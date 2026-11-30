import 'package:flutter/material.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:intl/intl.dart';
import '../services/api_service.dart';
import '../models/booking.dart';
import '../utils/app_feedback.dart';
import '../widgets/app_drawer.dart';
import '../widgets/create_booking_sheet.dart';
import '../widgets/feedback_widgets.dart';
import 'login_screen.dart';

class OutsideCalendarScreen extends StatefulWidget {
  const OutsideCalendarScreen({super.key});
  @override
  State<OutsideCalendarScreen> createState() => _OutsideCalendarScreenState();
}

class _OutsideCalendarScreenState extends State<OutsideCalendarScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  DateTime _focusedDay = DateTime.now();
  Map<DateTime, List<Booking>> _events = {};
  bool _loading = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadBookingsForWeek(_focusedDay);
  }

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

  DateTime _dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  DateTime _mondayOfWeek(DateTime dt) {
    final d = _dateOnly(dt);
    return DateTime(d.year, d.month, d.day - (d.weekday - 1));
  }

  Future<void> _loadBookingsForWeek(DateTime anyDateInWeek) async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final weekAnchorDates = [
      DateTime(anyDateInWeek.year, anyDateInWeek.month, anyDateInWeek.day - 7),
      _dateOnly(anyDateInWeek),
      DateTime(anyDateInWeek.year, anyDateInWeek.month, anyDateInWeek.day + 7),
    ];

    try {
      final startMap = isoWeekYear(weekAnchorDates.first);
      final fetchedBookings = await ApiService.getBookingsForWeek(
        year: startMap['year']!,
        week: startMap['week']!,
        objectId: 2,
        weeks: 3,
      );

      final Map<DateTime, List<Booking>> ev = {};
      for (final b in fetchedBookings) {
        final localStart = b.start.toLocal();
        final key = _dateOnly(localStart);
        final list = ev.putIfAbsent(key, () => []);
        if (!list.any((existing) => existing.id == b.id)) {
          list.add(b);
        }
      }
      for (final list in ev.values) {
        list.sort((a, b) => a.start.compareTo(b.start));
      }

      if (!mounted) return;
      setState(() {
        final merged = Map<DateTime, List<Booking>>.from(_events);
        // Clear all days belonging to the fetched weeks so deleted/updated bookings do not stay stale
        for (final anchor in weekAnchorDates) {
          final monday = _mondayOfWeek(anchor);
          for (int i = 0; i < 7; i++) {
            merged.remove(DateTime(monday.year, monday.month, monday.day + i));
          }
        }
        merged.addAll(ev);
        _events = merged;
        _loading = false;
      });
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
        final msg = AppFeedback.formatError(e, stackTrace: st, contextLabel: 'CalendarReitplatz');
        setState(() {
          _loading = false;
          if (_events.isEmpty) _loadError = msg;
        });
        if (_events.isNotEmpty) {
          AppFeedback.showError(
            context,
            msg,
            actionLabel: 'Erneut',
            onAction: () => _loadBookingsForWeek(anyDateInWeek),
          );
        }
      }
    }
  }

  List<Booking> _getEventsForDay(DateTime day) => _events[_dateOnly(day)] ?? [];

  Future<void> _openCreateBookingSheet() async {
    final createdList = await showCreateBookingSheet(
      context: context,
      objectId: 2,
      initialFocusedDay: _focusedDay,
      existingBookings: _events.values.expand((e) => e).toList(),
    );

    if (createdList != null && createdList.isNotEmpty && mounted) {
      setState(() {
        for (final booking in createdList) {
          final key = _dateOnly(booking.start.toLocal());
          _events.putIfAbsent(key, () => []).add(booking);
        }
      });
      await _loadBookingsForWeek(_focusedDay);
      if (mounted) AppFeedback.showSuccess(context, 'Buchung erfolgreich.');
    }
  }

  void _jumpToToday() {
    final today = DateTime.now();
    final prevWeek = isoWeekYear(_focusedDay);
    final todayWeek = isoWeekYear(today);
    setState(() {
      _focusedDay = today;
    });
    if (prevWeek['year'] != todayWeek['year'] || prevWeek['week'] != todayWeek['week']) {
      _loadBookingsForWeek(today);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      drawer: const AppDrawer(),
      key: _scaffoldKey,
      appBar: AppBar(
        title: const Text('Reitplatz Außen 20x60m'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null && _events.isEmpty
              ? ErrorRetryView(
                  title: 'Belegungsplan nicht verfügbar',
                  message: _loadError!,
                  onRetry: () => _loadBookingsForWeek(_focusedDay),
                )
              : Column(
                  children: [
                    SizedBox(
                      height: 260,
                      child: TableCalendar(
                        locale: 'de_DE',
                        firstDay: DateTime.now().subtract(const Duration(days: 365)),
                        lastDay: DateTime.now().add(const Duration(days: 365)),
                        focusedDay: _focusedDay,
                        calendarFormat: CalendarFormat.twoWeeks,
                        headerStyle: const HeaderStyle(
                          formatButtonVisible: false,
                        ),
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
                        ),
                        startingDayOfWeek: StartingDayOfWeek.monday,
                        selectedDayPredicate: (d) => isSameDay(d, _focusedDay),
                        onDaySelected: (selected, focused) {
                          final prevWeek = isoWeekYear(_focusedDay);
                          final nextWeek = isoWeekYear(selected);
                          setState(() {
                            _focusedDay = selected;
                          });
                          if (prevWeek['year'] != nextWeek['year'] || prevWeek['week'] != nextWeek['week']) {
                            _loadBookingsForWeek(selected);
                          }
                        },
                        onPageChanged: (focusedDay) {
                          _focusedDay = focusedDay;
                          _loadBookingsForWeek(focusedDay);
                        },
                        eventLoader: _getEventsForDay,
                        calendarStyle: CalendarStyle(
                          outsideDaysVisible: false,
                          todayDecoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.2),
                            shape: BoxShape.circle,
                          ),
                          selectedDecoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary,
                            shape: BoxShape.circle,
                          ),
                          markerDecoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.secondary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        children: _getEventsForDay(_focusedDay).map((b) {
                          return ListTile(
                            leading: b.exclusive
                                ? const Icon(Icons.lock, color: Colors.redAccent)
                                : const Icon(Icons.event),
                            title: Text(
                              '${DateFormat('EEE dd.MM HH:mm', 'de_DE').format(b.start)} — ${DateFormat('HH:mm').format(b.end)}',
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if ((b.nameRider ?? '').isNotEmpty) Text('Reiter: ${b.nameRider}'),
                                if ((b.nameHorse ?? '').isNotEmpty) Text('Pferd: ${b.nameHorse}'),
                                if ((b.descUsage ?? '').isNotEmpty) Text('Verwendung: ${b.descUsage}'),
                              ],
                            ),
                            isThreeLine: true,
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
      floatingActionButton: FloatingActionButton(
        onPressed: _openCreateBookingSheet,
        child: const Icon(Icons.add),
      ),
    );
  }
}
