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
import '../services/recording_notification_service.dart';
import '../services/route_progress_tracker.dart';
import '../services/active_recording_draft_store.dart';
import '../services/auth_service.dart';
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
  final ActiveRecordingDraft? draft;
  final DateTime Function()? now;

  const ActiveTrackingScreen({
    super.key,
    this.route,
    required this.activity,
    this.recordingMode = 'plan_route',
    this.initialPosition,
    this.draft,
    this.now,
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
  bool get _isPaused => _draft?.isPaused ?? false;
  bool _isFinished = false;
  bool _hasStarted = true;

  // Real GPS & movement data
  StreamSubscription<RecordedPoint>? _locationSubscription;
  Timer? _gpsFreshnessTimer;
  bool _startingGps = false;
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
  Timer? _timer;
  final _metricTick = ValueNotifier(0);
  ActiveRecordingDraft? _draft;
  late final ActiveRecordingDraftStore _draftStore;
  late final RecordingNotificationService _notification;
  int _checkpointPoints = 0;
  String? _draftError;

  DateTime get _now => (widget.now?.call() ?? DateTime.now()).toUtc();
  double get _traveledDistanceMeters => _draft?.distanceMeters ?? 0;
  double get _traveledDistanceKm => _traveledDistanceMeters / 1000;
  int get _activeSeconds => (_draft?.activeMilliseconds(_now) ?? 0) ~/ 1000;
  int get _totalElapsedSeconds => _draft?.elapsedSeconds(_now) ?? 0;

  bool get _isCycling => widget.activity.toLowerCase() == 'cycling';

  CalorieEstimateResult get _calorieResult => estimateGrossSessionCalories(
        activityType: widget.activity,
        weightKg: _draft?.weightKg,
        distanceMeters: _traveledDistanceMeters,
        durationSeconds: _activeSeconds,
        acceptedGpsFixCount: _draft?.points.length ?? 0,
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
    _draft = widget.draft;
    _draftStore = ActiveRecordingDraftStore(
        context.read<AuthService?>()?.recordingOwner ?? 'guest');
    _notification = RecordingNotificationService(
      units: context.read<UnitPreferences>(),
      onPauseChanged: (paused) {
        if (paused != _isPaused) _togglePause();
      },
      onOpen: () {
        final route = ModalRoute.of(context);
        if (route != null) {
          Navigator.of(context).popUntil((item) => item == route);
        }
      },
      onStop: () => unawaited(_finishAndReviewActivity()),
    );
    _hasStarted = _draft != null || !_isFreeRecording;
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
  }

  void _startRecording() {
    if (_hasStarted || _isFinished) return;
    setState(() => _hasStarted = true);
    _beginRecordingSession();
  }

  void _beginRecordingSession() {
    final weight = context.read<AuthService?>()?.cachedProfile['weightKg'];
    final draft = _draft ??= ActiveRecordingDraft(
      recordingMode: _isFreeRecording ? 'free' : 'planned',
      activityType: widget.activity,
      startedAtUtc: _now,
      route: widget.route,
      weightKg: weight is num ? weight.toDouble() : null,
    );
    for (final point in draft.points) {
      _currentPosition = point.toLatLng();
      _trackedLatLngs.add(point.toLatLng());
      _updateNavigation(point);
      _lastAcceptedGpsAt = point.timestamp;
    }
    if (_navigationFix case final fix? when draft.points.isEmpty) {
      _updateNavigation(fix);
    }
    if (draft.completedAtUtc != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_finishAndReviewActivity());
      });
      return;
    }
    ActiveRecordingDraftStore.isRecording.value = true;
    unawaited(_checkpoint());
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _metricTick.value++;
      _refreshNotification();
      if (timer.tick % ActiveRecordingDraftStore.checkpointInterval.inSeconds ==
          0) {
        unawaited(_checkpoint());
      }
    });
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

  Future<void> _checkpoint() async {
    _checkpointPoints = 0;
    try {
      await _draftStore.save(_draft!);
      if (mounted && _draftError != null) setState(() => _draftError = null);
    } catch (_) {
      if (mounted) {
        setState(() => _draftError = 'Could not back up this recording.');
      }
    }
  }

  Future<void> _startGpsStream() async {
    if (_isFinished ||
        _startingGps ||
        (!_notification.needsStart &&
            (_isPaused || _locationSubscription != null))) {
      return;
    }
    _startingGps = true;
    LocationStatus permissionStatus;
    try {
      permissionStatus = await LocationService.checkAndRequestPermission();
    } catch (_) {
      permissionStatus = LocationStatus.error;
    } finally {
      _startingGps = false;
    }
    if (!mounted || _isFinished) return;
    if (permissionStatus != LocationStatus.ready) {
      setState(
          () => _locationMessage = _locationStatusMessage(permissionStatus));
      return;
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!_notification.isActive &&
        lifecycle != null &&
        lifecycle != AppLifecycleState.resumed) {
      return;
    }
    if (_notification.needsStart) _notification.start(_notificationStats);
    if ((_isPaused && !_notification.isActive) ||
        _locationSubscription != null) {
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

          _draft!.addPoint(recordedPoint, _previousDistancePoint);
          if (++_checkpointPoints >=
              ActiveRecordingDraftStore.checkpointPoints) {
            unawaited(_checkpoint());
          }
          _updateNavigation(recordedPoint);
          _previousDistancePoint = recordedPoint;
          _trackedLatLngs.add(recordedPoint.toLatLng());
          _lastAcceptedGpsAt = recordedPoint.timestamp;
          _locationMessage = null;
        });
        _refreshNotification();
      },
      onDone: () => _locationSubscription = null,
      onError: (Object error) {
        unawaited(_handleGpsStreamError());
      },
    );
  }

  void _refreshNotification() {
    if (_notification.isActive) _notification.update(_notificationStats);
  }

  RecordingNotificationStats get _notificationStats =>
      RecordingNotificationStats(
        activity: widget.activity,
        freeRecording: _isFreeRecording,
        paused: _isPaused,
        distanceMeters: _traveledDistanceMeters,
        elapsed: _formattedActiveTime,
        paceOrSpeed: _formattedPaceOrSpeed,
        routeName: widget.route?.name,
        remainingMeters: _progress?.remainingMeters ??
            (widget.route == null ? null : widget.route!.distanceKm * 1000),
        offRoute: (_progress?.offRouteDistanceMeters ?? 0) > 35,
        turn: _progress?.nextTurn,
      );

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
    setState(() {
      _draft!.togglePause(_now);
      _previousDistancePoint = null;
      _heading.resetMovement();
      _eta.clear();
    });
    _refreshNotification();
    unawaited(_checkpoint());
    if (!_isPaused) unawaited(_startGpsStream());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_hasStarted || _isFinished) return;
    if (state == AppLifecycleState.paused) unawaited(_checkpoint());
    if (state == AppLifecycleState.resumed) {
      _metricTick.value++;
      unawaited(_startGpsStream());
    }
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
      await _finishAndReviewActivity();
    }
  }

  Future<void> _finishAndReviewActivity() async {
    if (_isFinished || !mounted) return;
    _isFinished = true;
    _notification.stop();
    final draft = _draft!;
    final completedAt = draft.completedAtUtc ??= _now;
    _timer?.cancel();
    _gpsFreshnessTimer?.cancel();
    unawaited(_locationSubscription?.cancel());
    await _checkpoint();
    if (!mounted) return;
    final gpsDataList = draft.points.map((p) => p.toJson()).toList();
    Navigator.pushReplacementNamed(
      context,
      '/activity_complete',
      arguments: {
        'activityType': widget.activity,
        'recordingMode': widget.recordingMode,
        'distanceKm': _traveledDistanceKm,
        'durationSeconds': _activeSeconds,
        'activeDurationSeconds': _activeSeconds,
        'totalElapsedSeconds': _totalElapsedSeconds,
        'startedAt': draft.startedAtUtc,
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
        'idempotencyKey': draft.idempotencyKey,
        'timePerKm': draft.timePerKm,
        'draftStore': _draftStore,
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
    _notification.stop();
    _timer?.cancel();
    _locationSubscription?.cancel();
    _gpsFreshnessTimer?.cancel();
    if (_draft != null) ActiveRecordingDraftStore.isRecording.value = false;
    _metricTick.dispose();
    _trackingScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _buildRecordingScreen(context);
}
