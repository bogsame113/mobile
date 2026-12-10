/// Formats a playback time the way players show it: `m:ss`, and `h:mm:ss`
/// from one hour. A negative or missing time is shown as `0:00`.
String formatVideoTime(Duration time) {
  final totalSeconds = time.isNegative ? 0 : time.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$ss';
  }
  return '$minutes:$ss';
}
