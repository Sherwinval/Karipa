part of 'active_tracking_screen.dart';

// Presentation shares the screen library; lifecycle and state stay on the State.
extension _ActiveTrackingView on _ActiveTrackingScreenState {
  Widget _buildRecordingScreen(BuildContext context) {
    final units = context.watch<UnitPreferences>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final activity = widget.activity;
    final activityName = activity.isEmpty
        ? 'Activity'
        : activity[0].toUpperCase() + activity.substring(1).toLowerCase();

    return PopScope(
      canPop: !_hasStarted,
      onPopInvokedWithResult: (didPop, result) async {
        if (!didPop) await _confirmFinishActivity();
      },
      child: Scaffold(
        backgroundColor: scheme.surface,
        body: SafeArea(
          bottom: false,
          child: _RecordingWidth(
              child: LayoutBuilder(builder: (context, constraints) {
            final header = _RecordingHeader(
                activityName: activityName,
                hasStarted: _hasStarted,
                paused: _isPaused,
                onClose: _confirmFinishActivity);
            final selector = _buildViewSelector(context);
            final wide =
                constraints.maxWidth >= 560 && constraints.maxHeight < 360;
            final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
            final scrollMetrics = wide ||
                constraints.maxHeight < 420 * scale ||
                scale > 1.3 ||
                constraints.maxWidth < 265;
            final metrics = ValueListenableBuilder(
              valueListenable: _metricTick,
              builder: (context, _, __) => _buildMetrics(context, units,
                  compact: !_showStats, narrow: constraints.maxWidth < 320),
            );
            final content = CustomScrollView(
              key: const PageStorageKey('recording-content'),
              controller: _trackingScrollController,
              slivers: [
                SliverToBoxAdapter(child: _buildGpsStatus(context)),
                SliverToBoxAdapter(
                    child: !_showStats && _hasStarted && _progress != null
                        ? Padding(
                            padding:
                                const EdgeInsets.only(bottom: AppSpacing.xs),
                            child: NavigationTopBanner(progress: _progress!))
                        : const SizedBox.shrink()),
                SliverLayoutBuilder(builder: (context, constraints) {
                  final available = constraints.viewportMainAxisExtent -
                      constraints.precedingScrollExtent;
                  final minHeight = wide || !scrollMetrics ? 160.0 : 240.0;
                  return SliverToBoxAdapter(
                      child: Visibility(
                    visible: !_showStats,
                    maintainState: true,
                    child: RepaintBoundary(
                        child: SizedBox(
                      height: (scrollMetrics ? available * 0.55 : available)
                          .clamp(minHeight, double.infinity),
                      child: _buildWorkoutMap(),
                    )),
                  ));
                }),
                if (_showStats)
                  SliverLayoutBuilder(builder: (context, constraints) {
                    return SliverToBoxAdapter(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: math.max(
                            0,
                            constraints.viewportMainAxisExtent -
                                constraints.precedingScrollExtent,
                          ),
                        ),
                        child: metrics,
                      ),
                    );
                  })
                else if (scrollMetrics)
                  SliverToBoxAdapter(child: metrics),
              ],
            );
            final top = Column(
                mainAxisSize: MainAxisSize.min, children: [header, selector]);
            return Flex(
              direction: wide ? Axis.horizontal : Axis.vertical,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (wide)
                  Flexible(
                      child: SingleChildScrollView(primary: false, child: top))
                else
                  top,
                if (wide) const SizedBox(width: AppSpacing.md),
                Expanded(
                    key: const ValueKey('tracking-viewport'), child: content),
                if (!_showStats && !scrollMetrics) metrics,
              ],
            );
          })),
        ),
        bottomNavigationBar: _isFinished
            ? null
            : NavigationBottomHud(
                hasStarted: _hasStarted,
                paused: _isPaused,
                showTopDivider: _showStats,
                onToggle: _hasStarted ? _togglePause : _startRecording,
                onFinish: _hasStarted ? _confirmFinishActivity : null,
              ),
      ),
    );
  }

  Widget _buildViewSelector(BuildContext context) => ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: SegmentedButton<bool>(
            expandedInsets: EdgeInsets.zero,
            style: SegmentedButton.styleFrom(minimumSize: const Size(48, 48)),
            segments: const [
              ButtonSegment(
                  value: false,
                  icon: Icon(Icons.map_outlined),
                  label: Text('Map')),
              ButtonSegment(
                  value: true,
                  icon: Icon(Icons.bar_chart),
                  label: Text('Stats')),
            ],
            selected: {_showStats},
            onSelectionChanged: (values) => _selectStats(values.single),
          )));

  Widget _buildWorkoutMap() => RouteMapWidget(
        showGuidanceBanner: false,
        routePoints:
            _isFreeRecording ? const [] : widget.route?.coordinates ?? const [],
        trackedPoints: _trackedLatLngs,
        currentLocation:
            _hasStarted ? _navigationFix?.toLatLng() : _currentPosition,
        interactive: true,
        initialZoom: 15.5,
        navigating: _hasStarted,
        navigationHeading: _heading.heading,
        navigationAccuracy: _navigationFix?.accuracy,
        progress: _progress,
      );

  Widget _buildGpsStatus(BuildContext context) {
    if (!_hasStarted) {
      return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.md),
        child: Text('Press Start when you’re ready to record.',
            style: Theme.of(context).textTheme.bodyMedium),
      );
    }
    final message = _locationMessage ==
                _ActiveTrackingScreenState._backgroundPauseMessage &&
            !_isPaused
        ? null
        : _locationMessage;
    final waiting =
        message == _ActiveTrackingScreenState._inaccurateFixMessage ||
            message == _ActiveTrackingScreenState._staleFixMessage ||
            (!_isPaused && message == null && _lastAcceptedGpsAt == null);
    if (!waiting && message == null) return const SizedBox.shrink();

    final (title, summary) = switch (message) {
      _ActiveTrackingScreenState._backgroundPauseMessage => (
          'Recording paused in the background',
          'Resume when Karipa is open.',
        ),
      _ActiveTrackingScreenState._staleFixMessage => (
          'Waiting for accurate GPS',
          'Distance updates when GPS fixes resume.'
        ),
      _ when waiting => (
          'Waiting for accurate GPS',
          'Distance updates when accuracy improves.',
        ),
      _ => ('GPS needs attention', message!),
    };

    return Semantics(
        liveRegion: true,
        child: _RecordingDisclosure(
          key: const PageStorageKey('gps-details'),
          title: title,
          subtitle: summary,
          icon: waiting ? Icons.gps_not_fixed : Icons.info_outline,
          details:
              '${message == null || message == summary ? '' : '$message\n\n'}'
              'Only accepted GPS fixes contribute to distance. A calorie estimate requires at least two accepted fixes and measured movement. Calorie availability does not affect the other metrics.',
        ));
  }

  Widget _buildMetrics(BuildContext context, UnitPreferences units,
      {required bool compact, required bool narrow}) {
    final theme = Theme.of(context);
    final type = theme.textTheme;
    final scheme = theme.colorScheme;
    final secondary = type.headlineLarge?.copyWith(fontSize: 36);
    final time = _RecordingMetric(
        label: 'Active time',
        value: _formattedActiveTime,
        centered: !compact,
        style: compact
            ? type.headlineSmall
            : type.displayLarge?.copyWith(fontSize: narrow ? 56 : 64));
    final distance = _RecordingMetric(
        label: 'Recorded distance',
        value: units.distanceFromKm(_traveledDistanceKm).toStringAsFixed(2),
        unit: units.distanceUnit,
        centered: !compact,
        style: compact
            ? type.headlineSmall
            : type.displayLarge?.copyWith(fontSize: 52));
    final paceAvailable = (_isCycling ? _speedKmh : _paceSecondsPerKm) > 0;
    final paceLabel = _isCycling ? 'Avg. speed' : 'Avg. pace';
    final pace = _RecordingMetric(
        label: paceLabel,
        value: paceAvailable ? _formattedPaceOrSpeed.split(' ').first : null,
        unit: paceAvailable
            ? (_isCycling ? units.speedUnit : units.paceUnit)
            : null,
        centered: !compact,
        style: compact ? type.titleMedium : secondary);
    final targetKm = widget.route?.targetDistanceKm;
    final hasTarget = targetKm != null && targetKm.isFinite && targetKm > 0;
    final target = _RecordingMetric(
        label: 'Target distance',
        value: hasTarget
            ? units.distanceFromKm(targetKm).toStringAsFixed(2)
            : null,
        unit: hasTarget ? units.distanceUnit : null,
        centered: !compact,
        style: compact ? type.titleMedium : secondary);
    if (compact) {
      return Padding(
        padding:
            const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xs),
        child: DecoratedBox(
          key: const ValueKey('tracking-map-metrics'),
          decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(AppRadii.panel),
              border: Border.all(color: scheme.outlineVariant)),
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, vertical: AppSpacing.md),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _RecordingPair(
                      minColumnWidth: 118, first: time, second: distance),
                  const SizedBox(height: AppSpacing.sm),
                  _RecordingPair(
                      minColumnWidth: 118,
                      first: _isFreeRecording ? pace : target,
                      second: _isFreeRecording ? null : pace),
                ]),
          ),
        ),
      );
    }
    final calorieResult = _calorieResult;
    final calories = calorieResult.estimate?.calories;
    final calorieDetail = _profileWeightLoadFailed
        ? 'Profile weight could not be loaded. Other activity metrics are unaffected.'
        : calorieResult.unavailableReason;
    final about = _isFreeRecording
        ? 'Free Recording uses GPS observations only, without a predefined route or target distance.'
        : 'Navigation progress is estimated from GPS and the planned path. Recorded distance uses accepted GPS fixes.';
    final remaining = _progress?.remainingMeters;
    final route = widget.route;
    final now = DateTime.now();
    final estimate = remaining == null || route == null || _isPaused
        ? null
        : _eta.estimate(
            now: now,
            remainingMeters: remaining,
            activity: widget.activity,
            plannedSpeed: route.durationSeconds > 0
                ? route.distanceKm * 1000 / route.durationSeconds
                : 0);
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
        child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Column(
                key: const ValueKey('tracking-stats-readings'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.xxl,
                children: [
                  time,
                  distance,
                  _RecordingPair(
                    minColumnWidth: 134,
                    first: pace,
                    second: _isFreeRecording ? null : target,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xl),
              Divider(
                  height: 1,
                  color: KaripaGreenAccent.decorativeEdge(
                      scheme.surface, scheme.brightness)),
              _RecordingDisclosure(
                  key: const PageStorageKey('about-recording'),
                  title: 'Activity details',
                  metrics: [
                    if (remaining != null)
                      _RecordingMetric(
                          label: 'Remaining route distance',
                          value: units.formatDistance(remaining / 1000),
                          style: type.titleMedium),
                    if (remaining != null)
                      _RecordingMetric(
                          label: 'Estimated arrival',
                          value: estimate == null
                              ? null
                              : TimeOfDay.fromDateTime(now.add(estimate))
                                  .format(context),
                          style: type.titleMedium),
                    _RecordingMetric(
                        label: 'Elapsed time',
                        value: _formatSeconds(_totalElapsedSeconds),
                        style: type.titleMedium),
                    _RecordingMetric(
                        label: 'Est. gross calories',
                        value: calories?.toStringAsFixed(0),
                        unit: calories == null ? null : 'kcal',
                        style: type.titleMedium),
                  ],
                  details: 'Elapsed time includes pauses. $about\n\n'
                      '${paceAvailable ? '' : "$paceLabel needs at least 50 m of recorded distance and 5 seconds of active time.\n\n"}'
                      'Estimated gross calories use activity intensity (MET), weight and active time. MET category examples are provisional and await adviser review.'
                      '${calories == null && calorieDetail != null ? ' $calorieDetail' : ''}\n\n'
                      'Leaving Karipa pauses recording. Resume manually when the app is open. Background tracking and offline synchronization are not supported.'),
            ]));
  }
}
