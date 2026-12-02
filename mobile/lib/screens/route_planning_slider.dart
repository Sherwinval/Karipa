part of 'route_planning_screen.dart';

// Presentation shares the screen library; lifecycle and state stay on the State.
extension _RoutePlanningSlider on _RoutePlanningScreenState {
  Widget _buildDistanceSlider(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasCustomDistanceInput = _hasCustomDistanceInput;
    final hasInvalidCustomDistance = _hasInvalidCustomDistance;
    return LayoutBuilder(
      builder: (context, constraints) {
        final theme = Theme.of(context);
        final markerTextStyle = theme.textTheme.labelSmall ?? const TextStyle();
        final emphasizedMarkerStyle = markerTextStyle.copyWith(
          fontWeight: FontWeight.w800,
        );
        final direction = Directionality.of(context);
        final markerMeasurements =
            _RoutePlanningScreenState._distancePresetsKm.map((distance) {
          final label = '${distance.toInt()} km';
          final textPainter = TextPainter(
            text: TextSpan(
              text: label,
              style: emphasizedMarkerStyle,
            ),
            textDirection: direction,
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          return (
            distance: distance,
            label: label,
            width: textPainter.width,
            height: textPainter.height,
          );
        }).toList(growable: false);
        final maximumMarkerWidth =
            markerMeasurements.map((marker) => marker.width).reduce(
                  (first, second) => first > second ? first : second,
                );
        final sliderHorizontalInset = math
            .max(
              _RoutePlanningScreenState._sliderOverlayRadius,
              maximumMarkerWidth / 2,
            )
            .toDouble();
        final trackInset = sliderHorizontalInset +
            _RoutePlanningScreenState._sliderTrackHeight / 2;
        final markerTrackWidth = math
            .max(
              0.0,
              constraints.maxWidth -
                  2 * sliderHorizontalInset -
                  _RoutePlanningScreenState._sliderTrackHeight,
            )
            .toDouble();
        double markerCenter(int index) {
          final distance = markerMeasurements[index].distance;
          final valuePosition =
              (distance - _RoutePlanningScreenState._minimumTargetDistanceKm) /
                  (_RoutePlanningScreenState._maximumTargetDistanceKm -
                      _RoutePlanningScreenState._minimumTargetDistanceKm);
          final visualPosition = direction == TextDirection.ltr
              ? valuePosition
              : 1 - valuePosition;
          return trackInset + visualPosition * markerTrackWidth;
        }

        final middlePresetIndex =
            _RoutePlanningScreenState._distancePresetsKm.indexOf(15);
        final visibleMarkerIndices = <int>[];
        bool hasRoomForMarker(int candidateIndex) {
          final candidate = markerMeasurements[candidateIndex];
          final candidateCenter = markerCenter(candidateIndex);
          return visibleMarkerIndices.every((index) {
            final existing = markerMeasurements[index];
            final minimumGap =
                (candidate.width + existing.width) / 2 + AppSpacing.sm;
            return (candidateCenter - markerCenter(index)).abs() >= minimumGap;
          });
        }

        for (final candidateIndex in [
          0,
          markerMeasurements.length - 1,
          middlePresetIndex,
          2,
          4,
          1,
          5,
        ]) {
          if (hasRoomForMarker(candidateIndex)) {
            visibleMarkerIndices.add(candidateIndex);
          }
        }
        visibleMarkerIndices.sort();

        final markerLabels = visibleMarkerIndices.map((index) {
          final marker = markerMeasurements[index];
          final isSelectedPreset =
              !hasCustomDistanceInput && _targetDistanceKm == marker.distance;
          final isRecentlySnapped =
              isSelectedPreset && _emphasizedPresetKm == marker.distance;
          return Positioned(
            left: markerCenter(index) - marker.width / 2,
            top: 0,
            width: marker.width,
            height: marker.height,
            child: IgnorePointer(
              child: Center(
                child: AnimatedScale(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutBack,
                  scale: isRecentlySnapped &&
                          !MediaQuery.disableAnimationsOf(context)
                      ? 1.12
                      : 1,
                  child: Text(
                    marker.label,
                    maxLines: 1,
                    softWrap: false,
                    style: markerTextStyle.copyWith(
                      color: isRecentlySnapped
                          ? colorScheme.primary
                          : isSelectedPreset
                              ? colorScheme.onSurface
                              : colorScheme.onSurfaceVariant,
                      fontWeight:
                          isSelectedPreset ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(growable: false);
        final labelAreaHeight =
            markerMeasurements.map((marker) => marker.height).reduce(
                  (first, second) => first > second ? first : second,
                );
        final sliderTheme = SliderTheme.of(context).copyWith(
          padding: EdgeInsets.zero,
          trackHeight: _RoutePlanningScreenState._sliderTrackHeight,
          trackShape: const _GlassSliderTrackShape(),
          thumbShape: const RoundSliderThumbShape(
            enabledThumbRadius: _RoutePlanningScreenState._sliderThumbRadius,
          ),
          overlayShape: const RoundSliderOverlayShape(
            overlayRadius: _RoutePlanningScreenState._sliderOverlayRadius,
          ),
          activeTrackColor: KaripaPalette.coral,
          inactiveTrackColor: colorScheme.brightness == Brightness.light
              ? const Color(0xFFDDDAD2)
              : colorScheme.outlineVariant,
          thumbColor: KaripaPalette.coral,
          overlayColor: KaripaPalette.coral.withValues(alpha: 0.16),
          tickMarkShape: const _DistancePresetTickMarkShape(
            minimum: _RoutePlanningScreenState._minimumTargetDistanceKm,
            maximum: _RoutePlanningScreenState._maximumTargetDistanceKm,
            step: _RoutePlanningScreenState._targetDistanceStepKm,
            presets: _RoutePlanningScreenState._distancePresetsKm,
          ),
          activeTickMarkColor: colorScheme.onPrimary,
          inactiveTickMarkColor: colorScheme.brightness == Brightness.light
              ? KaripaPalette.stone
              : KaripaPalette.charcoal,
          valueIndicatorColor: KaripaPalette.coral,
          valueIndicatorTextStyle: const TextStyle(
            color: KaripaPalette.midnight,
            fontWeight: FontWeight.w600,
          ),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SliderTheme(
              data: sliderTheme,
              child: Semantics(
                label: hasCustomDistanceInput
                    ? 'Standard distance slider'
                    : 'Target distance',
                hint: hasCustomDistanceInput
                    ? _customTargetDistanceKm == null
                        ? 'The custom distance is invalid. Correct or clear the field to use the standard slider.'
                        : 'The custom target is active. Clear the custom distance field to use this 3 to 30 kilometer slider.'
                    : 'Drag or tap the track to adjust between 3 and 30 kilometers in 0.5 kilometer increments.',
                child: Slider(
                  onChangeStart: (_) => _snappedPresetsDuringGesture.clear(),
                  onChangeEnd: (_) => _snappedPresetsDuringGesture.clear(),
                  padding: EdgeInsets.symmetric(
                    horizontal: sliderHorizontalInset,
                  ),
                  value: _targetDistanceKm,
                  min: _RoutePlanningScreenState._minimumTargetDistanceKm,
                  max: _RoutePlanningScreenState._maximumTargetDistanceKm,
                  divisions:
                      ((_RoutePlanningScreenState._maximumTargetDistanceKm -
                                  _RoutePlanningScreenState
                                      ._minimumTargetDistanceKm) /
                              _RoutePlanningScreenState._targetDistanceStepKm)
                          .round(),
                  label: hasCustomDistanceInput
                      ? 'Standard range only'
                      : '${_targetDistanceKm.toStringAsFixed(1)} km',
                  semanticFormatterCallback: (value) =>
                      '${value.toStringAsFixed(1)} kilometers',
                  onChanged: hasCustomDistanceInput || _isGenerating
                      ? null
                      : _handleStandardDistanceChanged,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            SizedBox(
              height: labelAreaHeight,
              child: Stack(children: markerLabels),
            ),
            if (_customTargetDistanceKm != null ||
                hasInvalidCustomDistance) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                hasInvalidCustomDistance
                    ? 'Standard slider paused until the custom distance is corrected or cleared.'
                    : 'Custom target active; standard slider covers 3 to 30 km.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _GlassSliderTrackShape extends RoundedRectSliderTrackShape {
  const _GlassSliderTrackShape();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    super.paint(context, offset,
        parentBox: parentBox,
        sliderTheme: sliderTheme,
        enableAnimation: enableAnimation,
        textDirection: textDirection,
        thumbCenter: thumbCenter,
        secondaryOffset: secondaryOffset,
        isDiscrete: isDiscrete,
        isEnabled: isEnabled,
        additionalActiveTrackHeight: 0);
    final rect = getPreferredRect(
        parentBox: parentBox,
        offset: offset,
        sliderTheme: sliderTheme,
        isEnabled: isEnabled,
        isDiscrete: isDiscrete);
    if (rect.width <= 8 || rect.height <= 0) return;
    final highlight =
        Rect.fromLTWH(rect.left + 4, rect.top + 2, rect.width - 8, 2);
    context.canvas.drawRRect(
        RRect.fromRectAndRadius(highlight, const Radius.circular(2)),
        Paint()
          ..color = Colors.white.withValues(alpha: isEnabled ? 0.32 : 0.12));
  }
}

class _DistancePresetTickMarkShape extends SliderTickMarkShape {
  const _DistancePresetTickMarkShape({
    required this.minimum,
    required this.maximum,
    required this.step,
    required this.presets,
  });

  final double minimum;
  final double maximum;
  final double step;
  final List<double> presets;

  @override
  Size getPreferredSize({
    required SliderThemeData sliderTheme,
    required bool isEnabled,
  }) =>
      Size.zero;

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    required bool isEnabled,
    required TextDirection textDirection,
  }) {
    final trackRect = sliderTheme.trackShape!.getPreferredRect(
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: true,
    );
    final trackPadding = trackRect.height;
    final adjustedTrackWidth = trackRect.width - trackPadding;
    if (adjustedTrackWidth <= 0) return;

    var position =
        (center.dx - trackRect.left - trackPadding / 2) / adjustedTrackWidth;
    if (textDirection == TextDirection.rtl) position = 1 - position;
    final intervalCount = ((maximum - minimum) / step).round();
    final tickIndex = (position * intervalCount).round();
    final distance = minimum + tickIndex * step;
    if (!presets.contains(distance)) return;

    final isOnActiveTrack = textDirection == TextDirection.ltr
        ? center.dx < thumbCenter.dx
        : center.dx > thumbCenter.dx;
    final markerColor = isOnActiveTrack
        ? sliderTheme.activeTickMarkColor!
        : sliderTheme.inactiveTickMarkColor!;
    context.canvas.drawCircle(
      center,
      2.5,
      Paint()..color = markerColor,
    );
  }
}
