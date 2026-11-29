import 'dart:convert';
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
import 'package:aktivstall_app/services/api_service.dart';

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

    // Open booking creation wizard
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    // Step 0: Date picker -> confirm today
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    // Step 1: Start time -> enter 18:00
    await tester.enterText(find.widgetWithText(TextFormField, 'Stunden'), '18');
    await tester.enterText(find.widgetWithText(TextFormField, 'Minuten'), '00');
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    // Step 2: End time -> default +1h (19:00) -> confirm
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    // Step 3: Metadata dialog -> fill fields and check exclusive
    await tester.enterText(find.widgetWithText(TextField, 'Name Reiter'), 'Anna');
    await tester.enterText(find.widgetWithText(TextField, 'Name Pferd'), 'Luna');
    await tester.enterText(find.widgetWithText(TextField, 'Kurz: Zweck / Nutzung'), 'Dressur');
    await tester.enterText(find.widgetWithText(TextField, 'Details (optional)'), 'Zirkel');
    await tester.ensureVisible(find.text('Ich benötige die Halle alleine'));
    await tester.tap(find.text('Ich benötige die Halle alleine'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    // Step 4: Confirmation dialog -> verify summary and tap 'Buchen'
    expect(find.text('Bestätigen'), findsOneWidget);
    await tester.tap(find.text('Buchen'));
    await tester.pumpAndSettle();

    // Verify request payload sent to /v2/bookings/bulk
    expect(capturedBulkBody, isNotNull);
    expect(capturedBulkBody!['object_id'], 1);
    expect(capturedBulkBody!['exclusive'], 1);
    expect(capturedBulkBody!['name_rider'], 'Anna');
    expect(capturedBulkBody!['name_horse'], 'Luna');
    expect(capturedBulkBody!['desc_usage'], 'Dressur');
    expect(capturedBulkBody!['details'], 'Zirkel');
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

    // Step 0 -> Step 1 -> Step 2 -> Step 3 -> Step 4 ('Buchen')
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Stunden'), '10');
    await tester.enterText(find.widgetWithText(TextFormField, 'Minuten'), '00');
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buchen'));
    await tester.pumpAndSettle();

    expect(find.text('Zeitraum nicht verfügbar'), findsOneWidget);
    expect(find.textContaining('Zeitfenster ist bereits exklusiv belegt.'), findsOneWidget);
    await tester.tap(find.text('Verstanden'));
    await tester.pumpAndSettle();
  });

  testWidgets('MyBookingsScreen edit sheet validates times, updates booking with details, and deletes booking',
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
    await tester.enterText(find.widgetWithText(TextFormField, 'Stunden'), '13');
    await tester.enterText(find.widgetWithText(TextFormField, 'Minuten'), '00');
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Speichern'));
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Endzeit muss nach Startzeit sein!'), findsOneWidget);
    expect(capturedUpdateBody, isNull);

    // Fix End time to 15:30 and update rider & details
    await tester.tap(find.text('Ende'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Stunden'), '15');
    await tester.enterText(find.widgetWithText(TextFormField, 'Minuten'), '30');
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Name Reiter'), 'Moritz');
    await tester.enterText(find.widgetWithText(TextField, 'Details (optional)'), 'Hindernisse');

    await tester.ensureVisible(find.text('Speichern'));
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(capturedUpdateBody, isNotNull);
    expect(capturedUpdateBody!['name_rider'], 'Moritz');
    expect(capturedUpdateBody!['details'], 'Hindernisse');
    expect(find.text('Reiter: Moritz'), findsOneWidget);
    expect(find.text('Details: Hindernisse'), findsOneWidget);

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
}
