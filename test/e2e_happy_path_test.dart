import 'dart:convert';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:table_calendar/table_calendar.dart';

import 'package:aktivstall_app/screens/abaeppeldienst_screen.dart';
import 'package:aktivstall_app/screens/bookings_screen.dart';
import 'package:aktivstall_app/screens/calendar_screen.dart';
import 'package:aktivstall_app/screens/home_screen.dart';
import 'package:aktivstall_app/screens/login_screen.dart';
import 'package:aktivstall_app/screens/outside_calendar_screen.dart';
import 'package:aktivstall_app/services/api_service.dart';
import 'package:aktivstall_app/utils/booking_utils.dart';
import 'package:aktivstall_app/utils/picker_utils.dart';

/// End-to-End Full Happy Path Test:
/// Verifies every core user action across all screens and resources:
///   1. Login on `LoginScreen` -> Dashboard on `HomeScreen`
///   2. Navigate to `CalendarScreen` ("Reithalle", object_id=1) and create an inside booking
///   3. Navigate via Drawer to `OutsideCalendarScreen` ("Reitplatz Außen", object_id=2) and create an outside booking
///   4. Navigate via Drawer to `MyBookingsScreen` and verify both bookings are listed
///   5. Edit the booking time for both the inside and outside booking and verify updated times
///   6. Delete both bookings and verify they are removed
///   7. Navigate via Drawer to `AbaeppeldienstScreen`, claim a free duty with an estimated time, and release it again
///   8. Log out via Drawer back to `LoginScreen`
///
/// By default, this runs fast (~2s) against an in-memory stateful v2 backend simulator.
/// To run this exact test against the real live/staging PHP backend instead, run:
///   flutter test test/e2e_happy_path_test.dart --dart-define=E2E_LIVE=true --dart-define=TEST_EMAIL=your@email.de --dart-define=TEST_PASSWORD=yourpass
void main() {
  const bool isLiveBackend = bool.fromEnvironment('E2E_LIVE', defaultValue: false);
  const String liveEmail = String.fromEnvironment('TEST_EMAIL', defaultValue: 'test@example.com');
  const String livePassword = String.fromEnvironment('TEST_PASSWORD', defaultValue: 'test1234');

  setUpAll(() async {
    await initializeDateFormatting('de_DE', null);
    Intl.defaultLocale = 'de_DE';
    if (isLiveBackend) {
      // Allow real HTTP connections in flutter_test when E2E_LIVE=true
      HttpOverrides.global = null;
    }
  });

  tearDown(() {
    ApiService.client = http.Client();
  });

  /// Polls real async I/O (via `tester.runAsync`) and pumps frames without hanging
  /// on infinite animations like `CircularProgressIndicator`.
  Future<void> pumpUntil(
    WidgetTester tester,
    bool Function() condition, {
    Duration timeout = const Duration(seconds: 20),
    String? reason,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
      if (condition()) {
        return;
      }
    }
    fail(reason ?? 'Timed out after ${timeout.inSeconds}s');
  }

  /// Dismisses any floating top toast so subsequent assertions never match stale messages
  /// and no 8-second auto-dismiss timers remain pending.
  Future<void> dismissToastIfVisible(WidgetTester tester) async {
    final closeIcons = find.byIcon(Icons.close);
    if (closeIcons.evaluate().isNotEmpty) {
      await tester.tap(closeIcons.last);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }
  }

  /// Spins the booking wheel time picker dialog to the given [hour] and [minute] and confirms.
  Future<void> pickWheelTime(WidgetTester tester, int hour, int minute) async {
    final hourPicker = tester.widget<CupertinoPicker>(find.byKey(const Key('hour_wheel')));
    final minutePicker = tester.widget<CupertinoPicker>(find.byKey(const Key('minute_wheel')));
    hourPicker.scrollController!.jumpToItem(kBookingHours.indexOf(hour));
    minutePicker.scrollController!.jumpToItem(kBookingMinutes.indexOf(minute));
    await tester.pumpAndSettle();
  }

  /// Navigates using the AppDrawer from the currently mounted Scaffold.
  Future<void> navigateViaDrawer(
    WidgetTester tester, {
    required String itemLabel,
    required Type targetScreen,
    Type? previousScreen,
  }) async {
    final ScaffoldState scaffold = tester.state(find.byType(Scaffold));
    scaffold.openDrawer();
    await tester.pumpAndSettle();

    await tester.tap(find.text(itemLabel));
    await pumpUntil(
      tester,
      () =>
          find.byType(targetScreen).evaluate().isNotEmpty &&
          (previousScreen == null || find.byType(previousScreen).evaluate().isEmpty) &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty,
      reason: 'Timed out navigating via drawer to $targetScreen ($itemLabel).',
    );
  }

  /// Finds a future `(date, startHour)` slot for [objectId] where neither the initial
  /// 1-hour booking (`[startHour:00, startHour+1:00)`) nor the edited 1-hour booking
  /// (`[startHour:30, startHour+1:30)`) overlaps any existing booking on the server.
  Future<({DateTime date, int startHour})> findFreeBookingSlot(
    WidgetTester tester, {
    required int objectId,
  }) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final wk = isoWeekYear(tomorrow);

    final existing = await tester.runAsync(
          () => ApiService.getBookingsForWeek(
            year: wk['year']!,
            week: wk['week']!,
            objectId: objectId,
            weeks: 3,
          ),
        ) ??
        const [];

    // Prefer low-traffic hours first; every candidate allows +90 min without crossing 22:00
    const candidateHours = [20, 6, 7, 19, 18, 8, 9, 12, 13, 14, 15, 16, 17, 10, 11];

    for (int dayOffset = 1; dayOffset <= 14; dayOffset++) {
      final candidateDate = today.add(Duration(days: dayOffset));
      for (final hour in candidateHours) {
        final windowStart = DateTime(
          candidateDate.year,
          candidateDate.month,
          candidateDate.day,
          hour,
          0,
        );
        final windowEnd = windowStart.add(const Duration(minutes: 90));

        final hasOverlap = existing.any((b) {
          final bStart = b.start.toLocal();
          final bEnd = b.end.toLocal();
          return bStart.isBefore(windowEnd) && bEnd.isAfter(windowStart);
        });

        if (!hasOverlap) {
          return (date: candidateDate, startHour: hour);
        }
      }
    }

    fail('Could not find a free 90-minute slot for object_id=$objectId in the next 14 days.');
  }

  /// Resets the bookings ListView to the top if needed and scrolls until `Reiter: [rider]` is visible.
  Future<void> scrollToBookingRider(WidgetTester tester, String rider) async {
    final riderFinder = find.text('Reiter: $rider');
    final scrollableFinder = find.byType(Scrollable).first;
    if (riderFinder.evaluate().isEmpty) {
      final scrollableState = tester.state<ScrollableState>(scrollableFinder);
      scrollableState.position.jumpTo(0);
      await tester.pumpAndSettle();
    }
    await tester.scrollUntilVisible(
      riderFinder,
      150,
      scrollable: scrollableFinder,
    );
    await tester.pumpAndSettle();
  }

  /// Creates a booking on the currently open calendar screen (`CalendarScreen` or `OutsideCalendarScreen`).
  Future<void> createBookingOnCurrentCalendar(
    WidgetTester tester, {
    required DateTime targetDate,
    required int startHour,
    required int startMinute,
    required String rider,
    required String horse,
    required String usage,
  }) async {
    final now = DateTime.now();

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    // Select target date in Material DatePicker
    await tester.tap(find.text('Datum'));
    await tester.pumpAndSettle();
    final monthDiff = (targetDate.year - now.year) * 12 + (targetDate.month - now.month);
    for (int i = 0; i < monthDiff; i++) {
      final nextMonthBtn = find.byTooltip('Nächster Monat');
      if (nextMonthBtn.evaluate().isNotEmpty) {
        await tester.tap(nextMonthBtn);
      } else {
        await tester.tap(find.byIcon(Icons.chevron_right).last);
      }
      await tester.pumpAndSettle();
    }
    final dayInPicker = find.descendant(
      of: find.byType(DatePickerDialog),
      matching: find.text('${targetDate.day}'),
    );
    await tester.tap(dayInPicker.first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    // Select Start time (auto-sets End time to +1h)
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    await pickWheelTime(tester, startHour, startMinute);
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    // Enter booking details
    await tester.enterText(find.widgetWithText(TextField, 'Name Reiter'), rider);
    await tester.enterText(find.widgetWithText(TextField, 'Name Pferd'), horse);
    await tester.enterText(find.widgetWithText(TextField, 'Zweck / Nutzung'), usage);

    // Tap header Save icon -> submits booking
    await tester.tap(find.byIcon(Icons.save));
    await pumpUntil(
      tester,
      () =>
          (find.text('Buchung erfolgreich.').evaluate().isNotEmpty &&
              find.text('Neue Buchung').evaluate().isEmpty &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty) ||
          find.text('Trotzdem buchen').evaluate().isNotEmpty ||
          find.text('Buchungskonflikt').evaluate().isNotEmpty,
      reason: 'Timed out waiting for booking creation ($rider).',
    );

    if (find.text('Buchungskonflikt').evaluate().isNotEmpty) {
      fail(
        'Unexpected booking conflict while creating $rider on '
        '${DateFormat('dd.MM.yyyy').format(targetDate)} $startHour:${startMinute.toString().padLeft(2, '0')}.',
      );
    }

    // On a busy live backend, handle the optional 3+ simultaneous bookings popup
    if (find.text('Trotzdem buchen').evaluate().isNotEmpty) {
      await tester.tap(find.text('Trotzdem buchen'));
      await pumpUntil(
        tester,
        () =>
            find.text('Buchung erfolgreich.').evaluate().isNotEmpty &&
            find.text('Neue Buchung').evaluate().isEmpty &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty,
        reason: 'Timed out waiting for booking confirmation after occupancy dialog ($rider).',
      );
    }

    expect(find.text('Buchung erfolgreich.'), findsOneWidget);
    await dismissToastIfVisible(tester);
  }

  /// Edits the start and end time of a specific booking card on `MyBookingsScreen` and verifies the update.
  Future<void> editBookingTimeInMyBookings(
    WidgetTester tester, {
    required String rider,
    required int newStartHour,
    required int newStartMinute,
    required int newEndHour,
    required int newEndMinute,
  }) async {
    await scrollToBookingRider(tester, rider);
    final riderFinder = find.text('Reiter: $rider');

    final cardFinder = find.ancestor(of: riderFinder, matching: find.byType(Card));
    expect(cardFinder, findsOneWidget);

    await tester.tap(find.descendant(of: cardFinder, matching: find.byIcon(Icons.edit)));
    await tester.pumpAndSettle();
    expect(find.text('Buchung bearbeiten'), findsOneWidget);

    // Update Start time
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    await pickWheelTime(tester, newStartHour, newStartMinute);
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    // Update End time
    await tester.tap(find.text('Ende'));
    await tester.pumpAndSettle();
    await pickWheelTime(tester, newEndHour, newEndMinute);
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    // Save changes
    await tester.tap(find.byIcon(Icons.save));
    await pumpUntil(
      tester,
      () =>
          (find.text('Buchung bearbeiten').evaluate().isEmpty &&
              find.text('Änderungen gespeichert!').evaluate().isNotEmpty &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty) ||
          find.text('Trotzdem buchen').evaluate().isNotEmpty,
      reason: 'Timed out waiting for booking time update ($rider).',
    );

    if (find.text('Trotzdem buchen').evaluate().isNotEmpty) {
      await tester.tap(find.text('Trotzdem buchen'));
      await pumpUntil(
        tester,
        () =>
            find.text('Buchung bearbeiten').evaluate().isEmpty &&
            find.text('Änderungen gespeichert!').evaluate().isNotEmpty &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty,
        reason: 'Timed out waiting for booking update after occupancy dialog ($rider).',
      );
    }

    expect(find.text('Änderungen gespeichert!'), findsOneWidget);
    await dismissToastIfVisible(tester);

    // Verify updated time range is rendered on the booking card
    await scrollToBookingRider(tester, rider);

    final expectedTimeRange =
        '${newStartHour.toString().padLeft(2, '0')}:${newStartMinute.toString().padLeft(2, '0')} — '
        '${newEndHour.toString().padLeft(2, '0')}:${newEndMinute.toString().padLeft(2, '0')}';
    final updatedCard = find.ancestor(of: riderFinder, matching: find.byType(Card));
    expect(
      find.descendant(of: updatedCard, matching: find.textContaining(expectedTimeRange)),
      findsOneWidget,
    );
  }

  /// Deletes a specific booking card on `MyBookingsScreen` and verifies its removal.
  Future<void> deleteBookingInMyBookings(WidgetTester tester, {required String rider}) async {
    await scrollToBookingRider(tester, rider);
    final riderFinder = find.text('Reiter: $rider');

    final cardFinder = find.ancestor(of: riderFinder, matching: find.byType(Card));
    await tester.tap(find.descendant(of: cardFinder.first, matching: find.byIcon(Icons.delete)));
    await tester.pumpAndSettle();

    expect(find.text('Buchung löschen?'), findsOneWidget);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Löschen'));
    await pumpUntil(
      tester,
      () =>
          find.text('Reiter: $rider').evaluate().isEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty,
      reason: 'Timed out waiting for E2E booking deletion ($rider).',
    );

    expect(find.text('Reiter: $rider'), findsNothing);
    await dismissToastIfVisible(tester);
  }

  /// Ensures a free (unclaimed, non-past) day is selected on `AbaeppeldienstScreen`.
  /// In mock mode today is immediately free; on a live backend this scans future days if needed.
  Future<void> selectFreeDutyDay(WidgetTester tester) async {
    if (find.text('Dienst übernehmen').evaluate().isNotEmpty) {
      return;
    }

    final calendarFinder = find.byType(TableCalendar);
    final now = DateTime.now();
    final daysInCurrentMonth = DateTime(now.year, now.month + 1, 0).day;
    for (int d = now.day + 1; d <= daysInCurrentMonth; d++) {
      final dayFinder = find.descendant(of: calendarFinder, matching: find.text('$d'));
      if (dayFinder.evaluate().isNotEmpty) {
        await tester.tap(dayFinder.first);
        await tester.pumpAndSettle();
        if (find.text('Dienst übernehmen').evaluate().isNotEmpty) {
          return;
        }
      }
    }

    // Fallback: advance to next month and search for the first free day
    await tester.tap(find.descendant(of: calendarFinder, matching: find.byIcon(Icons.chevron_right)));
    await pumpUntil(
      tester,
      () => find.byType(CircularProgressIndicator).evaluate().isEmpty,
      reason: 'Timed out loading next month in AbaeppeldienstScreen.',
    );

    for (int d = 1; d <= 28; d++) {
      final dayFinder = find.descendant(of: calendarFinder, matching: find.text('$d'));
      if (dayFinder.evaluate().isNotEmpty) {
        await tester.tap(dayFinder.first);
        await tester.pumpAndSettle();
        if (find.text('Dienst übernehmen').evaluate().isNotEmpty) {
          return;
        }
      }
    }

    fail('Could not find a free day to claim on AbaeppeldienstScreen.');
  }

  testWidgets(
      'E2E Full Happy Path: Login -> Inside & Outside Bookings -> Edit Times -> Delete -> Abäppeldienst Claim & Delete -> Logout',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});

    final List<Map<String, dynamic>> dbBookings = [];
    final List<Map<String, dynamic>> dbDuties = [];
    String? lastUsedDutyName;
    int nextBookingId = 1000;
    int nextDutyId = 500;

    if (!isLiveBackend) {
      // Stateful in-memory Backend v2 simulator covering auth, bookings CRUD, and duties CRUD
      ApiService.client = MockClient((http.Request request) async {
        final path = request.url.path;

        if (path == '/v2/auth/login') {
          return http.Response(
            jsonEncode({
              'success': true,
              'code': 'login_success',
              'message': 'Erfolgreich angemeldet.',
              'data': {
                'token': 'e2e-jwt-token',
                'refresh_token': 'e2e-refresh-token',
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }

        if (path == '/v2/bookings/my') {
          return http.Response(
            jsonEncode({
              'success': true,
              'code': 'ok',
              'message': 'OK',
              'data': dbBookings,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }

        if (path == '/v2/bookings') {
          final objId = int.tryParse(request.url.queryParameters['object_id'] ?? '1') ?? 1;
          final filtered = dbBookings.where((b) => b['object_id'] == objId).toList();
          return http.Response(
            jsonEncode({
              'success': true,
              'code': 'ok',
              'message': 'OK',
              'data': filtered,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }

        if (path == '/v2/bookings/bulk') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final slots = body['slots'] as List;
          final created = <Map<String, dynamic>>[];
          for (final slot in slots) {
            final row = {
              'id': nextBookingId++,
              'object_id': body['object_id'],
              'user_id': 1,
              'start_time': slot['start_time'],
              'end_time': slot['end_time'],
              'name_rider': body['name_rider'],
              'name_horse': body['name_horse'],
              'desc_usage': body['desc_usage'],
              'details': body['details'],
              'exclusive': body['exclusive'],
            };
            dbBookings.add(row);
            created.add(row);
          }
          return http.Response(
            jsonEncode({
              'success': true,
              'code': 'booking_created',
              'message': 'Buchung erfolgreich erstellt.',
              'data': created,
            }),
            201,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }

        if (path.startsWith('/v2/bookings/update/') && request.method == 'PUT') {
          final id = int.parse(path.split('/').last);
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final idx = dbBookings.indexWhere((b) => b['id'] == id);
          if (idx == -1) {
            return http.Response(
              jsonEncode({'success': false, 'code': 'not_found', 'message': 'Buchung nicht gefunden.', 'data': null}),
              404,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          dbBookings[idx] = {
            ...dbBookings[idx],
            'object_id': body['object_id'],
            'start_time': body['start_time'],
            'end_time': body['end_time'],
            'name_rider': body['name_rider'],
            'name_horse': body['name_horse'],
            'desc_usage': body['desc_usage'],
            'details': body['details'],
            'exclusive': body['exclusive'],
          };
          return http.Response(
            jsonEncode({
              'success': true,
              'code': 'booking_updated',
              'message': 'Buchung aktualisiert.',
              'data': dbBookings[idx],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }

        if (path.startsWith('/v2/bookings/delete/') && request.method == 'DELETE') {
          final id = int.parse(path.split('/').last);
          dbBookings.removeWhere((b) => b['id'] == id);
          return http.Response(
            jsonEncode({
              'success': true,
              'code': 'booking_deleted',
              'message': 'Buchung erfolgreich gelöscht.',
              'data': null,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }

        if (path == '/v2/duties' && request.method == 'GET') {
          final monthParam = request.url.queryParameters['month'];
          final filtered = monthParam == null
              ? dbDuties
              : dbDuties.where((d) => (d['duty_date'] as String).startsWith(monthParam)).toList();
          return http.Response(
            jsonEncode({
              'success': true,
              'code': 'duties_loaded',
              'message': 'OK',
              'data': {
                'duties': filtered,
                'last_used_name': lastUsedDutyName,
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }

        if (path == '/v2/duties' && request.method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final dutyDate = body['duty_date'] as String;
          if (dbDuties.any((d) => d['duty_date'] == dutyDate)) {
            return http.Response(
              jsonEncode({
                'success': false,
                'code': 'duty_already_claimed',
                'message': 'Dieser Tag wurde bereits von jemand anderem übernommen.',
                'data': null,
              }),
              409,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          final created = {
            'id': nextDutyId++,
            'duty_date': dutyDate,
            'user_id': 1,
            'name': body['name'],
            'initials': body['initials'],
            'estimated_time': body['estimated_time'],
            'is_own': true,
          };
          dbDuties.add(created);
          lastUsedDutyName = body['name'] as String?;
          return http.Response(
            jsonEncode({
              'success': true,
              'code': 'duty_created',
              'message': 'Abäppeldienst erfolgreich übernommen.',
              'data': created,
            }),
            201,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }

        if (path.startsWith('/v2/duties/delete/') && request.method == 'DELETE') {
          final id = int.parse(path.split('/').last);
          dbDuties.removeWhere((d) => d['id'] == id);
          return http.Response(
            jsonEncode({
              'success': true,
              'code': 'duty_deleted',
              'message': 'Abäppeldienst erfolgreich abgegeben.',
              'data': null,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }

        if (path == '/v2/auth/logout') {
          return http.Response(
            jsonEncode({'success': true, 'code': 'logged_out', 'message': 'Logged out', 'data': null}),
            200,
          );
        }

        return http.Response('Not found', 404);
      });
    }

    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('de', 'DE'),
        localizationsDelegates: [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: [
          Locale('de', 'DE'),
          Locale('en', 'US'),
        ],
        home: LoginScreen(),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Log in -> Dashboard
    await tester.enterText(find.widgetWithText(TextField, 'Email'), liveEmail);
    await tester.enterText(find.widgetWithText(TextField, 'Passwort'), livePassword);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
    await pumpUntil(
      tester,
      () =>
          find.byType(HomeScreen).evaluate().isNotEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty,
      reason: 'Timed out waiting for HomeScreen after login.',
    );
    expect(find.byType(HomeScreen), findsOneWidget);

    // 2. Inside resource ("Reithalle", object_id=1): find a conflict-free 90-min window & create booking
    final insideSlot = await findFreeBookingSlot(tester, objectId: 1);
    await tester.tap(find.text('Reithalle').last);
    await pumpUntil(
      tester,
      () =>
          find.byType(CalendarScreen).evaluate().isNotEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty,
      reason: 'Timed out waiting for CalendarScreen to load.',
    );
    expect(find.byType(CalendarScreen), findsOneWidget);

    await createBookingOnCurrentCalendar(
      tester,
      targetDate: insideSlot.date,
      startHour: insideSlot.startHour,
      startMinute: 0,
      rider: 'E2E-Reiter-Halle',
      horse: 'E2E-Pferd-Halle',
      usage: 'E2E-Test-Halle',
    );

    // 3. Outside resource ("Reitplatz Außen", object_id=2): find a conflict-free 90-min window & create booking
    final outsideSlot = await findFreeBookingSlot(tester, objectId: 2);
    await navigateViaDrawer(
      tester,
      itemLabel: 'Reitplatz',
      targetScreen: OutsideCalendarScreen,
      previousScreen: CalendarScreen,
    );
    expect(find.byType(OutsideCalendarScreen), findsOneWidget);

    await createBookingOnCurrentCalendar(
      tester,
      targetDate: outsideSlot.date,
      startHour: outsideSlot.startHour,
      startMinute: 0,
      rider: 'E2E-Reiter-Platz',
      horse: 'E2E-Pferd-Platz',
      usage: 'E2E-Test-Platz',
    );

    // 4. Open "Meine Buchungen" -> verify both inside & outside bookings exist
    await navigateViaDrawer(
      tester,
      itemLabel: 'Meine Buchungen',
      targetScreen: MyBookingsScreen,
      previousScreen: OutsideCalendarScreen,
    );
    expect(find.byType(MyBookingsScreen), findsOneWidget);

    // 5. Edit the booking time for BOTH inside and outside bookings (+30 min shift within the free 90-min window)
    await editBookingTimeInMyBookings(
      tester,
      rider: 'E2E-Reiter-Halle',
      newStartHour: insideSlot.startHour,
      newStartMinute: 30,
      newEndHour: insideSlot.startHour + 1,
      newEndMinute: 30,
    );

    await editBookingTimeInMyBookings(
      tester,
      rider: 'E2E-Reiter-Platz',
      newStartHour: outsideSlot.startHour,
      newStartMinute: 30,
      newEndHour: outsideSlot.startHour + 1,
      newEndMinute: 30,
    );

    // 6. Delete BOTH created bookings
    await deleteBookingInMyBookings(tester, rider: 'E2E-Reiter-Halle');
    await deleteBookingInMyBookings(tester, rider: 'E2E-Reiter-Platz');

    // 7. Navigate to "Abäppeldienst" -> claim a free duty with estimated time -> delete (release) it
    await navigateViaDrawer(
      tester,
      itemLabel: 'Abäppeldienst',
      targetScreen: AbaeppeldienstScreen,
      previousScreen: MyBookingsScreen,
    );
    expect(find.byType(AbaeppeldienstScreen), findsOneWidget);

    await selectFreeDutyDay(tester);

    await tester.ensureVisible(find.text('Dienst übernehmen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dienst übernehmen'));
    await tester.pumpAndSettle();

    // Verify inline time wheels appear automatically with 16:30 default, then set to 17:00
    expect(find.byKey(const Key('hour_wheel')), findsOneWidget);
    expect(find.byKey(const Key('minute_wheel')), findsOneWidget);
    final dutyHourPicker = tester.widget<CupertinoPicker>(find.byKey(const Key('hour_wheel')));
    final dutyMinutePicker = tester.widget<CupertinoPicker>(find.byKey(const Key('minute_wheel')));
    expect(kBookingHours[dutyHourPicker.scrollController!.selectedItem], 16);
    expect(kBookingMinutes[dutyMinutePicker.scrollController!.selectedItem], 30);

    await tester.enterText(find.widgetWithText(TextFormField, 'Dein Name'), 'E2E Dienst');
    await pickWheelTime(tester, 17, 0);

    await tester.tap(find.widgetWithText(ElevatedButton, 'Übernehmen'));
    await pumpUntil(
      tester,
      () =>
          find.text('Dienst abgeben').evaluate().isNotEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty,
      reason: 'Timed out waiting for Abäppeldienst claim to complete.',
    );

    expect(find.text('Eigener Dienst'), findsWidgets);
    expect(find.text('E2E Dienst - ca. 17:00 Uhr'), findsOneWidget);
    await dismissToastIfVisible(tester);

    // Release (delete) the claimed duty
    await tester.ensureVisible(find.text('Dienst abgeben'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dienst abgeben'));
    await tester.pumpAndSettle();

    expect(find.text('Dienst stornieren?'), findsOneWidget);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Stornieren'));
    await pumpUntil(
      tester,
      () =>
          find.text('Status: Noch frei').evaluate().isNotEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty,
      reason: 'Timed out waiting for Abäppeldienst release to complete.',
    );

    expect(find.text('Dienst übernehmen'), findsOneWidget);
    await dismissToastIfVisible(tester);

    // 8. Open Drawer -> Logout -> Verify back on LoginScreen
    final ScaffoldState dutyScaffold = tester.state(find.byType(Scaffold));
    dutyScaffold.openDrawer();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Logout'));
    await pumpUntil(
      tester,
      () => find.byType(LoginScreen).evaluate().isNotEmpty,
      reason: 'Timed out waiting to return to LoginScreen after logout.',
    );

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(await ApiService.getToken(), isNull);

    // Close HTTP keep-alive connection pool so dart:io's 15s idle timers are cancelled before teardown
    ApiService.client.close();
  });
}
