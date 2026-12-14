import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme/design_tokens.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../models/route_model.dart';
import '../services/location_service.dart';
import '../services/navigation_heading_tracker.dart';
import '../services/route_progress_tracker.dart';
import '../services/api_service.dart';
import '../services/calorie_estimation_service.dart';
import '../widgets/activity_confirmation_dialog.dart';
import '../widgets/route_map_widget.dart';
import '../widgets/map/navigation_bottom_hud.dart';
import '../widgets/map/navigation_top_banner.dart';
import '../services/unit_preferences.dart';

part 'active_tracking_view.dart';
part 'active_tracking_widgets.dart';

class ActiveTrackingScreen extends StatefulWidget {
  final PathRoute? route;
  final String activity;
  final String recordingMode;
  final Position? initialPosition;

  const ActiveTrackingScreen({
    super.key,
    this.route,
    required this.activity,
    this.recordingMode = 'plan_route',
    this.initialPosition,
  });

  @override
  State<ActiveTrackingScreen> createState() => _ActiveTrackingScreenState();
}

class _ActiveTrackingScreenState extends State<ActiveTrackingScreen>
    with WidgetsBindingObserver {
  bool _showStats = false;
  final _trackingScrollController = ScrollController();

  void _selectStats(bool selected) {
    if (_showStats == selected) return;
    if (_trackingScrollController.hasClients) {
      _trackingScrollController.jumpTo(0);
    }
    setState(() => _showStats = selected);
  }

  // Activity state
  bool _isPaused = false;
  bool _isFinished = false;
  bool _hasStarted = true;

  // Real GPS & movement data
  StreamSubscription<RecordedPoint>? _locationSubscription;
  Timer? _gpsFreshnessTimer;
  final List<RecordedPoint> _recordedGpsPoints = [];
  RecordedPoint? _previousDistancePoint;
  final List<LatLng> _trackedLatLngs = [];
  LatLng? _currentPosition;
  RecordedPoint? _navigationFix;
  final _heading = NavigationHeadingTracker();
  final _eta = NavigationEta();
  RouteProgressTracker? _progress;
  DateTime? _lastAcceptedGpsAt;
  String? _locationMessage;
  static const _inaccurateFixMessage =
      'GPS accuracy is too low to record this fix. Distance uses accurate GPS fixes only.';
  static const _staleFixMessage =
      'No recent accurate GPS fix. Recorded distance is not increasing until location updates resume.';
  static const _backgroundPauseMessage =
      'Recording paused because Karipa left the foreground. Background tracking is not supported; resume manually when the app is open.';

  // Active duration tracking (excluding paused intervals)
  Timer? _timer;
  final _metricTick = ValueNotifier(0);
  final Stopwatch _activeStopwatch = Stopwatch();
  final Stopwatch _elapsedStopwatch = Stopwatch();
  DateTime _startedAt = DateTime.now();
  late final String _idempotencyKey;

  // Live metrics
  double _traveledDistanceMeters = 0.0;
  double? _profileWeightKg;
  bool _profileWeightLoadFailed = false;

  double get _traveledDistanceKm => _traveledDistanceMeters / 1000.0;
  int get _activeSeconds => _activeStopwatch.elapsed.inSeconds;
  int get _totalElapsedSeconds => _elapsedStopwatch.elapsed.inSeconds;

  bool get _isCycling => widget.activity.toLowerCase() == 'cycling';

  CalorieEstimateResult get _calorieResult => estimateGrossSessionCalories(
        activityType: widget.activity,
        weightKg: _profileWeightKg,
        distanceMeters: _traveledDistanceMeters,
        durationSeconds: _activeSeconds,
        acceptedGpsFixCount: _recordedGpsPoints.length,
      );

  GrossCalorieEstimate? get _calorieEstimate => _calorieResult.estimate;

  double? get _estimatedGrossCalories => _calorieEstimate?.calories;

  // Pace in seconds per km
  double get _paceSecondsPerKm {
    if (_traveledDistanceKm < 0.05 || _activeSeconds < 5) return 0.0;
    return _activeSeconds / _traveledDistanceKm;
  }

  // Speed in km/h
  double get _speedKmh {
    if (_activeSeconds < 5 || _traveledDistanceKm < 0.05) return 0.0;
    final hours = _activeSeconds / 3600.0;
    return _traveledDistanceKm / hours;
  }

  String get _formattedPaceOrSpeed {
    final units = context.read<UnitPreferences>();
    if (_isCycling) {
      return units.formatSpeed(_speedKmh);
    }
    if (_paceSecondsPerKm == 0.0) return '--:-- ${units.paceUnit}';
    return units.formatPace(_paceSecondsPerKm / 60);
  }

  String get _formattedActiveTime {
    final h = _activeSeconds ~/ 3600;
    final m = (_activeSeconds % 3600) ~/ 60;
    final s = _activeSeconds % 60;
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _hasStarted = !_isFreeRecording;
    final route = widget.route;
    if (!_isFreeRecording && route != null && route.coordinates.length > 1) {
      final progress = RouteProgressTracker(route.coordinates);
      if (progress.points.length > 1) _progress = progress;
    }

    if (widget.initialPosition != null) {
      _currentPosition = LatLng(
        widget.initialPosition!.latitude,
        widget.initialPosition!.longitude,
      );
      final fix = RecordedPoint.fromPosition(widget.initialPosition!);
      if (fix.accuracy <= 30) _navigationFix = fix;
    }

    if (_hasStarted) _beginRecordingSession();
    _loadProfileWeight();
  }

  void _startRecording() {
    if (_hasStarted || _isFinished) return;
    setState(() => _hasStarted = true);
    _beginRecordingSession();
  }

  void _beginRecordingSession() {
    _startedAt = DateTime.now();
    _idempotencyKey = 'tracking-${_startedAt.toUtc().microsecondsSinceEpoch}';
    _activeStopwatch.start();
    _elapsedStopwatch.start();
    if (_navigationFix case final fix?) _updateNavigation(fix);
    _startActiveTimer();
    unawaited(_startGpsStream());
    _gpsFreshnessTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      final lastUpdate = _lastAcceptedGpsAt;
      if (_isPaused || lastUpdate == null || !mounted) return;
      if (DateTime.now().difference(lastUpdate) > const Duration(seconds: 15)) {
        setState(() {
          _locationMessage = _staleFixMessage;
        });
      }
    });
  }

  void _startActiveTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) _metricTick.value++;
    });
  }

  Future<void> _loadProfileWeight() async {
    try {
      final profile = await ApiService.getProfile();
      final value = profile['weightKg'];
      if (!mounted) return;
      setState(() {
        _profileWeightKg = value is num ? value.toDouble() : null;
        _profileWeightLoadFailed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _profileWeightKg = null;
        _profileWeightLoadFailed = true;
      });
    }
  }

  Future<void> _startGpsStream() async {
    if (_isFinished) return;
    _locationSubscription?.cancel();
    final permissionStatus = await LocationService.checkAndRequestPermission();
    if (!mounted || _isFinished) return;
    if (permissionStatus != LocationStatus.ready) {
      setState(
          () => _locationMessage = _locationStatusMessage(permissionStatus));
      return;
    }

    _locationSubscription = LocationService.getTrackingStream().listen(
      (recordedPoint) {
        if (_isPaused || _isFinished) return;

        setState(() {
          _currentPosition = recordedPoint.toLatLng();

          if (recordedPoint.accuracy > 30.0) {
            _locationMessage = _inaccurateFixMessage;
            return;
          }

          final lastPoint = _previousDistancePoint;
          if (lastPoint != null) {
            _traveledDistanceMeters +=
                GpsSegmentDistance.acceptedMeters(lastPoint, recordedPoint);
          }

          _recordedGpsPoints.add(recordedPoint);
          _updateNavigation(recordedPoint);
          _previousDistancePoint = recordedPoint;
          _trackedLatLngs.add(recordedPoint.toLatLng());
          _lastAcceptedGpsAt = recordedPoint.timestamp;
          _locationMessage = null;
        });
      },
      onError: (Object error) {
        unawaited(_handleGpsStreamError());
      },
    );
  }

  void _updateNavigation(RecordedPoint fix) {
    _navigationFix = fix;
    _heading.update(fix);
    _progress?.update(fix.toLatLng());
    _eta.add(fix);
  }

  Future<void> _handleGpsStreamError() async {
    try {
      final status = await LocationService.checkPermission();
      if (!mounted) return;
      setState(() {
        _locationMessage = status == LocationStatus.ready
            ? 'GPS updates stopped. Recorded distance is based only on fixes already received.'
            : _locationStatusMessage(status);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _locationMessage =
            'GPS is unavailable. Recorded distance is based only on fixes already received.';
      });
    }
  }

  String _locationStatusMessage(LocationStatus status) {
    return switch (status) {
      LocationStatus.serviceDisabled =>
        'Location services are off. Turn on GPS to record additional distance.',
      LocationStatus.permissionDenied =>
        'Location permission is denied. Allow access in device settings to resume GPS recording.',
      LocationStatus.permissionDeniedForever =>
        'Location permission is blocked. Allow access in device settings to resume GPS recording.',
      LocationStatus.lowAccuracy =>
        'GPS accuracy is low. Recorded distance will not include inaccurate fixes.',
      LocationStatus.error =>
        'GPS is unavailable. Recorded distance will not be replaced by planned route distance.',
      LocationStatus.ready => 'GPS is ready.',
    };
  }

  void _togglePause() {
    if (!_hasStarted || _isFinished) return;
    final wasPaused = _isPaused;
    if (_isPaused) {
      _activeStopwatch.start();
    } else {
      _activeStopwatch.stop();
    }
    setState(() {
      _isPaused = !_isPaused;
      _previousDistancePoint = null;
      _heading.resetMovement();
      _eta.clear();
    });
    if (wasPaused) unawaited(_startGpsStream());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive ||
        !_hasStarted ||
        _isPaused ||
        _isFinished) {
      return;
    }
    _activeStopwatch.stop();
    setState(() {
      _isPaused = true;
      _previousDistancePoint = null;
      _heading.resetMovement();
      _eta.clear();
      _locationMessage = _backgroundPauseMessage;
    });
  }

  Future<void> _confirmFinishActivity() async {
    if (_isFinished) return;
    if (!_hasStarted) {
      Navigator.maybePop(context);
      return;
    }
    final shouldFinish = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const ActivityConfirmationDialog(
        title: 'Finish recording?',
        message:
            'Your recording will stop. You can review the activity before saving it.',
        cancelLabel: 'Back to activity',
        confirmLabel: 'Finish & review',
      ),
    );

    if (shouldFinish == true) {
      _finishAndReviewActivity();
    }
  }

  void _finishAndReviewActivity() {
    if (_isFinished) return;
    _activeStopwatch.stop();
    _elapsedStopwatch.stop();
    _isPaused = true;
    _isFinished = true;
    _timer?.cancel();
    unawaited(_locationSubscription?.cancel());
    _gpsFreshnessTimer?.cancel();
    final completedAt = DateTime.now();
    final gpsDataList = _recordedGpsPoints.map((p) => p.toJson()).toList();
    Navigator.pushReplacementNamed(
      context,
      '/activity_complete',
      arguments: {
        'activityType': widget.activity,
        'recordingMode': widget.recordingMode,
        'distanceKm': _traveledDistanceKm,
        'durationSeconds': _activeSeconds,
        'activeDurationSeconds': _activeSeconds,
        'totalElapsedSeconds': completedAt.difference(_startedAt).inSeconds,
        'startedAt': _startedAt,
        'completedAt': completedAt,
        'paceOrSpeed': _formattedPaceOrSpeed,
        'averagePaceSecondsPerKm':
            _isCycling || _paceSecondsPerKm == 0 ? null : _paceSecondsPerKm,
        'averageSpeedKmh': !_isCycling || _speedKmh == 0 ? null : _speedKmh,
        'calories': _estimatedGrossCalories,
        'calorieUnavailableReason': _calorieResult.unavailableReason,
        'calorieMetCode': _calorieEstimate?.metCode,
        'calorieMetValue': _calorieEstimate?.metValue,
        'calorieWeightKg': _calorieEstimate?.weightKg,
        'calorieDurationMinutes': _calorieEstimate?.durationMinutes,
        'calorieMethodVersion': _calorieEstimate?.methodVersion,
        'route': widget.route,
        'idempotencyKey': _idempotencyKey,
        'gpsData': gpsDataList,
        'gpsPoints': _trackedLatLngs,
      },
    );
  }

  bool get _isFreeRecording => widget.recordingMode == 'free_recording';

  String _formatSeconds(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final remainder = seconds % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _locationSubscription?.cancel();
    _gpsFreshnessTimer?.cancel();
    _metricTick.dispose();
    _trackingScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _buildRecordingScreen(context);
}
