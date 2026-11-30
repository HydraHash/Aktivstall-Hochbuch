import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../models/booking.dart';
import '../models/duty.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AuthException implements Exception {
  final String message;
  AuthException([this.message = 'Sitzung abgelaufen. Bitte erneut anmelden.']);

  @override
  String toString() => message;
}

class ApiException implements Exception {
  final String message;
  final String? code;
  final int? statusCode;
  ApiException(this.message, {this.code, this.statusCode});

  @override
  String toString() => message;
}

class ApiService {
  static const String baseUrl = 'https://app.aktivstall-hochbuch.de/v2';
  static http.Client client = http.Client();

  static Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('token');
  }

  static Future<String?> getRefreshToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('refresh_token');
  }

  static Future<void> _saveTokens({required String token, String? refreshToken}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('token', token);
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await prefs.setString('refresh_token', refreshToken);
    }
  }

  static Future<void> _clearLocalTokens() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
    await prefs.remove('refresh_token');
    await prefs.remove('duty_display_name');
  }

  /// Extracts `data` from the v2 response envelope `{"success", "code", "message", "data"}`
  /// while remaining backwards-compatible if a raw list or map is returned.
  static dynamic _unwrapData(String body) {
    final decoded = json.decode(body);
    if (decoded is Map<String, dynamic> && decoded.containsKey('data')) {
      return decoded['data'];
    }
    return decoded;
  }

  /// Extracts the user-facing `message` (or `error`) from a v2 error response.
  static String _extractErrorMessage(String body, String fallback) {
    try {
      final decoded = json.decode(body);
      if (decoded is Map<String, dynamic>) {
        final msg = decoded['message'] ?? decoded['error'];
        if (msg is String && msg.trim().isNotEmpty) {
          return msg.trim();
        }
      }
    } catch (_) {}
    return fallback;
  }

  static String? _extractErrorCode(String body) {
    try {
      final decoded = json.decode(body);
      if (decoded is Map<String, dynamic> && decoded['code'] is String) {
        return decoded['code'] as String;
      }
    } catch (_) {}
    return null;
  }

  static ApiException _buildApiException(http.Response res, String fallback) {
    return ApiException(
      _extractErrorMessage(res.body, fallback),
      code: _extractErrorCode(res.body),
      statusCode: res.statusCode,
    );
  }

  /// Attempts to rotate the access & refresh tokens using `POST /v2/auth/refresh`.
  static Future<String?> refreshAccessToken() async {
    final refreshToken = await getRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) {
      return null;
    }

    try {
      final uri = Uri.parse('$baseUrl/auth/refresh');
      final res = await client.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'refresh_token': refreshToken}),
      );

      if (res.statusCode == 200) {
        final data = _unwrapData(res.body);
        if (data is Map<String, dynamic>) {
          final newToken = data['token'] as String?;
          final newRefresh = data['refresh_token'] as String?;
          if (newToken != null && newToken.isNotEmpty) {
            await _saveTokens(token: newToken, refreshToken: newRefresh);
            return newToken;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  /// Sends an authenticated HTTP request, automatically retrying once on a stale
  /// keep-alive socket (`ClientException`) for idempotent requests and refreshing once on 401.
  static Future<http.Response> _sendAuthorized(
    Future<http.Response> Function(String authHeader) requestFn, {
    bool retryOnConnectionClosed = false,
  }) async {
    String? token = await getToken();
    if (token == null || token.isEmpty) {
      await _clearLocalTokens();
      throw AuthException('Kein Authentifizierungs-Token vorhanden.');
    }

    String formatBearer(String t) => t.startsWith('Bearer ') ? t : 'Bearer $t';

    Future<http.Response> executeWithRetry(String authHeader) async {
      try {
        return await requestFn(authHeader);
      } on http.ClientException {
        if (!retryOnConnectionClosed) rethrow;
        return await requestFn(authHeader);
      } on HttpException {
        if (!retryOnConnectionClosed) rethrow;
        return await requestFn(authHeader);
      }
    }

    http.Response res = await executeWithRetry(formatBearer(token));
    if (res.statusCode == 401) {
      final refreshedToken = await refreshAccessToken();
      if (refreshedToken != null) {
        res = await executeWithRetry(formatBearer(refreshedToken));
      }
      if (res.statusCode == 401) {
        await _clearLocalTokens();
        throw AuthException(_extractErrorMessage(res.body, 'Sitzung abgelaufen! Bitte neu anmelden.'));
      }
    }
    return res;
  }

  // GET bookings for a given iso year/week and objectId
  static Future<List<Booking>> getBookingsForWeek({
    required int year,
    required int week,
    required int objectId,
    int weeks = 1,
  }) async {
    final uri = Uri.parse('$baseUrl/bookings?year=$year&week=$week&weeks=$weeks&object_id=$objectId');
    final res = await _sendAuthorized(
      (auth) => client.get(uri, headers: {'Authorization': auth}),
      retryOnConnectionClosed: true,
    );

    if (res.statusCode == 200) {
      final data = _unwrapData(res.body);
      final List raw = data is List ? data : <dynamic>[];
      return raw.map<Booking>((e) => Booking.fromJson(e as Map<String, dynamic>)).toList();
    } else {
      throw _buildApiException(res, 'Buchungen konnten nicht geladen werden.');
    }
  }

  // POST create single or serial bookings via /bookings/bulk
  static Future<List<Booking>> createBooking({
    required int objectId,
    required List<DateTime> startUtcs,
    required List<DateTime> endUtcs,
    bool exclusive = false,
    String? details,
    String? nameRider,
    String? nameHorse,
    String? descUsage,
  }) async {
    if (startUtcs.length != endUtcs.length) {
      throw ApiException('Start- und Endzeiten stimmen nicht überein.');
    }

    final slots = <Map<String, String>>[];
    for (int i = 0; i < startUtcs.length; i++) {
      slots.add({
        'start_time': startUtcs[i].toIso8601String(),
        'end_time': endUtcs[i].toIso8601String(),
      });
    }

    final payload = {
      'object_id': objectId,
      'slots': slots,
      'exclusive': exclusive ? 1 : 0,
      'details': details ?? '',
      'name_rider': nameRider ?? '',
      'name_horse': nameHorse ?? '',
      'desc_usage': descUsage ?? '',
    };

    final uri = Uri.parse('$baseUrl/bookings/bulk');
    final res = await _sendAuthorized(
      (auth) => client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'Authorization': auth},
        body: json.encode(payload),
      ),
    );

    if (res.statusCode == 200 || res.statusCode == 201) {
      final data = _unwrapData(res.body);
      final List raw = data is List ? data : <dynamic>[];
      return raw.map<Booking>((e) => Booking.fromJson(e as Map<String, dynamic>)).toList();
    } else {
      throw _buildApiException(res, 'Buchung konnte nicht erstellt werden.');
    }
  }

  // POST feedback route with image support
  static Future<bool> postFeedback({
    required String os,
    required String message,
    File? imageFile,
  }) async {
    final uri = Uri.parse('$baseUrl/feedback/image');
    String? token = await getToken();

    Future<http.StreamedResponse> sendMultipart(String? bearerToken) async {
      final request = http.MultipartRequest('POST', uri);
      if (bearerToken != null && bearerToken.isNotEmpty) {
        request.headers['Authorization'] =
            bearerToken.startsWith('Bearer ') ? bearerToken : 'Bearer $bearerToken';
      }
      request.fields['os'] = os;
      request.fields['message'] = message;

      if (imageFile != null) {
        final fileStream = await http.MultipartFile.fromPath('image', imageFile.path);
        request.files.add(fileStream);
      }
      return client.send(request);
    }

    var response = await sendMultipart(token);
    if (response.statusCode == 401) {
      final newToken = await refreshAccessToken();
      if (newToken != null) {
        response = await sendMultipart(newToken);
      }
      if (response.statusCode == 401) {
        await _clearLocalTokens();
        throw AuthException('Sitzung abgelaufen. Bitte erneut anmelden.');
      }
    }

    if (response.statusCode == 200 || response.statusCode == 201) {
      return true;
    }

    final body = await response.stream.bytesToString();
    throw ApiException(
      _extractErrorMessage(body, 'Feedback konnte nicht gesendet werden.'),
      code: _extractErrorCode(body),
      statusCode: response.statusCode,
    );
  }

  // POST login information
  static Future<String> login(String email, String password, {bool remember = true}) async {
    final uri = Uri.parse('$baseUrl/auth/login');
    final res = await client.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email.trim(),
        'password': password,
        'remember': remember,
      }),
    );

    if (res.statusCode == 200) {
      final data = _unwrapData(res.body);
      String? token;
      String? refreshToken;

      if (data is Map<String, dynamic>) {
        token = data['token'] as String?;
        refreshToken = data['refresh_token'] as String?;
      }

      if (token == null || token.isEmpty) {
        throw ApiException('Vom Server wurde kein gültiges Token zurückgegeben.');
      }

      await _saveTokens(token: token, refreshToken: refreshToken);
      return token;
    } else {
      throw _buildApiException(
        res,
        'E-Mail oder Passwort falsch.',
      );
    }
  }

  // POST require new password (sends 6-digit security code via email)
  static Future<String> requestPasswordReset(String email) async {
    final uri = Uri.parse('$baseUrl/auth/check');
    final res = await client.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email.trim()}),
    );

    if (res.statusCode == 200) {
      return _extractErrorMessage(
        res.body,
        'Falls diese E-Mail registriert ist, wurde ein 6-stelliger Code gesendet.',
      );
    } else {
      throw _buildApiException(
        res,
        'E-Mail-Adresse ungültig.',
      );
    }
  }

  // POST new password confirm request with 6-digit code
  static Future<void> confirmPasswordReset(String email, String code, String newPassword) async {
    final uri = Uri.parse('$baseUrl/auth/reset');
    final res = await client.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email.trim(),
        'code': code.trim(),
        'password': newPassword,
      }),
    );

    if (res.statusCode != 200) {
      throw _buildApiException(
        res,
        'Code, E-Mail oder Passwort ungültig.',
      );
    }
  }

  // POST register of new user (v2 returns 201 Created)
  static Future<void> register(String email, String password, String code) async {
    final uri = Uri.parse('$baseUrl/auth/register');
    final res = await client.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email.trim(),
        'password': password,
        'code': code.trim(),
      }),
    );

    if (res.statusCode != 200 && res.statusCode != 201) {
      throw _buildApiException(
        res,
        'Registrierung fehlgeschlagen.',
      );
    }
  }

  // GET all bookings for current user
  static Future<List<Booking>> getMyBookings() async {
    final uri = Uri.parse('$baseUrl/bookings/my');
    final res = await _sendAuthorized(
      (auth) => client.get(uri, headers: {'Authorization': auth}),
      retryOnConnectionClosed: true,
    );

    if (res.statusCode == 200) {
      final data = _unwrapData(res.body);
      final List raw = data is List ? data : <dynamic>[];
      return raw.map<Booking>((e) => Booking.fromJson(e as Map<String, dynamic>)).toList();
    } else {
      throw _buildApiException(
        res,
        'Buchungen konnten nicht geladen werden.',
      );
    }
  }

  // PUT Update existing booking
  static Future<bool> updateBooking({
    required int bookingId,
    required int objectId,
    required DateTime startUtc,
    required DateTime endUtc,
    bool exclusive = false,
    String? details,
    String? nameRider,
    String? nameHorse,
    String? descUsage,
  }) async {
    final payload = {
      'object_id': objectId,
      'start_time': startUtc.toIso8601String(),
      'end_time': endUtc.toIso8601String(),
      'exclusive': exclusive ? 1 : 0,
      'details': details ?? '',
      'name_rider': nameRider ?? '',
      'name_horse': nameHorse ?? '',
      'desc_usage': descUsage ?? '',
    };

    final uri = Uri.parse('$baseUrl/bookings/update/$bookingId');
    final res = await _sendAuthorized(
      (auth) => client.put(
        uri,
        headers: {'Content-Type': 'application/json', 'Authorization': auth},
        body: json.encode(payload),
      ),
    );

    if (res.statusCode == 200) {
      return true;
    } else {
      throw _buildApiException(
        res,
        'Änderungen konnten nicht gespeichert werden.',
      );
    }
  }

  // DELETE a booking by ID
  static Future<void> deleteBooking(int id) async {
    final uri = Uri.parse('$baseUrl/bookings/delete/$id');
    final res = await _sendAuthorized(
      (auth) => client.delete(uri, headers: {'Authorization': auth}),
    );

    if (res.statusCode == 200 || res.statusCode == 204) {
      return;
    } else {
      throw _buildApiException(
        res,
        'Buchung konnte nicht gelöscht werden.',
      );
    }
  }

  // GET all Abäppeldienst duties for a given month (YYYY-MM) + last used name for current user
  static Future<({List<Duty> duties, String? lastUsedName})> getDutiesForMonth({
    required int year,
    required int month,
  }) async {
    final monthStr = '$year-${month.toString().padLeft(2, '0')}';
    final uri = Uri.parse('$baseUrl/duties?month=$monthStr');
    final res = await _sendAuthorized(
      (auth) => client.get(uri, headers: {'Authorization': auth}),
      retryOnConnectionClosed: true,
    );

    if (res.statusCode == 200) {
      final data = _unwrapData(res.body);
      List rawDuties = <dynamic>[];
      String? lastUsedName;

      if (data is Map<String, dynamic>) {
        if (data['duties'] is List) {
          rawDuties = data['duties'] as List;
        }
        final rawName = data['last_used_name'];
        if (rawName is String && rawName.trim().isNotEmpty) {
          lastUsedName = rawName.trim();
        }
      } else if (data is List) {
        rawDuties = data;
      }

      final duties = rawDuties
          .map<Duty>((e) => Duty.fromJson(e as Map<String, dynamic>))
          .toList();
      return (duties: duties, lastUsedName: lastUsedName);
    } else {
      throw _buildApiException(res, 'Abäppeldienst konnte nicht geladen werden.');
    }
  }

  // POST claim a single exclusive day for Abäppeldienst
  static Future<Duty> claimDuty({
    required DateTime date,
    required String name,
    required String estimatedTime,
    String? initials,
  }) async {
    final dateStr =
        '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final trimmedName = name.trim();
    final resolvedInitials = (initials != null && initials.trim().isNotEmpty)
        ? initials.trim().toUpperCase()
        : computeDutyInitials(trimmedName);
    final normalizedTime = normalizeDutyTime(estimatedTime) ?? estimatedTime.trim();

    final uri = Uri.parse('$baseUrl/duties');
    final res = await _sendAuthorized(
      (auth) => client.post(
        uri,
        headers: {'Content-Type': 'application/json', 'Authorization': auth},
        body: jsonEncode({
          'duty_date': dateStr,
          'name': trimmedName,
          'initials': resolvedInitials,
          'estimated_time': normalizedTime,
        }),
      ),
    );

    if (res.statusCode == 200 || res.statusCode == 201) {
      final data = _unwrapData(res.body);
      if (data is Map<String, dynamic>) {
        final parsed = Duty.fromJson(data);
        if (parsed.estimatedTime == null && normalizedTime.isNotEmpty) {
          return Duty(
            id: parsed.id,
            dutyDate: parsed.dutyDate,
            userId: parsed.userId,
            name: parsed.name,
            initials: parsed.initials,
            isOwn: parsed.isOwn,
            estimatedTime: normalizedTime,
          );
        }
        return parsed;
      }
      throw ApiException('Ungültige Serverantwort beim Speichern des Dienstes.');
    } else {
      throw _buildApiException(res, 'Dienst konnte nicht übernommen werden.');
    }
  }

  // DELETE release own claimed Abäppeldienst by ID
  static Future<void> deleteDuty(int id) async {
    final uri = Uri.parse('$baseUrl/duties/delete/$id');
    final res = await _sendAuthorized(
      (auth) => client.delete(uri, headers: {'Authorization': auth}),
    );

    if (res.statusCode == 200 || res.statusCode == 204) {
      return;
    } else {
      throw _buildApiException(res, 'Dienst konnte nicht abgegeben werden.');
    }
  }

  // LOGOUT from app and revoke server refresh token
  static Future<void> logout() async {
    final token = await getToken();
    final refreshToken = await getRefreshToken();
    await _clearLocalTokens();

    if (token != null || refreshToken != null) {
      try {
        final uri = Uri.parse('$baseUrl/auth/logout');
        final headers = <String, String>{'Content-Type': 'application/json'};
        if (token != null && token.isNotEmpty) {
          headers['Authorization'] = token.startsWith('Bearer ') ? token : 'Bearer $token';
        }
        await client.post(
          uri,
          headers: headers,
          body: refreshToken != null ? jsonEncode({'refresh_token': refreshToken}) : jsonEncode({}),
        );
      } catch (_) {}
    }
  }
}
