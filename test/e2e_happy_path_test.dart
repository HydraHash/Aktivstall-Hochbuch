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

import 'package:aktivstall_app/screens/bookings_screen.dart';
import 'package:aktivstall_app/screens/calendar_screen.dart';
import 'package:aktivstall_app/screens/home_screen.dart';
import 'package:aktivstall_app/screens/login_screen.dart';
import 'package:aktivstall_app/services/api_service.dart';
import 'package:aktivstall_app/utils/picker_utils.dart';

/// End-to-End Happy Path Test:
/// Verifies the complete user journey across screens:
///   1. Login on `LoginScreen`
///   2. View dashboard overview on `HomeScreen`
///   3. Navigate to `CalendarScreen` ("Reithalle") and create a new booking
///   4. Navigate via Drawer to `MyBookingsScreen` and verify the created booking is listed
///   5. Delete the booking and Log out via Drawer back to `LoginScreen`
///
/// By default, this runs fast (~1s) against an in-memory stateful v2 backend simulator.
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

  testWidgets('E2E Happy Path: Login -> Dashboard -> Create Booking -> My Bookings -> Delete -> Logout',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});

    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final List<Map<String, dynamic>> dbBookings = [];
    int nextId = 1000;

    if (!isLiveBackend) {
      // Stateful in-memory Backend v2 simulator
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
              'id': nextId++,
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

        if (path.startsWith('/v2/bookings/delete/')) {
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

    // 1. Log in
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

    // 2. Navigate from Dashboard to Reithalle CalendarScreen
    await tester.tap(find.text('Zum Belegungsplan').first);
    await pumpUntil(
      tester,
      () =>
          find.byType(CalendarScreen).evaluate().isNotEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty,
      reason: 'Timed out waiting for CalendarScreen to load.',
    );
    expect(find.byType(CalendarScreen), findsOneWidget);

    // 3. Create a booking for tomorrow at 20:00–21:00 via CreateBookingSheet
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    // Open DatePicker and select tomorrow if in same month
    await tester.tap(find.text('Datum'));
    await tester.pumpAndSettle();
    if (tomorrow.month == DateTime.now().month) {
      await tester.tap(find.text('${tomorrow.day}').last);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    // Select Start time 20:00 (auto-sets End time to 21:00)
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    final hourPicker = tester.widget<CupertinoPicker>(find.byKey(const Key('hour_wheel')));
    final minutePicker = tester.widget<CupertinoPicker>(find.byKey(const Key('minute_wheel')));
    hourPicker.scrollController!.jumpToItem(kBookingHours.indexOf(20));
    minutePicker.scrollController!.jumpToItem(kBookingMinutes.indexOf(0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    // Enter booking details
    await tester.enterText(find.widgetWithText(TextField, 'Name Reiter'), 'E2E-Reiter');
    await tester.enterText(find.widgetWithText(TextField, 'Name Pferd'), 'E2E-Pferd');
    await tester.enterText(find.widgetWithText(TextField, 'Zweck / Nutzung'), 'E2E-Test');

    // Tap header Save icon -> directly submits booking
    await tester.tap(find.byIcon(Icons.save));
    await pumpUntil(
      tester,
      () =>
          find.text('Buchung erfolgreich.').evaluate().isNotEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty,
      reason: 'Timed out waiting for booking creation confirmation.',
    );

    expect(find.text('Buchung erfolgreich.'), findsOneWidget);

    // 4. Open Drawer -> Navigate to "Meine Buchungen"
    final ScaffoldState calendarScaffold = tester.state(find.byType(Scaffold));
    calendarScaffold.openDrawer();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Meine Buchungen'));
    await pumpUntil(
      tester,
      () =>
          find.byType(MyBookingsScreen).evaluate().isNotEmpty &&
          find.byType(CalendarScreen).evaluate().isEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty,
      reason: 'Timed out waiting for MyBookingsScreen to load.',
    );
    expect(find.byType(MyBookingsScreen), findsOneWidget);
    expect(find.text('Reiter: E2E-Reiter'), findsOneWidget);

    // 5. Delete only the E2E-created booking
    final e2eCard = find.ancestor(
      of: find.text('Reiter: E2E-Reiter'),
      matching: find.byType(Card),
    );
    await tester.tap(
      find.descendant(of: e2eCard.first, matching: find.byIcon(Icons.delete)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Löschen'));
    await pumpUntil(
      tester,
      () =>
          find.text('Reiter: E2E-Reiter').evaluate().isEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty,
      reason: 'Timed out waiting for E2E booking deletion.',
    );

    expect(find.text('Reiter: E2E-Reiter'), findsNothing);

    // 6. Open Drawer -> Logout -> Verify back on LoginScreen
    final ScaffoldState bookingsScaffold = tester.state(find.byType(Scaffold));
    bookingsScaffold.openDrawer();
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
