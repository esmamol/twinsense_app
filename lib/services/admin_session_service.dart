import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class SessionExpiredException implements Exception {
  const SessionExpiredException();
}

class AdminAuthResult {
  final bool ok;
  final String? error;

  const AdminAuthResult({required this.ok, this.error});
}

class AdminSessionService {
  AdminSessionService._();

  static final AdminSessionService instance = AdminSessionService._();

  static const String baseUrl = String.fromEnvironment(
    'TWINSENSE_BACKEND_URL',
    defaultValue: 'https://twinsense-backend.onrender.com',
  );

  static const String thingsBoardUrl =
      'https://eu.thingsboard.cloud/dashboard/78dfd7d0-fbc9-11f1-a296-933b29e09ca6?publicId=9411edf0-fbc8-11f1-a296-933b29e09ca6';

  static const String _kCookieKey = 'twinsense_admin_session_cookie';
  static const String _kEmailKey = 'twinsense_admin_email';
  static const String _kFullNameKey = 'twinsense_admin_full_name';
  static const String _kRoleKey = 'twinsense_admin_role';

  String? _sessionCookie;
  String? _email;
  String? _fullName;
  String _role = 'admin';

  String? get sessionCookie => _sessionCookie;
  String? get email => _email;
  String get fullName =>
      (_fullName != null && _fullName!.isNotEmpty) ? _fullName! : 'Yönetici';
  String get role => _role;
  bool get isSuperAdmin => _role == 'super_admin';
  bool get isLoggedIn => _sessionCookie != null && _sessionCookie!.isNotEmpty;

  String get twin3dUrl => '$baseUrl/3d?embed=1';

  Map<String, String> authHeaders({bool jsonContent = false}) {
    final headers = <String, String>{};
    if (jsonContent) {
      headers['Content-Type'] = 'application/json';
    }
    if (!kIsWeb && _sessionCookie != null && _sessionCookie!.isNotEmpty) {
      headers['Cookie'] = 'session=$_sessionCookie';
    }
    return headers;
  }

  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    _sessionCookie = prefs.getString(_kCookieKey);
    _email = prefs.getString(_kEmailKey);
    _fullName = prefs.getString(_kFullNameKey);
    _role = prefs.getString(_kRoleKey) ?? 'admin';
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    if (_sessionCookie != null) {
      await prefs.setString(_kCookieKey, _sessionCookie!);
    }
    if (_email != null) {
      await prefs.setString(_kEmailKey, _email!);
    }
    if (_fullName != null) {
      await prefs.setString(_kFullNameKey, _fullName!);
    }
    await prefs.setString(_kRoleKey, _role);
  }

  Future<AdminAuthResult> login({
    required String email,
    required String password,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty || password.isEmpty) {
      return const AdminAuthResult(
        ok: false,
        error: 'E-posta ve şifre alanları zorunludur.',
      );
    }

    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/api/auth/login'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': cleanEmail,
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 40));

      Map<String, dynamic> body = {};
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          body = decoded;
        }
      } catch (_) {}

      if (response.statusCode == 200 && body['ok'] == true) {
        final extractedCookie = _extractSessionCookie(
          response.headers['set-cookie'],
        );

        if (!kIsWeb && (extractedCookie == null || extractedCookie.isEmpty)) {
          return const AdminAuthResult(
            ok: false,
            error: 'Sunucudan oturum çerezi alınamadı. Lütfen tekrar deneyin.',
          );
        }

        _sessionCookie = extractedCookie ?? 'web-session';
        _email = cleanEmail;
        _fullName = null;
        _role = 'admin';
        await _persist();

        // Rol ve ad-soyad bilgisini senkronize et (super_admin kontrolü)
        await refreshProfile();

        return const AdminAuthResult(ok: true);
      }

      final errorMsg = (body['error'] as String?)?.trim();
      return AdminAuthResult(
        ok: false,
        error: (errorMsg != null && errorMsg.isNotEmpty)
            ? errorMsg
            : 'Giriş başarısız (HTTP ${response.statusCode}).',
      );
    } catch (_) {
      return const AdminAuthResult(
        ok: false,
        error:
            'Sunucuya bağlanılamadı. Render sunucusu uyanıyor olabilir, lütfen birkaç saniye sonra tekrar deneyin.',
      );
    }
  }

  /// Oturum geçerliyse kullanıcının `super_admin` yetkisini ve adını tespit eder.
  Future<bool> refreshProfile() async {
    if (!isLoggedIn) return false;
    try {
      final res = await http
          .get(
            Uri.parse('$baseUrl/api/admins?t=${DateTime.now().millisecondsSinceEpoch}'),
            headers: authHeaders(),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 401) {
        return false;
      }

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic> && data['ok'] == true) {
          _role = 'super_admin';
          final currentId = data['current_id'];
          final admins = data['admins'];
          if (admins is List) {
            for (final item in admins) {
              if (item is Map && item['id'] == currentId) {
                _fullName = (item['full_name'] ?? '').toString().trim();
                final srvEmail = (item['email'] ?? '').toString().trim();
                if (srvEmail.isNotEmpty) _email = srvEmail;
                break;
              }
            }
          }
          await _persist();
          return true;
        }
      } else if (res.statusCode == 403) {
        // Oturum geçerli ama normal yönetici (admin)
        _role = 'admin';
        await _persist();
        return true;
      }
    } catch (_) {}
    return true;
  }

  Future<void> logout() async {
    try {
      await http
          .post(
            Uri.parse('$baseUrl/api/auth/logout'),
            headers: authHeaders(),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {}

    await clearLocalSession();
  }

  Future<void> clearLocalSession() async {
    _sessionCookie = null;
    _email = null;
    _fullName = null;
    _role = 'admin';
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kCookieKey);
    await prefs.remove(_kEmailKey);
    await prefs.remove(_kFullNameKey);
    await prefs.remove(_kRoleKey);
  }

  Future<void> registerFcmToken(String token) async {
    if (token.trim().isEmpty) return;
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/token'),
            headers: authHeaders(jsonContent: true),
            body: jsonEncode({'token': token.trim()}),
          )
          .timeout(const Duration(seconds: 25));
      if (res.statusCode >= 400) {
        debugPrint('FCM token kayıt hatası (${res.statusCode}): ${res.body}');
      }
    } catch (e) {
      debugPrint('FCM token gönderilemedi: $e');
    }
  }

  Future<Map<String, dynamic>> fetchLive({String roomCode = 'oda_06'}) async {
    final res = await http
        .get(
          Uri.parse(
            '$baseUrl/api/live?room=${Uri.encodeComponent(roomCode)}&t=${DateTime.now().millisecondsSinceEpoch}',
          ),
          headers: authHeaders(),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 401) throw const SessionExpiredException();
    if (res.statusCode == 200) {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) return decoded;
    }
    return {};
  }

  Future<List<Map<String, dynamic>>> fetchHistory({
    String roomCode = 'oda_06',
  }) async {
    final res = await http
        .get(
          Uri.parse(
            '$baseUrl/api/history?room=${Uri.encodeComponent(roomCode)}&t=${DateTime.now().millisecondsSinceEpoch}',
          ),
          headers: authHeaders(),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 401) throw const SessionExpiredException();
    if (res.statusCode == 200) {
      final decoded = jsonDecode(res.body);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    }
    return [];
  }

  Future<List<Map<String, dynamic>>> fetchEvents({String? roomCode}) async {
    final roomQuery = (roomCode != null && roomCode.isNotEmpty)
        ? 'room=${Uri.encodeComponent(roomCode)}&'
        : '';
    final res = await http
        .get(
          Uri.parse(
            '$baseUrl/api/events?${roomQuery}t=${DateTime.now().millisecondsSinceEpoch}',
          ),
          headers: authHeaders(),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 401) throw const SessionExpiredException();
    if (res.statusCode == 200) {
      final decoded = jsonDecode(res.body);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    }
    return [];
  }

  Future<bool> toggleLight(bool turnOn, {String roomCode = 'oda_06'}) async {
    final endpoint = turnOn ? '/api/light/on' : '/api/light/off';
    final res = await http
        .post(
          Uri.parse('$baseUrl$endpoint'),
          headers: authHeaders(jsonContent: true),
          body: jsonEncode({'room_code': roomCode}),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 401) throw const SessionExpiredException();
    if (res.statusCode == 200) {
      final decoded = jsonDecode(res.body);
      return decoded is Map && decoded['status'] == 'ok';
    }
    return false;
  }

  Future<List<Map<String, dynamic>>> fetchRooms() async {
    final res = await http
        .get(
          Uri.parse('$baseUrl/api/rooms?t=${DateTime.now().millisecondsSinceEpoch}'),
          headers: authHeaders(),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 401) throw const SessionExpiredException();
    if (res.statusCode == 200) {
      final decoded = jsonDecode(res.body);
      if (decoded is Map && decoded['ok'] == true && decoded['rooms'] is List) {
        return (decoded['rooms'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    }
    return [];
  }

  Future<Map<String, dynamic>?> fetchRoomEnergy(String roomCode) async {
    final res = await http
        .get(
          Uri.parse(
            '$baseUrl/api/rooms/${Uri.encodeComponent(roomCode)}/energy?t=${DateTime.now().millisecondsSinceEpoch}',
          ),
          headers: authHeaders(),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 401) throw const SessionExpiredException();
    if (res.statusCode == 200) {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic> && decoded['ok'] == true) {
        return decoded;
      }
    }
    return null;
  }

  Future<bool?> fetchBridgeStatus() async {
    final res = await http
        .get(
          Uri.parse('$baseUrl/api/bridge/status?t=${DateTime.now().millisecondsSinceEpoch}'),
          headers: authHeaders(),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 401) throw const SessionExpiredException();
    if (res.statusCode == 200) {
      final decoded = jsonDecode(res.body);
      if (decoded is Map) return decoded['active'] == true;
    }
    return null;
  }

  Future<bool?> toggleBridge(bool active) async {
    final res = await http
        .post(
          Uri.parse('$baseUrl/api/bridge/toggle'),
          headers: authHeaders(jsonContent: true),
          body: jsonEncode({'active': active}),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 401) throw const SessionExpiredException();
    if (res.statusCode == 200) {
      final decoded = jsonDecode(res.body);
      if (decoded is Map && decoded['ok'] == true) {
        return decoded['active'] == true;
      }
    }
    return null;
  }

  Future<Map<String, dynamic>?> fetchCarbonAnalytics(String rangeKey) async {
    final res = await http
        .get(
          Uri.parse(
            '$baseUrl/api/carbon/analytics?range=$rangeKey&source=mock&t=${DateTime.now().millisecondsSinceEpoch}',
          ),
          headers: authHeaders(),
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode == 401) throw const SessionExpiredException();
    if (res.statusCode == 200) {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic> && decoded['ok'] == true) {
        return decoded;
      }
    }
    return null;
  }

  Future<Map<String, dynamic>> fetchAdmins() async {
    final res = await http
        .get(
          Uri.parse('$baseUrl/api/admins?t=${DateTime.now().millisecondsSinceEpoch}'),
          headers: authHeaders(),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 401) throw const SessionExpiredException();
    final decoded = jsonDecode(res.body);
    if (decoded is Map<String, dynamic>) return decoded;
    return {'ok': false, 'error': 'Beklenmeyen yanıt.'};
  }

  Future<Map<String, dynamic>> createAdmin({
    required String fullName,
    required String email,
    required String password,
    required String role,
  }) async {
    final res = await http
        .post(
          Uri.parse('$baseUrl/api/admins'),
          headers: authHeaders(jsonContent: true),
          body: jsonEncode({
            'full_name': fullName.trim(),
            'email': email.trim().toLowerCase(),
            'password': password,
            'role': role,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 401) throw const SessionExpiredException();
    final decoded = jsonDecode(res.body);
    if (decoded is Map<String, dynamic>) return decoded;
    return {'ok': false, 'error': 'Hesap oluşturulamadı.'};
  }

  Future<Map<String, dynamic>> deleteAdmin(int adminId) async {
    final res = await http
        .delete(
          Uri.parse('$baseUrl/api/admins/$adminId'),
          headers: authHeaders(),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 401) throw const SessionExpiredException();
    final decoded = jsonDecode(res.body);
    if (decoded is Map<String, dynamic>) return decoded;
    return {'ok': false, 'error': 'Silme işlemi başarısız.'};
  }

  String? _extractSessionCookie(String? setCookieHeader) {
    if (setCookieHeader == null || setCookieHeader.isEmpty) return null;
    final match = RegExp(r'(?:^|,\s*)session=([^;,\s]+)').firstMatch(
      setCookieHeader,
    );
    return match?.group(1);
  }
}
