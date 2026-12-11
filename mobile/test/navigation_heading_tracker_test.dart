import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:karipa/services/location_service.dart';
import 'package:karipa/services/navigation_heading_tracker.dart';

RecordedPoint fix(
        {double lat = 0,
        double lon = 0,
        double heading = -1,
        double speed = 0,
        double accuracy = 10}) =>
    RecordedPoint.fromPosition(Position(
      latitude: lat,
      longitude: lon,
      timestamp: DateTime(2026),
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: heading,
      headingAccuracy: accuracy,
      speed: speed,
      speedAccuracy: 0,
    ));

void main() {
  test(
      'uses device course in motion and holds it through stationary GPS jitter',
      () {
    final tracker = NavigationHeadingTracker();
    expect(tracker.update(fix(heading: 355, speed: 2)), 355);
    expect(tracker.update(fix(lon: 0.00001, heading: 77)), 355);
    expect(tracker.update(fix(lon: 0.00002, heading: 5, speed: 1)), 5);
  });

  test(
      'initializes from an accurate heading and falls back to movement azimuth',
      () {
    final tracker = NavigationHeadingTracker();
    expect(tracker.update(fix(heading: 15)), 15);
    expect(tracker.update(fix(lon: 0.00004, heading: double.nan)),
        closeTo(90, 0.01));
    tracker.resetMovement();
    expect(tracker.update(fix(lat: 1)), closeTo(90, 0.01));
    expect(tracker.update(fix(lat: 0.99995)), closeTo(180, 0.01));
  });

  test('interpolates along the shortest arc across north', () {
    expect(NavigationHeadingTracker.shortestDelta(355, 5), 10);
    expect(NavigationHeadingTracker.shortestDelta(5, 355), -10);
  });
}
