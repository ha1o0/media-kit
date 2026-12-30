/// A direct decoder Surface cannot apply mpv video filters or shaders.
/// The native VO still renders subtitle tracks through mpv/libass.
bool androidDirectOutputEligible({
  required String decoder,
  required Object? tracks,
  required String hdrHint,
  required String filters,
  required String shaders,
  required String deinterlace,
  bool allowSdr = false,
  bool forceSdrToneMap = false,
}) {
  if (!const {'mediacodec', 'mediacodec,mediacodec-copy'}.contains(decoder) ||
      (!allowSdr && hdrHint == 'no') ||
      !const {'', '[]'}.contains(filters) ||
      !const {'', '[]'}.contains(shaders) ||
      !const {'no', 'false', '0', ''}.contains(deinterlace)) {
    return false;
  }
  if (tracks is! List) return false;
  final selectedHdr = tracks.any((track) =>
      track is Map &&
      track['type'] == 'video' &&
      track['selected'] == true &&
      (const {'pq', 'hlg'}.contains(track['demux-gamma']) ||
          const {5, 7, 8, 10, 20}.contains(track['dolby-vision-profile'])));
  // When an SDR-only legacy device explicitly chooses "map to SDR", route
  // HDR/Dolby sources through mpv's GPU pipeline so tone mapping executes.
  if (allowSdr && selectedHdr && forceSdrToneMap) {
    return false;
  }
  return tracks.any((track) =>
      track is Map &&
      track['type'] == 'video' &&
      track['selected'] == true &&
      const {'h264', 'hevc', 'vp9', 'av1'}.contains(track['codec']) &&
      (track['demux-rotate'] == null || track['demux-rotate'] == 0) &&
      (allowSdr ||
          const {'pq', 'hlg'}.contains(track['demux-gamma']) ||
          const {5, 8, 10}.contains(track['dolby-vision-profile'])));
}

bool androidDirectOutputNeedsRenderer(
  String property,
  String value, {
  bool allowSdr = false,
  bool hdrActive = true,
  bool sourceIsHdr = false,
}) {
  switch (property) {
    case 'hwdec':
      return !const {'mediacodec', 'mediacodec,mediacodec-copy'}
          .contains(value);
    case 'vf':
    case 'glsl-shaders':
      return !const {'', '[]'}.contains(value);
    case 'deinterlace':
      return !const {'no', 'false', '0', ''}.contains(value);
    case 'target-colorspace-hint':
      return (!allowSdr || (hdrActive && sourceIsHdr)) && value == 'no';
    case 'user-data/floe-sdr-tone-map':
      return allowSdr && !hdrActive && sourceIsHdr && value == 'yes';
    case 'sub-hdr-peak':
    case 'image-subs-hdr-peak':
      return hdrActive && value != 'sdr' && double.tryParse(value) != 203;
    case 'secondary-sub-hdr-peak':
    case 'secondary-image-subs-hdr-peak':
      return hdrActive &&
          value != 'shared' &&
          value != 'sdr' &&
          double.tryParse(value) != 203;
    case 'brightness':
    case 'contrast':
    case 'saturation':
    case 'gamma':
    case 'hue':
      return double.tryParse(value) != 0;
    default:
      return false;
  }
}

bool androidDirectCommandNeedsRenderer(List<String> command) {
  final args = command.where((part) => part != 'no-osd').toList();
  if (args.length < 2) return false;
  if (args.first == 'vf') return args[1] != 'remove' && args[1] != 'clr';
  return args.length > 2 &&
      args[0] == 'change-list' &&
      args[1] == 'glsl-shaders' &&
      args[2] != 'remove' &&
      args[2] != 'clr';
}

/// Whether setting [property] to [value] clears a condition that required GPU
/// rendering, so direct output can be re-evaluated during playback.
bool androidDirectOutputCanReenter(
  String property,
  String value, {
  bool allowSdr = false,
  bool hdrActive = true,
  bool sourceIsHdr = false,
}) {
  const watchedProperties = {
    'hwdec',
    'vf',
    'glsl-shaders',
    'deinterlace',
    'target-colorspace-hint',
    'user-data/floe-sdr-tone-map',
    'sub-hdr-peak',
    'image-subs-hdr-peak',
    'secondary-sub-hdr-peak',
    'secondary-image-subs-hdr-peak',
    'brightness',
    'contrast',
    'saturation',
    'gamma',
    'hue',
  };
  return watchedProperties.contains(property) &&
      !androidDirectOutputNeedsRenderer(
        property,
        value,
        allowSdr: allowSdr,
        hdrActive: hdrActive,
        sourceIsHdr: sourceIsHdr,
      );
}
