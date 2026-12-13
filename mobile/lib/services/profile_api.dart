import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import 'api_transport.dart';

class ProfileApi {
  static String? _profileEtag;

  static void clearProfileCache() {
    _profileEtag = null;
  }

  static void _rememberProfileVersion(http.Response response) {
    _profileEtag = response.headers['etag'] ?? _profileEtag;
  }

  static Future<Map<String, dynamic>> getProfile() async {
    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) {
      return {'heightCm': null, 'weightKg': null};
    }

    final response = await ApiConfig.send(
      '/auth/profile',
      (uri) => http.get(
        uri,
        headers: ApiTransport.headers(token),
      ),
      timeout: const Duration(seconds: 20),
      token: token,
    );
    if (response.statusCode == 200) _rememberProfileVersion(response);
    if (response.statusCode != 200) {
      throw Exception(ApiTransport.responseMessage(
          response, 'Failed to load profile measurements'));
    }
    final data = jsonDecode(response.body);
    if (data is! Map || data['success'] != true || data['profile'] is! Map) {
      throw Exception('The server returned an invalid profile response');
    }
    return Map<String, dynamic>.from(data['profile'] as Map);
  }

  static Future<Map<String, dynamic>?> refreshProfileIfChanged() async {
    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) return null;

    final response = await ApiConfig.send(
      '/auth/profile',
      (uri) => http.get(uri, headers: {
        ...ApiTransport.headers(token),
        if (_profileEtag != null) 'If-None-Match': _profileEtag!,
      }),
      timeout: const Duration(seconds: 20),
      token: token,
    );
    if (response.statusCode == 304) return null;
    if (response.statusCode != 200) {
      throw Exception(
          ApiTransport.responseMessage(response, 'Failed to refresh profile'));
    }
    _rememberProfileVersion(response);
    final data = jsonDecode(response.body);
    if (data is! Map || data['success'] != true || data['profile'] is! Map) {
      throw Exception('The server returned an invalid profile response');
    }
    return Map<String, dynamic>.from(data['profile'] as Map);
  }

  static Future<Map<String, dynamic>> updateProfile({
    required double? heightCm,
    required double? weightKg,
  }) async {
    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) {
      throw Exception('Sign in to save profile measurements.');
    }

    final response = await ApiConfig.send(
      '/auth/profile',
      (uri) => http.patch(
        uri,
        headers: ApiTransport.headers(token),
        body: jsonEncode({'heightCm': heightCm, 'weightKg': weightKg}),
      ),
      timeout: const Duration(seconds: 20),
      token: token,
    );
    if (response.statusCode == 200) _rememberProfileVersion(response);
    if (response.statusCode != 200) {
      throw Exception(ApiTransport.responseMessage(
          response, 'Failed to save profile measurements'));
    }
    final data = jsonDecode(response.body);
    if (data is! Map || data['success'] != true || data['profile'] is! Map) {
      throw Exception('The server returned an invalid profile response');
    }
    return Map<String, dynamic>.from(data['profile'] as Map);
  }

  static Future<Map<String, dynamic>> updateProfileName(String name) async {
    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) {
      throw Exception('Sign in to save your profile name.');
    }

    final response = await ApiConfig.send(
      '/auth/profile',
      (uri) => http.patch(
        uri,
        headers: ApiTransport.headers(token),
        body: jsonEncode({'name': name}),
      ),
      timeout: const Duration(seconds: 20),
      token: token,
    );
    if (response.statusCode == 200) _rememberProfileVersion(response);
    if (response.statusCode != 200) {
      throw Exception(ApiTransport.responseMessage(
          response, 'Failed to save profile name'));
    }
    final data = jsonDecode(response.body);
    if (data is! Map || data['success'] != true || data['profile'] is! Map) {
      throw Exception('The server returned an invalid profile response');
    }
    return Map<String, dynamic>.from(data['profile'] as Map);
  }

  static Future<Map<String, dynamic>> updateProfilePhoto(
    String photoData,
  ) async {
    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) {
      throw Exception('Sign in to save your profile photo.');
    }

    final response = await ApiConfig.send(
      '/auth/profile',
      (uri) => http.patch(
        uri,
        headers: ApiTransport.headers(token),
        body: jsonEncode({'photoData': photoData}),
      ),
      timeout: const Duration(seconds: 30),
      token: token,
    );
    if (response.statusCode == 200) _rememberProfileVersion(response);
    if (response.statusCode != 200) {
      throw Exception(ApiTransport.responseMessage(
          response, 'Failed to save profile photo'));
    }
    final data = jsonDecode(response.body);
    if (data is! Map || data['success'] != true || data['profile'] is! Map) {
      throw Exception('The server returned an invalid profile response');
    }
    return Map<String, dynamic>.from(data['profile'] as Map);
  }
}
