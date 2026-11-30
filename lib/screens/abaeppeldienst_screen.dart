import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:table_calendar/table_calendar.dart';
import '../config/brand.dart';
import '../models/duty.dart';
import '../services/api_service.dart';
import '../utils/app_feedback.dart';
import '../utils/picker_utils.dart';
import '../widgets/app_drawer.dart';
import '../widgets/feedback_widgets.dart';
import 'login_screen.dart';

class AbaeppeldienstScreen extends StatefulWidget {
  const AbaeppeldienstScreen({super.key});

  @override
  State<AbaeppeldienstScreen> createState() => _AbaeppeldienstScreenState();
}

class _AbaeppeldienstScreenState extends State<AbaeppeldienstScreen> {
  static const Color _ownDutyColor = Color(0xFF4F6F52); // muted sage green
  static const String _prefNameKey = 'duty_display_name';

  DateTime _focusedDay = DateTime.now();
  DateTime _selectedDay = DateTime.now();
  Map<DateTime, Duty> _duties = {};
  String? _lastUsedName;
  bool _loading = true;
  bool _submitting = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _focusedDay = _dateOnly(now);
    _selectedDay = _dateOnly(now);
    _loadDutiesForMonth(_focusedDay);
  }

  DateTime _dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  bool _isPastDate(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return _dateOnly(day).isBefore(today);
  }

  Future<void> _loadDutiesForMonth(DateTime monthAnchor) async {
    setState(() {
      _loading = true;
      _loadError = null;
    });

    try {
      final result = await ApiService.getDutiesForMonth(
        year: monthAnchor.year,
        month: monthAnchor.month,
      );

      if (!mounted) return;
      setState(() {
        final merged = Map<DateTime, Duty>.from(_duties);
        // Clear existing entries for the fetched month so released duties don't stay stale
        merged.removeWhere(
          (date, _) => date.year == monthAnchor.year && date.month == monthAnchor.month,
        );
        for (final duty in result.duties) {
          merged[_dateOnly(duty.dutyDate)] = duty;
        }
        _duties = merged;
        if (result.lastUsedName != null && result.lastUsedName!.isNotEmpty) {
          _lastUsedName = result.lastUsedName;
        }
        _loading = false;
      });
    } on AuthException {
      if (mounted) {
        setState(() => _loading = false);
        AppFeedback.showWarning(context, 'Sitzung abgelaufen. Bitte erneut anmelden.');
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
        );
      }
    } catch (e, st) {
      if (mounted) {
        final msg = AppFeedback.formatError(e, stackTrace: st, contextLabel: 'Abaeppeldienst');
        setState(() {
          _loading = false;
          if (_duties.isEmpty) _loadError = msg;
        });
        if (_duties.isNotEmpty) {
          AppFeedback.showError(
            context,
            msg,
            actionLabel: 'Erneut',
            onAction: () => _loadDutiesForMonth(monthAnchor),
          );
        }
      }
    }
  }

  void _jumpToToday() {
    final today = _dateOnly(DateTime.now());
    final monthChanged = _focusedDay.year != today.year || _focusedDay.month != today.month;
    setState(() {
      _focusedDay = today;
      _selectedDay = today;
    });
    if (monthChanged) {
      _loadDutiesForMonth(today);
    }
  }

  Future<void> _promptAndClaim(DateTime day) async {
    final prefs = await SharedPreferences.getInstance();
    final initialName = (_lastUsedName != null && _lastUsedName!.isNotEmpty)
        ? _lastUsedName!
        : (prefs.getString(_prefNameKey) ?? '');

    if (!mounted) return;
    final result = await showDialog<({String name, String estimatedTime})>(
      context: context,
      builder: (c) => _ClaimDutyDialog(date: day, initialName: initialName),
    );

    if (result == null || result.name.trim().isEmpty || !mounted) return;

    setState(() => _submitting = true);
    try {
      await prefs.setString(_prefNameKey, result.name.trim());
      final created = await ApiService.claimDuty(
        date: day,
        name: result.name.trim(),
        estimatedTime: result.estimatedTime,
      );

      if (!mounted) return;
      setState(() {
        _duties[_dateOnly(created.dutyDate)] = created;
        _lastUsedName = created.name;
      });
      AppFeedback.showSuccess(context, 'Dienst erfolgreich übernommen.');
    } on AuthException {
      if (mounted) {
        AppFeedback.showWarning(context, 'Sitzung abgelaufen. Bitte erneut anmelden.');
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
        );
      }
    } catch (e, st) {
      if (mounted) {
        setState(() => _submitting = false);
        final msg = AppFeedback.formatError(e, stackTrace: st, contextLabel: 'ClaimDuty');
        if (AppFeedback.isConflictError(e)) {
          await AppFeedback.showConflictDialog(
            context,
            title: 'Tag bereits vergeben',
            message: msg,
          );
          _loadDutiesForMonth(_focusedDay);
        } else {
          AppFeedback.showError(context, msg);
        }
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _confirmAndRelease(Duty duty) async {
    final fmtDate = DateFormat('EEE, dd.MM.yyyy', 'de_DE');
    final timeSuffix = duty.formattedEstimatedTime != null ? ' (${duty.formattedEstimatedTime})' : '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) {
        final scheme = Theme.of(c).colorScheme;
        return AlertDialog(
          title: const Text('Dienst stornieren?'),
          content: Text(
            'Möchten Sie den Dienst am ${fmtDate.format(duty.dutyDate)}$timeSuffix stornieren?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Abbrechen'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Stornieren'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() => _submitting = true);
    try {
      await ApiService.deleteDuty(duty.id);
      if (!mounted) return;
      setState(() {
        _duties.remove(_dateOnly(duty.dutyDate));
      });
      AppFeedback.showSuccess(context, 'Dienst storniert.');
    } on AuthException {
      if (mounted) {
        AppFeedback.showWarning(context, 'Sitzung abgelaufen. Bitte erneut anmelden.');
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
        );
      }
    } catch (e, st) {
      if (mounted) {
        AppFeedback.showError(context, e, stackTrace: st, contextLabel: 'DeleteDuty');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _buildDayCell(
    BuildContext context,
    DateTime day, {
    required bool isSelected,
    required bool isToday,
  }) {
    final duty = _duties[_dateOnly(day)];
    final bool claimed = duty != null;
    final bool isOwn = duty?.isOwn ?? false;
    final bool isPast = _isPastDate(day);

    Color backgroundColor;
    Color textColor;
    BoxBorder? border;

    if (claimed) {
      backgroundColor = isOwn ? _ownDutyColor : Brand.primary;
      textColor = Colors.white;
      if (isSelected) {
        border = Border.all(color: Colors.black87, width: 2.2);
      }
    } else {
      backgroundColor = isToday ? Brand.primary.withValues(alpha: 0.16) : Colors.transparent;
      textColor = isPast ? Colors.black38 : Colors.black87;
      if (isSelected) {
        border = Border.all(color: Brand.primary, width: 2.2);
      } else {
        border = Border.all(color: Colors.black12, width: 0.9);
      }
    }

    return Container(
      margin: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(9),
        border: border,
      ),
      alignment: Alignment.center,
      child: claimed
          ? Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${day.day}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: textColor,
                    height: 1.05,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  duty.initials,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: textColor.withValues(alpha: 0.95),
                    letterSpacing: 0.3,
                    height: 1.0,
                  ),
                ),
              ],
            )
          : Text(
              '${day.day}',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: isSelected || isToday ? FontWeight.w700 : FontWeight.w500,
                color: textColor,
              ),
            ),
    );
  }

  Widget _buildLegend() {
    Widget item(Color fill, String label, {bool outlined = false}) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(
              color: outlined ? Colors.white : fill,
              shape: BoxShape.circle,
              border: outlined ? Border.all(color: Colors.black38, width: 1.2) : null,
            ),
          ),
          const SizedBox(width: 5),
          Text(label, style: const TextStyle(fontSize: 11.5, color: Colors.black54)),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          item(_ownDutyColor, 'Eigener Dienst'),
          item(Brand.primary, 'Belegt'),
          item(Colors.white, 'Frei', outlined: true),
        ],
      ),
    );
  }

  Widget _buildActionCard(BuildContext context) {
    final fmtFullDate = DateFormat('EEEE, dd.MM.yyyy', 'de_DE');
    final duty = _duties[_dateOnly(_selectedDay)];
    final isPast = _isPastDate(_selectedDay);
    final scheme = Theme.of(context).colorScheme;

    return Card(
      elevation: 2,
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Brand.secondary.withValues(alpha: 0.45)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              fmtFullDate.format(_selectedDay),
              style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold, color: Colors.black87),
            ),
            const Divider(height: 18),
            if (duty == null) ...[
              Row(
                children: [
                  Icon(
                    isPast ? Icons.history : Icons.event_available,
                    size: 20,
                    color: isPast ? Colors.black38 : _ownDutyColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isPast ? 'Vergangener Tag – nicht mehr buchbar.' : 'Status: Noch frei',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: isPast ? Colors.black45 : _ownDutyColor,
                      ),
                    ),
                  ),
                ],
              ),
              if (!isPast) ...[
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Brand.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: _submitting ? null : () => _promptAndClaim(_selectedDay),
                  icon: _submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.check_circle_outline),
                  label: const Text('Dienst übernehmen', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
              ],
            ] else ...[
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: duty.isOwn ? _ownDutyColor : Brand.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      duty.initials,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          duty.isOwn ? 'Eigener Dienst' : 'Bereits übernommen',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: duty.isOwn ? _ownDutyColor : Brand.primary,
                          ),
                        ),
                        Text(
                          duty.formattedEstimatedTime != null
                              ? '${duty.name} - ${duty.formattedEstimatedTime}'
                              : duty.name,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (duty.isOwn && !isPast) ...[
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: scheme.error,
                    side: BorderSide(color: scheme.error),
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: _submitting ? null : () => _confirmAndRelease(duty),
                  icon: _submitting
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: scheme.error),
                        )
                      : const Icon(Icons.delete_outline),
                  label: const Text('Dienst abgeben', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      drawer: const AppDrawer(),
      appBar: AppBar(
        title: const Text('Abäppeldienst'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null && _duties.isEmpty
              ? ErrorRetryView(
                  title: 'Dienst nicht verfügbar',
                  message: _loadError!,
                  onRetry: () => _loadDutiesForMonth(_focusedDay),
                )
              : RefreshIndicator(
                  onRefresh: () => _loadDutiesForMonth(_focusedDay),
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: TableCalendar(
                            locale: 'de_DE',
                            firstDay: DateTime.now().subtract(const Duration(days: 365)),
                            lastDay: DateTime.now().add(const Duration(days: 365)),
                            focusedDay: _focusedDay,
                            calendarFormat: CalendarFormat.month,
                            startingDayOfWeek: StartingDayOfWeek.monday,
                            rowHeight: 42,
                            daysOfWeekHeight: 20,
                            headerStyle: const HeaderStyle(
                              formatButtonVisible: false,
                              headerPadding: EdgeInsets.symmetric(vertical: 6),
                            ),
                            calendarStyle: const CalendarStyle(
                              outsideDaysVisible: false,
                            ),
                            selectedDayPredicate: (d) => isSameDay(d, _selectedDay),
                            onDaySelected: (selected, focused) {
                              setState(() {
                                _selectedDay = _dateOnly(selected);
                                _focusedDay = _dateOnly(focused);
                              });
                            },
                            onPageChanged: (focusedDay) {
                              _focusedDay = _dateOnly(focusedDay);
                              _loadDutiesForMonth(_focusedDay);
                            },
                            calendarBuilders: CalendarBuilders(
                              headerTitleBuilder: (context, day) {
                                return Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        DateFormat.yMMMM('de_DE').format(day),
                                        style: const TextStyle(fontSize: 17),
                                      ),
                                    ),
                                    OutlinedButton(
                                      onPressed: _jumpToToday,
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                        minimumSize: Size.zero,
                                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        side: const BorderSide(color: Colors.black54),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                      ),
                                      child: const Text(
                                        'Heute',
                                        style: TextStyle(fontSize: 14, color: Colors.black87),
                                      ),
                                    ),
                                  ],
                                );
                              },
                              defaultBuilder: (context, day, focusedDay) =>
                                  _buildDayCell(context, day, isSelected: false, isToday: false),
                              todayBuilder: (context, day, focusedDay) =>
                                  _buildDayCell(context, day, isSelected: false, isToday: true),
                              selectedBuilder: (context, day, focusedDay) => _buildDayCell(
                                context,
                                day,
                                isSelected: true,
                                isToday: isSameDay(day, DateTime.now()),
                              ),
                            ),
                          ),
                        ),
                        const Divider(height: 12),
                        _buildLegend(),
                        _buildActionCard(context),
                      ],
                    ),
                  ),
                ),
    );
  }
}

class _ClaimDutyDialog extends StatefulWidget {
  final DateTime date;
  final String initialName;

  const _ClaimDutyDialog({
    required this.date,
    required this.initialName,
  });

  @override
  State<_ClaimDutyDialog> createState() => _ClaimDutyDialogState();
}

class _ClaimDutyDialogState extends State<_ClaimDutyDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late TimeOfDay _estimatedTime;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialName);
    _estimatedTime = const TimeOfDay(hour: 16, minute: 30);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  String _formatTime(TimeOfDay time) {
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final fmtDate = DateFormat('EEE, dd.MM.yyyy', 'de_DE');
    final previewInitials = computeDutyInitials(_nameCtrl.text);

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('Dienst übernehmen'),
      content: SizedBox(
        width: 280,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Datum: ${fmtDate.format(widget.date)}',
                  style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.black87),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _nameCtrl,
                  autofocus: widget.initialName.isEmpty,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: 'Dein Name',
                    suffixIcon: Container(
                      margin: const EdgeInsets.all(8),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF4F6F52).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      alignment: Alignment.center,
                      width: 40,
                      child: Text(
                        previewInitials,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: Color(0xFF4F6F52),
                        ),
                      ),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return 'Bitte deinen Namen eingeben.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Icon(Icons.access_time, size: 17, color: Colors.black54),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'Ungefähre Uhrzeit',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Colors.black87),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                BookingTimeWheelPicker(
                  initial: _estimatedTime,
                  wheelHeight: 138,
                  maxHourHint: 'Uhrzeiten sind bis maximal 22:00 Uhr möglich.',
                  onChanged: (t) => setState(() => _estimatedTime = t),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Brand.primary,
            foregroundColor: Colors.white,
          ),
          onPressed: () {
            if (_formKey.currentState?.validate() ?? false) {
              Navigator.pop(
                context,
                (
                  name: _nameCtrl.text.trim(),
                  estimatedTime: _formatTime(_estimatedTime),
                ),
              );
            }
          },
          child: const Text('Übernehmen'),
        ),
      ],
    );
  }
}
