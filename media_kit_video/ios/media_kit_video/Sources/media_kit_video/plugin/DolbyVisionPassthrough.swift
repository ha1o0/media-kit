import AVFoundation
#if os(tvOS)
  import AVKit
#endif
import CoreMedia
import CoreVideo
import IOSurface
import Metal
import QuartzCore
import UIKit

/// Native Dolby Vision presentation. The decoded frame goes to an
/// AVSampleBufferDisplayLayer, so the system compositor applies the per-frame
/// Dolby Vision display mapping (as AVPlayer does). libmpv draws only OSD and
/// subtitles into a transparent sRGB target shown in a layer above it.
///
/// libmpv owns presentation timing: every frame is enqueued for immediate
/// display when libmpv hands it over, exactly like the composited path.
final class DolbyVisionPassthroughView: UIView {
  override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }

  private var videoLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
  private let overlayLayer = CAMetalLayer()
  private let device: MTLDevice?
  private let queue: MTLCommandQueue?
  private var formatDescription: CMVideoFormatDescription?
  private var lastVideo: CVPixelBuffer?
  private var overlaySize = CGSize.zero
  private(set) var enqueuedFrames = 0
  private(set) var failures = 0
  var onFailure: ((String) -> Void)?
  private var rejected = false
  private var statusObserver: NSKeyValueObservation?
  // nextDrawable may wait for the compositor: never on the platform thread,
  // and keep at most the latest overlay waiting.
  private let overlayQueue = DispatchQueue(label: "media_kit_video.dovi-overlay", qos: .userInteractive)
  private let pendingOverlay = LatestPictureInPictureFrame<CVPixelBuffer>()
  #if os(tvOS)
    private let displayCriteria = TVDisplayCriteriaController()
    private var presentingCompositedHdr = false
    private var lastHdrColorSpace: Int32 = 0
    private var lastRefreshRate: Float = 0
    var onHdrFailure: ((String) -> Void)?
  #endif

  override init(frame: CGRect) {
    device = MTLCreateSystemDefaultDevice()
    queue = device?.makeCommandQueue()
    super.init(frame: frame)
    isOpaque = true
    backgroundColor = .black
    isUserInteractionEnabled = false
    videoLayer.videoGravity = .resizeAspect
    videoLayer.backgroundColor = UIColor.black.cgColor
    overlayLayer.device = device
    overlayLayer.pixelFormat = .bgra8Unorm
    overlayLayer.framebufferOnly = false
    overlayLayer.isOpaque = false
    overlayLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
    overlayLayer.contentsGravity = .resize
    layer.addSublayer(overlayLayer)
    statusObserver = videoLayer.observe(\.status, options: [.new]) { [weak self] layer, _ in
      guard layer.status == .failed else { return }
      DispatchQueue.main.async {
        guard let self = self, !self.isHidden,
          self.videoLayer.status == .failed || self.videoLayer.requiresFlushToResumeDecoding else { return }
        self.reject(String(describing: self.videoLayer.error))
      }
    }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func layoutSubviews() {
    super.layoutSubviews()
    layoutOverlay()
  }

  /// libplacebo positions subtitles inside a target with the video's display
  /// aspect; place that target over the aspect-fit video rectangle.
  private func layoutOverlay() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    overlayLayer.frame = overlaySize.width > 0 && overlaySize.height > 0
      ? AVMakeRect(aspectRatio: overlaySize, insideRect: bounds) : bounds
    CATransaction.commit()
  }

  private var isLayerFailed: Bool {
    #if os(tvOS)
      if #available(tvOS 18.0, *) {
        return videoLayer.sampleBufferRenderer.status == .failed ||
          videoLayer.sampleBufferRenderer.requiresFlushToResumeDecoding
      }
    #endif
    return videoLayer.status == .failed || videoLayer.requiresFlushToResumeDecoding
  }

  private var layerErrorDescription: String {
    #if os(tvOS)
      if #available(tvOS 18.0, *) {
        return String(describing: videoLayer.sampleBufferRenderer.error)
      }
    #endif
    return String(describing: videoLayer.error)
  }

  private func enqueueSample(_ sample: CMSampleBuffer) {
    #if os(tvOS)
      if #available(tvOS 18.0, *) {
        videoLayer.sampleBufferRenderer.enqueue(sample)
        return
      }
    #endif
    videoLayer.enqueue(sample)
  }

  private func flushLayerRemovingImage() {
    #if os(tvOS)
      if #available(tvOS 18.0, *) {
        videoLayer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
        return
      }
    #endif
    videoLayer.flushAndRemoveImage()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    #if os(tvOS)
      if window == nil {
        displayCriteria.reset()
      } else if !isHidden, let description = formatDescription, lastRefreshRate > 0 {
        displayCriteria.apply(to: window, formatDescription: description, refreshRate: lastRefreshRate)
      }
    #endif
  }

  /// Must be called on the main thread.
  @discardableResult
  func display(video: CVPixelBuffer, overlay: CVPixelBuffer?, refreshRate: Float = 0) -> Bool {
    guard !rejected else { return false }
    if isLayerFailed {
      reject(layerErrorDescription)
      return false
    }
    #if os(tvOS)
      if presentingCompositedHdr {
        presentingCompositedHdr = false
        lastHdrColorSpace = 0
        formatDescription = nil
        lastVideo = nil
      }
      if overlayLayer.isHidden { overlayLayer.isHidden = false }
      lastRefreshRate = refreshRate
    #endif
    // A paused redraw hands the same decoded frame again.
    if video !== lastVideo {
      guard let sample = makeSample(video) else {
        reject("could not create the Dolby Vision sample buffer")
        return false
      }
      enqueueSample(sample)
      lastVideo = video
      enqueuedFrames += 1
    }
    #if os(tvOS)
      displayCriteria.apply(to: window, formatDescription: formatDescription, refreshRate: refreshRate)
    #endif
    if let overlay = overlay { schedule(overlay) }
    return true
  }

  #if os(tvOS)
    /// Presents a libmpv-composited 10-bit PQ/HLG frame directly through
    /// AVSampleBufferDisplayLayer on tvOS (supports tvOS 15+ without requiring
    /// CAMetalLayer.wantsExtendedDynamicRangeContent).
    @discardableResult
    func displayCompositedHdr(pixel: CVPixelBuffer, colorSpace: Int32, refreshRate: Float) -> Bool {
      guard !rejected else { return false }
      if isLayerFailed {
        rejectHdr(layerErrorDescription)
        return false
      }
      guard let kind = PictureInPictureColorTags.kind(colorSpace: colorSpace),
        let surface = CVPixelBufferGetIOSurface(pixel)?.takeUnretainedValue() else {
        rejectHdr("composited HDR frame lacks an IOSurface or valid color space")
        return false
      }
      if !presentingCompositedHdr || lastHdrColorSpace != colorSpace {
        presentingCompositedHdr = true
        lastHdrColorSpace = colorSpace
        formatDescription = nil
        lastVideo = nil
      }
      overlayLayer.isHidden = true
      pendingOverlay.discard()
      lastRefreshRate = refreshRate
      if pixel !== lastVideo {
        var wrappedOut: Unmanaged<CVPixelBuffer>?
        guard CVPixelBufferCreateWithIOSurface(kCFAllocatorDefault, surface, nil, &wrappedOut) == kCVReturnSuccess,
          let wrapped = wrappedOut?.takeRetainedValue() else {
          rejectHdr("could not wrap composited HDR IOSurface")
          return false
        }
        CVBufferSetAttachment(wrapped, DolbyVisionFrame.decoderOwnerAttachmentKey, pixel, .shouldNotPropagate)
        HDRPictureInPictureTags.apply(wrapped, kind: kind, yuv: false)
        let transfer = kind == .pq
          ? kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ
          : kCVImageBufferTransferFunction_ITU_R_2100_HLG
        IOSurfaceSetValue(surface, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_2020)
        IOSurfaceSetValue(surface, kCVImageBufferTransferFunctionKey, transfer)
        guard let sample = makeSample(wrapped) else {
          rejectHdr("could not create HDR sample buffer")
          return false
        }
        enqueueSample(sample)
        lastVideo = pixel
        enqueuedFrames += 1
      }
      displayCriteria.apply(to: window, formatDescription: formatDescription, refreshRate: refreshRate)
      return true
    }

    private func rejectHdr(_ reason: String) {
      guard !rejected else { return }
      rejected = true
      failures += 1
      pendingOverlay.discard()
      flushLayerRemovingImage()
      displayCriteria.reset()
      lastVideo = nil
      presentingCompositedHdr = false
      lastHdrColorSpace = 0
      NSLog("DolbyVisionPassthroughView: falling back from tvOS HDR sample layer: %@", reason)
      onHdrFailure?(reason)
    }
  #endif

  private func reject(_ reason: String) {
    #if os(tvOS)
      if presentingCompositedHdr {
        rejectHdr(reason)
        return
      }
    #endif
    guard !rejected else { return }
    rejected = true
    failures += 1
    pendingOverlay.discard()
    flushLayerRemovingImage()
    #if os(tvOS)
      displayCriteria.reset()
    #endif
    lastVideo = nil
    NSLog("DolbyVisionPassthroughView: falling back to mpv: %@", reason)
    onFailure?(reason)
  }

  private func schedule(_ overlay: CVPixelBuffer) {
    guard let surface = CVPixelBufferGetIOSurface(overlay)?.takeUnretainedValue() else { return }
    let size = CGSize(width: IOSurfaceGetWidth(surface), height: IOSurfaceGetHeight(surface))
    if overlaySize != size {
      overlaySize = size
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      overlayLayer.drawableSize = size
      CATransaction.commit()
      layoutOverlay()
    }
    guard pendingOverlay.store(overlay, handoff: false) else { return }
    overlayQueue.async { [weak self] in
      guard let self = self, let pending = self.pendingOverlay.take() else { return }
      self.present(pending.frame)
    }
  }

  /// Drops the retained image, e.g. when the source is no longer Dolby Vision.
  func clear() {
    pendingOverlay.discard()
    flushLayerRemovingImage()
    #if os(tvOS)
      displayCriteria.reset()
      presentingCompositedHdr = false
      lastHdrColorSpace = 0
      lastRefreshRate = 0
      overlayLayer.isHidden = false
    #endif
    lastVideo = nil
    formatDescription = nil
    rejected = false
  }

  private func makeSample(_ pixel: CVPixelBuffer) -> CMSampleBuffer? {
    if formatDescription == nil ||
      !CMVideoFormatDescriptionMatchesImageBuffer(formatDescription!, imageBuffer: pixel) {
      var description: CMVideoFormatDescription?
      guard CMVideoFormatDescriptionCreateForImageBuffer(
        allocator: kCFAllocatorDefault, imageBuffer: pixel,
        formatDescriptionOut: &description) == noErr else { return nil }
      formatDescription = description
    }
    guard let description = formatDescription else { return nil }
    var timing = CMSampleTimingInfo(duration: .invalid,
      presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    guard CMSampleBufferCreateReadyWithImageBuffer(
      allocator: kCFAllocatorDefault, imageBuffer: pixel, formatDescription: description,
      sampleTiming: &timing, sampleBufferOut: &sample) == noErr, let sample = sample else { return nil }
    if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
      CFArrayGetCount(attachments) > 0 {
      let dictionary = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
      CFDictionarySetValue(dictionary,
        Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
        Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
    return sample
  }

  private func present(_ overlay: CVPixelBuffer) {
    guard let device = device, let queue = queue,
      CVPixelBufferGetPixelFormatType(overlay) == kCVPixelFormatType_32BGRA,
      let surface = CVPixelBufferGetIOSurface(overlay)?.takeUnretainedValue() else { return }
    let width = IOSurfaceGetWidth(surface), height = IOSurfaceGetHeight(surface)
    guard width > 0, height > 0 else { return }
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
    descriptor.storageMode = .shared
    descriptor.usage = .shaderRead
    guard let source = device.makeTexture(descriptor: descriptor, iosurface: surface, plane: 0),
      let drawable = overlayLayer.nextDrawable(),
      drawable.texture.width == width, drawable.texture.height == height,
      let commandBuffer = queue.makeCommandBuffer(),
      let blit = commandBuffer.makeBlitCommandEncoder() else { return }
    blit.copy(from: source, sourceSlice: 0, sourceLevel: 0,
      sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: width, height: height, depth: 1),
      to: drawable.texture, destinationSlice: 0, destinationLevel: 0,
      destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
    blit.endEncoding()
    commandBuffer.addCompletedHandler { [overlay] _ in withExtendedLifetime(overlay) {} }
    commandBuffer.present(drawable)
    commandBuffer.commit()
  }

  func stats() -> [String: Any] {
    var result: [String: Any] = ["enqueued": enqueuedFrames, "failures": failures,
     "status": videoLayer.status.rawValue,
     "error": videoLayer.error.map { String(describing: $0) } ?? NSNull(),
     "rpuBytes": lastVideo.map { DolbyVisionFrame.describe($0)["rpuBytes"] ?? 0 } ?? 0,
     "transfer": lastVideo.map { DolbyVisionFrame.describe($0)["transfer"] ?? "absent" } ?? "absent",
     "overlaySize": String(describing: overlaySize)]
    #if os(tvOS)
      if #available(tvOS 18.0, *) {
        result["status"] = videoLayer.sampleBufferRenderer.status.rawValue
        result["error"] = videoLayer.sampleBufferRenderer.error.map { String(describing: $0) } ?? NSNull()
      }
      result["hdrDirect"] = presentingCompositedHdr
      result["hdrColorSpace"] = lastHdrColorSpace
      result["displayCriteria"] = displayCriteria.stats(for: window)
    #endif
    return result
  }
}
