import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import '../models/route_model.dart';
import '../models/activity_model.dart';
import 'api_transport.dart';
import 'profile_api.dart';

class AuthenticationRequiredException extends SessionExpiredException {
  const AuthenticationRequiredException();

  @override
  String toString() => 'Please sign in again to view the leaderboard.';
}

class ApiService {
  /// Successful server-side saves/deletes invalidate weekly leaderboard data.
  static final activityRevision = ValueNotifier<int>(0);
  static const _localActivitiesKey = 'guestActivities';

  static String get baseUrl => ApiConfig.baseUrl;

  static Future<List<ActivityModel>> _getLocalActivities() async {
    final prefs = await SharedPreferences.getInstance();
    final activities = prefs.getStringList(_localActivitiesKey) ?? [];
    return activities
        .map((activity) => ActivityModel.fromJson(
            jsonDecode(activity) as Map<String, dynamic>))
        .toList()
      ..sort((a, b) => b.completedAt.compareTo(a.completedAt));
  }

  /// Generate routes from the routing service and return distance-first rankings.
  static Future<List<PathRoute>> generateRoutes({
    required String activity,
    required double targetDistanceKm,
    required Map<String, dynamic> preferences,
    required double latitude,
    required double longitude,
    String? additionalNotes,
  }) async {
    final token = await ApiTransport.getToken();
    final headers = ApiTransport.headers(token);
    late final http.Response response;
    try {
      response = await ApiConfig.send(
        '/routes/generate',
        (uri) => http.post(
          uri,
          headers: headers,
          body: jsonEncode({
            'activity': activity.toLowerCase(),
            'targetDistanceKm': targetDistanceKm,
            'preferences': preferences,
            if (additionalNotes != null && additionalNotes.trim().isNotEmpty)
              'additionalNotes': additionalNotes.trim(),
            'startLocation': {
              'latitude': latitude,
              'longitude': longitude,
            },
          }),
        ),
        timeout: const Duration(seconds: 20),
        token: token,
      );
    } on http.ClientException {
      throw Exception(
          'Unable to connect to the route service. Check your internet connection and retry.');
    } on SocketException {
      throw Exception(
          'Unable to connect to the route service. Check your internet connection and retry.');
    } on TimeoutException {
      throw Exception(
          'The route service took too long to respond. Please retry.');
    }

    if (response.statusCode == 200) {
      try {
        final data = jsonDecode(response.body);
        if (data is Map && data['success'] == true && data['routes'] is List) {
          final meta = data['meta'] is Map
              ? Map<String, dynamic>.from(data['meta'] as Map)
              : <String, dynamic>{};
          final unsupportedPreferences = meta['unsupportedPreferences'] is List
              ? (meta['unsupportedPreferences'] as List)
                  .whereType<String>()
                  .toList()
              : <String>[];
          final preferenceNotices = <String>[];
          if (additionalNotes != null &&
              additionalNotes.trim().isNotEmpty &&
              meta['notesInterpreted'] != true &&
              meta['rankingSource'] != 'groq') {
            preferenceNotices.add(
                'Additional notes could not be interpreted; selected route switches were used.');
          }
          if (unsupportedPreferences.isNotEmpty) {
            preferenceNotices.add(
                'These requests could not be verified from available routing data: ${unsupportedPreferences.join(', ')}.');
          }
          final preferenceNotice =
              preferenceNotices.isEmpty ? null : preferenceNotices.join(' ');
          return (data['routes'] as List)
              .map((r) => PathRoute.fromJson({
                    ...Map<String, dynamic>.from(r as Map),
                    'maximumDistanceDeviationKm':
                        meta['maximumDistanceDeviationKm'],
                    'closeCandidateAvailable': meta['closeCandidateAvailable'],
                    'overallInsight': r['overallInsight'] ??
                        meta['overallInsight'] ??
                        r['comparisonInsight'] ??
                        meta['comparisonInsight'],
                    'rankingSource':
                        r['rankingSource'] ?? meta['rankingSource'],
                    'preferenceNotice': preferenceNotice,
                  }))
              .toList();
        }
      } on FormatException {
        throw Exception(
            'The route service returned an unreadable response. Please retry.');
      }
      throw Exception(
          'The route service returned an invalid response. Please retry.');
    }

    throw Exception(
        ApiTransport.responseMessage(response, 'Failed to generate routes'));
  }

  static void clearProfileCache() => ProfileApi.clearProfileCache();

  static Future<Map<String, dynamic>> getProfile() => ProfileApi.getProfile();

  static Future<Map<String, dynamic>?> refreshProfileIfChanged() =>
      ProfileApi.refreshProfileIfChanged();

  static Future<Map<String, dynamic>> updateProfile({
    required double? heightCm,
    required double? weightKg,
  }) =>
      ProfileApi.updateProfile(heightCm: heightCm, weightKg: weightKg);

  static Future<Map<String, dynamic>> updateProfileName(String name) =>
      ProfileApi.updateProfileName(name);

  static Future<Map<String, dynamic>> updateProfilePhoto(String photoData) =>
      ProfileApi.updateProfilePhoto(photoData);

  /// Save route to backend
  static Future<bool> saveRoute(PathRoute route) async {
    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) return false;

    final headers = ApiTransport.headers(token);
    final response = await ApiConfig.send(
      '/routes',
      (uri) => http.post(
        uri,
        headers: headers,
        body: jsonEncode({
          'activityType': route.activityType,
          'distanceKm': route.distanceKm,
          'durationSeconds': route.durationSeconds,
          'score': route.score,
        }),
      ),
      timeout: const Duration(seconds: 30),
      token: token,
    );
    return response.statusCode == 201;
  }

  /// Get user's saved activities
  static Future<List<ActivityModel>> getActivities() async {
    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) return _getLocalActivities();

    final headers = ApiTransport.headers(token);
    final response = await ApiConfig.send(
      '/activities',
      (uri) => http.get(uri, headers: headers),
      token: token,
    );

    if (response.statusCode != 200) {
      throw Exception(ApiTransport.responseMessage(
          response, 'Failed to load activity history'));
    }

    final data = jsonDecode(response.body);
    if (data is Map && data['success'] == true && data['activities'] is List) {
      return (data['activities'] as List)
          .map((a) => ActivityModel.fromJson(a as Map<String, dynamic>))
          .toList();
    }
    throw Exception('The server returned an invalid activity history response');
  }

  static Future<Map<String, dynamic>> getWeeklyLeaderboard(
      {String? activityType}) async {
    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) {
      throw const AuthenticationRequiredException();
    }

    final response = await ApiConfig.send(
      '/activities/leaderboard/weekly',
      (uri) => http.get(
        activityType == null
            ? uri
            : uri.replace(queryParameters: {'activityType': activityType}),
        headers: ApiTransport.headers(token),
      ),
      timeout: const Duration(seconds: 20),
      token: token,
    );
    if (response.statusCode != 200) {
      throw Exception(
          ApiTransport.responseMessage(response, 'Failed to load leaderboard'));
    }

    final data = jsonDecode(response.body);
    if (data is! Map || data['success'] != true || data['entries'] is! List) {
      throw Exception('The server returned an invalid leaderboard response');
    }
    return Map<String, dynamic>.from(data);
  }

  /// Get single activity by ID
  static Future<ActivityModel?> getActivity(String id) async {
    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) return null;

    final headers = ApiTransport.headers(token);
    final response = await ApiConfig.send(
      '/activities/$id',
      (uri) => http.get(uri, headers: headers),
      token: token,
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['activity'] != null) {
        return ActivityModel.fromJson(data['activity'] as Map<String, dynamic>);
      }
    }
    return null;
  }

  /// Delete activity by ID
  static Future<bool> deleteActivity(String id) async {
    if (id.startsWith('local-')) {
      final prefs = await SharedPreferences.getInstance();
      final activities = prefs.getStringList(_localActivitiesKey) ?? [];
      activities.removeWhere((activity) {
        final data = jsonDecode(activity) as Map<String, dynamic>;
        return data['id'] == id;
      });
      await prefs.setStringList(_localActivitiesKey, activities);
      return true;
    }

    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) return false;

    final headers = ApiTransport.headers(token);
    final response = await ApiConfig.send(
      '/activities/$id',
      (uri) => http.delete(uri, headers: headers),
      token: token,
    );
    if (response.statusCode == 200) {
      activityRevision.value++;
      return true;
    }
    return false;
  }

  /// Record completed activity
  static Future<Map<String, dynamic>> saveActivity({
    required String activityType,
    String recordingMode = 'plan_route',
    required double distanceMeters,
    required int durationSeconds,
    int? totalElapsedSeconds,
    double? targetDistanceMeters,
    Map<String, dynamic>? routeData,
    double? averagePaceSecondsPerKm,
    double? averageSpeedKmh,
    double? calories,
    String? calorieMetCode,
    double? calorieMetValue,
    double? calorieWeightKg,
    double? calorieDurationMinutes,
    String? calorieMethodVersion,
    required String idempotencyKey,
    required DateTime startedAt,
    required DateTime completedAt,
    List<Map<String, dynamic>>? gpsData,
  }) async {
    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) {
      final prefs = await SharedPreferences.getInstance();
      final activities = prefs.getStringList(_localActivitiesKey) ?? [];
      final localId = 'local-$idempotencyKey';
      if (activities.any((activity) =>
          (jsonDecode(activity) as Map<String, dynamic>)['id'] == localId)) {
        return {'success': true, 'localOnly': true};
      }
      final localActivity = <String, dynamic>{
        'id': localId,
        'userId': '',
        'activityType': activityType.toLowerCase(),
        'recordingMode': recordingMode,
        'distanceKm': distanceMeters / 1000,
        'durationSeconds': durationSeconds,
        'activeDurationSeconds': durationSeconds,
        'totalElapsedSeconds': totalElapsedSeconds ?? durationSeconds,
        'targetDistanceKm':
            targetDistanceMeters == null ? null : targetDistanceMeters / 1000,
        'routeData': routeData,
        'averagePaceMinPerKm': averagePaceSecondsPerKm == null
            ? null
            : averagePaceSecondsPerKm / 60,
        'averageSpeedKmh': averageSpeedKmh,
        'calories': calories,
        'calorieMetCode': calorieMetCode,
        'calorieMetValue': calorieMetValue,
        'calorieWeightKg': calorieWeightKg,
        'calorieDurationMinutes': calorieDurationMinutes,
        'calorieMethodVersion': calorieMethodVersion,
        'idempotencyKey': idempotencyKey,
        'startedAt': startedAt.toUtc().toIso8601String(),
        'completedAt': completedAt.toUtc().toIso8601String(),
        'gpsData': gpsData ?? [],
      };
      activities.add(jsonEncode(localActivity));
      await prefs.setStringList(_localActivitiesKey, activities);
      return {'success': true, 'localOnly': true};
    }

    final headers = ApiTransport.headers(token);
    final response = await ApiConfig.send(
      '/activities',
      (uri) => http.post(
        uri,
        headers: headers,
        body: jsonEncode({
          'activityType': activityType.toLowerCase(),
          'recordingMode': recordingMode,
          'distanceMeters': distanceMeters,
          'durationSeconds': durationSeconds,
          'activeDurationSeconds': durationSeconds,
          'totalElapsedSeconds': totalElapsedSeconds ?? durationSeconds,
          'targetDistanceMeters': targetDistanceMeters,
          'averagePaceSecondsPerKm': averagePaceSecondsPerKm,
          'averageSpeedKmh': averageSpeedKmh,
          'calories': calories,
          'calorieMetCode': calorieMetCode,
          'calorieMetValue': calorieMetValue,
          'calorieWeightKg': calorieWeightKg,
          'calorieDurationMinutes': calorieDurationMinutes,
          'calorieMethodVersion': calorieMethodVersion,
          'idempotencyKey': idempotencyKey,
          'startedAt': startedAt.toUtc().toIso8601String(),
          'completedAt': completedAt.toUtc().toIso8601String(),
          'gpsData': gpsData,
          'routeData': routeData,
        }),
      ),
      timeout: const Duration(seconds: 30),
      token: token,
    );

    if (response.statusCode == 201 || response.statusCode == 200) {
      try {
        final data = jsonDecode(response.body);
        if (data is Map && data['success'] == true && data['activity'] is Map) {
          activityRevision.value++;
          return {
            'success': true,
            'activity': data['activity'],
            'alreadySaved': data['alreadySaved'] == true
          };
        }
      } on FormatException {
        return {
          'success': false,
          'message': 'The server returned an invalid save confirmation.',
        };
      }
      return {
        'success': false,
        'message': 'The server did not confirm that the activity was saved.',
      };
    }
    return {
      'success': false,
      'message':
          ApiTransport.responseMessage(response, 'Failed to save activity'),
    };
  }
}
