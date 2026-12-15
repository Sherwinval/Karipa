import '../widgets/favorite_route_button.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import '../models/route_model.dart';
import '../services/api_service.dart';
import '../services/active_recording_draft_store.dart';
import '../services/unit_preferences.dart';
import '../theme/design_tokens.dart';
import '../widgets/activity_confirmation_dialog.dart';
import '../widgets/route_map_widget.dart';
import '../widgets/activity/activity_review_metrics.dart';
import '../widgets/activity/activity_save_actions.dart';

class ActivityCompleteScreen extends StatefulWidget {
  final String activityType;
  final String recordingMode;
  final double distanceKm;
  final int durationSeconds;
  final int totalElapsedSeconds;
  final DateTime startedAt;
  final DateTime completedAt;
  final String paceOrSpeed;
  final double? averagePaceSecondsPerKm;
  final double? averageSpeedKmh;
  final double? calories;
  final String? calorieUnavailableReason;
  final String? calorieMetCode;
  final double? calorieMetValue;
  final double? calorieWeightKg;
  final double? calorieDurationMinutes;
  final String? calorieMethodVersion;
  final PathRoute? route;
  final List<LatLng> gpsPoints;
  final List<Map<String, dynamic>> gpsData;
  final String idempotencyKey;
  final ActiveRecordingDraftStore? draftStore;
  final List<Map<String, int>> timePerKm;

  ActivityCompleteScreen({
    super.key,
    required this.activityType,
    this.recordingMode = 'plan_route',
    required this.distanceKm,
    required this.durationSeconds,
    int? totalElapsedSeconds,
    DateTime? startedAt,
    DateTime? completedAt,
    required this.paceOrSpeed,
    this.averagePaceSecondsPerKm,
    this.averageSpeedKmh,
    required this.calories,
    this.calorieUnavailableReason,
    this.calorieMetCode,
    this.calorieMetValue,
    this.calorieWeightKg,
    this.calorieDurationMinutes,
    this.calorieMethodVersion,
    this.route,
    required this.gpsPoints,
    this.gpsData = const [],
    this.idempotencyKey = '',
    this.draftStore,
    this.timePerKm = const [],
  })  : totalElapsedSeconds = totalElapsedSeconds ?? durationSeconds,
        startedAt = startedAt ?? DateTime.now(),
        completedAt = completedAt ?? DateTime.now();

  @override
  State<ActivityCompleteScreen> createState() => _ActivityCompleteScreenState();
}

class _ActivityCompleteScreenState extends State<ActivityCompleteScreen> {
  final _actionsKey = GlobalKey();
  bool _isSaving = false;
  bool _isSaved = false;
  bool _savedLocally = false;
  bool _pendingSync = false;
  String? _saveError;

  bool get _isFreeRecording => widget.recordingMode == 'free_recording';

  Map<String, dynamic>? get _routeSummary {
    final route = widget.route;
    if (_isFreeRecording || route == null) return null;
    return {
      ...route.toJson(),
      'id': route.id,
      'name': route.name,
      'activityType': route.activityType,
      'distanceKm': route.distanceKm,
      'targetDistanceKm': route.targetDistanceKm,
      'absoluteDistanceDeviationKm': route.absoluteDistanceDeviationKm,
      'percentageDistanceDeviation': route.percentageDistanceDeviation,
      'rankingSource': route.rankingSource,
    };
  }

  String _formatDuration(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final remainder = seconds % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
  }

  Future<void> _saveActivity() async {
    if (_isSaving || _isSaved) return;
    setState(() {
      _isSaving = true;
      _saveError = null;
    });

    try {
      final result = await ApiService.saveActivity(
        activityType: widget.activityType,
        recordingMode: widget.recordingMode,
        distanceMeters: widget.distanceKm * 1000,
        durationSeconds: widget.durationSeconds,
        totalElapsedSeconds: widget.totalElapsedSeconds,
        targetDistanceMeters: _isFreeRecording || widget.route == null
            ? null
            : widget.route!.targetDistanceKm * 1000,
        routeData: _routeSummary,
        averagePaceSecondsPerKm: widget.averagePaceSecondsPerKm,
        averageSpeedKmh: widget.averageSpeedKmh,
        calories: widget.calories,
        calorieMetCode: widget.calorieMetCode,
        calorieMetValue: widget.calorieMetValue,
        calorieWeightKg: widget.calorieWeightKg,
        calorieDurationMinutes: widget.calorieDurationMinutes,
        calorieMethodVersion: widget.calorieMethodVersion,
        idempotencyKey: widget.idempotencyKey,
        startedAt: widget.startedAt,
        completedAt: widget.completedAt,
        gpsData: widget.gpsData,
        timePerKm: widget.timePerKm,
      );
      if (result['success'] != true) {
        throw Exception(result['message'] ?? 'The activity was not saved.');
      }
      await widget.draftStore?.clear(widget.idempotencyKey);
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _isSaved = true;
        _savedLocally = result['localOnly'] == true;
        _pendingSync = result['pendingSync'] == true;
      });
      _revealActionFeedback();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _saveError = error.toString().replaceFirst('Exception: ', '');
      });
      _revealActionFeedback();
    }
  }

  void _revealActionFeedback() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final actions = _actionsKey.currentContext;
      if (actions != null && Scrollable.maybeOf(actions) != null) {
        Scrollable.ensureVisible(actions, alignment: 1);
      }
    });
  }

  Future<void> _discardActivity() async {
    if (_isSaved || _isSaving) return;
    final discard = await showDialog<bool>(
      context: context,
      builder: (_) => const ActivityConfirmationDialog(
        title: 'Discard activity?',
        message: 'You’ll lose this recording and its metrics.',
        cancelLabel: 'Keep reviewing',
        confirmLabel: 'Discard activity',
        destructive: true,
      ),
    );
    if (discard != true || !mounted) return;
    setState(() => _isSaving = true);
    try {
      await widget.draftStore?.clear(widget.idempotencyKey);
      if (mounted) {
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not discard the recording.')),
      );
    }
  }

  bool get _isCycling => widget.activityType.toLowerCase() == 'cycling';

  static final _paceOrSpeedWithUnit =
      RegExp(r'^(\S+) (min/km|min/mi|/km|/mi|km/h|mph)$');

  @override
  Widget build(BuildContext context) {
    final units = context.watch<UnitPreferences>();
    final theme = Theme.of(context);
    return PopScope(
      canPop: _isSaved,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _discardActivity();
      },
      child: Scaffold(
        backgroundColor: theme.colorScheme.surface,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final margin = AppSpacing.pageMargin(constraints.maxWidth);
              final pinActions = constraints.maxHeight >= 540 &&
                  MediaQuery.textScalerOf(context).scale(16) <= 20;
              final actions = ActivitySaveActions(
                actionsKey: _actionsKey,
                saveError: _saveError,
                isSaved: _isSaved,
                savedLocally: _savedLocally,
                pendingSync: _pendingSync,
                isSaving: _isSaving,
                onSave: _saveActivity,
                onDiscard: _discardActivity,
              );
              return Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        margin,
                        AppSpacing.xl,
                        margin,
                        AppSpacing.xl,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: AppSizes.contentMaxWidth,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ..._buildReview(context, units),
                              if (!pinActions) ...[
                                const SizedBox(height: AppSpacing.xl),
                                actions,
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (pinActions)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(
                            color: theme.colorScheme.outlineVariant
                                .withValues(alpha: 0.18),
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          margin,
                          AppSpacing.md,
                          margin,
                          AppSpacing.sm,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: AppSizes.contentMaxWidth,
                            ),
                            child: actions,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _buildReview(BuildContext context, UnitPreferences units) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final activity = widget.activityType;
    final activityLabel = activity.isEmpty
        ? 'Activity'
        : '${activity[0].toUpperCase()}${activity.substring(1).toLowerCase()}';
    final route = _isFreeRecording ? null : widget.route;
    final routePoints = route?.coordinates ?? const <LatLng>[];
    final paceOrSpeed = _paceOrSpeedWithUnit.firstMatch(widget.paceOrSpeed);

    return [
      if (route != null)
        Align(
            alignment: Alignment.centerRight,
            child: FavoriteRouteButton(route: route)),
      Semantics(
        header: true,
        child: Text('Review activity', style: theme.textTheme.headlineSmall),
      ),
      const SizedBox(height: AppSpacing.xs),
      Text(
        '$activityLabel · ${_isFreeRecording ? 'Free recording' : 'Planned route'}',
        style: muted,
      ),
      if (!_isSaved) ...[
        const SizedBox(height: AppSpacing.md),
        Text(
          'Not saved yet',
          style: theme.textTheme.labelLarge,
        ),
      ],
      const SizedBox(height: AppSpacing.xl),
      ActivityReviewMetrics(metrics: [
        ActivityReviewMetric(
          label: 'GPS distance',
          value: units.distanceFromKm(widget.distanceKm).toStringAsFixed(2),
          unit: units.distanceUnit,
          icon: Icons.straighten,
        ),
        ActivityReviewMetric(
          label: 'Active duration',
          value: _formatDuration(widget.durationSeconds),
          icon: Icons.timer_outlined,
        ),
        ActivityReviewMetric(
          label: 'Total elapsed',
          value: _formatDuration(widget.totalElapsedSeconds),
          icon: Icons.schedule,
        ),
        ActivityReviewMetric(
          label: _isCycling ? 'Average speed' : 'Average pace',
          value: paceOrSpeed?.group(1) ?? widget.paceOrSpeed,
          unit: paceOrSpeed?.group(2),
          icon: Icons.speed,
        ),
      ]),
      if (widget.gpsPoints.isNotEmpty || routePoints.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.xl),
        SizedBox(
          height: 148,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadii.panel),
            child: RouteMapWidget(
              routePoints: routePoints,
              trackedPoints: widget.gpsPoints,
              interactive: false,
              initialZoom: 14.2,
            ),
          ),
        ),
      ],
      if (route != null) ...[
        const SizedBox(height: AppSpacing.lg),
        Text('Planned route', style: theme.textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Network distance ${units.formatDistance(route.distanceKm)} · '
          'Target ${units.formatDistance(route.targetDistanceKm)}\n'
          'Deviation ${units.formatDistance(route.absoluteDistanceDeviationKm)} '
          '(${route.percentageDistanceDeviation.toStringAsFixed(1)}%)',
          style: muted,
        ),
      ],
      const SizedBox(height: AppSpacing.xl),
      Text('Estimated gross calories', style: theme.textTheme.titleSmall),
      const SizedBox(height: AppSpacing.xs),
      Text(
        widget.calories == null
            ? 'Unavailable'
            : '${widget.calories!.toStringAsFixed(0)} kcal · estimate',
        style: theme.textTheme.titleMedium,
      ),
      const SizedBox(height: AppSpacing.xs),
      Text(
        widget.calories == null
            ? widget.calorieUnavailableReason ??
                'Valid weight and supported activity context are required.'
            : 'Provisional MET ${widget.calorieMetCode ?? 'unknown'} '
                '(${widget.calorieMetValue?.toStringAsFixed(1) ?? 'unknown'} MET) '
                '× ${widget.calorieWeightKg == null ? 'unknown weight' : units.weightFromKg(widget.calorieWeightKg!).toStringAsFixed(1)} '
                '${units.weightUnit} × ${widget.calorieDurationMinutes?.toStringAsFixed(2) ?? 'unknown'} '
                'counted minutes / 60. Adviser review is pending.',
        style: muted,
      ),
    ];
  }
}
