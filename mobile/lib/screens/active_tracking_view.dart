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
            horizontalInset: 0,
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Size the map from the viewport before entering the scroll view.
                final mapHeight =
                    (constraints.maxHeight * 0.44).clamp(140.0, 420.0);
                return SingleChildScrollView(
                  key: const PageStorageKey('recording-content'),
                  // The side gutters allow a page swipe alongside the map.
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.sm, 0, AppSpacing.sm, AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _RecordingHeader(
                          activityName: activityName,
                          hasStarted: _hasStarted,
                          paused: _isPaused,
                          onClose: _confirmFinishActivity),
                      RepaintBoundary(
                        child: SizedBox(
                          height: mapHeight,
                          child: Stack(fit: StackFit.expand, children: [
                            RouteMapWidget(
                              routePoints:
                                  widget.route?.coordinates ?? const [],
                              trackedPoints: _trackedLatLngs,
                              currentLocation: _hasStarted
                                  ? _navigationFix?.toLatLng()
                                  : _currentPosition,
                              interactive: true,
                              initialZoom: 15.5,
                              navigating: _hasStarted,
                              navigationHeading: _heading.heading,
                              navigationAccuracy: _navigationFix?.accuracy,
                              progress: _progress,
                            ),
                            PositionedDirectional(
                                start: AppSpacing.md,
                                end: AppSizes.touchTarget + AppSpacing.xl,
                                bottom: AppSpacing.sm,
                                child: IgnorePointer(
                                    child: Align(
                                        alignment:
                                            AlignmentDirectional.bottomStart,
                                        child: ColoredBox(
                                            color: scheme.surface,
                                            child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal:
                                                            AppSpacing.xs),
                                                child: Text(
                                                    '© OpenStreetMap contributors',
                                                    style: theme.textTheme
                                                        .labelSmall)))))),
                          ]),
                        ),
                      ),
                      Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildGpsStatus(context),
                                const SizedBox(height: AppSpacing.lg),
                                ValueListenableBuilder(
                                    valueListenable: _metricTick,
                                    builder: (context, _, __) =>
                                        _buildMetrics(context, units)),
                              ])),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        bottomNavigationBar: _isFinished
            ? null
            : _hasStarted
                ? ValueListenableBuilder(
                    valueListenable: _metricTick,
                    builder: (context, _, __) => _buildNavigationHud(units),
                  )
                : SafeArea(
                    top: false,
                    child: _RecordingWidth(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Divider(height: 1, color: scheme.outlineVariant),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                vertical: AppSpacing.sm),
                            child: _RecordingControls(
                              first: _recordingButton(
                                context,
                                label: !_hasStarted
                                    ? 'Start'
                                    : _isPaused
                                        ? 'Resume'
                                        : 'Pause',
                                icon: !_hasStarted || _isPaused
                                    ? Icons.play_arrow_rounded
                                    : Icons.pause_circle_outline,
                                onPressed: _hasStarted
                                    ? _togglePause
                                    : _startRecording,
                              ),
                              second: _recordingButton(
                                context,
                                label: 'Finish & review',
                                icon: Icons.stop_outlined,
                                onPressed:
                                    _hasStarted ? _confirmFinishActivity : null,
                                primary: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
      ),
    );
  }

  Widget _buildNavigationHud(UnitPreferences units) {
    final now = DateTime.now();
    final route = widget.route;
    final remaining = _progress?.remainingMeters;
    final liveSpeed = _eta.recentSpeed(now);
    final estimate = remaining == null
        ? null
        : _eta.estimate(
            now: now,
            remainingMeters: remaining,
            activity: widget.activity,
            plannedSpeed: route == null || route.durationSeconds <= 0
                ? 0
                : route.distanceKm * 1000 / route.durationSeconds,
          );
    return NavigationBottomHud(
      units: units,
      remainingKm: remaining == null ? null : remaining / 1000,
      remainingTime: estimate,
      eta: estimate == null || _isPaused ? null : now.add(estimate),
      elapsed: _formatSeconds(_totalElapsedSeconds),
      traveledKm: _traveledDistanceKm,
      pace: liveSpeed == null
          ? _formattedPaceOrSpeed
          : _isCycling
              ? units.formatSpeed(liveSpeed * 3.6)
              : units.formatPace(1000 / liveSpeed / 60),
      paused: _isPaused,
      onPause: _togglePause,
      onFinish: _confirmFinishActivity,
    );
  }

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
    final type = Theme.of(context).textTheme;
    final divider =
        Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant);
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
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _RecordingPair(
          minColumnWidth: time.length > 5 || distance.length > 5 ? 196 : 130,
          first: _RecordingMetric(
              label: 'Distance',
              semanticLabel: 'Recorded distance',
              value: distance,
              unit: units.distanceUnit,
              style: type.displayMedium),
          second: _RecordingMetric(
              label: 'Active time', value: time, style: type.headlineLarge)),
      if (_totalElapsedSeconds != _activeSeconds)
        Text('Elapsed $elapsed', style: type.bodySmall),
      const SizedBox(height: AppSpacing.lg),
      divider,
      const SizedBox(height: AppSpacing.lg),
      _RecordingPair(
          minColumnWidth: 130,
          first: _RecordingMetric(
              label: paceLabel,
              value: paceAvailable ? _formattedPaceOrSpeed : null,
              style: type.titleLarge),
          second: _RecordingMetric(
              label: 'Est. gross calories',
              value: calories?.toStringAsFixed(0),
              unit: calories == null ? null : 'kcal',
              style: type.titleMedium)),
      const SizedBox(height: AppSpacing.lg),
      divider,
      _RecordingDisclosure(
          key: const PageStorageKey('about-recording'),
          title: 'Activity details',
          details: 'Elapsed time: $elapsed (includes pauses).\n\n'
              '$about\n\n'
              '${paceAvailable ? '' : "$paceLabel needs at least 50 m of recorded distance and 5 seconds of active time.\n\n"}'
              'Estimated gross calories use activity intensity (MET), weight and active time. MET category examples are provisional and await adviser review.'
              '${calories == null && calorieDetail != null ? ' $calorieDetail' : ''}\n\n'
              'Leaving Karipa pauses recording. Resume manually when the app is open. Background tracking and offline synchronization are not supported.'),
    ]);
  }

  Widget _recordingButton(
    BuildContext context, {
    required String label,
    required IconData icon,
    required VoidCallback? onPressed,
    bool primary = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        textStyle: Theme.of(context)
            .textTheme
            .labelLarge
            ?.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
        minimumSize: const Size(0, AppSizes.buttonHeight),
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm, vertical: AppSpacing.md),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.control)),
        side: BorderSide.none,
        backgroundColor: primary ? scheme.primary : scheme.surfaceContainer,
        foregroundColor: primary ? scheme.onPrimary : scheme.primary,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: AppSpacing.xs),
          Flexible(child: Text(label, textAlign: TextAlign.center)),
        ],
      ),
    );
  }
}
