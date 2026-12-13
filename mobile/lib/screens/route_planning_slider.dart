part of 'route_planning_screen.dart';

// Presentation shares the screen library; lifecycle and state stay on the State.
extension _RoutePlanningSlider on _RoutePlanningScreenState {
  Widget _buildDistanceSlider(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasCustomDistanceInput = _hasCustomDistanceInput;
    final hasInvalidCustomDistance = _hasInvalidCustomDistance;
    final highContrast = MediaQuery.highContrastOf(context);
    final dark = colorScheme.brightness == Brightness.dark;
    final rim = highContrast ? colorScheme.onSurface : colorScheme.outline;
    final highlight = highContrast
        ? Colors.transparent
        : (dark ? colorScheme.onSurface : Colors.white)
            .withValues(alpha: dark ? 0.06 : 0.46);
    final cardSurface = colorScheme.surfaceContainerLow;
    final sliderBase = SliderTheme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final theme = Theme.of(context);
        final markerTextStyle = theme.textTheme.labelSmall ?? const TextStyle();
        final emphasizedMarkerStyle = markerTextStyle.copyWith(
          fontWeight: FontWeight.w800,
        );
        final direction = Directionality.of(context);
        final textScaler = MediaQuery.textScalerOf(context);
        List<({double distance, String label, double width, double height})>
            measureMarkers({required bool includeUnit}) {
          return _RoutePlanningScreenState._distancePresetsKm.map((distance) {
            final label = '${distance.toInt()}${includeUnit ? ' km' : ''}';
            final textPainter = TextPainter(
              text: TextSpan(text: label, style: emphasizedMarkerStyle),
              textDirection: direction,
              textScaler: textScaler,
              maxLines: 1,
            )..layout();
            final measurement = (
              distance: distance,
              label: label,
              width: textPainter.width,
              height: textPainter.height,
            );
            textPainter.dispose();
            return measurement;
          }).toList(growable: false);
        }

        const markerScale = 1.12;
        // Leave room for the snap animation, including its ease-out overshoot.
        const markerPaintScale = 1.14;
        const trackRadius = _RoutePlanningScreenState._sliderTrackHeight / 2;
        double insetFor(double labelWidth) => math.max(
              _RoutePlanningScreenState._sliderOverlayRadius,
              labelWidth * markerPaintScale / 2 - trackRadius,
            );
        var markerMeasurements = measureMarkers(includeUnit: true);
        final endLabelWidth = markerMeasurements.last.width;
        final endpointSeparation =
            constraints.maxWidth - 2 * (insetFor(endLabelWidth) + trackRadius);
        if (endpointSeparation <
            (markerMeasurements.first.width + endLabelWidth) *
                    markerPaintScale /
                    2 +
                AppSpacing.xs) {
          // The selected distance and slider semantics already supply the unit.
          markerMeasurements = measureMarkers(includeUnit: false);
        }
        final maximumMarkerWidth =
            markerMeasurements.map((marker) => marker.width).reduce(math.max);
        final sliderHorizontalInset = math.min(
          math.max(maximumMarkerWidth / 2, insetFor(maximumMarkerWidth)),
          constraints.maxWidth / 4,
        );
        // The track shape uses the rounded cap centers for thumb travel.
        final trackInset = sliderHorizontalInset + trackRadius;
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
          final halfWidth = candidate.width * markerPaintScale / 2;
          if (candidateCenter - halfWidth < 0 ||
              candidateCenter + halfWidth > constraints.maxWidth) {
            return false;
          }
          return visibleMarkerIndices.every((index) {
            final existing = markerMeasurements[index];
            final minimumGap =
                (candidate.width + existing.width) * markerPaintScale / 2 +
                    AppSpacing.xs;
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
                      ? markerScale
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
        final sliderTheme = sliderBase.copyWith(
          trackHeight: _RoutePlanningScreenState._sliderTrackHeight,
          activeTrackColor: sliderBase.activeTrackColor ?? colorScheme.primary,
          inactiveTrackColor: highContrast
              ? cardSurface
              : colorScheme.primary.withValues(alpha: dark ? 0.12 : 0.07),
          disabledActiveTrackColor: Color.alphaBlend(
            colorScheme.onSurface.withValues(alpha: 0.21),
            cardSurface,
          ),
          disabledInactiveTrackColor: cardSurface,
          thumbColor: sliderBase.thumbColor ?? colorScheme.primary,
          activeTickMarkColor: colorScheme.onPrimary,
          inactiveTickMarkColor: colorScheme.onSurfaceVariant,
          showValueIndicator: ShowValueIndicator.onlyForDiscrete,
          trackShape: _DistanceSliderTrackShape(rim: rim, highlight: highlight),
          thumbShape: _DistanceSliderThumbShape(edge: colorScheme.onPrimary),
          overlayShape: const RoundSliderOverlayShape(
            overlayRadius: _RoutePlanningScreenState._sliderOverlayRadius,
          ),
          tickMarkShape: SliderTickMarkShape.noTickMark,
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
                child: SizedBox(
                  height: AppSizes.touchTarget,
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

class _DistanceSliderTrackShape extends SliderTrackShape
    with BaseSliderTrackShape {
  const _DistanceSliderTrackShape({required this.rim, required this.highlight});

  final Color rim;
  final Color highlight;

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final rail = super.getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final cap = math.min(rail.height, rail.width) / 2;
    // Flutter uses this rect for pointer input and thumb placement.
    return Rect.fromLTRB(
        rail.left + cap, rail.top, rail.right - cap, rail.bottom);
  }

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
  }) {
    final travel = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final radius = travel.height / 2;
    final track = Rect.fromLTRB(
        travel.left - radius, travel.top, travel.right + radius, travel.bottom);
    final rail = RRect.fromRectAndRadius(track, Radius.circular(radius));
    final enabled = enableAnimation.value;
    final canvas = context.canvas;
    canvas.drawRRect(
      rail,
      Paint()
        ..color = Color.lerp(sliderTheme.disabledInactiveTrackColor,
            sliderTheme.inactiveTrackColor, enabled)!,
    );
    canvas.drawRRect(
      rail.deflate(0.5),
      Paint()
        ..color = Color.lerp(rim.withValues(alpha: 0.45), rim, enabled)!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    if (highlight.a > 0 && track.width > track.height) {
      canvas.drawLine(
        Offset(track.left + radius, track.top + 2),
        Offset(track.right - radius, track.top + 2),
        Paint()
          ..strokeWidth = 1
          ..strokeCap = StrokeCap.round
          ..color = highlight.withValues(alpha: highlight.a * enabled),
      );
    }

    final leftToRight = textDirection == TextDirection.ltr;
    final activeSide = leftToRight
        ? Rect.fromLTRB(track.left, track.top, thumbCenter.dx, track.bottom)
        : Rect.fromLTRB(thumbCenter.dx, track.top, track.right, track.bottom);
    canvas.save();
    canvas.clipRect(activeSide, doAntiAlias: false);
    canvas.drawRRect(
      rail,
      Paint()
        ..color = Color.lerp(sliderTheme.disabledActiveTrackColor,
            sliderTheme.activeTrackColor, enabled)!,
    );
    canvas.restore();

    // Paint only the presets, in the same coordinate space as the track.
    final activeTick = Color.lerp(sliderTheme.disabledActiveTickMarkColor,
        sliderTheme.activeTickMarkColor, enabled)!;
    final inactiveTick = Color.lerp(sliderTheme.disabledInactiveTickMarkColor,
        sliderTheme.inactiveTickMarkColor, enabled)!;
    final tickPaint = Paint();
    const min = _RoutePlanningScreenState._minimumTargetDistanceKm;
    const range = _RoutePlanningScreenState._maximumTargetDistanceKm - min;
    for (final preset in _RoutePlanningScreenState._distancePresetsKm) {
      final position = (preset - min) / range;
      final fraction = leftToRight ? position : 1 - position;
      final x = travel.left + fraction * travel.width;
      tickPaint.color = activeSide.contains(Offset(x, track.center.dy))
          ? activeTick
          : inactiveTick;
      canvas.drawCircle(Offset(x, track.center.dy), 2, tickPaint);
    }
  }
}

class _DistanceSliderThumbShape extends SliderComponentShape {
  const _DistanceSliderThumbShape({required this.edge});

  static const _radius = _RoutePlanningScreenState._sliderThumbRadius;
  final Color edge;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.fromRadius(_radius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final enabled = enableAnimation.value;
    context.canvas.drawCircle(
      center,
      _radius,
      Paint()
        ..color = Color.lerp(
          sliderTheme.disabledThumbColor,
          sliderTheme.thumbColor,
          enabled,
        )!,
    );
    context.canvas.drawCircle(
      center,
      _radius - 2,
      Paint()
        ..color = edge.withValues(alpha: enabled)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }
}
