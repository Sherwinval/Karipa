import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' show MapCamera;
import 'package:latlong2/latlong.dart' show LatLng;

import '../../theme/design_tokens.dart';
import 'route_map_attribution.dart';
import 'route_preview_arrows.dart';
import 'route_preview_geometry.dart';

typedef _Anchor = ({Offset point, Color color, Rect? label});

class RoutePreviewOverlay extends StatelessWidget {
  const RoutePreviewOverlay({
    super.key,
    required this.landmarks,
    required this.route,
    required this.section,
    required this.currentLocation,
    required this.compact,
    required this.hasRecenter,
  });

  final RoutePreviewGeometry landmarks;
  final RoutePreviewGeometry route;
  final int? section;
  final LatLng? currentLocation;
  final bool compact;
  final bool hasRecenter;

  static bool recenterAtTop(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(12) > 18;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final viewport = Offset.zero & camera.nonRotatedSize;
    if (viewport.width < 36 || viewport.height < 36) {
      return const SizedBox.shrink();
    }
    final insets = viewport.deflate(AppSpacing.sm);
    final labels = <Widget>[];
    final anchors = <_Anchor>[];
    final occupied = <Rect>[];
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final largeLabels = recenterAtTop(context);
    final textStyle = Theme.of(context).textTheme.labelSmall!.copyWith(
          color: KaripaPalette.ink,
          fontWeight: FontWeight.w700,
          fontSize: 12,
          height: 1.15,
        );

    Size measure(String text, TextStyle style, double maxWidth) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
      )..layout(maxWidth: maxWidth);
      final size = painter.size;
      painter.dispose();
      return size;
    }

    final creditSize = RouteMapAttribution.measure(
      context,
      insets.width - (hasRecenter && !largeLabels ? 64 : 0),
    );
    final creditRect = Rect.fromLTWH(insets.left,
        insets.bottom - creditSize.height, creditSize.width, creditSize.height);
    occupied.add(creditRect);
    if (hasRecenter) {
      occupied.add(Rect.fromLTWH(
        viewport.right - AppSizes.touchTarget - AppSpacing.md,
        largeLabels
            ? AppSpacing.md
            : viewport.bottom - AppSizes.touchTarget - AppSpacing.md,
        AppSizes.touchTarget,
        AppSizes.touchTarget,
      ));
    }

    final first = landmarks.points.firstOrNull;
    final last = landmarks.hasPath ? landmarks.points.last : null;
    final start = first == null ? null : camera.latLngToScreenOffset(first);
    final finish = last == null ? null : camera.latLngToScreenOffset(last);
    final fix = currentLocation;
    final location = fix == null ? null : camera.latLngToScreenOffset(fix);
    final endpointLocations = [
      if (start != null) start,
      if (finish != null && finish != start) finish,
    ];
    final selected = section == null ? null : route.sections[section!];

    Rect? placeBadge(Offset point, Size size, {required bool centered}) {
      final Size(:width, :height) = size;
      if (height > insets.height || width > insets.width) return null;
      // Detailed labels sit beside their true anchor. A compact symbol can
      // stay centered until another label or anchor needs that space.
      final origins = [
        if (centered) point - size.center(Offset.zero),
        point - Offset(width / 2, height + 9),
        point + Offset(12, -height / 2),
        point - Offset(width + 12, height / 2),
        point + Offset(-width / 2, 10),
        point + Offset(12, -height - 9),
        point + const Offset(12, 10),
        point - Offset(width + 12, height + 10),
        for (final area in occupied) ...[
          Offset(point.dx - width / 2, area.top - height - 6),
          Offset(point.dx - width / 2, area.bottom + 6),
          Offset(area.right + 6, point.dy - height / 2),
          Offset(area.left - width - 6, point.dy - height / 2),
        ],
      ];
      for (final origin in origins) {
        final candidate = Rect.fromLTWH(
          origin.dx.clamp(insets.left, insets.right - width),
          origin.dy.clamp(insets.top, insets.bottom - height),
          width,
          height,
        );
        if (occupied.any((area) => area.inflate(4).overlaps(candidate)) ||
            endpointLocations.any((endpoint) =>
                (endpoint - point).distance > 3 &&
                candidate.inflate(3).contains(endpoint))) {
          continue;
        }
        return candidate;
      }
      return null;
    }

    void badge(
      Offset point,
      String label,
      IconData symbol, {
      bool position = false,
      bool finish = false,
    }) {
      if (!viewport.inflate(2).contains(point)) return;
      const iconSize = 18.0;
      const gap = 6.0;
      const horizontalPadding = 8.0;
      final accent = position ? KaripaPalette.veniceBlue : KaripaPalette.ink;
      final background = finish ? KaripaPalette.paleBlue : KaripaPalette.merino;
      final textWidth =
          math.min(insets.width, viewport.width * (largeLabels ? 0.9 : 0.6)) -
              iconSize -
              gap -
              horizontalPadding * 2;
      Rect? callout;
      if (!compact && textWidth >= 20) {
        final text = measure(label, textStyle, textWidth);
        callout = placeBadge(
          point,
          Size(
            text.width.ceilToDouble() + iconSize + gap + horizontalPadding * 2,
            math.max(iconSize, text.height) + 10,
          ),
          centered: false,
        );
      }
      final rect =
          callout ?? placeBadge(point, const Size.square(26), centered: true);
      anchors.add((point: point, color: accent, label: rect));
      occupied.add(Rect.fromCircle(center: point, radius: 4));
      if (rect == null) return;
      occupied.add(rect);
      labels.add(Positioned.fromRect(
        rect: rect,
        child: Semantics(
          label: label,
          excludeSemantics: true,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(rect.height / 2),
              border: Border.all(color: accent, width: 2),
            ),
            child: callout != null
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: horizontalPadding),
                    child: Row(
                      children: [
                        Icon(symbol, color: accent, size: iconSize),
                        const SizedBox(width: gap),
                        Expanded(child: Text(label, style: textStyle)),
                      ],
                    ),
                  )
                : Icon(symbol, color: accent, size: iconSize),
          ),
        ),
      ));
    }

    if (start != null) {
      badge(
        start,
        landmarks.isClosed ? 'Start / Finish' : 'Start',
        landmarks.isClosed ? Icons.sports_score : Icons.trip_origin,
      );
    }
    if (finish != null) {
      if (!landmarks.isClosed) {
        badge(finish, 'Finish', Icons.flag_outlined, finish: true);
      } else if (finish != start && viewport.contains(finish)) {
        anchors.add((point: finish, color: KaripaPalette.ink, label: null));
        occupied.add(Rect.fromCircle(center: finish, radius: 4));
      }
    }
    if (location != null) {
      badge(location, 'You are here', Icons.my_location, position: true);
    }

    if (selected != null && section! > 0) {
      final entry = camera.latLngToScreenOffset(selected.points.first);
      final number = '${section! + 1}';
      final text = measure(number, textStyle, insets.width);
      final diameter = math.max(24.0, math.max(text.width, text.height) + 8);
      final rect = Rect.fromCircle(center: entry, radius: diameter / 2);
      if (insets.contains(rect.topLeft) &&
          insets.contains(rect.bottomRight) &&
          !occupied.any((area) => area.inflate(10).overlaps(rect))) {
        occupied.add(rect);
        labels.add(Positioned.fromRect(
          rect: rect,
          child: Semantics(
            label: 'Section $number entry',
            excludeSemantics: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: KaripaPalette.rockBlue,
                border: Border.all(color: KaripaPalette.ink, width: 2),
              ),
              child: Center(child: Text(number, style: textStyle)),
            ),
          ),
        ));
      }
    }

    final arrows = routePreviewArrows(
      camera: camera,
      path: selected ?? route.whole,
      junctions: selected?.junctions ?? route.junctionFractions,
      exclusions: occupied,
      compact: compact,
    );
    return Positioned.fill(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: _RouteAnnotations(arrows, anchors),
              ),
              ...labels,
              Positioned.fromRect(
                rect: creditRect,
                child: const RouteMapAttribution(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RouteAnnotations extends CustomPainter {
  _RouteAnnotations(this.arrows, this.anchors);

  final List<RoutePreviewArrow> arrows;
  final List<_Anchor> anchors;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..strokeJoin = StrokeJoin.round;
    for (final arrow in arrows) {
      final direction = arrow.direction;
      final perpendicular = Offset(-direction.dy, direction.dx);
      final tip = arrow.center + direction * 10;
      final back = arrow.center - direction * 7;
      final left = back + perpendicular * 7;
      final right = back - perpendicular * 7;
      final path = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(left.dx, left.dy)
        ..lineTo(arrow.center.dx - direction.dx * 2,
            arrow.center.dy - direction.dy * 2)
        ..lineTo(right.dx, right.dy)
        ..close();
      canvas.drawPath(
          path,
          paint
            ..color = KaripaPalette.merino
            ..style = PaintingStyle.fill);
      canvas.drawPath(
          path,
          paint
            ..color = KaripaPalette.veniceBlue
            ..strokeWidth = 1.6
            ..style = PaintingStyle.stroke);
    }

    for (final anchor in anchors.reversed) {
      final label = anchor.label;
      if (label != null && !label.contains(anchor.point)) {
        final target = Offset(
          anchor.point.dx.clamp(label.left, label.right),
          anchor.point.dy.clamp(label.top, label.bottom),
        );
        canvas.drawLine(
            anchor.point,
            target,
            paint
              ..color = KaripaPalette.merino
              ..strokeWidth = 4.5);
        canvas.drawLine(
            anchor.point,
            target,
            paint
              ..color = anchor.color
              ..strokeWidth = 1.5);
      }
      paint.style = PaintingStyle.fill;
      canvas.drawCircle(anchor.point, 4, paint..color = KaripaPalette.merino);
      canvas.drawCircle(anchor.point, 2.6, paint..color = anchor.color);
    }
  }

  @override
  bool shouldRepaint(_RouteAnnotations oldDelegate) =>
      arrows != oldDelegate.arrows || anchors != oldDelegate.anchors;
}
