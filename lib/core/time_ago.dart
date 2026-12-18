/// Small relative-time helper mirroring date-fns formatDistanceToNow.
String formatDistanceToNow(DateTime? dt) {
  if (dt == null) return '';
  final diff = DateTime.now().difference(dt.toLocal());
  String plural(int n, String unit) => n == 1 ? '1 $unit' : '$n ${unit}s';
  if (diff.inSeconds < 60) return 'a few seconds ago';
  if (diff.inMinutes < 60) return '${plural(diff.inMinutes, 'minute')} ago';
  if (diff.inHours < 24) return '${plural(diff.inHours, 'hour')} ago';
  if (diff.inDays < 7) return '${plural(diff.inDays, 'day')} ago';
  if (diff.inDays < 30) return '${plural(diff.inDays ~/ 7, 'week')} ago';
  if (diff.inDays < 365) return '${plural(diff.inDays ~/ 30, 'month')} ago';
  return '${plural(diff.inDays ~/ 365, 'year')} ago';
}
