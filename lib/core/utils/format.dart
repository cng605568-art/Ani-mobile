/// `14:22`, `1:02:09`. Always zero-padded so tabular figures line up.
String formatClock(Duration d) {
  final negative = d.isNegative;
  final total = d.abs();
  final h = total.inHours;
  final m = total.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = total.inSeconds.remainder(60).toString().padLeft(2, '0');
  final body = h > 0 ? '$h:$m:$s' : '$m:$s';
  return negative ? '-$body' : body;
}

/// `1.2 GB`, `640 MB`, `12 KB`.
String formatBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  const kb = 1024;
  const mb = kb * 1024;
  const gb = mb * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(0)} MB';
  return '${(bytes / kb).toStringAsFixed(0)} KB';
}

/// `2D 4H`, `5H 12M`, `8M` until a unix timestamp (seconds).
String formatCountdown(int unixSeconds) {
  final target = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000);
  final d = target.difference(DateTime.now());
  if (d.isNegative) return 'NOW';
  if (d.inDays > 0) return '${d.inDays}D ${d.inHours.remainder(24)}H';
  if (d.inHours > 0) return '${d.inHours}H ${d.inMinutes.remainder(60)}M';
  return '${d.inMinutes.clamp(1, 59)}M';
}

/// `01`, `12`, `104`.
String pad2(int n) => n.toString().padLeft(2, '0');
