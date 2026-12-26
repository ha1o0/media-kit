#if os(tvOS)
  import AVFoundation
  import AVKit
  import CoreMedia
  import UIKit

  /// Coordinates Apple TV dynamic range and refresh rate matching via
  /// `AVDisplayManager.preferredDisplayCriteria` (public initializer on tvOS 17+).
  /// Restores the window's default criteria when leaving HDR/Dolby playback.
  final class TVDisplayCriteriaController {
    private weak var appliedWindow: UIWindow?
    private var appliedRefreshRate: Float = 0
    private var appliedFormat: CMVideoFormatDescription?

    func apply(
      to window: UIWindow?,
      formatDescription: CMVideoFormatDescription?,
      refreshRate: Float
    ) {
      guard #available(tvOS 17.0, *) else { return }
      guard let window = window,
        let formatDescription = formatDescription,
        refreshRate.isFinite, refreshRate >= 1, refreshRate <= 240 else {
        reset()
        return
      }
      let manager = window.avDisplayManager
      guard manager.isDisplayCriteriaMatchingEnabled else { return }
      if appliedWindow === window,
        abs(appliedRefreshRate - refreshRate) < 0.01,
        let previous = appliedFormat,
        CMFormatDescriptionEqual(previous, otherFormatDescription: formatDescription) {
        return
      }
      if let previousWindow = appliedWindow, previousWindow !== window {
        previousWindow.avDisplayManager.preferredDisplayCriteria = nil
      }
      manager.preferredDisplayCriteria = AVDisplayCriteria(
        refreshRate: refreshRate,
        formatDescription: formatDescription
      )
      appliedWindow = window
      appliedRefreshRate = refreshRate
      appliedFormat = formatDescription
    }

    func reset() {
      if let window = appliedWindow {
        window.avDisplayManager.preferredDisplayCriteria = nil
      }
      appliedWindow = nil
      appliedRefreshRate = 0
      appliedFormat = nil
    }

    func stats(for window: UIWindow?) -> [String: Any] {
      let enabled = window?.avDisplayManager.isDisplayCriteriaMatchingEnabled ?? false
      let switching = window?.avDisplayManager.isDisplayModeSwitchInProgress ?? false
      return [
        "matchingEnabled": enabled,
        "switching": switching,
        "refreshRate": appliedRefreshRate,
        "active": appliedWindow != nil,
      ]
    }
  }
#endif
