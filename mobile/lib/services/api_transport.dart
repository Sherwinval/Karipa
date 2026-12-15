import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';

class ApiTransport {
  static Future<String?> getToken() async {
    final session = ApiConfig.session;
    if (session != null) return session.token;
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('jwt_token') ?? prefs.getString('token');
    return token == null || token.isEmpty ? null : token;
  }

  static String? accountId(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final claims = jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      return claims is Map ? claims['sub']?.toString() : null;
    } on FormatException {
      return null;
    }
  }

  static Map<String, String> headers(String? token) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  static String responseMessage(http.Response response, String fallback) {
    try {
      final data = jsonDecode(response.body);
      if (data is Map && data['message'] is String) {
        final details = <String>[data['message'] as String];
        if (data['suggestions'] is List) {
          final suggestions = (data['suggestions'] as List)
              .whereType<String>()
              .where((suggestion) => suggestion.trim().isNotEmpty)
              .toList();
          if (suggestions.isNotEmpty) {
            details.add('Suggestions: ${suggestions.join('; ')}');
          }
        }
        if (data['preferencesNotInterpreted'] == true) {
          details.add(
              'Additional notes could not be applied; selected route switches were used.');
        }
        return details.join('\n');
      }
    } on FormatException {
      // Use the status code when the server did not return JSON.
    }
    return '$fallback (HTTP ${response.statusCode})';
  }
}
