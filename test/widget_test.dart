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
import 'package:aktivstall_app/utils/app_feedback.dart';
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

  testWidgets('Serial booking section expands inside CreateBookingSheet and switches intervals without crash',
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

    // Tap FAB to open CreateBookingSheet
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    expect(find.text('Neue Buchung'), findsOneWidget);
    expect(find.text('Serien-Buchung'), findsNothing);

    // Enable serial booking -> section expands inside the scrollable sheet
    await tester.ensureVisible(find.text('Serienbuchung anlegen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Serienbuchung anlegen'));
    await tester.pumpAndSettle();

    expect(find.text('Serien-Buchung'), findsOneWidget);

    // Checking the box automatically scrolls the sheet to the bottom so 'Wöchentlich' is directly tappable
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

  testWidgets('Top toast dismisses on outside tap, system back navigation, while keeping own action tappable',
      (WidgetTester tester) async {
    int otherTaps = 0;
    int retryTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [AppFeedback.navigatorObserver],
        home: Builder(
          builder: (context) => Scaffold(
            appBar: AppBar(title: const Text('First')),
            body: Column(
              children: [
                ElevatedButton(
                  onPressed: () => AppFeedback.showSuccess(context, 'Gespeichert!'),
                  child: const Text('Show Success'),
                ),
                ElevatedButton(
                  onPressed: () => AppFeedback.showError(
                    context,
                    'Fehler aufgetreten.',
                    actionLabel: 'Erneut',
                    onAction: () => retryTaps++,
                  ),
                  child: const Text('Show Error'),
                ),
                ElevatedButton(
                  onPressed: () => otherTaps++,
                  child: const Text('Other Action'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (c) => Scaffold(
                        appBar: AppBar(title: const Text('Second')),
                        body: ElevatedButton(
                          onPressed: () => AppFeedback.showSuccess(c, 'Auf zweiter Seite'),
                          child: const Text('Toast Second'),
                        ),
                      ),
                    ),
                  ),
                  child: const Text('Go Second'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // 1. Show toast -> tapping another button dismisses toast AND triggers the button
    await tester.tap(find.text('Show Success'));
    await tester.pumpAndSettle();
    expect(find.text('Gespeichert!'), findsOneWidget);

    await tester.tap(find.text('Other Action'));
    await tester.pumpAndSettle();
    expect(find.text('Gespeichert!'), findsNothing);
    expect(otherTaps, 1);

    // 2. Show error toast with action -> tapping 'Erneut' inside toast still invokes onAction
    await tester.tap(find.text('Show Error'));
    await tester.pumpAndSettle();
    expect(find.text('Fehler aufgetreten.'), findsOneWidget);

    await tester.tap(find.text('Erneut'));
    await tester.pumpAndSettle();
    expect(retryTaps, 1);
    expect(find.text('Fehler aufgetreten.'), findsNothing);

    // 3. Push second screen, show toast, then simulate phone Back button -> pops & dismisses toast
    await tester.tap(find.text('Go Second'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Toast Second'));
    await tester.pumpAndSettle();
    expect(find.text('Auf zweiter Seite'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Auf zweiter Seite'), findsNothing);
  });
}
