import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../theme/design_tokens.dart';
import 'package:intl/intl.dart';
import '../services/api_service.dart';
import '../services/device_connectivity.dart';
import '../models/activity_model.dart';
import 'package:provider/provider.dart';
import '../services/unit_preferences.dart';
import '../widgets/main_tab_scope.dart';
import '../widgets/activity_feed_entry.dart';

class ActivityHistoryScreen extends StatefulWidget {
  const ActivityHistoryScreen({super.key});

  @override
  State<ActivityHistoryScreen> createState() => _ActivityHistoryScreenState();
}

class _ActivityHistoryScreenState extends State<ActivityHistoryScreen> {
  bool _isLoading = true;
  bool _wasActive = true;
  List<ActivityModel> _activities = [];
  String? _errorMessage;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    ApiService.activityRevision.addListener(_fetchHistory);
    _fetchHistory();
  }

  @override
  void dispose() {
    ApiService.activityRevision.removeListener(_fetchHistory);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = MainTabScope.maybeOf(context);
    final active = scope == null || scope.index == 2;
    if (active && !_wasActive && !_isLoading) _fetchHistory();
    _wasActive = active;
  }

  Future<void> _fetchHistory() async {
    final request = ++_request;
    setState(() => _isLoading = _activities.isEmpty);
    List<ActivityModel> pending = [];
    try {
      pending = await ApiService.getPendingActivities();
      if (!mounted || request != _request) return;
      if (pending.isNotEmpty) {
        setState(() {
          _activities = pending;
          _errorMessage = null;
          _isLoading = false;
        });
      }
      if (pending.isNotEmpty && await DeviceConnectivity.isOffline()) return;
      final saved = await ApiService.getActivities();
      final list = [
        ...saved,
        ...pending.where((item) => !saved.any((savedItem) =>
            savedItem.startedAt.millisecondsSinceEpoch ==
                item.startedAt.millisecondsSinceEpoch &&
            savedItem.completedAt.millisecondsSinceEpoch ==
                item.completedAt.millisecondsSinceEpoch &&
            savedItem.activityType == item.activityType)),
      ]..sort((a, b) => b.completedAt.compareTo(a.completedAt));
      if (mounted && request == _request) {
        setState(() {
          _activities = list;
          _errorMessage = null;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted && request == _request) {
        setState(() {
          if (pending.isEmpty) {
            _errorMessage = e.toString().replaceFirst('Exception: ', '');
          }
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final units = context.watch<UnitPreferences>();
    final tabScope = MainTabScope.maybeOf(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final media = MediaQuery.of(context);
    final margin = AppSpacing.pageMargin(media.size.width);
    const title = 'Activity History';
    final titleStyle =
        (theme.appBarTheme.titleTextStyle ?? theme.textTheme.titleLarge!)
            .copyWith(color: colors.onSurface);
    final titleWidth = media.size.width -
        media.padding.horizontal -
        2 * margin -
        (tabScope == null ? kToolbarHeight : 0);
    final titleSize = _measureText(context, title, titleStyle,
        maxWidth: titleWidth.clamp(0.0, double.infinity));

    return MainSection(
      backgroundColor: colors.surface,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: tabScope != null
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Back',
                onPressed: () => Navigator.of(context)
                    .pushNamedAndRemoveUntil('/home', (route) => false),
              ),
        titleSpacing: margin,
        toolbarHeight: (titleSize.height + AppSpacing.sm)
            .clamp(kToolbarHeight, double.infinity),
        title: MediaQuery(
          data: media,
          child: DefaultTextStyle(style: titleStyle, child: const Text(title)),
        ),
        backgroundColor: colors.surface,
        elevation: 0,
      ),
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(builder: (context, constraints) {
          final clearance = MediaQuery.paddingOf(context).bottom;
          final inset = ((constraints.maxWidth - AppSizes.contentMaxWidth) / 2)
              .clamp(
                  AppSpacing.pageMargin(constraints.maxWidth), double.infinity);
          final padding = EdgeInsets.fromLTRB(
              inset, AppSpacing.sm, inset, AppSpacing.xl + clearance);
          final error = _errorMessage;
          if (_isLoading) {
            return Padding(
              padding: EdgeInsets.only(bottom: clearance),
              child: const Center(
                child: CircularProgressIndicator(
                    semanticsLabel: 'Loading activity history'),
              ),
            );
          }

          final Widget content;
          if (error != null || _activities.isEmpty) {
            content = Center(
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: padding,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      error == null
                          ? Icons.history_toggle_off
                          : Icons.error_outline,
                      size: AppSpacing.xxl,
                      color: error == null
                          ? colors.onSurfaceVariant
                          : colors.error,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      error == null
                          ? 'No Activities Found'
                          : 'Could not load activity history',
                      style: theme.textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      error ??
                          'Completed outdoor workouts recorded through GPS will be saved here automatically.',
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: colors.onSurfaceVariant),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    OutlinedButton(
                      onPressed: error == null
                          ? () => Navigator.pushNamed(
                              context, '/activity_selection')
                          : _fetchHistory,
                      child: Text(
                          error == null ? 'Start an Activity' : 'Try Again'),
                    ),
                  ],
                ),
              ),
            );
          } else {
            final dateFormat = DateFormat.yMMMMd();
            final timeFormat = DateFormat.jm();
            final shortDateFormat = DateFormat.MMMd();
            content = Material(
              color: colors.surface,
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: padding,
                itemCount: _activities.length,
                itemBuilder: (context, index) {
                  final activity = _activities[index];
                  final completed = activity.completedAt.toLocal();
                  final started = activity.startedAt.toLocal();
                  // The feed stays in completion order, including overnight workouts.
                  final startsGroup = index == 0 ||
                      !DateUtils.isSameDay(completed,
                          _activities[index - 1].completedAt.toLocal());
                  final time = timeFormat.format(started);
                  final recordingTime = DateUtils.isSameDay(completed, started)
                      ? time
                      : '${shortDateFormat.format(started)} · $time';
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (startsGroup)
                        Padding(
                          padding: EdgeInsets.only(
                            top: index == 0 ? AppSpacing.xs : AppSpacing.lg,
                            bottom: AppSpacing.xs,
                          ),
                          child: Semantics(
                            header: true,
                            child: Text(
                              dateFormat.format(completed),
                              style: theme.textTheme.titleSmall
                                  ?.copyWith(color: colors.onSurface),
                            ),
                          ),
                        )
                      else
                        Divider(
                            height: 1,
                            color:
                                colors.outlineVariant.withValues(alpha: 0.70)),
                      _HistoryEntry(
                        key: ValueKey('history-entry-${activity.id}'),
                        activity: activity,
                        units: units,
                        recordingTime: recordingTime,
                        onTap: () {
                          Navigator.pushNamed(
                            context,
                            '/activity_details',
                            arguments: {'activity': activity},
                          ).then((_) {
                            if (mounted) _fetchHistory();
                          });
                        },
                      ),
                    ],
                  );
                },
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: _fetchHistory,
            color: colors.onSurface,
            child: content,
          );
        }),
      ),
    );
  }
}

class _HistoryEntry extends StatelessWidget {
  const _HistoryEntry({
    super.key,
    required this.activity,
    required this.units,
    required this.recordingTime,
    required this.onTap,
  });

  final ActivityModel activity;
  final UnitPreferences units;
  final String recordingTime;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final type = activity.activityType.toLowerCase();
    final name = activityDisplayName(type);
    final mode = activity.recordingMode == 'free_recording'
        ? 'Free Recording'
        : 'Plan a Route';
    final pending = activity.id.startsWith('pending-');
    final pace = activity.averagePaceMinPerKm;
    final speed = activity.averageSpeedKmh;
    final metrics = [
      (label: 'Distance', value: units.formatDistance(activity.distanceKm)),
      (label: 'Active time', value: activity.formattedDuration),
      if (type == 'cycling')
        (
          label: 'Avg speed',
          value: speed == null ? 'Unavailable' : units.formatSpeed(speed)
        )
      else
        (label: 'Avg pace', value: units.formatPace(pace ?? 0)),
    ];
    final narration = [
      name,
      mode,
      recordingTime,
      if (pending) 'Pending sync',
      for (final metric in metrics)
        '${metric.label}: ${metric.value.startsWith('--:--') ? 'Unavailable' : metric.value}',
    ].join(', ');
    final muted =
        theme.textTheme.bodySmall!.copyWith(color: colors.onSurfaceVariant);

    return ActivityFeedEntry(
      icon: activityGlyph(type),
      narration: narration,
      onTap: onTap,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: theme.textTheme.titleSmall?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text('$mode · $recordingTime', style: muted),
          if (pending) Text('Pending sync', style: muted),
        ],
      ),
      footer: _HistoryMetrics(metrics: metrics),
    );
  }
}

class _HistoryMetrics extends StatelessWidget {
  const _HistoryMetrics({required this.metrics});

  final List<({String label, String value})> metrics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label =
        theme.textTheme.labelSmall!.copyWith(color: colors.onSurfaceVariant);
    final value = theme.textTheme.titleSmall!.copyWith(
      color: colors.onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final distance = theme.textTheme.titleMedium!.copyWith(
      color: colors.onSurface,
      fontWeight: FontWeight.w800,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    TextStyle valueStyle(int index) {
      final text = metrics[index].value;
      if (text == 'Unavailable' || text.startsWith('--:--')) {
        return value.copyWith(
            color: colors.onSurfaceVariant, fontWeight: FontWeight.w600);
      }
      return index == 0 ? distance : value;
    }

    return LayoutBuilder(builder: (context, constraints) {
      final widths = [
        for (final (index, metric) in metrics.indexed)
          math
              .max(_measureText(context, metric.label, label).width,
                  _measureText(context, metric.value, valueStyle(index)).width)
              .ceilToDouble(),
      ];
      final available = constraints.maxWidth;
      final third = (available - 2 * AppSpacing.md) / 3;
      final threeColumns = widths.every((width) => width <= third);
      final gap = threeColumns ? AppSpacing.md : AppSpacing.sm;
      final columns =
          List.filled(metrics.length, threeColumns ? third : available);
      final pairWidth = available - gap;

      void fitPair(int first) {
        columns[first] =
            (pairWidth / 2).clamp(widths[first], pairWidth - widths[first + 1]);
        columns[first + 1] = pairWidth - columns[first];
      }

      if (!threeColumns) {
        if (widths[0] + widths[1] <= pairWidth) {
          fitPair(0);
        } else if (widths[1] + widths[2] <= pairWidth) {
          fitPair(1);
        }
      }

      return SizedBox(
        width: available,
        child: Wrap(
          spacing: gap,
          runSpacing: AppSpacing.sm,
          children: [
            for (final (index, metric) in metrics.indexed)
              SizedBox(
                width: columns[index],
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(metric.label, style: label),
                    Text(metric.value, style: valueStyle(index)),
                  ],
                ),
              ),
          ],
        ),
      );
    });
  }
}

Size _measureText(BuildContext context, String text, TextStyle style,
    {double maxWidth = double.infinity}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout(maxWidth: maxWidth);
  final size = painter.size;
  painter.dispose();
  return size;
}
