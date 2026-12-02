import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/booking.dart';
import '../screens/login_screen.dart';
import '../services/api_service.dart';
import '../utils/app_feedback.dart';
import '../utils/booking_utils.dart';
import '../utils/picker_utils.dart';
import 'feedback_widgets.dart';

/// Opens the create-booking bottom sheet (matching the edit-booking sheet UI).
/// Returns the list of newly created [Booking]s, or `null` if cancelled.
Future<List<Booking>?> showCreateBookingSheet({
  required BuildContext context,
  required int objectId,
  required DateTime initialFocusedDay,
  List<Booking> existingBookings = const [],
}) {
  return showModalBottomSheet<List<Booking>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) => CreateBookingSheet(
      objectId: objectId,
      initialFocusedDay: initialFocusedDay,
      existingBookings: existingBookings,
    ),
  );
}

class CreateBookingSheet extends StatefulWidget {
  final int objectId;
  final DateTime initialFocusedDay;
  final List<Booking> existingBookings;

  const CreateBookingSheet({
    super.key,
    required this.objectId,
    required this.initialFocusedDay,
    this.existingBookings = const [],
  });

  @override
  State<CreateBookingSheet> createState() => _CreateBookingSheetState();
}

class _CreateBookingSheetState extends State<CreateBookingSheet> {
  static const List<String> _intervalList = <String>[
    'Täglich',
    'Wöchentlich',
    'Alle 2 Wochen',
    'Monatlich',
  ];
  static const List<String> _numberDefaultList = <String>['2x', '3x', '4x', '5x'];
  static const List<String> _numberBiWeeklyList = <String>['2x', '3x'];
  static const List<String> _numberMonthlyList = <String>['2x'];

  late DateTime _selectedDate;
  late TimeOfDay _startTime;
  late TimeOfDay _endTime;
  bool _endManuallyPicked = false;

  final _formKey = GlobalKey<FormState>();
  final _scrollController = ScrollController();
  final _riderCtrl = TextEditingController();
  final _horseCtrl = TextEditingController();
  final _usageCtrl = TextEditingController();

  bool _exclusive = false;
  bool _serialBooking = false;
  String _serialInterval = _intervalList[1]; // Wöchentlich
  String _numberIntervals = _numberDefaultList[1]; // 3x

  bool _isSaving = false;
  String? _validationError;

  List<String> _optionsForInterval(String interval) {
    if (interval == 'Alle 2 Wochen') return _numberBiWeeklyList;
    if (interval == 'Monatlich') return _numberMonthlyList;
    return _numberDefaultList;
  }

  TimeOfDay _defaultEndFor(TimeOfDay start) {
    final startMinutes = start.hour * 60 + start.minute;
    final endMinutes = startMinutes + 60;
    if (endMinutes >= kMaxBookingHour * 60) {
      return const TimeOfDay(hour: kMaxBookingHour, minute: 0);
    }
    return TimeOfDay(hour: endMinutes ~/ 60, minute: endMinutes % 60);
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final focused = DateTime(
      widget.initialFocusedDay.year,
      widget.initialFocusedDay.month,
      widget.initialFocusedDay.day,
    );
    _selectedDate = focused.isBefore(today) ? today : focused;

    int nextQuarter = ((now.minute + 14) ~/ 15) * 15;
    int initialHour = now.hour;
    if (nextQuarter == 60) {
      nextQuarter = 0;
      initialHour = (now.hour + 1) % 24;
    }
    var defaultStart = clampBookingTime(TimeOfDay(hour: initialHour, minute: nextQuarter));
    if (defaultStart.hour == kMaxBookingHour) {
      defaultStart = const TimeOfDay(hour: kMaxBookingHour - 1, minute: 0);
    }
    _startTime = defaultStart;
    _endTime = _defaultEndFor(_startTime);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _riderCtrl.dispose();
    _horseCtrl.dispose();
    _usageCtrl.dispose();
    super.dispose();
  }

  Future<void> _onSavePressed() async {
    final formValid = _formKey.currentState?.validate() ?? false;
    if (!formValid) return;

    if (_startTime.hour < kMinBookingHour ||
        _startTime.hour >= kMaxBookingHour ||
        _endTime.hour > kMaxBookingHour ||
        (_endTime.hour == kMaxBookingHour && _endTime.minute > 0)) {
      setState(() => _validationError = 'Buchungen sind nur zwischen 06:00 und 22:00 Uhr möglich.');
      return;
    }

    final startLocal = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      _startTime.hour,
      _startTime.minute,
    );
    final endLocal = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      _endTime.hour,
      _endTime.minute,
    );

    if (!endLocal.isAfter(startLocal)) {
      setState(() => _validationError = 'Endzeit muss nach Startzeit sein!');
      return;
    }

    final durationMin = endLocal.difference(startLocal).inMinutes;
    if (durationMin < 15 || durationMin > 240) {
      setState(() => _validationError = 'Dauer muss 15–240 Minuten sein!');
      return;
    }

    final int totalBookings = _serialBooking ? int.parse(_numberIntervals.replaceAll('x', '')) : 1;

    final startList = <DateTime>[];
    final endList = <DateTime>[];
    for (int i = 0; i < totalBookings; i++) {
      DateTime currentStart = startLocal;
      DateTime currentEnd = endLocal;

      if (_serialBooking && i > 0) {
        if (_serialInterval == 'Monatlich') {
          final targetStartMonth = startLocal.month + i;
          final maxStartDay = DateTime(startLocal.year, targetStartMonth + 1, 0).day;
          final clampedStartDay = startLocal.day > maxStartDay ? maxStartDay : startLocal.day;

          final targetEndMonth = endLocal.month + i;
          final maxEndDay = DateTime(endLocal.year, targetEndMonth + 1, 0).day;
          final clampedEndDay = endLocal.day > maxEndDay ? maxEndDay : endLocal.day;

          currentStart = DateTime(startLocal.year, targetStartMonth, clampedStartDay, startLocal.hour, startLocal.minute);
          currentEnd = DateTime(endLocal.year, targetEndMonth, clampedEndDay, endLocal.hour, endLocal.minute);
        } else {
          int daysToAdd = 0;
          if (_serialInterval == 'Täglich') daysToAdd = 1 * i;
          if (_serialInterval == 'Wöchentlich') daysToAdd = 7 * i;
          if (_serialInterval == 'Alle 2 Wochen') daysToAdd = 14 * i;
          currentStart = startLocal.add(Duration(days: daysToAdd));
          currentEnd = endLocal.add(Duration(days: daysToAdd));
        }
      }
      startList.add(currentStart.toUtc());
      endList.add(currentEnd.toUtc());
    }

    // Check if any selected slot already has 3 or more simultaneous bookings
    if (!_exclusive) {
      int maxOverlap = 0;
      for (int i = 0; i < startList.length; i++) {
        final overlap = maxConcurrentBookings(
          slotStart: startList[i],
          slotEnd: endList[i],
          existingBookings: widget.existingBookings,
        );
        if (overlap > maxOverlap) maxOverlap = overlap;
      }

      if (maxOverlap >= 3) {
        final proceed = await AppFeedback.showOccupancyInfoDialog(
          context,
          existingCount: maxOverlap,
          isSerial: _serialBooking,
        );
        if (!proceed || !mounted) return;
      }
    }

    setState(() {
      _validationError = null;
      _isSaving = true;
    });

    try {
      final createdList = await ApiService.createBooking(
        objectId: widget.objectId,
        startUtcs: startList,
        endUtcs: endList,
        exclusive: _exclusive,
        nameRider: _riderCtrl.text.trim(),
        nameHorse: _horseCtrl.text.trim(),
        descUsage: _usageCtrl.text.trim(),
      );

      if (mounted) {
        Navigator.pop(context, createdList);
      }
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
        setState(() => _isSaving = false);
        final msg = AppFeedback.formatError(e, stackTrace: st, contextLabel: 'CreateBooking');
        if (AppFeedback.isConflictError(e)) {
          await AppFeedback.showConflictDialog(context, message: msg);
        } else {
          setState(() => _validationError = msg);
        }
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fmtDate = DateFormat('EEEE, dd.MM.yyyy', 'de_DE');
    final mq = MediaQuery.of(context);
    final scheme = Theme.of(context).colorScheme;
    final availableHeight = mq.size.height - mq.padding.top - mq.viewInsets.bottom;
    final maxSheetHeight = (availableHeight * 0.88).clamp(220.0, mq.size.height * 0.9);
    final numberOptions = _optionsForInterval(_serialInterval);

    return AnimatedPadding(
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxSheetHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. PINNED HEADER WITH GREEN SAVE ICON & RED CLOSE ICON
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Neue Buchung',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                    ),
                    if (_isSaving)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            color: Color(0xFF4F6F52),
                            strokeWidth: 2.2,
                          ),
                        ),
                      )
                    else
                      IconButton(
                        icon: const Icon(Icons.save, color: Color(0xFF4F6F52)),
                        iconSize: 30,
                        tooltip: 'Speichern',
                        onPressed: _onSavePressed,
                      ),
                    IconButton(
                      icon: Icon(Icons.close, color: scheme.error),
                      iconSize: 30,
                      tooltip: 'Schließen',
                      onPressed: _isSaving ? null : () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),

              if (_validationError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: InlineErrorBanner(
                    message: _validationError!,
                    onDismiss: () => setState(() => _validationError = null),
                  ),
                ),

              // 2. SCROLLABLE FORM BODY
              Flexible(
                child: SingleChildScrollView(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.calendar_today),
                        title: const Text('Datum'),
                        subtitle: Text(fmtDate.format(_selectedDate)),
                        onTap: () async {
                          final now = DateTime.now();
                          final firstDate = DateTime(now.year, now.month, now.day);
                          final newDate = await showDatePicker(
                            context: context,
                            locale: const Locale('de', 'DE'),
                            initialDate: _selectedDate.isBefore(firstDate) ? firstDate : _selectedDate,
                            firstDate: firstDate,
                            lastDate: firstDate.add(const Duration(days: 365)),
                            helpText: 'Datum auswählen',
                            confirmText: 'Weiter',
                            cancelText: 'Abbrechen',
                          );
                          if (newDate != null) {
                            setState(() {
                              _selectedDate = newDate;
                              _validationError = null;
                            });
                          }
                        },
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.access_time),
                              title: const Text('Start'),
                              subtitle: Text(_startTime.format(context)),
                              onTap: () async {
                                final newTime = await showNumericTimePicker(
                                  context: context,
                                  title: 'Startzeit wählen:',
                                  initial: _startTime,
                                );
                                if (newTime != null) {
                                  if (newTime.hour >= kMaxBookingHour) {
                                    setState(() {
                                      _validationError = 'Startzeit muss vor 22:00 Uhr liegen.';
                                    });
                                    return;
                                  }
                                  setState(() {
                                    _startTime = newTime;
                                    if (!_endManuallyPicked) {
                                      _endTime = _defaultEndFor(_startTime);
                                    }
                                    _validationError = null;
                                  });
                                }
                              },
                            ),
                          ),
                          Expanded(
                            child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.access_time_filled),
                              title: const Text('Ende'),
                              subtitle: Text(_endTime.format(context)),
                              onTap: () async {
                                final newTime = await showNumericTimePicker(
                                  context: context,
                                  title: 'Endzeit wählen:',
                                  initial: _endTime,
                                );
                                if (newTime != null) {
                                  setState(() {
                                    _endTime = newTime;
                                    _endManuallyPicked = true;
                                    _validationError = null;
                                  });
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const Divider(),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _riderCtrl,
                              decoration: const InputDecoration(labelText: 'Name Reiter'),
                              validator: (v) {
                                if (v == null || v.trim().isEmpty) return 'Bitte Reiter angeben.';
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _horseCtrl,
                              decoration: const InputDecoration(labelText: 'Name Pferd'),
                              validator: (v) {
                                if (v == null || v.trim().isEmpty) return 'Bitte Pferd angeben.';
                                return null;
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _usageCtrl,
                        decoration: const InputDecoration(labelText: 'Zweck / Nutzung'),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return 'Bitte Zweck / Nutzung angeben.';
                          return null;
                        },
                      ),
                      const SizedBox(height: 8),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _exclusive,
                        onChanged: (v) => setState(() => _exclusive = v ?? false),
                        title: Text(
                          widget.objectId == 1
                              ? 'Ich benötige die Halle alleine'
                              : 'Ich benötige den Reitplatz alleine',
                        ),
                        controlAffinity: ListTileControlAffinity.leading,
                      ),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _serialBooking,
                        onChanged: (v) {
                          final enabled = v ?? false;
                          setState(() => _serialBooking = enabled);
                          if (enabled) {
                            FocusScope.of(context).unfocus();
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted && _scrollController.hasClients) {
                                _scrollController.animateTo(
                                  _scrollController.position.maxScrollExtent,
                                  duration: const Duration(milliseconds: 260),
                                  curve: Curves.easeOut,
                                );
                              }
                            });
                          }
                        },
                        title: const Text('Serienbuchung anlegen'),
                        controlAffinity: ListTileControlAffinity.leading,
                      ),
                      if (_serialBooking) ...[
                        const Divider(),
                        const SizedBox(height: 4),
                        const Text(
                          'Serien-Buchung',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: DropdownButtonFormField<String>(
                                key: const Key('serial_interval_dropdown'),
                                initialValue: _serialInterval,
                                decoration: const InputDecoration(
                                  labelText: 'Intervall',
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                ),
                                items: _intervalList
                                    .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                                    .toList(),
                                onChanged: (newValue) {
                                  if (newValue == null) return;
                                  setState(() {
                                    _serialInterval = newValue;
                                    final allowed = _optionsForInterval(newValue);
                                    if (!allowed.contains(_numberIntervals)) {
                                      _numberIntervals = allowed.first;
                                    }
                                  });
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: DropdownButtonFormField<String>(
                                key: ValueKey('serial_count_${_serialInterval}_$_numberIntervals'),
                                initialValue: _numberIntervals,
                                decoration: const InputDecoration(
                                  labelText: 'Anzahl',
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                ),
                                items: numberOptions
                                    .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                                    .toList(),
                                onChanged: (newValue) {
                                  if (newValue != null) {
                                    setState(() => _numberIntervals = newValue);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
