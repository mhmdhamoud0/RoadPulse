/// Small text-formatting helpers, written by hand to avoid adding the
/// `intl` package just for a few date strings.
class Formatters {
  Formatters._();

  static String _twoDigits(int n) => n.toString().padLeft(2, '0');

  /// "14:05"
  static String time(DateTime t) => '${_twoDigits(t.hour)}:${_twoDigits(t.minute)}';

  /// "Today, 14:05" / "Yesterday, 09:12" / "28/11/2026, 18:40"
  static String dateTime(DateTime t) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(t.year, t.month, t.day);
    final diff = today.difference(day).inDays;

    if (diff == 0) return 'Today, ${time(t)}';
    if (diff == 1) return 'Yesterday, ${time(t)}';
    return '${_twoDigits(t.day)}/${_twoDigits(t.month)}/${t.year}, ${time(t)}';
  }

  /// "28/11"
  static String dayMonth(DateTime t) =>
      '${_twoDigits(t.day)}/${_twoDigits(t.month)}';

  /// "04:37" or "1:04:37"
  static String duration(Duration d) {
    final minutes = _twoDigits(d.inMinutes.remainder(60));
    final seconds = _twoDigits(d.inSeconds.remainder(60));
    return d.inHours > 0
        ? '${d.inHours}:$minutes:$seconds'
        : '$minutes:$seconds';
  }

  /// "350 m" / "1.2 km"
  static String distance(double meters) => meters < 1000
      ? '${meters.round()} m'
      : '${(meters / 1000).toStringAsFixed(1)} km';
}
