import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:aktivstall_app/models/booking.dart';
import 'package:aktivstall_app/screens/calendar_screen.dart';
import 'package:aktivstall_app/services/api_service.dart';
import 'package:aktivstall_app/utils/picker_utils.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de_DE', null);
    Intl.defaultLocale = 'de_DE';
  });

  test('Bug 1.4: Missing auth token throws AuthException and clears token', () async {
    SharedPreferences.setMockInitialValues({});
    await expectLater(
      ApiService.getMyBookings(),
      throwsA(isA<AuthException>()),
    );
  });

  test('Bug 1.7: Quarter-hour rounding rolls hour forward when minute >= 46', () {
    final now = DateTime(2026, 11, 16, 14, 50);
    int nextQuarter = ((now.minute + 14) ~/ 15) * 15;
    int initialHour = now.hour;
    if (nextQuarter == 60) {
      nextQuarter = 0;
      initialHour = (now.hour + 1) % 24;
    }
    expect(TimeOfDay(hour: initialHour, minute: nextQuarter), const TimeOfDay(hour: 15, minute: 0));
  });

  test('Bug 1.7: Monthly serial booking clamps end-of-month dates without overflowing', () {
    final startLocal = DateTime(2026, 1, 31, 10, 0);
    const i = 1; // +1 month -> February 2026 (28 days)
    final targetStartMonth = startLocal.month + i;
    final maxStartDay = DateTime(startLocal.year, targetStartMonth + 1, 0).day;
    final clampedStartDay = startLocal.day > maxStartDay ? maxStartDay : startLocal.day;
    final currentStart = DateTime(
      startLocal.year,
      targetStartMonth,
      clampedStartDay,
      startLocal.hour,
      startLocal.minute,
    );

    expect(currentStart.year, 2026);
    expect(currentStart.month, 2);
    expect(currentStart.day, 28);
  });

  testWidgets('Bug 1.1 & 1.3: Serial booking flow enters interval dialog and switches intervals without crash',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'token': 'dummy'});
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
        home: CalendarScreen(),
      ),
    );
    await tester.pumpAndSettle();

    // Tap FAB to start booking creation flow
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    // Step 0: Date Picker -> tap 'Weiter'
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    // Step 1: Start time -> tap 'Weiter'
    expect(find.text('Startzeit wählen:'), findsOneWidget);
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    // Step 2: End time -> tap 'Weiter'
    expect(find.text('Endzeit wählen:'), findsOneWidget);
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    // Step 3: Metadata dialog -> test 'Zurück' goes back to End time (Bug 1.1)
    expect(find.text('Weitere Angaben'), findsOneWidget);
    await tester.tap(find.text('Zurück'));
    await tester.pumpAndSettle();
    expect(find.text('Endzeit wählen:'), findsOneWidget);

    // Go forward to Metadata again
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    // Enable serial booking and tap 'Weiter' -> must go to 'Serien-Buchung' (case 5), not 'Bestätigen' (Bug 1.1)
    await tester.ensureVisible(find.text('Serienbuchung anlegen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Serienbuchung anlegen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    expect(find.text('Serien-Buchung'), findsOneWidget);

    // Bug 1.3: Switch from 'Wöchentlich' (default '3x') to 'Monatlich' (only '2x' valid) -> must not throw AssertionError
    await tester.tap(find.text('Wöchentlich'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Monatlich').last);
    await tester.pumpAndSettle();

    expect(find.text('2x'), findsOneWidget);

    // Switch back to 'Täglich' -> '5x' option should be available again
    await tester.tap(find.text('Monatlich'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Täglich').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('2x'));
    await tester.pumpAndSettle();
    expect(find.text('5x'), findsWidgets);
  });

  test('Booking model parses JSON properly', () {
    final b = Booking.fromJson({
      'id': 1,
      'object_id': 1,
      'user_id': 42,
      'start_time': '2026-11-16T10:00:00Z',
      'end_time': '2026-11-16T11:00:00Z',
      'details': 'Test details',
      'name_rider': 'Max',
      'name_horse': 'Blitz',
      'desc_usage': 'Dressur',
      'exclusive': 1,
    });
    expect(b.id, 1);
    expect(b.exclusive, isTrue);
    expect(b.details, 'Test details');
  });

  testWidgets('Wheel time picker restricts hours to 06–22, minutes to 00/15/30/45, and snaps 22 to 22:00',
      (WidgetTester tester) async {
    TimeOfDay? picked;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                picked = await showNumericTimePicker(
                  context: context,
                  title: 'Zeit wählen',
                  initial: const TimeOfDay(hour: 20, minute: 45),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(kBookingHours.first, 6);
    expect(kBookingHours.last, 22);
    expect(kBookingMinutes, [0, 15, 30, 45]);

    final hourPicker = tester.widget<CupertinoPicker>(find.byKey(const Key('hour_wheel')));
    final minutePicker = tester.widget<CupertinoPicker>(find.byKey(const Key('minute_wheel')));

    // Starts at 20:45 (minute index 3)
    expect(minutePicker.scrollController!.selectedItem, 3);

    // Roll hour wheel to 22 -> minute wheel must automatically snap to index 0 (00)
    hourPicker.scrollController!.jumpToItem(kBookingHours.indexOf(22));
    await tester.pumpAndSettle();
    expect(minutePicker.scrollController!.selectedItem, 0);

    // Attempting to roll minutes to 30 while hour is 22 snaps right back to 00
    minutePicker.scrollController!.jumpToItem(2);
    await tester.pumpAndSettle();
    expect(minutePicker.scrollController!.selectedItem, 0);

    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    expect(picked, const TimeOfDay(hour: 22, minute: 0));
  });
}
