/// Computes a 2-letter uppercase shortcut from a person's display name.
/// - "Anna Müller" -> "AM"
/// - "Lisa" -> "LI"
/// - "Dr. Max von Berg" -> "DB" (first & last token)
String computeDutyInitials(String name) {
  final cleaned = name.trim();
  if (cleaned.isEmpty) return '?';
  final parts = cleaned.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.length >= 2) {
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1)).toUpperCase();
  }
  final single = parts.first;
  return single.length >= 2 ? single.substring(0, 2).toUpperCase() : single.toUpperCase();
}

/// Normalizes an optional time string ("16:30:00" or "16:30") into "HH:mm".
String? normalizeDutyTime(dynamic raw) {
  if (raw == null) return null;
  final s = raw.toString().trim();
  if (s.isEmpty) return null;
  final match = RegExp(r'^(\d{1,2}):(\d{2})(?::\d{2})?$').firstMatch(s);
  if (match == null) return null;
  final h = int.tryParse(match.group(1)!);
  final m = int.tryParse(match.group(2)!);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return null;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}

class Duty {
  final int id;
  final DateTime dutyDate; // local date-only (year, month, day)
  final int userId;
  final String name;
  final String initials;
  final bool isOwn;
  final String? estimatedTime; // optional "HH:mm"

  Duty({
    required this.id,
    required this.dutyDate,
    required this.userId,
    required this.name,
    required this.initials,
    required this.isOwn,
    this.estimatedTime,
  });

  String? get formattedEstimatedTime =>
      estimatedTime != null ? 'ca. $estimatedTime Uhr' : null;

  factory Duty.fromJson(Map<String, dynamic> j) {
    final rawDate = (j['duty_date'] ?? j['date'] ?? '').toString();
    DateTime parsedDate;
    if (rawDate.length >= 10) {
      final d = DateTime.parse(rawDate.substring(0, 10));
      parsedDate = DateTime(d.year, d.month, d.day);
    } else {
      final now = DateTime.now();
      parsedDate = DateTime(now.year, now.month, now.day);
    }

    final displayName = (j['name'] as String? ?? '').trim();
    final rawInitials = (j['initials'] as String? ?? '').trim();
    final resolvedInitials = rawInitials.isNotEmpty
        ? rawInitials.toUpperCase()
        : computeDutyInitials(displayName);

    final rawIsOwn = j['is_own'];
    final isOwn = rawIsOwn is bool
        ? rawIsOwn
        : (rawIsOwn.toString() == '1' || rawIsOwn.toString().toLowerCase() == 'true');

    return Duty(
      id: j['id'] is int ? j['id'] as int : int.parse(j['id'].toString()),
      dutyDate: parsedDate,
      userId: j['user_id'] is int ? j['user_id'] as int : int.parse(j['user_id'].toString()),
      name: displayName,
      initials: resolvedInitials,
      isOwn: isOwn,
      estimatedTime: normalizeDutyTime(j['estimated_time'] ?? j['estimatedTime']),
    );
  }
}
