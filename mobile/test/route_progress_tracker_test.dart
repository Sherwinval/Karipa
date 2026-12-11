import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karipa/services/location_service.dart';
import 'package:karipa/services/route_progress_tracker.dart';
import 'package:karipa/widgets/map/navigation_top_banner.dart';
import 'package:latlong2/latlong.dart';

const start = LatLng(0, 0);
const bend = LatLng(0.001, 0);
const loop = [start, bend, LatLng(0.001, 0.001), LatLng(0, 0.001), start];

void main() {
  test('closed route starts at zero and advances to the finish in order', () {
    final tracker = RouteProgressTracker(loop)..update(start);
    expect(tracker.segmentIndex, 0);
    expect(tracker.completedMeters, 0);
    expect(tracker.remainingMeters, closeTo(445, 2));

    tracker.update(const LatLng(0.0005, 0.00001));
    expect(tracker.completedMeters, closeTo(56, 1));
    expect(tracker.completed.last, tracker.remaining.first);
    expect(tracker.completed.first, start);
    expect(tracker.remaining.last, start);
    expect(tracker.mapTurn?.point, bend);
    expect(tracker.mapTurn?.angle, closeTo(90, 1));
    expect(tracker.mapTurn?.instruction, 'Turn right');

    for (final point in loop.skip(1)) {
      tracker.update(point);
    }
    expect(tracker.remainingMeters, closeTo(0, 0.01));
  });

  test('off-route position holds progress and a shallow bend is skipped', () {
    final tracker = RouteProgressTracker([
      start,
      bend,
      const LatLng(0.002, 0.0001),
      const LatLng(0.002, 0.001),
    ])
      ..update(const LatLng(0.0005, 0));
    expect(tracker.nextTurn?.point, const LatLng(0.002, 0.0001));
    final before = tracker.completedMeters;
    tracker.update(const LatLng(0.0005, -0.001));
    expect(tracker.offRouteDistanceMeters, greaterThan(100));
    expect(tracker.completedMeters, before);
  });

  test('rolling speed updates estimates and stationary fixes use planned pace',
      () {
    final tracker = NavigationEta();
    final now = DateTime(2026);
    void add(double speed, int age) => tracker.add(RecordedPoint(
          latitude: 0,
          longitude: 0,
          accuracy: 5,
          speed: speed,
          timestamp: now.subtract(Duration(seconds: age)),
        ));
    Duration? eta() => tracker.estimate(
        now: now, remainingMeters: 500, activity: 'running', plannedSpeed: 2);
    add(7, 31);
    add(4, 5);
    add(6, 1);
    expect(eta(), const Duration(seconds: 100));
    add(0, 0);
    expect(eta(), const Duration(seconds: 250));
  });

  testWidgets('banner distinguishes estimated bends, off-route and near finish',
      (tester) async {
    final tracker = RouteProgressTracker(loop)..update(const LatLng(0.0005, 0));
    Future<void> show() => tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: NavigationTopBanner(key: UniqueKey(), progress: tracker)),
        ));
    await show();
    expect(find.text('Path bends right in about 56 m'), findsOneWidget);
    expect(find.text('Estimated from route shape'), findsOneWidget);
    tracker.update(const LatLng(0.0005, -0.001));
    await show();
    expect(find.text('Away from the planned route'), findsOneWidget);
    for (final point in loop.skip(1)) {
      tracker.update(point);
    }
    await show();
    expect(find.text('Near route finish'), findsOneWidget);
  });
}
