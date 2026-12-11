import 'dart:ui';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karipa/widgets/map/route_preview_arrows.dart';
import 'package:karipa/widgets/map/route_preview_geometry.dart';
import 'package:latlong2/latlong.dart';

const _southwest = LatLng(14.598, 120.978);
const _northeast = LatLng(14.602, 120.982);
const _northwest = LatLng(14.602, 120.978);
const _southeast = LatLng(14.598, 120.982);
const _center = LatLng(14.600, 120.980);

void main() {
  test('closure uses geodesic distance and retains both actual endpoints', () {
    const near = LatLng(14.598025, 120.978);
    const open = LatLng(14.59809, 120.978);
    final almostClosed = RoutePreviewGeometry([_southwest, _northeast, near]);
    expect(almostClosed.isClosed, isTrue);
    expect(almostClosed.points, [_southwest, _northeast, near]);
    expect(almostClosed.whole.points.last, near);
    expect(almostClosed.sections.last.points.last, near);
    expect(
        RoutePreviewGeometry([_southwest, _northeast, open]).isClosed, isFalse);
    expect(RoutePreviewGeometry([_southwest, near]).isClosed, isFalse);
  });

  test('a figure-eight preserves each interior crossing in route order', () {
    const coordinates = [
      _southwest,
      _northeast,
      _northwest,
      _southeast,
      _southwest,
    ];
    final geometry = RoutePreviewGeometry(coordinates);
    expect(geometry.junctionFractions.map((visit) => visit.segment), [0, 2]);
    final visits =
        geometry.sections.where((section) => section.junctions.isNotEmpty);
    expect(visits.length, 2);
    for (final (index, section) in visits.indexed) {
      final visit = section.junctions.single;
      expect(visit.fraction, inExclusiveRange(0, 1));
      final direction =
          section.world[visit.segment + 1] - section.world[visit.segment];
      expect(direction.dx, greaterThan(0));
      expect(direction.dy.sign, index == 0 ? -1 : 1);
    }
    expect(geometry.points, coordinates);
  });

  test('three visits at one vertex occur in three ordered ranges', () {
    final geometry = RoutePreviewGeometry([
      const LatLng(14.597, 120.980),
      _center,
      _northeast,
      const LatLng(14.603, 120.980),
      _center,
      _northwest,
      const LatLng(14.600, 120.976),
      _center,
      _southeast,
    ]);
    final occurrences = geometry.sections
        .where((section) => section.points.contains(_center))
        .toList();
    expect(occurrences, hasLength(3));
    for (var i = 1; i < occurrences.length; i++) {
      expect(occurrences[i].startMeters,
          greaterThan(occurrences[i - 1].startMeters));
    }
    expect(geometry.points.where((point) => point == _center), hasLength(3));
  });

  test('an unevenly sampled out-and-back separates opposing directions', () {
    const start = LatLng(14.600, 120.977);
    const turnaround = LatLng(14.600, 120.983);
    final geometry = RoutePreviewGeometry([
      start,
      _center,
      turnaround,
      const LatLng(14.600, 120.982),
      const LatLng(14.600, 120.979),
      start,
    ]);
    expect(geometry.isClosed, isTrue);
    expect(geometry.sections.first.points.first, start);
    expect(geometry.sections.last.points.last, start);
    expect(
        geometry.sections.any((section) => section.points.last == turnaround),
        isTrue);
    for (final section in geometry.sections) {
      final signs = <double>{};
      for (var i = 1; i < section.points.length; i++) {
        signs.add(
            (section.points[i].longitude - section.points[i - 1].longitude)
                .sign);
      }
      expect(signs, hasLength(1));
    }
    final camera = _camera();
    final overview = _arrows(geometry, camera);
    expect(overview, hasLength(1));
    expect(overview.single.direction.dx, closeTo(1, 0.001));
    final inbound = _arrows(geometry, camera, section: geometry.sections.last);
    expect(inbound, isNotEmpty);
    expect(inbound.every((arrow) => arrow.direction.dx < 0), isTrue);
  });

  test('near-coincident passes linked by a short connector stay separate', () {
    final geometry = RoutePreviewGeometry(const [
      LatLng(14.600000, 120.979),
      LatLng(14.600000, 120.981),
      LatLng(14.600024, 120.981),
      LatLng(14.600024, 120.979),
    ]);
    expect(geometry.sections, hasLength(2));
    expect(geometry.sections.first.points.last.longitude,
        closeTo(120.981, 0.00001));
    expect(geometry.sections.last.points.first,
        geometry.sections.first.points.last);
    expect(_arrows(geometry, _camera()), hasLength(1));
    expect(
        _arrows(geometry, _camera(), section: geometry.sections.last)
            .first
            .direction
            .dx,
        lessThan(0));
  });

  test(
      'arrowheads track projected geometry through rotation and avoid exclusions',
      () {
    final geometry = RoutePreviewGeometry([
      const LatLng(14.600, 120.978),
      _center,
      _center,
      const LatLng(14.600, 120.982),
    ]);
    final northUp = _arrows(geometry, _camera());
    final rotated = _arrows(geometry, _camera(rotation: 90));
    expect(northUp, isNotEmpty);
    expect(rotated, isNotEmpty);
    for (final arrow in northUp) {
      expect(arrow.direction.dx, closeTo(1, 0.001));
      expect(arrow.center.dy, closeTo(160, 0.01));
    }
    for (final arrow in rotated) {
      expect(arrow.direction.dy, closeTo(1, 0.001));
      expect(arrow.center.dx, closeTo(180, 0.01));
    }
    final exclusion = Rect.fromCircle(center: northUp.first.center, radius: 15);
    final clear = _arrows(geometry, _camera(), exclusions: [exclusion]);
    expect(clear, isNotEmpty);
    expect(
        clear.every((arrow) => !exclusion.inflate(11).contains(arrow.center)),
        isTrue);
    final compact = _arrows(geometry, _camera(), compact: true);
    expect(compact.length, lessThanOrEqualTo(northUp.length));
  });

  test('empty, duplicate and invalid geometry fail gracefully without bridging',
      () {
    for (final points in <List<LatLng>>[
      [],
      [_center],
      [_center, _center, _center],
      [_southwest, const LatLng(double.nan, 0), _northeast],
    ]) {
      final geometry = RoutePreviewGeometry(points);
      expect(geometry.isClosed, isFalse);
      expect(geometry.sections, isEmpty);
      expect(_arrows(geometry, _camera()), isEmpty);
    }
    final original = [_southwest, _southwest, _center, _northeast];
    final geometry = RoutePreviewGeometry(original);
    expect(geometry.points, original);
    expect(geometry.whole.points, [_southwest, _center, _northeast]);
    expect(geometry.sections, isNotEmpty);
    expect(original, [_southwest, _southwest, _center, _northeast]);
  });
}

MapCamera _camera({double rotation = 0}) => MapCamera(
      crs: const Epsg3857(),
      center: _center,
      zoom: 16,
      rotation: rotation,
      nonRotatedSize: const Size(360, 320),
    );

List<RoutePreviewArrow> _arrows(
  RoutePreviewGeometry geometry,
  MapCamera camera, {
  RoutePreviewPath? section,
  List<Rect> exclusions = const [],
  bool compact = false,
}) =>
    routePreviewArrows(
      camera: camera,
      path: section ?? geometry.whole,
      junctions: section?.junctions ?? geometry.junctionFractions,
      exclusions: exclusions,
      compact: compact,
    );
