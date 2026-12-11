import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/design_tokens.dart';
import '../services/location_service.dart';
import '../services/api_service.dart';
import '../utils/planning_duration.dart';
import '../widgets/green_accent_icon.dart';

part 'route_planning_view.dart';
part 'route_planning_distance.dart';
part 'route_planning_slider.dart';

class RoutePlanningScreen extends StatefulWidget {
  final String activity;

  const RoutePlanningScreen({super.key, required this.activity});

  @override
  State<RoutePlanningScreen> createState() => _RoutePlanningScreenState();
}

class _RoutePlanningScreenState extends State<RoutePlanningScreen> {
  static const _minimumTargetDistanceKm = 3.0;
  static const _maximumTargetDistanceKm = 30.0;
  static const _maximumCustomDistanceKm = 100.0;
  static const _targetDistanceStepKm = 0.5;
  static const _distanceSnapThresholdKm = 0.5;
  static const _sliderTrackHeight = 12.0;
  static const _sliderThumbRadius = 12.0;
  static const _sliderOverlayRadius = 24.0;
  static const _distancePresetsKm = <double>[
    3,
    5,
    10,
    15,
    20,
    25,
    30,
  ];

  double _targetDistanceKm = _minimumTargetDistanceKm;
  final _customDistanceController = TextEditingController();
  final Set<double> _snappedPresetsDuringGesture = {};
  Timer? _snapEmphasisTimer;
  double? _emphasizedPresetKm;
  double? _customTargetDistanceKm;
  String? _customDistanceError;
  bool _showCustomDistance = false;

  List<({String label, double km})> get _quickPresets =>
      switch (widget.activity.toLowerCase()) {
        'walking' => [
            (label: '3 km', km: 3),
            (label: '5 km', km: 5),
            (label: '10 km', km: 10)
          ],
        'cycling' => [
            (label: '10 km', km: 10),
            (label: '20 km', km: 20),
            (label: '30 km', km: 30),
            (label: '50 km', km: 50)
          ],
        _ => [
            (label: '5K', km: 5),
            (label: '10K', km: 10),
            (label: 'Half 21K', km: 21),
            (label: '~42.5K', km: 42.5)
          ],
      };

  void _selectPreset(double km) {
    if (_isGenerating) return;
    FocusScope.of(context).unfocus();
    if (km > _maximumTargetDistanceKm) {
      _customDistanceController.text = km.toStringAsFixed(1);
      _handleCustomDistanceChanged(_customDistanceController.text);
      setState(() => _showCustomDistance = true);
    } else {
      _customDistanceController.clear();
      setState(() {
        _customTargetDistanceKm = null;
        _customDistanceError = null;
        _targetDistanceKm = km;
      });
    }
  }

  void _returnToSlider() {
    FocusScope.of(context).unfocus();
    _customDistanceController.clear();
    _handleCustomDistanceChanged('');
    setState(() => _showCustomDistance = false);
  }

  bool _avoidMajorRoads = true;
  bool _preferSidewalks = true;
  bool _preferLoop = true;
  late bool _preferCyclingLanes;

  bool _isGenerating = false;
  String? _errorMessage;
  final _errorKey = GlobalKey();

  bool get _hasCustomDistanceInput =>
      _customDistanceController.text.trim().isNotEmpty;

  bool get _hasInvalidCustomDistance =>
      _hasCustomDistanceInput && _customTargetDistanceKm == null;

  @override
  void initState() {
    super.initState();
    _preferCyclingLanes = widget.activity.toLowerCase() == 'cycling';
  }

  @override
  void dispose() {
    _snapEmphasisTimer?.cancel();
    _customDistanceController.dispose();
    super.dispose();
  }

  void _handleStandardDistanceChanged(double value) {
    final previousValue = _targetDistanceKm;
    final isLeavingPreset = _distancePresetsKm.contains(previousValue) &&
        (value - previousValue).abs() <= _targetDistanceStepKm;
    final nearestPreset = _distancePresetsKm.reduce(
      (nearest, preset) =>
          (preset - value).abs() < (nearest - value).abs() ? preset : nearest,
    );
    final shouldSnap = !isLeavingPreset &&
        (nearestPreset - value).abs() <= _distanceSnapThresholdKm;
    final nextValue = shouldSnap ? nearestPreset : value;
    if (nextValue == previousValue) return;
    final didSnap = shouldSnap && nextValue != value;

    setState(() {
      _targetDistanceKm = nextValue;
      if (didSnap) _emphasizedPresetKm = nearestPreset;
    });
    if (didSnap) {
      _snapEmphasisTimer?.cancel();
      _snapEmphasisTimer = Timer(const Duration(milliseconds: 450), () {
        if (!mounted) return;
        setState(() => _emphasizedPresetKm = null);
      });
      if (_snappedPresetsDuringGesture.add(nearestPreset)) {
        unawaited(HapticFeedback.selectionClick());
      }
    }
  }

  void _handleCustomDistanceChanged(String input) {
    final trimmedInput = input.trim();
    setState(() {
      _customTargetDistanceKm = null;
      if (trimmedInput.isEmpty) {
        _customDistanceError = null;
        return;
      }

      final distance = double.tryParse(trimmedInput);
      if (distance == null || !distance.isFinite) {
        _customDistanceError = 'Enter a valid number of kilometers.';
        return;
      }
      if (distance <= _maximumTargetDistanceKm) {
        _customDistanceError = 'Enter a distance greater than 30 km.';
        return;
      }
      if (distance > _maximumCustomDistanceKm) {
        _customDistanceError = 'Maximum custom distance is 100 km.';
        return;
      }

      final halfStepCount = distance / _targetDistanceStepKm;
      if (!halfStepCount.isFinite ||
          halfStepCount != halfStepCount.roundToDouble()) {
        _customDistanceError = 'Use 0.5 km increments, such as 30.5 km.';
        return;
      }

      _customTargetDistanceKm = distance;
      _customDistanceError = null;
    });
  }

  Future<void> _handleGenerateRoutes() async {
    if (_isGenerating || _hasInvalidCustomDistance) return;
    FocusScope.of(context).unfocus();
    final distance = _customTargetDistanceKm ?? _targetDistanceKm;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    setState(() {
      _isGenerating = true;
      _errorMessage = null;
    });

    try {
      // 1. Acquire real GPS Location
      final permissionStatus =
          await LocationService.checkAndRequestPermission();

      if (permissionStatus == LocationStatus.serviceDisabled) {
        throw Exception(
            'Location services are turned off on your device. Please enable GPS in your device settings.');
      } else if (permissionStatus == LocationStatus.permissionDenied) {
        throw Exception(
            'Location permission was denied. Allow location access to create routes from your current position, then retry.');
      } else if (permissionStatus == LocationStatus.permissionDeniedForever) {
        throw Exception(
            'Location permission is blocked. Open your device settings to allow location access, then retry route planning.');
      }

      final position = await LocationService.getCurrentPosition();
      if (position == null) {
        throw Exception(
            'Could not determine current GPS position. Please check your signal and try again.');
      }

      // 2. Call backend Route Generation API
      final routes = await ApiService.generateRoutes(
        activity: widget.activity,
        targetDistanceKm: distance,
        preferences: {
          'avoidMajorRoads': _avoidMajorRoads,
          'preferSidewalks': _preferSidewalks,
          'preferLoop': _preferLoop,
          'preferCyclingInfrastructure': _preferCyclingLanes,
        },
        latitude: position.latitude,
        longitude: position.longitude,
      );

      if (!mounted) return;

      if (routes.isEmpty) {
        throw Exception(
            'No routes could be generated around this area. Try selecting a different distance.');
      }

      Navigator.pushNamed(
        context,
        '/recommended_routes',
        arguments: {
          'routes': routes,
          'activity': widget.activity,
          'targetDistanceKm': distance,
          'currentLocation': position,
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceAll('Exception:', '').trim();
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_errorMessage!),
        action:
            SnackBarAction(label: 'Retry', onPressed: _handleGenerateRoutes),
      ));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final errorContext = _errorKey.currentContext;
        if (!mounted || errorContext == null) return;
        Scrollable.ensureVisible(errorContext,
            alignment: 1,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 160));
      });
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  void _toggleCustomDistance() =>
      setState(() => _showCustomDistance = !_showCustomDistance);

  void _setPreferLoop(bool value) => setState(() => _preferLoop = value);

  void _setAvoidMajorRoads(bool value) =>
      setState(() => _avoidMajorRoads = value);

  void _setPreferSidewalks(bool value) =>
      setState(() => _preferSidewalks = value);

  void _setPreferCyclingLanes(bool value) =>
      setState(() => _preferCyclingLanes = value);

  @override
  Widget build(BuildContext context) => _buildPlanningScreen(context);
}
