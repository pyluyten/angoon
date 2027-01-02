/// Git timestamps are Unix seconds. Use the viewer's zone at the commit instant.
String formatGitDate(int seconds) {
  if (seconds < -8640000000000 || seconds > 8640000000000) {
    return 'Unknown date';
  }
  final local = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  final stamp = local.toString();
  return stamp.substring(0, stamp.lastIndexOf(':'));
}
