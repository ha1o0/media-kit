/// Tracks whether the active Android native HDR Surface has received a rendered
/// video frame for the current file and surface binding, so an empty
/// SurfaceView punch-hole never reveals a stale Flutter surface behind it
/// before playback begins.
class AndroidNativeFrameGate {
  int? _readyWid;
  int? _pendingRestartWid;
  bool _hasDecodedDimensions = false;
  Duration? _lastPosition;

  bool get isReady => _readyWid != null;
  bool get hasDecodedDimensions => _hasDecodedDimensions;

  /// Seeds decoded dimensions when attaching to an already-configured player.
  void seedVideoDimensions(int? width, int? height) {
    if ((width ?? 0) > 0 && (height ?? 0) > 0) {
      _hasDecodedDimensions = true;
    }
  }

  /// Resets frame readiness when unloading or preparing a new media item.
  void resetForMedia() {
    _readyWid = null;
    _pendingRestartWid = null;
    _hasDecodedDimensions = false;
    _lastPosition = null;
  }

  /// Clears readiness when binding a different native surface so a freshly
  /// created SurfaceView stays covered until mpv renders into it.
  void onSurfaceBindingChanged(int? wid) {
    if (wid == null || wid == 0 || wid != _readyWid) {
      _readyWid = null;
      _pendingRestartWid = null;
      _lastPosition = null;
    }
  }

  /// Records decoded video dimensions for the current file. Returns the wid to
  /// reveal if an earlier playback restart was waiting on video dimensions.
  int? onVideoDimensions({
    required int width,
    required int height,
    required bool canReveal,
    required int? wid,
  }) {
    final valid = width > 0 && height > 0;
    _hasDecodedDimensions = valid;
    if (!valid || !canReveal || wid == null || wid == 0) return null;
    if (_pendingRestartWid != wid || _readyWid == wid) return null;
    return _markReady(wid);
  }

  /// Primary reveal signal: mpv emits MPV_EVENT_PLAYBACK_RESTART after queueing
  /// the first frame (including paused starts and resume seeks).
  int? onPlaybackRestart({
    required bool canReveal,
    required int? wid,
  }) {
    if (!canReveal || wid == null || wid == 0) return null;
    if (_readyWid == wid) return null;
    if (!_hasDecodedDimensions) {
      _pendingRestartWid = wid;
      return null;
    }
    return _markReady(wid);
  }

  /// Fallback reveal signal when playback position advances smoothly without a
  /// playback-restart notification.
  int? onPosition({
    required Duration position,
    required bool playing,
    required bool buffering,
    required bool canReveal,
    required int? wid,
  }) {
    if (!canReveal || wid == null || wid == 0) {
      _lastPosition = null;
      return null;
    }
    if (_readyWid == wid) return null;
    final previous = _lastPosition;
    _lastPosition = position;
    if (previous == null || !playing || buffering) return null;
    final delta = position - previous;
    if (delta <= Duration.zero || delta > const Duration(seconds: 2)) {
      return null;
    }
    if (!_hasDecodedDimensions) return null;
    return _markReady(wid);
  }

  /// Fallback reveal for non-seekable live streams after a surface rebind,
  /// where widListener skips seeking and mpv will not emit playback-restart.
  int? onNonSeekableRebind({
    required bool canReveal,
    required int? wid,
  }) {
    if (!canReveal || wid == null || wid == 0) return null;
    if (_readyWid == wid) return null;
    if (!_hasDecodedDimensions) return null;
    return _markReady(wid);
  }

  int _markReady(int wid) {
    _readyWid = wid;
    _pendingRestartWid = null;
    return wid;
  }
}
