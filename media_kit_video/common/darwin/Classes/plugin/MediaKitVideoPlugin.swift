#if canImport(Flutter)
  import Flutter
#elseif canImport(FlutterMacOS)
  import FlutterMacOS
#endif

public class MediaKitVideoPlugin: NSObject, FlutterPlugin {
  private static let CHANNEL_NAME = "com.alexmercerind/media_kit_video"

  public static func register(with registrar: FlutterPluginRegistrar) {
    #if canImport(Flutter)
      let binaryMessenger = registrar.messenger()
      let registry = registrar.textures()
      let utils: UtilsProtocol? = nil
    #elseif canImport(FlutterMacOS)
      let binaryMessenger = registrar.messenger
      let registry = registrar.textures
      let utils: UtilsProtocol? = Utils(registrar)
    #endif

    let channel = FlutterMethodChannel(
      name: CHANNEL_NAME,
      binaryMessenger: binaryMessenger
    )
    let instance = MediaKitVideoPlugin(
      registry: registry,
      channel: channel,
      utils: utils
    )
    registrar.addMethodCallDelegate(instance, channel: channel)
    #if os(iOS) || os(tvOS)
      let factory = HDRMetalVideoPlatformViewFactory { [weak instance] textureId, view in
        instance?.videoOutputManager.attachHdrView(textureId: textureId, view: view)
      }
      instance.hdrViewFactory = factory
      registrar.register(factory, withId: "media_kit_video/hdr")
    #endif
  }

  private let channel: FlutterMethodChannel
  private let videoOutputManager: VideoOutputManager
  private let utils: UtilsProtocol?
  #if os(iOS) || os(tvOS)
    private var hdrViewFactory: HDRMetalVideoPlatformViewFactory?
  #endif

  init(
    registry: FlutterTextureRegistry,
    channel: FlutterMethodChannel,
    utils: UtilsProtocol?
  ) {
    self.channel = channel
    videoOutputManager = VideoOutputManager(
      registry: registry
    )
    self.utils = utils
  }

  public func handle(
    _ call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    switch call.method {
    case "VideoOutputManager.Create":
      handleCreateMethodCall(call.arguments, result)
    case "VideoOutputManager.SetSize":
      handleSetSizeMethodCall(call.arguments, result)
    case "VideoOutputManager.SetAnime4KEnabled":
      handleSetAnime4KEnabledMethodCall(call.arguments, result)
    case "VideoOutputManager.SetPostProcessingEffect":
      handleSetPostProcessingEffectMethodCall(call.arguments, result)
    #if os(iOS) || os(tvOS)
      case "IOSHdrVideoView.UpdateLayout":
        guard let args = call.arguments as? [String: Any],
          let viewId = args["viewId"] as? NSNumber else {
          result(nil)
          return
        }
        hdrViewFactory?.updateLayout(viewId: viewId.int64Value, arguments: args)
        result(nil)
      case "VideoOutputManager.GetRenderStats":
        guard let args = call.arguments as? [String: Any],
          let value = args["handle"] as? String, let handle = Int64(value) else {
          result(nil)
          return
        }
        videoOutputManager.renderStats(handle: handle, reset: args["reset"] as? Bool ?? false) { result($0) }
      case "VideoOutputManager.ProbeGpuRecovery":
        guard ProcessInfo.processInfo.environment["BOTA_IOS_RENDER_PROBE"] == "1",
          let args = call.arguments as? [String: Any],
          let value = args["handle"] as? String, let handle = Int64(value) else {
          result(false)
          return
        }
        videoOutputManager.probeGpuRecovery(handle: handle) { result($0) }
      case "VideoOutputManager.GetHdrState":
        guard let args = call.arguments as? [String: Any],
          let value = args["handle"] as? String, let handle = Int64(value) else {
          result(nil)
          return
        }
        result(videoOutputManager.hdrState(handle: handle))
      case "VideoOutputManager.CopyArtwork":
        guard let args = call.arguments as? [String: Any],
          let value = args["handle"] as? String, let handle = Int64(value) else {
          result(nil)
          return
        }
        videoOutputManager.copyArtwork(handle: handle) { data in
          result(data.map { FlutterStandardTypedData(bytes: $0) })
        }
    #endif
    case "VideoOutputManager.Dispose":
      handleDisposeMethodCall(call.arguments, result)
    case "Utils.EnterNativeFullscreen":
      handleEnterNativeFullscreenMethodCall(call.arguments, result)
    case "Utils.ExitNativeFullscreen":
      handleExitNativeFullscreenMethodCall(call.arguments, result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleCreateMethodCall(
    _ arguments: Any?,
    _ result: FlutterResult
  ) {
    let args = arguments as? [String: Any]
    let handleStr = args?["handle"] as! String
    let handle: Int64? = Int64(handleStr)
    let configDict = args?["configuration"] as! [String: Any]
    let configuration = VideoOutputConfiguration.fromDict(configDict)

    assert(handle != nil, "handle must be an Int64")

    videoOutputManager.create(
      handle: handle!,
      configuration: configuration,
      textureUpdateCallback: { (_ textureId: Int64, _ size: CGSize, _ hdrActive: Bool) in
        self.channel.invokeMethod(
          "VideoOutput.Resize",
          arguments: [
            "handle": handle!,
            "id": textureId,
            "hdrActive": hdrActive,
            "rect": [
              "top": 0,
              "left": 0,
              "width": size.width,
              "height": size.height,
            ],
          ] as [String: Any]
        )
      }
    )

    result(nil)
  }

  private func handleSetSizeMethodCall(
    _ arguments: Any?,
    _ result: FlutterResult
  ) {
    let args = arguments as? [String: Any]
    let handleStr = args?["handle"] as! String
    let widthStr = args?["width"] as! String
    let heightStr = args?["height"] as! String

    let handle: Int64? = Int64(handleStr)
    let width: Int64? = Int64(widthStr)
    let height: Int64? = Int64(heightStr)

    assert(handle != nil, "handle must be an Int64")

    self.videoOutputManager.setSize(
      handle: handle!,
      width: width,
      height: height
    )

    result(nil)
  }

  private func handleSetAnime4KEnabledMethodCall(
    _ arguments: Any?,
    _ result: FlutterResult
  ) {
    let args = arguments as? [String: Any]
    let handleStr = args?["handle"] as! String
    let enabled = args?["enabled"] as! Bool
    let handle: Int64? = Int64(handleStr)

    assert(handle != nil, "handle must be an Int64")

    _ = self.videoOutputManager.setPostProcessingEffect(
      handle: handle!,
      effect: "anime4k.restore_cnn_s",
      enabled: enabled
    )

    result(nil)
  }

  private func handleSetPostProcessingEffectMethodCall(
    _ arguments: Any?,
    _ result: FlutterResult
  ) {
    let args = arguments as? [String: Any]
    let handleStr = args?["handle"] as! String
    let effect = args?["effect"] as! String
    let enabled = args?["enabled"] as! Bool
    let handle: Int64? = Int64(handleStr)

    assert(handle != nil, "handle must be an Int64")

    let applied = self.videoOutputManager.setPostProcessingEffect(
      handle: handle!,
      effect: effect,
      enabled: enabled
    )

    result(applied)
  }

  private func handleDisposeMethodCall(
    _ arguments: Any?,
    _ result: FlutterResult
  ) {
    let args = arguments as? [String: Any]
    let handleStr = args?["handle"] as! String
    let handle: Int64? = Int64(handleStr)

    assert(handle != nil, "handle must be an Int64")

    videoOutputManager.destroy(
      handle: handle!
    )

    result(nil)
  }

  private func handleEnterNativeFullscreenMethodCall(
    _: Any?,
    _ result: FlutterResult
  ) {
    if utils == nil {
      return result(FlutterMethodNotImplemented)
    }

    utils?.enterNativeFullscreen()
    result(nil)
  }

  private func handleExitNativeFullscreenMethodCall(
    _: Any?,
    _ result: FlutterResult
  ) {
    if utils == nil {
      return result(FlutterMethodNotImplemented)
    }

    utils?.exitNativeFullscreen()
    result(nil)
  }
}
