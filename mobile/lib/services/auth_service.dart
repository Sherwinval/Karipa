import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'api_service.dart';
import 'api_transport.dart';
import '../config/api_config.dart';

class AuthService extends ChangeNotifier implements ApiSession {
  static const profileSyncInterval = Duration(seconds: 15);

  bool _isAuthenticated = false;
  bool _isGuest = false;
  bool _sessionExpired = false;
  bool _isSyncingProfile = false;
  bool _disposed = false;
  DateTime? _lastProfileSyncAttempt;
  String? _token;
  String? _userId;
  String? _name;
  late final Future<void> initialized;

  bool get isAuthenticated => _isAuthenticated;
  bool get isGuest => _isGuest;
  bool get sessionExpired => _sessionExpired;
  @override
  String? get token => _token;
  String? get userId => _userId;
  String? get name => _name;

  AuthService() {
    initialized = _loadAuthStatus();
    ApiConfig.session = this;
  }

  Future<void> _loadAuthStatus() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('token');
    _userId = prefs.getString('userId');
    _name = prefs.getString('name');
    _isGuest = prefs.getBool('isGuest') ?? false;

    if (_token?.isNotEmpty == true) {
      _isAuthenticated = true;
    } else if (_isGuest && _name == null) {
      _name = 'Guest';
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> _saveAuthStatus() async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      _token == null
          ? prefs.remove('token')
          : prefs.setString('token', _token!),
      _userId == null
          ? prefs.remove('userId')
          : prefs.setString('userId', _userId!),
      _name == null ? prefs.remove('name') : prefs.setString('name', _name!),
      prefs.setBool('isGuest', _isGuest),
    ]);
  }

  @override
  Future<void> expireSession(String rejectedToken) async {
    if (_disposed || _token != rejectedToken) return;
    _sessionExpired = true;
    await _clearSession();
  }

  @override
  Future<void> validateBackend(Uri uri) async {
    await initialized;
    ApiService.clearProfileCache();
    final currentToken = token;
    if (_disposed || currentToken == null || currentToken.isEmpty) return;
    try {
      final response = await http
          .get(uri, headers: ApiTransport.headers(currentToken))
          .timeout(const Duration(seconds: 3));
      if (ApiConfig.isUnauthorized(response) ||
          (response.statusCode == 404 &&
              ApiTransport.responseMessage(response, '') == 'User not found')) {
        await expireSession(currentToken);
      }
    } on IOException {
      // The next authenticated request can still verify the session.
    } on http.ClientException {
      // Preserve the session when the backend cannot be reached.
    } on TimeoutException {
      // A timeout does not establish that the session has expired.
    }
  }

  Future<Map<String, dynamic>?> syncProfileUpdates() async {
    final currentToken = token;
    if (_disposed ||
        _sessionExpired ||
        _isGuest ||
        !_isAuthenticated ||
        currentToken == null ||
        currentToken.isEmpty ||
        _isSyncingProfile) {
      return null;
    }
    final now = DateTime.now();
    final lastAttempt = _lastProfileSyncAttempt;
    if (lastAttempt != null &&
        now.difference(lastAttempt) < profileSyncInterval) {
      return null;
    }
    _isSyncingProfile = true;
    _lastProfileSyncAttempt = now;
    try {
      final profile = await ApiService.refreshProfileIfChanged();
      if (_disposed || token != currentToken) return null;
      final name = profile?['name'];
      if (name is String && name.trim().isNotEmpty && name != _name) {
        _name = name;
        await _saveAuthStatus();
        if (_disposed || token != currentToken) return null;
        notifyListeners();
      }
      return profile;
    } on SessionExpiredException {
      return null;
    } finally {
      _isSyncingProfile = false;
    }
  }

  Future<Map<String, dynamic>> login(String email, String password) async {
    try {
      final response = await ApiConfig.send(
        '/auth/login',
        (uri) => http.post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email, 'password': password}),
        ),
        timeout: const Duration(seconds: 15),
      );

      final dynamic data;
      try {
        data = jsonDecode(response.body);
      } on FormatException {
        return {
          'success': false,
          'message':
              'The login service returned an unexpected response (HTTP ${response.statusCode}). Check that the API URL and backend are available.',
        };
      }

      if (data is! Map) {
        return {
          'success': false,
          'message': 'The login service returned an invalid response.',
        };
      }

      if (response.statusCode == 200 && data['success'] == true) {
        ApiService.clearProfileCache();
        _token = data['token'];
        _userId = data['userId'];
        _name = data['name'];
        _isAuthenticated = true;
        _isGuest = false;
        _sessionExpired = false;
        _lastProfileSyncAttempt = null;
        await _saveAuthStatus();
        notifyListeners();
        return {'success': true};
      }
      return {
        'success': false,
        'message': data['message'],
        'needsVerification': data['needsVerification']
      };
    } on ApiDiscoveryException catch (error) {
      return {'success': false, 'message': error.message};
    } on TimeoutException {
      return {
        'success': false,
        'message':
            'Login timed out. Check your Wi-Fi or tunnel connection and confirm the Karipa backend is running.',
      };
    } catch (e) {
      return {'success': false, 'message': 'Network error occurred'};
    }
  }

  /// Recovery never changes the current session or persists reset credentials.
  Future<Map<String, dynamic>> recoverPassword(
      String operation, Map<String, String> payload) async {
    if (!const {'request', 'resend', 'verify', 'reset'}.contains(operation)) {
      throw ArgumentError.value(operation, 'operation');
    }
    try {
      final response = await ApiConfig.send(
        '/auth/password/$operation',
        (uri) => http.post(uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload)),
      );
      final data = jsonDecode(response.body);
      if (data is! Map<String, dynamic>) throw const FormatException();
      if (response.statusCode == 200 && data['success'] == true) {
        final valid = switch (operation) {
          'request' || 'resend' => data['challengeId'] is String &&
              data['expiresIn'] is num &&
              data['resendAfter'] is num,
          'verify' =>
            data['authorization'] is String && data['expiresIn'] is num,
          _ => true,
        };
        if (!valid) throw const FormatException();
      }
      return {
        ...data,
        if (data['message'] is! String)
          'message':
              'Password recovery is temporarily unavailable. Please try again later.',
        'success': response.statusCode == 200 && data['success'] == true,
      };
    } on ApiDiscoveryException catch (error) {
      return {'success': false, 'message': error.message};
    } on TimeoutException {
      return {
        'success': false,
        'message':
            'The request timed out. Check your connection and try again. If you requested a code, check your inbox before resending.'
      };
    } on FormatException {
      return {
        'success': false,
        'message':
            'Password recovery is temporarily unavailable. Please try again later.'
      };
    } catch (_) {
      return {
        'success': false,
        'message':
            'Could not connect. Check your internet connection and try again.'
      };
    }
  }

  Future<Map<String, dynamic>> register(
    String name,
    String email,
    String password, {
    double? heightCm,
    double? weightKg,
  }) async {
    try {
      final response = await ApiConfig.send(
        '/auth/register',
        (uri) => http.post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'name': name,
            'email': email,
            'password': password,
            if (heightCm != null) 'heightCm': heightCm,
            if (weightKg != null) 'weightKg': weightKg,
          }),
        ),
      );

      final data = jsonDecode(response.body);
      return {
        'success': data['success'],
        'message': data['message'] ?? 'Registration failed'
      };
    } on ApiDiscoveryException catch (error) {
      return {'success': false, 'message': error.message};
    } catch (e) {
      return {'success': false, 'message': 'Network error occurred'};
    }
  }

  Future<Map<String, dynamic>> verifyOtp(String email, String otp) async {
    try {
      final response = await ApiConfig.send(
        '/auth/verify-otp',
        (uri) => http.post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email, 'otp': otp}),
        ),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode == 200 && data['success']) {
        ApiService.clearProfileCache();
        _token = data['token'];
        _userId = data['userId'];
        _name = data['name'];
        _isAuthenticated = true;
        _isGuest = false;
        _sessionExpired = false;
        _lastProfileSyncAttempt = null;
        await _saveAuthStatus();
        notifyListeners();
        return {'success': true};
      }
      return {
        'success': false,
        'message': data['message'] ?? 'Verification failed'
      };
    } on ApiDiscoveryException catch (error) {
      return {'success': false, 'message': error.message};
    } catch (e) {
      return {'success': false, 'message': 'Network error occurred'};
    }
  }

  Future<Map<String, dynamic>> resendOtp(String email) async {
    try {
      final response = await ApiConfig.send(
        '/auth/resend-otp',
        (uri) => http.post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email}),
        ),
      );
      final data = jsonDecode(response.body);
      return {
        'success': data['success'],
        'message': data['message'] ?? 'Failed to resend OTP'
      };
    } on ApiDiscoveryException catch (error) {
      return {'success': false, 'message': error.message};
    } catch (e) {
      return {'success': false, 'message': 'Network error occurred'};
    }
  }

  Future<void> continueAsGuest() async {
    _sessionExpired = false;
    _isGuest = true;
    _isAuthenticated = false;
    _token = null;
    _userId = null;
    _name = 'Guest';
    await _saveAuthStatus();
    notifyListeners();
  }

  Future<void> logout() async {
    _sessionExpired = false;
    await _clearSession();
  }

  Future<void> _clearSession() async {
    ApiService.clearProfileCache();
    _isAuthenticated = false;
    _isGuest = false;
    _token = null;
    _userId = null;
    _name = null;
    await _saveAuthStatus();
    if (!_disposed) notifyListeners();
  }

  Future<void> updateProfileName(String name) async {
    final currentToken = token;
    final profile = await ApiService.updateProfileName(name);
    if (_disposed || token != currentToken) return;
    final savedName = profile['name'];
    if (savedName is! String || savedName.trim().isEmpty) {
      throw Exception('The server returned an invalid profile name');
    }
    _name = savedName;
    await _saveAuthStatus();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (identical(ApiConfig.session, this)) ApiConfig.session = null;
    super.dispose();
  }
}
