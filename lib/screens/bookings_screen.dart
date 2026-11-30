import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/booking.dart';
import '../services/api_service.dart';
import '../utils/app_feedback.dart';
import '../utils/booking_utils.dart';
import '../widgets/app_drawer.dart';
import '../widgets/feedback_widgets.dart';
import '../utils/picker_utils.dart';
import 'login_screen.dart';

class MyBookingsScreen extends StatefulWidget {
  const MyBookingsScreen({super.key});

  @override
  State<MyBookingsScreen> createState() => _MyBookingsScreenState();
}

class _MyBookingsScreenState extends State<MyBookingsScreen> {
  bool _loading = true;
  String? _loadError;
  List<Booking> _bookings = [];

  @override
  void initState() {
    super.initState();
    _loadMyBookings();
  }

  Future<void> _loadMyBookings() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final bookings = await ApiService.getMyBookings();
      // Sort by start time ascending, and only keep future ones
      final now = DateTime.now();
      final upcoming = bookings.where((b) => b.end.isAfter(now)).toList()
        ..sort((a, b) => a.start.compareTo(b.start));
      if (mounted) {
        setState(() {
          _bookings = upcoming;
          _loading = false;
        });
      }
    } on AuthException {
      if (mounted) {
        setState(() => _loading = false);
        AppFeedback.showWarning(context, 'Sitzung abgelaufen. Bitte erneut anmelden.');
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (context) => const LoginScreen()),
          (Route<dynamic> route) => false,
        );
      }
    } catch (e, st) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = AppFeedback.formatError(
            e,
            stackTrace: st,
            contextLabel: 'MyBookings',
          );
        });
      }
    }
  }

  Future<void> _confirmDelete(Booking booking) async {
    final fmtDate = DateFormat('EEE, dd.MM.yyyy', 'de_DE');
    final fmtTime = DateFormat('HH:mm');

    Widget listRow(String label, String value) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('• ', style: TextStyle(color: Colors.black54)),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: '$label: ', style: const TextStyle(color: Colors.black54)),
                    TextSpan(
                      text: value,
                      style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.black87),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) {
        final scheme = Theme.of(c).colorScheme;
        return AlertDialog(
          title: const Text('Buchung löschen?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              listRow('Datum', fmtDate.format(booking.start)),
              listRow('Uhrzeit', '${fmtTime.format(booking.start)} – ${fmtTime.format(booking.end)} Uhr'),
              if ((booking.nameHorse ?? '').isNotEmpty) listRow('Pferd', booking.nameHorse!),
              if ((booking.descUsage ?? '').isNotEmpty) listRow('Verwendung', booking.descUsage!),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Abbrechen'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(c, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              child: const Text('Löschen'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await _deleteBooking(booking);
    }
  }

  Future<void> _deleteBooking(Booking booking) async {
    setState(() => _loading = true);
    try {
      await ApiService.deleteBooking(booking.id);
      setState(() => _bookings.removeWhere((b) => b.id == booking.id));
      
      if (mounted) {
        AppFeedback.showSuccess(context, 'Buchung erfolgreich gelöscht.');
      }
    } on AuthException {
      if (mounted) {
        AppFeedback.showWarning(context, 'Sitzung abgelaufen. Bitte erneut anmelden.');
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (context) => const LoginScreen()),
          (Route<dynamic> route) => false,
        );
      }
    } catch (e, st) {
      if (mounted) {
        AppFeedback.showError(context, e, stackTrace: st, contextLabel: 'DeleteBooking');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showEditSheet(Booking booking) async {
    final updated = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => _EditBookingSheet(booking: booking),
    );

    if (updated == true && mounted) {
      AppFeedback.showSuccess(context, 'Änderungen gespeichert!');
      _loadMyBookings();
    }
  }
  @override
  Widget build(BuildContext context) {
    final reithalleBookings = _bookings.where((b) => b.objectId == 1).toList();
    final aussenplatzBookings = _bookings.where((b) => b.objectId == 2).toList();

    return Scaffold(
      drawer: const AppDrawer(),
      appBar: AppBar(title: const Text('Meine Buchungen')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null && _bookings.isEmpty
              ? ErrorRetryView(
                  title: 'Buchungen nicht verfügbar',
                  message: _loadError!,
                  onRetry: _loadMyBookings,
                )
              : RefreshIndicator(
              onRefresh: _loadMyBookings,
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  // Section Reithalle ---
                  const Padding(
                    padding: EdgeInsets.only(left: 16, top: 8, bottom: 8),
                    child: Text('Reithalle Innen', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                  ),
                  ..._buildBookingSection(reithalleBookings, 'Keine Buchungen für die Reithalle.'),

                  // Visual Separator
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Divider(thickness: 1.5, indent: 16, endIndent: 16),
                  ),

                  // Section Reitplatz ---
                  const Padding(
                    padding: EdgeInsets.only(left: 16, bottom: 8),
                    child: Text('Reitplatz Außen', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                  ),
                  ..._buildBookingSection(aussenplatzBookings, 'Keine Buchungen für den Reitplatz.'),
                  
                  // Space at the bottom
                  const SizedBox(height: 12),
                ],
              ),
            ),
    );
  }

  // Helper 1: Show empty message or cards
  List<Widget> _buildBookingSection(List<Booking> sectionBookings, String emptyMessage) {
    if (sectionBookings.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
          child: Text(
            emptyMessage, 
            style: const TextStyle(fontStyle: FontStyle.italic, color: Colors.grey),
          ),
        )
      ];
    }
    // If not empty, map the bookings to cards
    return sectionBookings.map((b) => _buildBookingCard(b)).toList();
  }

  // Helper 2: Exctracted Card build method
  Widget _buildBookingCard(Booking b) {
    final fmt = DateFormat('EEE dd.MM HH:mm', 'de_DE');
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: ListTile(
        leading: b.objectId == 1
            ? const Icon(Icons.home, color: Colors.blueGrey)
            : const Icon(Icons.sunny, color: Colors.blueGrey),
        title: Text('${fmt.format(b.start)} — ${DateFormat('HH:mm').format(b.end)}'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if ((b.nameRider ?? '').isNotEmpty) Text('Reiter: ${b.nameRider}'),
            if ((b.nameHorse ?? '').isNotEmpty) Text('Pferd: ${b.nameHorse}'),
            if ((b.descUsage ?? '').isNotEmpty) Text('Verwendung: ${b.descUsage}'),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(icon: const Icon(Icons.edit, color: Colors.blueGrey), onPressed: () => _showEditSheet(b)),
            IconButton(icon: const Icon(Icons.delete, color: Colors.redAccent), onPressed: () => _confirmDelete(b)),
          ],
        ),
        isThreeLine: true,
      ),
    );
  }
}

class _EditBookingSheet extends StatefulWidget {
  final Booking booking;
  const _EditBookingSheet({required this.booking});

  @override
  State<_EditBookingSheet> createState() => _EditBookingSheetState();
}

class _EditBookingSheetState extends State<_EditBookingSheet> {
  final _formKey = GlobalKey<FormState>();
  late DateTime _selectedDate;
  late TimeOfDay _startTime;
  late TimeOfDay _endTime;
  late bool _exclusive;
  late final TextEditingController _riderCtrl;
  late final TextEditingController _horseCtrl;
  late final TextEditingController _usageCtrl;

  bool _isSaving = false;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final b = widget.booking;
    _selectedDate = b.start.toLocal();
    _startTime = TimeOfDay.fromDateTime(b.start.toLocal());
    _endTime = TimeOfDay.fromDateTime(b.end.toLocal());
    _exclusive = b.exclusive;
    _riderCtrl = TextEditingController(text: b.nameRider);
    _horseCtrl = TextEditingController(text: b.nameHorse);
    _usageCtrl = TextEditingController(text: b.descUsage);
  }

  @override
  void dispose() {
    _riderCtrl.dispose();
    _horseCtrl.dispose();
    _usageCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final formValid = _formKey.currentState?.validate() ?? false;
    if (!formValid) return;

    final newStartLocal = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      _startTime.hour,
      _startTime.minute,
    );
    final newEndLocal = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      _endTime.hour,
      _endTime.minute,
    );

    if (_startTime.hour < kMinBookingHour ||
        _endTime.hour > kMaxBookingHour ||
        (_endTime.hour == kMaxBookingHour && _endTime.minute > 0)) {
      setState(() => _validationError = 'Buchungen sind nur zwischen 06:00 und 22:00 Uhr möglich.');
      return;
    }

    if (!newEndLocal.isAfter(newStartLocal)) {
      setState(() => _validationError = 'Endzeit muss nach Startzeit sein!');
      return;
    }

    final durationMin = newEndLocal.difference(newStartLocal).inMinutes;
    if (durationMin < 15 || durationMin > 240) {
      setState(() => _validationError = 'Dauer muss zwischen 15-240 Min sein!');
      return;
    }

    setState(() {
      _isSaving = true;
      _validationError = null;
    });

    // Check if the updated non-exclusive slot already has 3+ other simultaneous bookings
    if (!_exclusive) {
      try {
        final wk = isoWeekYear(newStartLocal);
        final weekBookings = await ApiService.getBookingsForWeek(
          year: wk['year']!,
          week: wk['week']!,
          objectId: widget.booking.objectId,
          weeks: 1,
        );
        final overlap = maxConcurrentBookings(
          slotStart: newStartLocal,
          slotEnd: newEndLocal,
          existingBookings: weekBookings,
          excludeBookingId: widget.booking.id,
        );
        if (overlap >= 3 && mounted) {
          setState(() => _isSaving = false);
          final proceed = await AppFeedback.showOccupancyInfoDialog(
            context,
            existingCount: overlap,
          );
          if (!proceed || !mounted) return;
          setState(() => _isSaving = true);
        }
      } catch (_) {
        // Proceed with server validation if occupancy pre-check is unavailable
      }
    }

    try {
      await ApiService.updateBooking(
        bookingId: widget.booking.id,
        objectId: widget.booking.objectId,
        startUtc: newStartLocal.toUtc(),
        endUtc: newEndLocal.toUtc(),
        exclusive: _exclusive,
        nameRider: _riderCtrl.text,
        nameHorse: _horseCtrl.text,
        descUsage: _usageCtrl.text,
      );

      if (mounted) {
        Navigator.pop(context, true);
      }
    } on AuthException {
      if (mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (context) => const LoginScreen()),
          (Route<dynamic> route) => false,
        );
      }
    } catch (e, st) {
      if (mounted) {
        setState(() {
          _validationError = AppFeedback.formatError(
            e,
            stackTrace: st,
            contextLabel: 'UpdateBooking',
          );
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fmtDate = DateFormat('EEEE, dd.MM.yyyy', 'de_DE');
    final mq = MediaQuery.of(context);
    final scheme = Theme.of(context).colorScheme;
    final availableHeight = mq.size.height - mq.padding.top - mq.viewInsets.bottom;
    final maxSheetHeight = (availableHeight * 0.88).clamp(220.0, mq.size.height * 0.9);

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
                        'Buchung bearbeiten',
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
                        onPressed: _save,
                      ),
                    IconButton(
                      icon: Icon(Icons.close, color: scheme.error),
                      iconSize: 30,
                      tooltip: 'Schließen',
                      onPressed: _isSaving ? null : () => Navigator.pop(context, false),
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
                          final newDate = await showDatePicker(
                            context: context,
                            initialDate: _selectedDate,
                            firstDate: DateTime.now().subtract(const Duration(days: 1)),
                            lastDate: DateTime.now().add(const Duration(days: 365)),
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
                                  title: 'Startzeit anpassen',
                                  initial: _startTime,
                                );
                                if (newTime != null) {
                                  setState(() {
                                    _startTime = newTime;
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
                                  title: 'Endzeit anpassen',
                                  initial: _endTime,
                                );
                                if (newTime != null) {
                                  setState(() {
                                    _endTime = newTime;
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
                        title: Text(widget.booking.objectId == 1 ? 'Halle exklusiv benötigt' : 'Reitplatz exklusiv benötigt'),
                        controlAffinity: ListTileControlAffinity.leading,
                      ),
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