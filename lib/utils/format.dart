String formatBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  const units = <String>['B', 'KB', 'MB', 'GB'];
  var size = bytes.toDouble();
  var unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit++;
  }
  final text = size >= 100 || unit == 0
      ? size.toStringAsFixed(0)
      : size.toStringAsFixed(1);
  return '$text ${units[unit]}';
}

String formatPosition(Duration d) {
  final minutes = d.inMinutes;
  final seconds = d.inSeconds.remainder(60);
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// 用本地文件大小和时长反算码率，吸附到 B 站常见的几档。
///
/// 直接按 8.2MB / 6 分钟 算出来会是 191、196 这种数字，
/// 吸附到 64 / 132 / 192 才不会让「同一档」看起来忽高忽低。
String bitrateText(int fileSize, int duration) {
  if (fileSize <= 0 || duration <= 0) return 'AAC';
  final raw = fileSize * 8 / duration / 1000;
  const known = <int>[64, 132, 192];
  var best = known.first;
  var bestDiff = double.infinity;
  for (final kbps in known) {
    final diff = (raw - kbps).abs();
    if (diff < bestDiff) {
      bestDiff = diff;
      best = kbps;
    }
  }
  final value = bestDiff <= best * 0.15 ? best : raw.round();
  return 'AAC · ${value}kbps';
}
