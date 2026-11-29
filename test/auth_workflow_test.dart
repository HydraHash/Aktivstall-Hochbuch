//
// Fast local suite (~5 seconds, runs all 16 tests with simulated v2 backend):
// flutter test
//
// Run the E2E happy path against your live/staging PHP backend:
// flutter test test/e2e_happy_path_test.dart --dart-define=E2E_LIVE=true --dart-define=TEST_EMAIL=your@email.de --dart-define=TEST_PASSWORD=yourpassword
//
//
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:aktivstall_app/screens/home_screen.dart';
import 'package:aktivstall_app/screens/login_screen.dart';
import 'package:aktivstall_app/screens/password_reset_confirm_screen.dart';
import 'package:aktivstall_app/screens/password_reset_screen.dart';
import 'package:aktivstall_app/screens/register_screen.dart';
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

  testWidgets('Register workflow sends v2 payload and handles 201 Created', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    Map<String, dynamic>? capturedRegisterBody;
    String? capturedPath;

    ApiService.client = MockClient((http.Request request) async {
      capturedPath = request.url.path;
      if (request.url.path == '/v2/auth/register') {
        expect(request.method, 'POST');
        expect(request.headers['Content-Type'], contains('application/json'));
        capturedRegisterBody = jsonDecode(request.body) as Map<String, dynamic>;

        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'user_registered',
            'message': 'User registered successfully',
            'data': null,
          }),
          201,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('Not found', 404);
    });

    await tester.pumpWidget(_wrapWithApp(const LoginScreen()));
    await tester.pumpAndSettle();

    // Navigate from LoginScreen to RegisterScreen
    await tester.tap(find.text('Registrieren'));
    await tester.pumpAndSettle();
    expect(find.byType(RegisterScreen), findsOneWidget);

    // Fill registration form
    await tester.enterText(find.widgetWithText(TextField, 'Email'), '  neu@example.com  ');
    await tester.enterText(find.widgetWithText(TextField, 'Passwort'), 'SicheresPW123');
    await tester.enterText(find.widgetWithText(TextField, 'Registrierungs-Code'), ' CODE1 ');

    // Submit registration
    await tester.tap(find.widgetWithText(ElevatedButton, 'Registrieren'));
    await tester.pumpAndSettle();

    // Verify request sent to backend
    expect(capturedPath, '/v2/auth/register');
    expect(capturedRegisterBody, {
      'email': 'neu@example.com',
      'password': 'SicheresPW123',
      'code': 'CODE1',
    });

    // Verify RegisterScreen popped back to LoginScreen and showed confirmation
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('Registrierung erfolgreich.'), findsOneWidget);
  });

  testWidgets('Register failure (403 invalid code) displays backend error message', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});

    ApiService.client = MockClient((http.Request request) async {
      return http.Response(
        jsonEncode({
          'success': false,
          'code': 'invalid_registration_code',
          'message': 'Ungültiger Registrierungs-Code.',
          'data': null,
        }),
        403,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(_wrapWithApp(const RegisterScreen()));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'neu@example.com');
    await tester.enterText(find.widgetWithText(TextField, 'Passwort'), 'SicheresPW123');
    await tester.enterText(find.widgetWithText(TextField, 'Registrierungs-Code'), 'FALSCH');

    await tester.tap(find.widgetWithText(ElevatedButton, 'Registrieren'));
    await tester.pumpAndSettle();

    expect(find.byType(RegisterScreen), findsOneWidget);
    expect(find.textContaining('Ungültiger Registrierungs-Code.'), findsOneWidget);
  });

  testWidgets('Login workflow sends v2 payload, stores tokens, and navigates to HomeScreen',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    Map<String, dynamic>? capturedLoginBody;
    final List<String> requestedPaths = [];

    ApiService.client = MockClient((http.Request request) async {
      requestedPaths.add(request.url.path);

      if (request.url.path == '/v2/auth/login') {
        expect(request.method, 'POST');
        expect(request.headers['Content-Type'], contains('application/json'));
        capturedLoginBody = jsonDecode(request.body) as Map<String, dynamic>;

        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'login_success',
            'message': 'Erfolgreich angemeldet.',
            'data': {
              'token': 'jwt-access-token',
              'refresh_token': 'refresh-token-64',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }

      if (request.url.path == '/v2/bookings/my' || request.url.path == '/v2/bookings') {
        expect(request.headers['Authorization'], 'Bearer jwt-access-token');
        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'bookings_loaded',
            'message': 'OK',
            'data': [],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }

      return http.Response('Not found', 404);
    });

    await tester.pumpWidget(_wrapWithApp(const LoginScreen()));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Email'), '  reiter@example.com ');
    await tester.enterText(find.widgetWithText(TextField, 'Passwort'), 'geheim123');

    await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
    await tester.pumpAndSettle();

    expect(capturedLoginBody, {
      'email': 'reiter@example.com',
      'password': 'geheim123',
      'remember': true,
    });

    expect(await ApiService.getToken(), 'jwt-access-token');
    expect(await ApiService.getRefreshToken(), 'refresh-token-64');
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(requestedPaths, containsAll(['/v2/auth/login', '/v2/bookings/my', '/v2/bookings']));
  });

  testWidgets('Login failure displays backend v2 error message and stays on LoginScreen',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});

    ApiService.client = MockClient((http.Request request) async {
      return http.Response(
        jsonEncode({
          'success': false,
          'code': 'invalid_credentials',
          'message': 'E-Mail oder Passwort falsch.',
          'data': null,
        }),
        401,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(_wrapWithApp(const LoginScreen()));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'reiter@example.com');
    await tester.enterText(find.widgetWithText(TextField, 'Passwort'), 'falsch');

    await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('E-Mail oder Passwort falsch.'), findsOneWidget);
    expect(await ApiService.getToken(), isNull);
  });

  testWidgets('Password reset workflow requests 6-digit code and submits /v2/auth/reset',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    Map<String, dynamic>? capturedCheckBody;
    Map<String, dynamic>? capturedResetBody;

    ApiService.client = MockClient((http.Request request) async {
      if (request.url.path == '/v2/auth/check') {
        capturedCheckBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'reset_code_sent',
            'message': 'Falls diese E-Mail-Adresse registriert ist, wurde ein 6-stelliger Sicherheitscode gesendet.',
            'data': null,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path == '/v2/auth/reset') {
        capturedResetBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'password_reset_success',
            'message': 'Password reset successful',
            'data': null,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('Not found', 404);
    });

    await tester.pumpWidget(_wrapWithApp(const PasswordResetScreen()));
    await tester.pumpAndSettle();

    // Step 1: Enter email and request 6-digit security code
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'reiter@example.com');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Sicherheitscode anfordern'));
    await tester.pumpAndSettle();

    expect(capturedCheckBody, {'email': 'reiter@example.com'});
    expect(find.byType(PasswordResetConfirmScreen), findsOneWidget);

    // Step 2: Enter 6-digit code and new password
    await tester.enterText(
      find.widgetWithText(TextField, '6-stelliger Sicherheitscode (aus E-Mail)'),
      '654321',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Neues Passwort'), 'NeuesPasswort99');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Passwort ändern'));
    await tester.pumpAndSettle();

    expect(capturedResetBody, {
      'email': 'reiter@example.com',
      'code': '654321',
      'password': 'NeuesPasswort99',
    });
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  test('Automatic 401 token_expired interceptor refreshes tokens and retries request', () async {
    SharedPreferences.setMockInitialValues({
      'token': 'expired-jwt',
      'refresh_token': 'old-refresh-token',
    });

    int myBookingsCalls = 0;
    Map<String, dynamic>? capturedRefreshBody;

    ApiService.client = MockClient((http.Request request) async {
      if (request.url.path == '/v2/bookings/my') {
        myBookingsCalls++;
        // First attempt with expired token -> 401 token_expired
        if (request.headers['Authorization'] == 'Bearer expired-jwt') {
          return http.Response(
            jsonEncode({
              'success': false,
              'code': 'token_expired',
              'message': 'Sitzung abgelaufen! Bitte neu anmelden.',
              'data': null,
            }),
            401,
            headers: {'content-type': 'application/json'},
          );
        }
        // Retry with rotated token -> 200 OK
        if (request.headers['Authorization'] == 'Bearer fresh-jwt') {
          return http.Response(
            jsonEncode({
              'success': true,
              'code': 'bookings_loaded',
              'message': 'OK',
              'data': [
                {
                  'id': 99,
                  'object_id': 1,
                  'user_id': 7,
                  'start_time': '2026-11-25T10:00:00Z',
                  'end_time': '2026-11-25T11:00:00Z',
                  'name_rider': 'Lisa',
                  'exclusive': 0,
                }
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
      }

      if (request.url.path == '/v2/auth/refresh') {
        capturedRefreshBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'token_refreshed',
            'message': 'OK',
            'data': {
              'token': 'fresh-jwt',
              'refresh_token': 'new-refresh-token',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }

      return http.Response('Not found', 404);
    });

    final bookings = await ApiService.getMyBookings();

    expect(myBookingsCalls, 2);
    expect(capturedRefreshBody, {'refresh_token': 'old-refresh-token'});
    expect(await ApiService.getToken(), 'fresh-jwt');
    expect(await ApiService.getRefreshToken(), 'new-refresh-token');
    expect(bookings.length, 1);
    expect(bookings.first.id, 99);
  });

  test('Logout clears local tokens and notifies /v2/auth/logout', () async {
    SharedPreferences.setMockInitialValues({
      'token': 'active-jwt',
      'refresh_token': 'active-refresh',
    });

    Map<String, dynamic>? capturedLogoutBody;
    String? capturedAuthHeader;

    ApiService.client = MockClient((http.Request request) async {
      if (request.url.path == '/v2/auth/logout') {
        capturedAuthHeader = request.headers['Authorization'];
        capturedLogoutBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'logged_out',
            'message': 'Logged out',
            'data': null,
          }),
          200,
        );
      }
      return http.Response('Not found', 404);
    });

    await ApiService.logout();

    expect(await ApiService.getToken(), isNull);
    expect(await ApiService.getRefreshToken(), isNull);
    expect(capturedAuthHeader, 'Bearer active-jwt');
    expect(capturedLogoutBody, {'refresh_token': 'active-refresh'});
  });
}
