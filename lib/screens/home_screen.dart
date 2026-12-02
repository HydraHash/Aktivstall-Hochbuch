import 'package:aktivstall_app/screens/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../widgets/app_drawer.dart';
import '../widgets/feedback_widgets.dart';
import '../config/brand.dart';
import '../services/api_service.dart';
import '../utils/app_feedback.dart';
import '../models/booking.dart';
import '../models/duty.dart';
import 'abaeppeldienst_screen.dart';
import 'calendar_screen.dart';
import 'outside_calendar_screen.dart';
import 'bookings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const Color _ownDutyColor = Color(0xFF4F6F52);

  bool _loading = true;
  String? _loadError;

  Booking? _nextUserBooking;
  Duty? _nextUserDuty;

  Booking? _nextHalleBooking;
  int _halleUpcomingCount = 0;

  Booking? _nextPlatzBooking;
  int _platzUpcomingCount = 0;

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
  }

  // ISO week calculation
  Map<String, int> _isoWeekYear(DateTime date) {
    final d = DateTime.utc(date.year, date.month, date.day);
    final weekday = d.weekday;
    final thursday = d.add(Duration(days: 4 - weekday));
    final isoYear = thursday.year;
    final firstThursday = DateTime.utc(isoYear, 1, 4);
    final daysDiff = thursday.difference(DateTime.utc(isoYear, 1, 1)).inDays;
    final weekNumber = ((daysDiff + (firstThursday.weekday - 1)) / 7).floor() + 1;
    return {'year': isoYear, 'week': weekNumber};
  }

  Future<List<Duty>> _loadUpcomingDutiesSafe(DateTime now) async {
    final nextMonth = DateTime(now.year, now.month + 1, 1);
    try {
      final dutyResults = await Future.wait([
        ApiService.getDutiesForMonth(year: now.year, month: now.month),
        ApiService.getDutiesForMonth(year: nextMonth.year, month: nextMonth.month),
      ]);
      return [
        ...dutyResults[0].duties,
        ...dutyResults[1].duties,
      ];
    } on AuthException {
      rethrow;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _loadDashboardData() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final map = _isoWeekYear(now);

      // Execute booking and duty fetches concurrently
      final bookingResultsFuture = Future.wait([
        ApiService.getMyBookings(),
        ApiService.getBookingsForWeek(year: map['year']!, week: map['week']!, objectId: 1),
        ApiService.getBookingsForWeek(year: map['year']!, week: map['week']!, objectId: 2),
      ]);
      final dutiesFuture = _loadUpcomingDutiesSafe(now);

      final results = await bookingResultsFuture;
      final duties = await dutiesFuture;

      final myBookings = results[0];
      final halleBookings = results[1];
      final platzBookings = results[2];

      // Next user booking
      final myFuture = myBookings.where((b) => b.end.isAfter(now)).toList()
        ..sort((a, b) => a.start.compareTo(b.start));
      _nextUserBooking = myFuture.isNotEmpty ? myFuture.first : null;

      // Next upcoming own Abäppeldienst (today or future)
      final myFutureDuties = duties
          .where((d) => d.isOwn && !DateTime(d.dutyDate.year, d.dutyDate.month, d.dutyDate.day).isBefore(today))
          .toList()
        ..sort((a, b) => a.dutyDate.compareTo(b.dutyDate));
      _nextUserDuty = myFutureDuties.isNotEmpty ? myFutureDuties.first : null;

      // Reithalle bookings today (ongoing + upcoming vs strictly upcoming)
      final halleToday = halleBookings.where((b) =>
        b.start.year == now.year && b.start.month == now.month && b.start.day == now.day && b.end.isAfter(now)
      ).toList()..sort((a, b) => a.start.compareTo(b.start));

      _nextHalleBooking = halleToday.isNotEmpty ? halleToday.first : null;
      _halleUpcomingCount = halleToday.where((b) => b.start.isAfter(now)).length;

      // Reitplatz bookings today (ongoing + upcoming vs strictly upcoming)
      final platzToday = platzBookings.where((b) =>
        b.start.year == now.year && b.start.month == now.month && b.start.day == now.day && b.end.isAfter(now)
      ).toList()..sort((a, b) => a.start.compareTo(b.start));

      _nextPlatzBooking = platzToday.isNotEmpty ? platzToday.first : null;
      _platzUpcomingCount = platzToday.where((b) => b.start.isAfter(now)).length;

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
          _loadError = AppFeedback.formatError(
            e,
            stackTrace: st,
            contextLabel: 'Dashboard',
          );
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }


  Widget _buildMyNextBookingCard() {
    if (_nextUserBooking == null) {
      return const Card(
        margin: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Padding(
          padding: EdgeInsets.all(16.0),
          child: Center(child: Text('Aktuell keine anstehenden Buchungen.', style: TextStyle(fontStyle: FontStyle.italic))),
        ),
      );
    }

    final b = _nextUserBooking!;
    final fmtDate = DateFormat('EEEE, dd.MM.', 'de_DE');
    final fmtTime = DateFormat('HH:mm');
    final objectName = b.objectId == 1 ? 'Reithalle' : 'Reitplatz';
    final iconColor = b.objectId == 1 ? Colors.blue : Colors.green;

    return InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyBookingsScreen()))
          .then((_) {
        if (mounted) _loadDashboardData();
      }),
      child: Card(
        elevation: 4,
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Brand.primary.withValues(alpha: 0.3)),
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          leading: CircleAvatar(
            backgroundColor: iconColor.withValues(alpha: 0.2),
            child: Icon(Icons.event, color: iconColor),
          ),
          title: const Text('Nächste Buchung', style: TextStyle(fontSize: 12, color: Colors.grey)),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 4),
              Text(objectName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.black87)),
              Text('${fmtDate.format(b.start)} | ${fmtTime.format(b.start)} - ${fmtTime.format(b.end)} Uhr'),
            ],
          ),
          trailing: const Icon(Icons.arrow_forward_ios, size: 16, color: Colors.grey),
        ),
      ),
    );
  }

  Widget _buildMyNextDutyCard() {
    if (_nextUserDuty == null) {
      return const Card(
        margin: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Padding(
          padding: EdgeInsets.all(16.0),
          child: Center(
            child: Text(
              'Aktuell kein anstehender Abäppeldienst.',
              style: TextStyle(fontStyle: FontStyle.italic),
            ),
          ),
        ),
      );
    }

    final d = _nextUserDuty!;
    final fmtDate = DateFormat('EEEE, dd.MM.yyyy', 'de_DE');

    return InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AbaeppeldienstScreen()))
          .then((_) {
        if (mounted) _loadDashboardData();
      }),
      child: Card(
        elevation: 4,
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Brand.primary.withValues(alpha: 0.3)),
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          leading: CircleAvatar(
            backgroundColor: _ownDutyColor.withValues(alpha: 0.18),
            child: const Icon(Icons.cleaning_services_outlined, color: _ownDutyColor),
          ),
          title: const Text('Nächster Abäppeldienst', style: TextStyle(fontSize: 12, color: Colors.grey)),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 4),
              Text(
                fmtDate.format(d.dutyDate),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.black87),
              ),
              if (d.formattedEstimatedTime != null) Text(d.formattedEstimatedTime!),
            ],
          ),
          trailing: const Icon(Icons.arrow_forward_ios, size: 16, color: Colors.grey),
        ),
      ),
    );
  }

  Widget _buildFacilityOverview(String title, Booking? nextBooking, int count, Widget targetScreen) {
    final fmtTime = DateFormat('HH:mm');
    final isOngoing = nextBooking != null && !nextBooking.start.isAfter(DateTime.now());

    return Card(
      elevation: 2,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => targetScreen))
            .then((_) {
          if (mounted) _loadDashboardData();
        }),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const Divider(),
                    const SizedBox(height: 6),

                    // Next / Ongoing Booking Info
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.schedule, size: 20, color: Colors.grey),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            nextBooking != null
                                ? '${isOngoing ? 'Aktuelle Belegung' : 'Nächste Belegung'}: ${fmtTime.format(nextBooking.start)} - ${fmtTime.format(nextBooking.end)} Uhr'
                                : 'Heute keine weiteren Belegungen.',
                            style: const TextStyle(fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // Upcoming Count Info
                    Row(
                      children: [
                        const Icon(Icons.bar_chart, size: 20, color: Colors.grey),
                        const SizedBox(width: 8),
                        Text('Anstehende Buchungen heute: $count'),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.arrow_forward_ios, size: 16, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      drawer: const AppDrawer(),
      appBar: AppBar(
        title: const Text('Dashboard'),
        backgroundColor: Brand.primary,
      ),
      body: Stack(
        children: [
          // Centered Grayed-Out Background Icon
          Center(
            child: Opacity(
              opacity: 0.25,
              child: Image.asset(
                'assets/icon.png',
                width: 250,
              ),
            ),
          ),
          
          // Foreground Content
          _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
              ? ErrorRetryView(
                  title: 'Dashboard nicht verfügbar',
                  message: _loadError!,
                  onRetry: _loadDashboardData,
                )
              : RefreshIndicator(
                onRefresh: _loadDashboardData,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(top: 16, bottom: 40),
                  children: [
                    
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 8.0),
                      child: Text(
                        'Willkommen im \n Aktivstall Hochbuch!',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 8),

                    _buildMyNextBookingCard(),

                    _buildMyNextDutyCard(),

                    const SizedBox(height: 16),
                    
                    _buildFacilityOverview(
                      'Reithalle', 
                      _nextHalleBooking, 
                      _halleUpcomingCount, 
                      const CalendarScreen()
                    ),
                    
                    _buildFacilityOverview(
                      'Reitplatz', 
                      _nextPlatzBooking, 
                      _platzUpcomingCount, 
                      const OutsideCalendarScreen()
                    ),

                  ],
                ),
              ),
        ],
      ),
    );
  }
}