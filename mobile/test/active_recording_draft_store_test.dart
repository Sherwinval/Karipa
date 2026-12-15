import 'package:flutter_test/flutter_test.dart';
import 'package:karipa/models/route_model.dart';
import 'package:karipa/services/active_recording_draft_store.dart';
import 'package:karipa/services/location_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('incremental snapshots restore geometry, pauses, movement and splits',
      () async {
    final start = DateTime.utc(2026, 12, 15);
    final route = PathRoute.fromJson({
      'id': 'cached-loop',
      'geometry': {
        'coordinates': [
          [120.98, 14.59],
          [120.98, 14.61],
        ],
      },
    });
    final draft = ActiveRecordingDraft(
      recordingMode: 'planned',
      activityType: 'running',
      startedAtUtc: start,
      route: route,
      weightKg: 65,
    );
    final store = ActiveRecordingDraftStore('account-7');
    final first = RecordedPoint(
        latitude: 14.59, longitude: 120.98, timestamp: start, accuracy: 5);
    draft
      ..distanceMeters = 990
      ..addPoint(first, null);
    await store.save(draft);
    final next = RecordedPoint(
      latitude: 14.591,
      longitude: 120.98,
      timestamp: start.add(const Duration(seconds: 15)),
      accuracy: 5,
    );
    draft
      ..addPoint(next, first)
      ..togglePause(start.add(const Duration(seconds: 20)))
      ..togglePause(start.add(const Duration(seconds: 40)))
      ..togglePause(start.add(const Duration(seconds: 50)));
    await store.save(draft);
    SharedPreferences.resetStatic();

    final restored = (await ActiveRecordingDraftStore('account-7').load())!;
    expect(restored.idempotencyKey, draft.idempotencyKey);
    expect(restored.route!.coordinates, route.coordinates);
    expect(restored.weightKg, 65);
    expect(restored.points.map((point) => point.toJson()),
        [first.toJson(), next.toJson()]);
    expect(restored.distanceMeters, greaterThan(1000));
    expect(restored.timePerKm.single['kilometer'], 1);
    expect(restored.timePerKm.single['timeSeconds'], 1);
    expect(restored.isPaused, isTrue);
    expect(restored.accumulatedPausedMs, 20000);
    expect(restored.activeMilliseconds(start.add(const Duration(minutes: 2))),
        30000);
    expect(await ActiveRecordingDraftStore('account-8').load(), isNull);
  });

  test('Save and Discard clear only the matching workout', () async {
    final store = ActiveRecordingDraftStore('guest');
    for (final second in [1, 2]) {
      final draft = ActiveRecordingDraft(
        recordingMode: 'free',
        activityType: 'walking',
        startedAtUtc: DateTime.utc(2026, 12, 15, 0, 0, second),
      )..completedAtUtc = DateTime.utc(2026, 12, 15, 0, 1);
      final saving = store.save(draft);
      await store.clear('different-workout');
      await saving;
      expect((await store.load())!.completedAtUtc, draft.completedAtUtc);
      await store.clear(draft.idempotencyKey);
      SharedPreferences.resetStatic();
      expect(await store.load(), isNull);
    }
  });
}
