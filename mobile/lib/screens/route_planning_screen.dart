import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../theme/design_tokens.dart';
import '../services/device_connectivity.dart';
import '../services/location_service.dart';
import '../services/api_service.dart';
import '../utils/planning_duration.dart';
import '../widgets/green_accent_icon.dart';
import '../models/popular_corridor_model.dart';
import '../models/route_model.dart';
import '../widgets/map/popular_corridor_explorer.dart';

part 'route_planning_view.dart';
part 'route_planning_distance.dart';

class RoutePlanningScreen extends StatefulWidget {
  final String activity;

  const RoutePlanningScreen({super.key, required this.activity});

  @override
  State<RoutePlanningScreen> createState() => _RoutePlanningScreenState();
}

class _RoutePlanningScreenState extends State<RoutePlanningScreen> {
  static const _minimumTargetDistanceKm = 3.0;
  static const _maximumTargetDistanceKm = 100.0;
  static final _decimalDistance = RegExp(r'^([+-]?[0-9]+)(?:[.,]([0-9]*))?$');
  static final _trailingZeros = RegExp(r'0+$');

  double _targetDistanceKm = _minimumTargetDistanceKm;
  PopularCorridorModel? _corridor;
  PathRoute? _plannedRoute;
  double? _suggestedKm;
  void _selectCorridor(PopularCorridorModel? corridor) {
    if (_isGenerating) return;
    setState(() {
      _corridor = corridor;
      _suggestedKm = null;
    });
    if (corridor != null) _handleGenerateRoutes();
  }
  final _distanceController = TextEditingController(
    text: _minimumTargetDistanceKm.toStringAsFixed(1),
  );
  final _distanceFocusNode = FocusNode();
  final _distanceFieldKey = GlobalKey();
  bool _distanceInputIsValid = true;
  String? _distanceError;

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
    _distanceController.text = km.toStringAsFixed(1);
    _updateDistance(_distanceController.text);
    _distanceFocusNode.unfocus();
  }

  bool _avoidMajorRoads = true;
  bool _preferSidewalks = true;
  bool _preferLoop = true;
  late bool _preferCyclingLanes;

  bool _isGenerating = false;
  String? _errorMessage;
  final _errorKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _distanceFocusNode.addListener(_handleDistanceFocusChanged);
    _preferCyclingLanes = widget.activity.toLowerCase() == 'cycling';
  }

  @override
  void dispose() {
    _distanceFocusNode.dispose();
    _distanceController.dispose();
    super.dispose();
  }

  void _handleDistanceFocusChanged() {
    if (!_distanceFocusNode.hasFocus) {
      _updateDistance(_distanceController.text, showError: true);
    }
  }

  static ({double? km, String? error}) _parseDistance(String input) {
    final text = input.trim();
    if (text.isEmpty) return (km: null, error: 'Enter a target distance.');

    final match = _decimalDistance.firstMatch(text);
    if (match == null) return (km: null, error: 'Enter a valid distance.');
    final fraction = match[2];
    if (fraction == '') {
      return (km: null, error: 'Enter a digit after the decimal separator.');
    }

    // Check the fractional digits before conversion so precision is never lost.
    final significantFraction =
        (fraction ?? '').replaceFirst(_trailingZeros, '');
    final wholeKm = double.parse(match[1]!);
    if (wholeKm < _minimumTargetDistanceKm ||
        wholeKm > _maximumTargetDistanceKm ||
        (wholeKm == _maximumTargetDistanceKm &&
            significantFraction.isNotEmpty)) {
      return (km: null, error: 'Enter a distance from 3 to 100 km.');
    }
    if (significantFraction.isNotEmpty && significantFraction != '5') {
      return (km: null, error: 'Use 0.5 km steps, such as 4.5 km.');
    }
    return (km: wholeKm + (significantFraction == '5' ? 0.5 : 0), error: null);
  }

  bool _updateDistance(String input, {bool showError = false}) {
    final parsed = _parseDistance(input);
    final isValid = parsed.km != null;
    final error = showError ? parsed.error : null;
    final distance = parsed.km ?? _targetDistanceKm;
    if (isValid != _distanceInputIsValid ||
        error != _distanceError ||
        distance != _targetDistanceKm) {
      setState(() {
        _distanceInputIsValid = isValid;
        _distanceError = error;
        _targetDistanceKm = distance;
      });
    }
    return isValid;
  }

  Future<void> _handleGenerateRoutes() async {
    if (_isGenerating) return;
    if (!_updateDistance(_distanceController.text, showError: true)) {
      _distanceFocusNode.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final fieldContext = _distanceFieldKey.currentContext;
        if (!mounted || fieldContext == null || _distanceError == null) return;
        Scrollable.ensureVisible(fieldContext);
      });
      return;
    }
    FocusScope.of(context).unfocus();
    final distance = _targetDistanceKm;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    setState(() {
      _isGenerating = true;
      _errorMessage = null;
      _suggestedKm = null;
    });

    try {
      if (await DeviceConnectivity.isOffline()) {
        throw Exception(DeviceConnectivity.offlineRouteMessage);
      }
      if (!mounted) return;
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

      final position = await LocationService.getPlanningStartLocation();
      if (position == null) {
        throw Exception(
            'Could not determine current GPS position. Please check your signal and try again.');
      }

      // 2. Call backend Route Generation API
      final routes = await ApiService.generateRoutes(
        activity: widget.activity,
        corridorId: _corridor?.id,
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

      setState(() {
        _plannedRoute = routes.first;
        _isGenerating = false;
      });
      final suggested = await Navigator.pushNamed(
        context,
        '/recommended_routes',
        arguments: {
          'routes': routes,
          'activity': widget.activity,
          'targetDistanceKm': distance,
          'currentLocation': position,
        },
      );
      if (mounted && suggested is double) {
        setState(() => _isGenerating = false);
        _selectPreset(suggested);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _suggestedKm = e is CorridorDistanceException ? e.suggestedKm : null;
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
