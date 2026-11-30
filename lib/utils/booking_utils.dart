import '../models/booking.dart';

/// Computes the ISO 8601 week year and week number for [date].
Map<String, int> isoWeekYear(DateTime date) {
  final d = DateTime.utc(date.year, date.month, date.day);
  final weekday = d.weekday;
  final thursday = d.add(Duration(days: 4 - weekday));
  final isoYear = thursday.year;
  final firstThursday = DateTime.utc(isoYear, 1, 4);
  final daysDiff = thursday.difference(DateTime.utc(isoYear, 1, 1)).inDays;
  final weekNumber = ((daysDiff + (firstThursday.weekday - 1)) / 7).floor() + 1;
  return {'year': isoYear, 'week': weekNumber};
}

/// Computes the maximum number of simultaneous bookings in [existingBookings]
/// that overlap any instant of `[slotStart, slotEnd)` using a sweep-line scan.
/// Back-to-back bookings touching only at a boundary are not counted as overlapping.
int maxConcurrentBookings({
  required DateTime slotStart,
  required DateTime slotEnd,
  required Iterable<Booking> existingBookings,
  int? excludeBookingId,
}) {
  final startUtc = slotStart.toUtc();
  final endUtc = slotEnd.toUtc();
  if (!endUtc.isAfter(startUtc)) return 0;

  final events = <({DateTime time, int delta})>[];
  for (final b in existingBookings) {
    if (excludeBookingId != null && b.id == excludeBookingId) continue;
    final bStart = b.start.toUtc();
    final bEnd = b.end.toUtc();
    if (!bStart.isBefore(endUtc) || !bEnd.isAfter(startUtc)) continue;

    final clampedStart = bStart.isBefore(startUtc) ? startUtc : bStart;
    final clampedEnd = bEnd.isAfter(endUtc) ? endUtc : bEnd;
    if (clampedEnd.isAfter(clampedStart)) {
      events.add((time: clampedStart, delta: 1));
      events.add((time: clampedEnd, delta: -1));
    }
  }

  // Sort chronologically; on ties process ends (-1) before starts (+1)
  events.sort((a, b) {
    final cmp = a.time.compareTo(b.time);
    if (cmp != 0) return cmp;
    return a.delta.compareTo(b.delta);
  });

  int running = 0;
  int peak = 0;
  for (final e in events) {
    running += e.delta;
    if (running > peak) peak = running;
  }
  return peak;
}
