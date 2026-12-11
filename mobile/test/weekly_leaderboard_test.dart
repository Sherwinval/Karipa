import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:karipa/models/weekly_leaderboard.dart';
import 'package:karipa/services/api_service.dart';
import 'package:karipa/services/unit_preferences.dart';

void main() {
  test('Manila week range and countdown end at the exclusive Sunday boundary',
      () {
    final board = WeeklyLeaderboard.fromJson({
      'weekStart': '2026-06-13T16:00:00Z',
      'nextResetAt': '2026-06-20T16:00:00Z',
      'entries': [],
      'currentUser': null,
    });
    expect(board.periodLabel, contains('Sun, Jun 14'));
    expect(board.periodLabel, contains('Sat, Jun 20 (PHT)'));
    expect(board.countdown(DateTime.parse('2026-06-20T23:59:59+08:00')),
        contains('0d 0h 0m 1s'));
    expect(board.countdown(DateTime.parse('2026-06-21T00:00:00+08:00')),
        contains('fresh week'));
    expect(board.countdown(DateTime.parse('2026-06-21T00:00:01+08:00')),
        contains('fresh week'));
  });

  test('leaderboard kilometers use the shared metric and imperial preference',
      () async {
    SharedPreferences.setMockInitialValues({});
    final units = UnitPreferences();
    await units.initialized;
    expect(units.formatDistance(12), '12.00 km');
    await units.setSystem(UnitSystem.imperial);
    expect(units.formatDistance(12), '7.46 mi');
    units.dispose();
  });

  test(
      'successful server saves and deletes notify; failures and guest saves do not',
      () async {
    SharedPreferences.setMockInitialValues({'token': 'test-token'});
    var status = 201;
    var success = true;
    var notifications = 0;
    void changed() => notifications++;
    ApiService.activityRevision.addListener(changed);
    addTearDown(() => ApiService.activityRevision.removeListener(changed));
    final now = DateTime.utc(2026, 6, 20);
    Future<Map<String, dynamic>> save() => ApiService.saveActivity(
          activityType: 'cycling',
          recordingMode: 'free_recording',
          distanceMeters: 1000,
          durationSeconds: 600,
          idempotencyKey: 'test-save',
          startedAt: now,
          completedAt: now,
        );
    await http.runWithClient(() async {
      expect((await save())['success'], isTrue);
      expect(notifications, 1);
      status = 200;
      expect(await ApiService.deleteActivity('1'), isTrue);
      expect(notifications, 2);
      status = 400;
      success = false;
      expect((await save())['success'], isFalse);
      expect(await ApiService.deleteActivity('1'), isFalse);
      expect(notifications, 2);
      SharedPreferences.setMockInitialValues({});
      expect((await save())['localOnly'], isTrue);
      expect(notifications, 2);
    },
        () => MockClient((_) async => http.Response(
            jsonEncode({
              'success': success,
              if (success) 'activity': {'id': '1'},
            }),
            status)));
  });
}
