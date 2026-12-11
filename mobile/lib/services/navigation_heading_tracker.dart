import 'package:latlong2/latlong.dart';

import 'location_service.dart';

class NavigationHeadingTracker {
  static const _distance =
      Distance(roundResult: false, calculator: Haversine());
  LatLng? _reference;
  double? heading;

  static double shortestDelta(double from, double to) =>
      (to - from + 540) % 360 - 180;

  double? update(RecordedPoint fix) {
    final point = fix.toLatLng();
    final reference = _reference;
    final moved =
        reference != null && _distance.distance(reference, point) >= 3;
    final valid = fix.heading.isFinite && fix.heading >= 0 && fix.heading < 360;
    final reliable = fix.headingAccuracy.isFinite &&
        fix.headingAccuracy >= 0 &&
        fix.headingAccuracy <= 35;
    if (valid && (fix.speed >= 0.8 || (heading == null && reliable))) {
      heading = fix.heading;
      _reference = point;
    } else if (moved) {
      heading = _distance.bearing(reference, point) % 360;
      _reference = point;
    } else {
      _reference ??= point;
    }
    return heading;
  }

  void resetMovement() => _reference = null;
}
