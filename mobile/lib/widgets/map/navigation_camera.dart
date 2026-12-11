import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../services/navigation_heading_tracker.dart';

enum NavigationCameraMode { headingUp, northUp, freePan }

class NavigationCamera {
  NavigationCamera(TickerProvider vsync, this.controller)
      : _animation = AnimationController(
          vsync: vsync,
          duration: const Duration(milliseconds: 275),
        ) {
    _animation.addListener(_move);
  }

  static const zoom = 17.2;
  static const _distance =
      Distance(roundResult: false, calculator: Haversine());
  final MapController controller;
  final AnimationController _animation;
  NavigationCameraMode _followMode = NavigationCameraMode.headingUp;
  NavigationCameraMode mode = NavigationCameraMode.headingUp;
  bool overview = false;
  late MapCamera _origin;
  late LatLng _center;
  double _rotation = 0;

  bool get headingUp => _followMode == NavigationCameraMode.headingUp;
  bool get following => mode != NavigationCameraMode.freePan;

  void follow(LatLng point, double heading, {required bool animate}) {
    if (!following) return;
    _animation.stop();
    _origin = controller.camera;
    _center = _distance.offset(point, 35, heading);
    _rotation = headingUp ? -heading : 0;
    if (animate) {
      _animation.forward(from: 0);
    } else {
      controller.moveAndRotate(_center, zoom, _rotation);
    }
  }

  void _move() {
    final t = Curves.easeOutCubic.transform(_animation.value);
    final start = _origin.center;
    final longitudeDelta =
        (_center.longitude - start.longitude + 540) % 360 - 180;
    controller.moveAndRotate(
      LatLng(start.latitude + (_center.latitude - start.latitude) * t,
          (start.longitude + longitudeDelta * t + 540) % 360 - 180),
      _origin.zoom + (zoom - _origin.zoom) * t,
      _origin.rotation +
          NavigationHeadingTracker.shortestDelta(_origin.rotation, _rotation) *
              t,
    );
  }

  bool handleEvent(MapEvent event) {
    switch (event.source) {
      case MapEventSource.dragStart:
      case MapEventSource.onDrag:
      case MapEventSource.multiFingerGestureStart:
      case MapEventSource.onMultiFinger:
      case MapEventSource.doubleTap:
      case MapEventSource.doubleTapHold:
      case MapEventSource.doubleTapZoomAnimationController:
      case MapEventSource.scrollWheel:
      case MapEventSource.cursorKeyboardRotation:
      case MapEventSource.keyboard:
        if (!following && !overview) return false;
        _animation.stop();
        mode = NavigationCameraMode.freePan;
        overview = false;
        return true;
      default:
        return false;
    }
  }

  void resume() {
    overview = false;
    mode = _followMode;
  }

  void toggleCompass() {
    _followMode = headingUp
        ? NavigationCameraMode.northUp
        : NavigationCameraMode.headingUp;
    resume();
  }

  void showOverview(List<LatLng> route, Size viewport) {
    _animation.stop();
    mode = NavigationCameraMode.freePan;
    overview = true;
    controller.rotate(0);
    // The HUD is outside the map, so shrink the requested padding on short maps.
    final scale = (viewport.height / 380).clamp(0.15, 1.0);
    controller.fitCamera(CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(route),
      padding: EdgeInsets.fromLTRB(32, 110 * scale, 32, 160 * scale),
      maxZoom: zoom - 0.8,
    ));
  }

  void dispose() => _animation.dispose();
}
