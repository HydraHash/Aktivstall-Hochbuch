import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:aktivstall_app/models/duty.dart';
import 'package:aktivstall_app/screens/abaeppeldienst_screen.dart';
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

  test('computeDutyInitials derives 2-letter shortcuts cleanly', () {
    expect(computeDutyInitials('Anna Müller'), 'AM');
    expect(computeDutyInitials('Lisa'), 'LI');
    expect(computeDutyInitials('  Max von Berg '), 'MB');
    expect(computeDutyInitials('Ümit Özdemir'), 'ÜÖ');
    expect(computeDutyInitials(''), '?');
  });

  test('normalizeDutyTime normalizes valid time strings to HH:mm', () {
    expect(normalizeDutyTime('16:30:00'), '16:30');
    expect(normalizeDutyTime('16:30'), '16:30');
    expect(normalizeDutyTime('8:05'), '08:05');
    expect(normalizeDutyTime(null), isNull);
    expect(normalizeDutyTime(''), isNull);
    expect(normalizeDutyTime('25:99'), isNull);
  });

  testWidgets('AbaeppeldienstScreen loads month, claims free day, and releases own day',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'token': 'valid-jwt'});

    final now = DateTime.now();
    final todayStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final otherDay = now.day == 1 ? 2 : 1;
    final otherStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${otherDay.toString().padLeft(2, '0')}';

    Map<String, dynamic>? capturedClaimBody;
    bool deleted = false;
    final List<Map<String, dynamic>> serverDuties = [
      {
        'id': 1,
        'duty_date': otherStr,
        'user_id': 9,
        'name': 'Anna Müller',
        'initials': 'AM',
        'estimated_time': '09:30:00',
        'is_own': false,
      },
    ];

    ApiService.client = MockClient((http.Request request) async {
      if (request.url.path == '/v2/duties' && request.method == 'GET') {
        final expectedMonth = '${now.year}-${now.month.toString().padLeft(2, '0')}';
        expect(request.url.queryParameters['month'], expectedMonth);
        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'duties_loaded',
            'message': 'OK',
            'data': {
              'duties': serverDuties,
              'last_used_name': 'Lisa Klein',
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }

      if (request.url.path == '/v2/duties' && request.method == 'POST') {
        capturedClaimBody = jsonDecode(request.body) as Map<String, dynamic>;
        final created = {
          'id': 42,
          'duty_date': capturedClaimBody!['duty_date'],
          'user_id': 5,
          'name': capturedClaimBody!['name'],
          'initials': capturedClaimBody!['initials'],
          'estimated_time': capturedClaimBody!['estimated_time'],
          'is_own': true,
        };
        serverDuties.add(created);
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

      if (request.url.path == '/v2/duties/delete/42' && request.method == 'DELETE') {
        deleted = true;
        serverDuties.removeWhere((d) => d['id'] == 42);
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

      return http.Response('Not found', 404);
    });

    await tester.pumpWidget(_wrapWithApp(const AbaeppeldienstScreen()));
    await tester.pumpAndSettle();

    // Existing claimed day shows 2-letter initials "AM" in the calendar grid
    expect(find.text('AM'), findsOneWidget);
    // Today is free initially
    expect(find.text('Status: Noch frei'), findsOneWidget);
    expect(find.text('Dienst übernehmen'), findsOneWidget);

    // Tapping an already booked day (other user) in the calendar displays "Name - ca. HH:mm Uhr"
    await tester.tap(find.text('AM'));
    await tester.pumpAndSettle();
    expect(find.text('Anna Müller - ca. 09:30 Uhr'), findsOneWidget);

    // Jump back to today via "Heute" button
    await tester.tap(find.text('Heute'));
    await tester.pumpAndSettle();
    expect(find.text('Status: Noch frei'), findsOneWidget);

    // Claim today's duty (name + initials auto-fill, wheel picker defaults to 16:30)
    await tester.ensureVisible(find.text('Dienst übernehmen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dienst übernehmen'));
    await tester.pumpAndSettle();

    expect(find.text('Lisa Klein'), findsOneWidget);
    expect(find.text('LK'), findsOneWidget);
    expect(find.byKey(const Key('hour_wheel')), findsOneWidget);
    expect(find.byKey(const Key('minute_wheel')), findsOneWidget);

    await tester.tap(find.widgetWithText(ElevatedButton, 'Übernehmen'));
    await tester.pumpAndSettle();

    expect(capturedClaimBody, {
      'duty_date': todayStr,
      'name': 'Lisa Klein',
      'initials': 'LK',
      'estimated_time': '16:30',
    });
    expect(find.text('Dienst erfolgreich übernommen.'), findsOneWidget);
    expect(find.text('LK'), findsWidgets);
    expect(find.text('Eigener Dienst'), findsWidgets);
    expect(find.text('Lisa Klein - ca. 16:30 Uhr'), findsOneWidget);
    expect(find.text('Dienst abgeben'), findsOneWidget);

    // Release own duty
    await tester.ensureVisible(find.text('Dienst abgeben'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dienst abgeben'));
    await tester.pumpAndSettle();
    expect(find.text('Dienst stornieren?'), findsOneWidget);

    await tester.tap(find.widgetWithText(ElevatedButton, 'Stornieren'));
    await tester.pumpAndSettle();

    expect(deleted, isTrue);
    expect(find.text('Status: Noch frei'), findsOneWidget);
  });

  testWidgets('AbaeppeldienstScreen shows conflict dialog on 409 duty_already_claimed',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'token': 'valid-jwt'});

    ApiService.client = MockClient((http.Request request) async {
      if (request.url.path == '/v2/duties' && request.method == 'GET') {
        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'duties_loaded',
            'message': 'OK',
            'data': {'duties': [], 'last_used_name': null},
          }),
          200,
        );
      }
      if (request.url.path == '/v2/duties' && request.method == 'POST') {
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
      return http.Response('Not found', 404);
    });

    await tester.pumpWidget(_wrapWithApp(const AbaeppeldienstScreen()));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Dienst übernehmen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dienst übernehmen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Dein Name'), 'Lisa Klein');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Übernehmen'));
    await tester.pumpAndSettle();

    expect(find.text('Tag bereits vergeben'), findsOneWidget);
    expect(find.text('Dieser Tag wurde bereits von jemand anderem übernommen.'), findsOneWidget);
  });

  testWidgets('HomeScreen shows next upcoming own Abäppeldienst and navigates to AbaeppeldienstScreen',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'token': 'valid-jwt'});

    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
    final tomorrowStr =
        '${tomorrow.year}-${tomorrow.month.toString().padLeft(2, '0')}-${tomorrow.day.toString().padLeft(2, '0')}';
    final expectedMonth = '${tomorrow.year}-${tomorrow.month.toString().padLeft(2, '0')}';

    ApiService.client = MockClient((http.Request request) async {
      if (request.url.path == '/v2/bookings/my' || request.url.path == '/v2/bookings') {
        return http.Response(
          jsonEncode({'success': true, 'code': 'ok', 'message': 'OK', 'data': []}),
          200,
        );
      }
      if (request.url.path == '/v2/duties' && request.method == 'GET') {
        final isMatchingMonth = request.url.queryParameters['month'] == expectedMonth;
        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'duties_loaded',
            'message': 'OK',
            'data': {
              'duties': isMatchingMonth
                  ? [
                      {
                        'id': 55,
                        'duty_date': tomorrowStr,
                        'user_id': 5,
                        'name': 'Lisa Klein',
                        'initials': 'LK',
                        'estimated_time': '16:30',
                        'is_own': true,
                      },
                    ]
                  : [],
              'last_used_name': 'Lisa Klein',
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('Not found', 404);
    });

    await tester.pumpWidget(_wrapWithApp(const HomeScreen()));
    await tester.pumpAndSettle();

    final fmtDate = DateFormat('EEEE, dd.MM.yyyy', 'de_DE');
    expect(find.text('Nächster Abäppeldienst'), findsOneWidget);
    expect(find.text(fmtDate.format(tomorrow)), findsOneWidget);
    expect(find.text('ca. 16:30 Uhr'), findsOneWidget);

    await tester.tap(find.text('Nächster Abäppeldienst'));
    await tester.pumpAndSettle();

    expect(find.byType(AbaeppeldienstScreen), findsOneWidget);
  });
}
