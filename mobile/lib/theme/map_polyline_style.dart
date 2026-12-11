import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'design_tokens.dart';

/// High-contrast route pairs look the same over geographic tiles in both modes.
abstract final class MapPolylineStyle {
  static const double strokeWidth = 3.0;
  static const double cardRouteWidth = 3.5;
  static const double detailRouteWidth = 4.8;
  static const double selectedSectionWidth = 5.6;
  static const double borderStrokeWidth = 0.75;
  static const EdgeInsets boundsPadding = EdgeInsets.all(28);

  static const planned = KaripaPalette.veniceBlue;
  static const plannedCasing = KaripaPalette.merino;
  static const recorded = KaripaPalette.rockBlue;
  static const recordedCasing = KaripaPalette.ink;
  static final inactive = KaripaPalette.lightOutline.withValues(alpha: 0.68);
  static final inactiveCasing = KaripaPalette.merino.withValues(alpha: 0.7);

  static Polyline line({
    required List<LatLng> points,
    required Color color,
    required Color casing,
    double width = strokeWidth,
    double casingWidth = borderStrokeWidth,
  }) =>
      Polyline(
        points: points,
        color: color,
        strokeWidth: width,
        borderColor: casing,
        borderStrokeWidth: casingWidth,
        strokeCap: StrokeCap.round,
        strokeJoin: StrokeJoin.round,
      );
}
