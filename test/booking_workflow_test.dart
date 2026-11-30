import 'dart:convert';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:aktivstall_app/models/booking.dart';
import 'package:aktivstall_app/screens/bookings_screen.dart';
import 'package:aktivstall_app/screens/calendar_screen.dart';
import 'package:aktivstall_app/screens/home_screen.dart';
import 'package:aktivstall_app/services/api_service.dart';
import 'package:aktivstall_app/utils/booking_utils.dart';
import 'package:aktivstall_app/utils/picker_utils.dart';

Future<void> _selectWheelTime(WidgetTester tester, int hour, int minute) async {
  final hourPicker = tester.widget<CupertinoPicker>(find.byKey(const Key('hour_wheel')));
  final minutePicker = tester.widget<CupertinoPicker>(find.byKey(const Key('minute_wheel')));
  hourPicker.scrollController!.jumpToItem(kBookingHours.indexOf(hour));
  minutePicker.scrollController!.jumpToItem(kBookingMinutes.indexOf(minute));
  await tester.pumpAndSettle();
}

Widget _wrapWithApp(Widget home) {
  return MaterialApp(
    locale: const Locale('de', 'DE'),
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [
      Locale('de', 'DE'),
      Locale('en', 'US'),
    ],
    home: home,
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de_DE', null);
    Intl.defaultLocale = 'de_DE';
  });

  tearDown(() {
    ApiService.client = http.Client();
  });

  testWidgets('Create booking wizard submits v2 /bookings/bulk payload and renders created booking',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'token': 'valid-jwt'});
    Map<String, dynamic>? capturedBulkBody;

    final now = DateTime.now();
    final futureStart = DateTime(now.year, now.month, now.day, 18, 0).toUtc();
    final futureEnd = DateTime(now.year, now.month, now.day, 19, 0).toUtc();

    final List<Map<String, dynamic>> serverBookings = [];

    ApiService.client = MockClient((http.Request request) async {
      if (request.url.path == '/v2/bookings') {
        expect(request.url.queryParameters['weeks'], '3');
        expect(request.url.queryParameters['object_id'], '1');
        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'bookings_loaded',
            'message': 'OK',
            'data': serverBookings,
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }

      if (request.url.path == '/v2/bookings/bulk') {
        expect(request.method, 'POST');
        capturedBulkBody = jsonDecode(request.body) as Map<String, dynamic>;
        final created = {
          'id': 501,
          'object_id': 1,
          'user_id': 12,
          'start_time': futureStart.toIso8601String(),
          'end_time': futureEnd.toIso8601String(),
          'name_rider': 'Anna',
          'name_horse': 'Luna',
          'desc_usage': 'Dressur',
          'details': 'Zirkel',
          'exclusive': 1,
        };
        serverBookings.add(created);

        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'booking_created',
            'message': 'Buchung erfolgreich erstellt.',
            'data': [created],
          }),
          201,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }

      return http.Response('Not found', 404);
    });

    await tester.pumpWidget(_wrapWithApp(const CalendarScreen()));
    await tester.pumpAndSettle();

    // Open CreateBookingSheet
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    expect(find.text('Neue Buchung'), findsOneWidget);

    // Pick Start time 18:00 (auto-sets End time to 19:00)
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    await _selectWheelTime(tester, 18, 0);
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    // Fill metadata fields and check exclusive
    await tester.enterText(find.widgetWithText(TextField, 'Name Reiter'), 'Anna');
    await tester.enterText(find.widgetWithText(TextField, 'Name Pferd'), 'Luna');
    await tester.enterText(find.widgetWithText(TextField, 'Zweck / Nutzung'), 'Dressur');
    await tester.ensureVisible(find.text('Ich benötige die Halle alleine'));
    await tester.tap(find.text('Ich benötige die Halle alleine'));
    await tester.pumpAndSettle();

    // Tap header Save icon -> directly submits booking
    await tester.tap(find.byIcon(Icons.save));
    await tester.pumpAndSettle();

    // Verify request payload sent to /v2/bookings/bulk
    expect(capturedBulkBody, isNotNull);
    expect(capturedBulkBody!['object_id'], 1);
    expect(capturedBulkBody!['exclusive'], 1);
    expect(capturedBulkBody!['name_rider'], 'Anna');
    expect(capturedBulkBody!['name_horse'], 'Luna');
    expect(capturedBulkBody!['desc_usage'], 'Dressur');
    expect((capturedBulkBody!['slots'] as List).length, 1);

    // Verify booking is now rendered in the calendar list
    expect(find.text('Buchung erfolgreich.'), findsOneWidget);
    expect(find.text('Reiter: Anna'), findsOneWidget);
    expect(find.text('Pferd: Luna'), findsOneWidget);
  });

  testWidgets('Create booking conflict (409) displays conflict dialog with backend German message',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'token': 'valid-jwt'});

    ApiService.client = MockClient((http.Request request) async {
      if (request.url.path == '/v2/bookings') {
        return http.Response(
          jsonEncode({'success': true, 'code': 'ok', 'message': 'OK', 'data': []}),
          200,
        );
      }
      if (request.url.path == '/v2/bookings/bulk') {
        return http.Response(
          jsonEncode({
            'success': false,
            'code': 'slot_exclusive_conflict',
            'message': 'Zeitfenster ist bereits exklusiv belegt.',
            'data': null,
          }),
          409,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('Not found', 404);
    });

    await tester.pumpWidget(_wrapWithApp(const CalendarScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    // Select 10:00, fill required fields -> Save -> Conflict dialog
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    await _selectWheelTime(tester, 10, 0);
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextFormField, 'Name Reiter'), 'Anna');
    await tester.enterText(find.widgetWithText(TextFormField, 'Name Pferd'), 'Luna');
    await tester.enterText(find.widgetWithText(TextFormField, 'Zweck / Nutzung'), 'Dressur');

    await tester.tap(find.byIcon(Icons.save));
    await tester.pumpAndSettle();

    expect(find.text('Zeitraum nicht verfügbar'), findsOneWidget);
    expect(find.textContaining('Zeitfenster ist bereits exklusiv belegt.'), findsOneWidget);
    await tester.tap(find.text('Verstanden'));
    await tester.pumpAndSettle();
  });

  testWidgets('MyBookingsScreen edit sheet validates times, updates booking, and deletes booking',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'token': 'valid-jwt'});

    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final startUtc = DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 14, 0).toUtc();
    final endUtc = DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 15, 0).toUtc();

    Map<String, dynamic>? capturedUpdateBody;
    bool deletedOnServer = false;

    ApiService.client = MockClient((http.Request request) async {
      if (request.url.path == '/v2/bookings/my') {
        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'ok',
            'message': 'OK',
            'data': deletedOnServer
                ? []
                : [
                    {
                      'id': 77,
                      'object_id': 1,
                      'user_id': 5,
                      'start_time': startUtc.toIso8601String(),
                      'end_time': endUtc.toIso8601String(),
                      'name_rider': capturedUpdateBody?['name_rider'] ?? 'Max',
                      'name_horse': capturedUpdateBody?['name_horse'] ?? 'Blitz',
                      'desc_usage': capturedUpdateBody?['desc_usage'] ?? 'Springen',
                      'details': capturedUpdateBody?['details'] ?? 'Alt',
                      'exclusive': 0,
                    }
                  ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }

      if (request.url.path == '/v2/bookings/update/77') {
        expect(request.method, 'PUT');
        capturedUpdateBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'booking_updated',
            'message': 'Update der Buchung erfolgreich.',
            'data': null,
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }

      if (request.url.path == '/v2/bookings/delete/77') {
        expect(request.method, 'DELETE');
        deletedOnServer = true;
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

      return http.Response('Not found', 404);
    });

    await tester.pumpWidget(_wrapWithApp(const MyBookingsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Reiter: Max'), findsOneWidget);

    // 1. Open Edit Bottom Sheet
    await tester.tap(find.byIcon(Icons.edit));
    await tester.pumpAndSettle();

    expect(find.text('Buchung bearbeiten'), findsOneWidget);

    // Test time validation: set End time earlier than Start time (13:00 < 14:00)
    await tester.tap(find.text('Ende'));
    await tester.pumpAndSettle();
    await _selectWheelTime(tester, 13, 0);
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.save));
    await tester.pumpAndSettle();

    expect(find.text('Endzeit muss nach Startzeit sein!'), findsOneWidget);
    expect(capturedUpdateBody, isNull);

    // Fix End time to 15:30 and update rider & usage
    await tester.tap(find.text('Ende'));
    await tester.pumpAndSettle();
    await _selectWheelTime(tester, 15, 30);
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Name Reiter'), 'Moritz');
    await tester.enterText(find.widgetWithText(TextField, 'Zweck / Nutzung'), 'Longieren');

    await tester.tap(find.byIcon(Icons.save));
    await tester.pumpAndSettle();

    expect(capturedUpdateBody, isNotNull);
    expect(capturedUpdateBody!['name_rider'], 'Moritz');
    expect(capturedUpdateBody!['desc_usage'], 'Longieren');
    expect(find.text('Änderungen gespeichert!'), findsOneWidget);
    expect(find.text('Reiter: Moritz'), findsOneWidget);
    expect(find.text('Verwendung: Longieren'), findsOneWidget);

    // 2. Delete the booking
    await tester.tap(find.byIcon(Icons.delete));
    await tester.pumpAndSettle();

    expect(find.text('Buchung löschen?'), findsOneWidget);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Löschen'));
    await tester.pumpAndSettle();

    expect(deletedOnServer, isTrue);
    expect(find.text('Keine Buchungen für die Reithalle.'), findsOneWidget);
  });

  test('GET bookings retries automatically once on stale keep-alive ClientException', () async {
    SharedPreferences.setMockInitialValues({'token': 'valid-jwt'});
    int attempts = 0;

    ApiService.client = MockClient((http.Request request) async {
      attempts++;
      if (attempts == 1) {
        throw http.ClientException('Connection closed before full header was received', request.url);
      }
      return http.Response(
        jsonEncode({
          'success': true,
          'code': 'ok',
          'message': 'OK',
          'data': [],
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final result = await ApiService.getBookingsForWeek(year: 2026, week: 49, objectId: 1, weeks: 3);
    expect(attempts, 2);
    expect(result, isEmpty);
  });

  testWidgets('HomeScreen upcoming count excludes currently ongoing booking', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'token': 'valid-jwt'});
    final now = DateTime.now();
    final ongoingStart = now.subtract(const Duration(minutes: 20)).toUtc();
    final ongoingEnd = now.add(const Duration(minutes: 40)).toUtc();
    final futureStart = now.add(const Duration(hours: 2)).toUtc();
    final futureEnd = now.add(const Duration(hours: 3)).toUtc();

    ApiService.client = MockClient((http.Request request) async {
      if (request.url.path == '/v2/bookings/my') {
        return http.Response(
          jsonEncode({'success': true, 'code': 'ok', 'message': 'OK', 'data': []}),
          200,
        );
      }
      if (request.url.path == '/v2/bookings') {
        final isHalle = request.url.queryParameters['object_id'] == '1';
        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'ok',
            'message': 'OK',
            'data': isHalle
                ? [
                    {
                      'id': 1,
                      'object_id': 1,
                      'user_id': 1,
                      'start_time': ongoingStart.toIso8601String(),
                      'end_time': ongoingEnd.toIso8601String(),
                      'exclusive': 0,
                    },
                    {
                      'id': 2,
                      'object_id': 1,
                      'user_id': 2,
                      'start_time': futureStart.toIso8601String(),
                      'end_time': futureEnd.toIso8601String(),
                      'exclusive': 0,
                    },
                  ]
                : [],
          }),
          200,
        );
      }
      return http.Response('Not found', 404);
    });

    await tester.pumpWidget(_wrapWithApp(const HomeScreen()));
    await tester.pumpAndSettle();

    // Ongoing booking is shown as "Aktuelle Belegung", and upcoming count only counts the 1 future booking
    expect(find.textContaining('Aktuelle Belegung:'), findsOneWidget);
    expect(find.text('Anstehende Buchungen heute: 1'), findsOneWidget);
    expect(find.text('Anstehende Buchungen heute: 0'), findsOneWidget);
  });

  test('maxConcurrentBookings computes exact sweep-line peak without double-counting back-to-back slots', () {
    Booking makeBooking(int id, int startHour, int endHour) => Booking(
          id: id,
          objectId: 1,
          userId: id,
          start: DateTime(2026, 11, 30, startHour, 0),
          end: DateTime(2026, 11, 30, endHour, 0),
        );

    // 2 bookings 14–15 and 2 bookings 15–16 -> peak for 14–16 is 2 (not 4)
    final backToBack = [
      makeBooking(1, 14, 15),
      makeBooking(2, 14, 15),
      makeBooking(3, 15, 16),
      makeBooking(4, 15, 16),
    ];
    expect(
      maxConcurrentBookings(
        slotStart: DateTime(2026, 11, 30, 14, 0),
        slotEnd: DateTime(2026, 11, 30, 16, 0),
        existingBookings: backToBack,
      ),
      2,
    );

    // 4 simultaneous bookings 14–15 -> peak is 4 (or 3 if one is excluded)
    final fourSimultaneous = [
      makeBooking(1, 14, 15),
      makeBooking(2, 14, 15),
      makeBooking(3, 14, 15),
      makeBooking(4, 14, 15),
    ];
    expect(
      maxConcurrentBookings(
        slotStart: DateTime(2026, 11, 30, 14, 0),
        slotEnd: DateTime(2026, 11, 30, 15, 0),
        existingBookings: fourSimultaneous,
      ),
      4,
    );
    expect(
      maxConcurrentBookings(
        slotStart: DateTime(2026, 11, 30, 14, 0),
        slotEnd: DateTime(2026, 11, 30, 15, 0),
        existingBookings: fourSimultaneous,
        excludeBookingId: 4,
      ),
      3,
    );
  });

  testWidgets('Occupancy popup warns with actual count when booking into slot with 3+ existing bookings',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'token': 'valid-jwt'});
    final now = DateTime.now();
    final startUtc = DateTime(now.year, now.month, now.day, 18, 0).toUtc();
    final endUtc = DateTime(now.year, now.month, now.day, 19, 0).toUtc();

    bool submitted = false;
    final existing = List.generate(
      4,
      (i) => {
        'id': 10 + i,
        'object_id': 1,
        'user_id': 10 + i,
        'start_time': startUtc.toIso8601String(),
        'end_time': endUtc.toIso8601String(),
        'name_rider': 'Reiter $i',
        'name_horse': 'Pferd $i',
        'desc_usage': 'Dressur',
        'exclusive': 0,
      },
    );

    ApiService.client = MockClient((http.Request request) async {
      if (request.url.path == '/v2/bookings') {
        return http.Response(
          jsonEncode({'success': true, 'code': 'ok', 'message': 'OK', 'data': existing}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/v2/bookings/bulk') {
        submitted = true;
        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'booking_created',
            'message': 'OK',
            'data': [
              {
                'id': 999,
                'object_id': 1,
                'user_id': 99,
                'start_time': startUtc.toIso8601String(),
                'end_time': endUtc.toIso8601String(),
                'name_rider': 'Anna',
                'name_horse': 'Luna',
                'desc_usage': 'Dressur',
                'exclusive': 0,
              }
            ],
          }),
          201,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('Not found', 404);
    });

    await tester.pumpWidget(_wrapWithApp(const CalendarScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    await _selectWheelTime(tester, 18, 0);
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextFormField, 'Name Reiter'), 'Anna');
    await tester.enterText(find.widgetWithText(TextFormField, 'Name Pferd'), 'Luna');
    await tester.enterText(find.widgetWithText(TextFormField, 'Zweck / Nutzung'), 'Dressur');

    // First tap Save -> popup shows exact count (4) -> tap 'Abbrechen' -> should NOT submit
    await tester.tap(find.byIcon(Icons.save));
    await tester.pumpAndSettle();

    expect(find.text('Hinweis zur Auslastung'), findsOneWidget);
    expect(
      find.text('In diesem Zeitraum bestehen bereits 4 gleichzeitige Buchungen. Möchten Sie trotzdem buchen?'),
      findsOneWidget,
    );
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(submitted, isFalse);

    // Tap Save again -> tap 'Trotzdem buchen' -> submits booking
    await tester.tap(find.byIcon(Icons.save));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trotzdem buchen'));
    await tester.pumpAndSettle();
    expect(submitted, isTrue);
  });
}
