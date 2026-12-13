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
            final content = CustomScrollView(
              key: const PageStorageKey('recording-content'),
              slivers: [
                if (!wide) SliverToBoxAdapter(child: _buildGpsStatus(context)),
                SliverLayoutBuilder(builder: (context, constraints) {
                  final available = constraints.viewportMainAxisExtent -
                      constraints.precedingScrollExtent;
                  return SliverToBoxAdapter(
                      child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Visibility(
                          visible: !_showStats,
                          maintainState: true,
                          child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.xs),
                              child: RepaintBoundary(
                                  child: SizedBox(
                                height: available.clamp(
                                    wide ? 160.0 : 240.0, double.infinity),
                                child: _buildWorkoutMap(),
                              )))),
                      if (_showStats)
                        ValueListenableBuilder(
                            valueListenable: _metricTick,
                            builder: (context, _, __) =>
                                _buildMetrics(context, units)),
                    ],
                  ));
                }),
              ],
            );
            if (wide) {
              return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                        child: CustomScrollView(primary: false, slivers: [
                      SliverToBoxAdapter(child: header),
                      PinnedHeaderSliver(child: selector),
                      SliverToBoxAdapter(child: _buildGpsStatus(context)),
                    ])),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(child: content),
                  ]);
            }
            return Column(
                children: [header, selector, Expanded(child: content)]);
          })),
        ),
        bottomNavigationBar: _isFinished
            ? null
            : NavigationBottomHud(
                hasStarted: _hasStarted,
                paused: _isPaused,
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
        key: _mapKey,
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

  Widget _buildMetrics(BuildContext context, UnitPreferences units) {
    final theme = Theme.of(context);
    final type = theme.textTheme;
    final scheme = theme.colorScheme;
    final calorieResult = _calorieResult;
    final calories = calorieResult.estimate?.calories;
    final calorieDetail = _profileWeightLoadFailed
        ? 'Profile weight could not be loaded. Other activity metrics are unaffected.'
        : calorieResult.unavailableReason;
    final about = _isFreeRecording
        ? 'Free Recording uses GPS observations only, without a predefined route or target distance.'
        : 'Navigation progress is estimated from GPS and the planned path. Recorded distance uses accepted GPS fixes.';
    final distance =
        units.distanceFromKm(_traveledDistanceKm).toStringAsFixed(2);
    final time = _formattedActiveTime;
    final paceAvailable = (_isCycling ? _speedKmh : _paceSecondsPerKm) > 0;
    final paceLabel = _isCycling ? 'Avg. speed' : 'Avg. pace';
    final elapsed = _formatSeconds(_totalElapsedSeconds);
    final target = widget.route?.targetDistanceKm;
    final hasTarget = target != null && target.isFinite && target > 0;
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
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxl),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _RecordingMetric(
              label: 'Recorded distance',
              value: distance,
              unit: units.distanceUnit,
              style: type.displayLarge?.copyWith(fontSize: 64)),
          const SizedBox(height: AppSpacing.xl),
          Divider(height: 1, color: scheme.outlineVariant),
          const SizedBox(height: AppSpacing.lg),
          _RecordingPair(
            minColumnWidth: 200,
            first: _RecordingMetric(
                label: 'Active time', value: time, style: type.headlineLarge),
            second: _isFreeRecording
                ? null
                : _RecordingMetric(
                    label: 'Target distance',
                    value: hasTarget
                        ? units.distanceFromKm(target).toStringAsFixed(2)
                        : null,
                    unit: hasTarget ? units.distanceUnit : null,
                    style: type.titleLarge),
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
                    value: elapsed,
                    style: type.titleMedium),
                _RecordingMetric(
                    label: paceLabel,
                    value: paceAvailable ? _formattedPaceOrSpeed : null,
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
