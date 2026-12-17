import '../models/route_model.dart';
import '../widgets/favorite_route_button.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import '../models/activity_model.dart';
import '../theme/design_tokens.dart';
import '../theme/map_polyline_style.dart';
import '../widgets/activity_feed_entry.dart';
import '../widgets/activity/workout_summary.dart';
import '../widgets/map/route_preview_geometry.dart';
import '../widgets/route_map_widget.dart';
import '../services/api_service.dart';
import 'package:provider/provider.dart';
import '../services/unit_preferences.dart';

class ActivityDetailsScreen extends StatefulWidget {
  final ActivityModel activity;

  const ActivityDetailsScreen({super.key, required this.activity});

  @override
  State<ActivityDetailsScreen> createState() => _ActivityDetailsScreenState();
}

class _ActivityDetailsScreenState extends State<ActivityDetailsScreen> {
  bool _isDeleting = false;

  Future<void> _handleDelete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Activity?'),
        content: const Text(
            'Are you sure you want to permanently delete this workout? This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _isDeleting = true);
    final ok = await ApiService.deleteActivity(widget.activity.id);

    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _isDeleting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Failed to delete activity. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final units = context.watch<UnitPreferences>();
    final activity = widget.activity;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted =
        theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final isCycling = activity.activityType.toLowerCase() == 'cycling';
    final isFree = activity.recordingMode == 'free_recording';
    final route = activity.routeData;
    final routePoints = <LatLng>[];
    final geometry = route?['geometry'];
    if (geometry is Map && geometry['coordinates'] is List) {
      for (final coordinate in geometry['coordinates'] as List) {
        if (coordinate is List && coordinate.length >= 2) {
          routePoints.add(LatLng((coordinate[1] as num).toDouble(),
              (coordinate[0] as num).toDouble()));
        }
      }
    }
    final planned = RoutePreviewGeometry(routePoints);
    final tracked = RoutePreviewGeometry(activity.gpsPoints);
    final showMap = routePoints.isNotEmpty || activity.gpsPoints.isNotEmpty;
    final canFavorite =
        activity.recordingMode == 'plan_route' && routePoints.length >= 2;
    final canDelete = !activity.id.startsWith('pending-');
    final title = '${activityDisplayName(activity.activityType)} workout';
    final titleStyle =
        theme.appBarTheme.titleTextStyle ?? theme.textTheme.titleLarge!;
    final media = MediaQuery.of(context);
    final titleMeasure = TextPainter(
      text: TextSpan(text: title, style: titleStyle),
      textDirection: Directionality.of(context),
      textScaler: media.textScaler,
    )..layout();
    final actionWidth =
        AppSizes.touchTarget * ((canFavorite ? 1 : 0) + (canDelete ? 1 : 0));
    final leadingWidth = ModalRoute.of(context)?.impliesAppBarDismissal == true
        ? kToolbarHeight
        : 0;
    final inlineTitle = titleMeasure.width <=
            media.size.width -
                media.padding.horizontal -
                leadingWidth -
                actionWidth -
                2 * AppSpacing.lg &&
        titleMeasure.height <= kToolbarHeight - AppSpacing.sm;
    titleMeasure.dispose();

    final started = activity.startedAt.toLocal();
    final target = activity.targetDistanceKm;
    final networkDistance = route?['distanceKm'];
    final deviationKm = route?['absoluteDistanceDeviationKm'];
    final deviationPercent = route?['percentageDistanceDeviation'];
    final speed = activity.averageSpeedKmh;
    final average = isCycling
        ? speed == null
            ? 'Unavailable'
            : units.formatSpeed(speed)
        : units.formatPace(activity.averagePaceMinPerKm ?? 0);
    final extra = [
      (
        label: 'Total elapsed',
        value: _formatDuration(activity.totalElapsedSeconds)
      ),
      if (!isFree && target != null)
        (label: 'Target distance', value: units.formatDistance(target)),
      if (!isFree && networkDistance is num)
        (
          label: 'Planned network distance',
          value: units.formatDistance(networkDistance.toDouble())
        ),
      if (!isFree && deviationKm is num && deviationPercent is num)
        (
          label: 'Target deviation',
          value:
              '${units.formatDistance(deviationKm.toDouble())} (${deviationPercent.toStringAsFixed(1)}%)'
        ),
      (
        label: 'Est. gross calories',
        value: activity.calories == null
            ? 'Unavailable'
            : '${activity.calories!.toStringAsFixed(0)} kcal',
      ),
      if (activity.calories != null)
        (label: 'Calorie estimate status', value: 'Provisional'),
    ];
    final calorieExplanation = activity.calories == null
        ? 'No calorie estimate is available because a valid weight, measured movement, or applicable published activity/intensity context was unavailable. Other activity metrics are unaffected.'
        : activity.calorieMetCode == null
            ? 'This saved estimate has no calculation-basis metadata, so its method cannot be verified.'
            : 'Provisional MET ${activity.calorieMetCode} (${activity.calorieMetValue?.toStringAsFixed(1) ?? 'unknown'}), ${activity.calorieWeightKg == null ? 'unknown' : units.weightFromKg(activity.calorieWeightKg!).toStringAsFixed(1)} ${units.weightUnit} × ${activity.calorieDurationMinutes?.toStringAsFixed(2) ?? 'unknown'} counted minutes / 60. Method: ${activity.calorieMethodVersion ?? 'unknown'}. Adviser review is pending.';

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: inlineTitle
            ? MediaQuery(data: media, child: Text(title, style: titleStyle))
            : null,
        backgroundColor: colors.surface,
        elevation: 0,
        actions: [
          if (canFavorite)
            FavoriteRouteButton(
              route: PathRoute.fromJson({
                ...route!,
                'activityType': activity.activityType,
              }),
            ),
          if (canDelete)
            IconButton(
              tooltip: 'Delete activity',
              icon: _isDeleting
                  ? const SizedBox.square(
                      dimension: AppSizes.compactIcon,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.delete_outline, color: colors.onSurface),
              onPressed: _isDeleting ? null : _handleDelete,
            ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, constraints) {
          final inset = ((constraints.maxWidth - AppSizes.contentMaxWidth) / 2)
              .clamp(
                  AppSpacing.pageMargin(constraints.maxWidth), double.infinity);
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
                inset, AppSpacing.xs, inset, AppSpacing.xxl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!inlineTitle) ...[
                  Semantics(
                      header: true, child: Text(title, style: titleStyle)),
                  const SizedBox(height: AppSpacing.sm),
                ],
                Text(
                    '${DateFormat.yMMMMd().format(started)} · ${DateFormat.jm().format(started)}',
                    style: muted),
                Text(isFree ? 'Free Recording' : 'Plan a Route', style: muted),
                if (!canDelete) Text('Pending sync', style: muted),
                if (!isFree && route != null) ...[
                  const SizedBox(height: AppSpacing.lg),
                  Text('Planned route', style: muted),
                  Text(route['name']?.toString() ?? 'Saved route',
                      style: theme.textTheme.titleSmall
                          ?.copyWith(color: colors.onSurface)),
                ],
                const SizedBox(height: AppSpacing.md),
                if (showMap) ...[
                  SizedBox(
                    height: 240,
                    child: RouteMapWidget(
                      routePoints: routePoints,
                      previewGeometry: planned,
                      trackedPoints: activity.gpsPoints.isEmpty
                          ? null
                          : activity.gpsPoints,
                      interactive: true,
                      initialZoom: 14.5,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  if (tracked.hasPath)
                    Wrap(
                      spacing: AppSpacing.lg,
                      runSpacing: AppSpacing.xs,
                      children: [
                        if (planned.hasPath)
                          const _TrackLabel(
                              label: 'Planned route',
                              color: MapPolylineStyle.planned),
                        const _TrackLabel(
                            label: 'Recorded track',
                            color: MapPolylineStyle.recorded),
                      ],
                    )
                  else
                    Text(
                      activity.gpsPoints.isEmpty
                          ? 'No GPS track was recorded.'
                          : 'The saved GPS checkpoints do not form a track.',
                      style: muted,
                    ),
                ] else
                  Text(
                    'No GPS track was recorded. Google-derived planned route geometry is not stored in activity history.',
                    style: muted,
                  ),
                const SizedBox(height: AppSpacing.xl),
                const _WorkoutSectionTitle('Recorded activity'),
                const SizedBox(height: AppSpacing.sm),
                WorkoutSummary(
                  distanceLabel: 'Distance',
                  distance: units
                      .distanceFromKm(activity.distanceKm)
                      .toStringAsFixed(2),
                  distanceUnit: units.distanceUnit,
                  activeDuration: activity.formattedDuration,
                  averageLabel: isCycling ? 'Average speed' : 'Average pace',
                  average: average,
                ),
                const SizedBox(height: AppSpacing.xl),
                const _WorkoutSectionTitle('Additional information'),
                const SizedBox(height: AppSpacing.xs),
                for (final item in extra) ...[
                  const Divider(height: 1),
                  WorkoutInfoRow(label: item.label, value: item.value),
                ],
                const Divider(height: 1),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: AppSpacing.md),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  expandedAlignment: AlignmentDirectional.centerStart,
                  shape: const Border(),
                  collapsedShape: const Border(),
                  title: const Text('About calorie estimates'),
                  children: [Text(calorieExplanation, style: muted)],
                ),
                const Divider(height: 1),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.gps_fixed,
                        size: AppSizes.compactIcon,
                        color: colors.onSurfaceVariant),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('GPS tracking fidelity',
                              style: theme.textTheme.labelLarge
                                  ?.copyWith(color: colors.onSurface)),
                          Text(
                            activity.gpsPoints.length == 1
                                ? '1 verified coordinate checkpoint recorded'
                                : '${activity.gpsPoints.length} verified coordinate checkpoints recorded',
                            style: muted,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
      ),
    );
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
}

class _WorkoutSectionTitle extends StatelessWidget {
  const _WorkoutSectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      header: true,
      child: Text(title,
          style: theme.textTheme.titleMedium
              ?.copyWith(color: theme.colorScheme.onSurface)),
    );
  }
}

class _TrackLabel extends StatelessWidget {
  const _TrackLabel({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: AppSpacing.md,
          height: 3,
          decoration: BoxDecoration(
            color: color,
            border: Border.all(
                color: color == MapPolylineStyle.planned
                    ? MapPolylineStyle.plannedCasing
                    : MapPolylineStyle.recordedCasing),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(label,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ),
      ],
    );
  }
}
