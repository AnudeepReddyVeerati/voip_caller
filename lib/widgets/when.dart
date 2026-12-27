import 'package:flutter/material.dart';

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

int _daysBetween(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day)
    .difference(DateTime.utc(a.year, a.month, a.day))
    .inDays;

/// "Today", "Yesterday", "Tomorrow", or "Mon 3 Nov".
String dayLabel(DateTime day, DateTime now) {
  switch (_daysBetween(day, now)) {
    case 0:
      return 'Today';
    case 1:
      return 'Yesterday';
    case -1:
      return 'Tomorrow';
  }
  final year = day.year == now.year ? '' : ' ${day.year}';
  return '${_days[day.weekday - 1]} ${day.day} ${_months[day.month - 1]}$year';
}

String clock(BuildContext context, DateTime t) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(t),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

/// "Active 5 min ago". Empty if we've never seen them.
String lastActive(DateTime? seen, DateTime now) {
  if (seen == null) return 'Offline';
  final ago = now.difference(seen);
  if (ago.inMinutes < 2) return 'Active just now';
  if (ago.inHours < 1) return 'Active ${ago.inMinutes} min ago';
  if (ago.inHours < 24) return 'Active ${ago.inHours} hr ago';
  if (ago.inDays < 7) {
    return 'Active ${ago.inDays} ${ago.inDays == 1 ? 'day' : 'days'} ago';
  }
  return 'Last active ${dayLabel(seen, now)}';
}

/// "4:12", or "1:04:12" past an hour.
String timer(Duration d) {
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  if (d.inHours == 0) return '${d.inMinutes}:$s';
  return '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:$s';
}

/// "4 min 12 s", for reading rather than watching.
String spoken(Duration d) {
  if (d.inMinutes == 0) return '${d.inSeconds} s';
  if (d.inHours == 0) return '${d.inMinutes} min ${d.inSeconds % 60} s';
  return '${d.inHours} hr ${d.inMinutes % 60} min';
}
