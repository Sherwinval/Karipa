part of 'route_planning_screen.dart';

// Presentation shares the screen library; lifecycle and state stay on the State.
extension _RoutePlanningDistance on _RoutePlanningScreenState {
  Widget _buildDistanceCard(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasCustomDistanceInput = _hasCustomDistanceInput;
    final hasInvalidCustomDistance = _hasInvalidCustomDistance;
    final selectedDistanceKm = _customTargetDistanceKm ?? _targetDistanceKm;
    final distanceDisplayText = hasInvalidCustomDistance
        ? 'Fix custom distance'
        : '${selectedDistanceKm.toStringAsFixed(1)} km';
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: _panelDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.straighten,
                  color: Theme.of(context).colorScheme.onSurface, size: 22),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Target Distance',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            label: 'Selected distance',
            value: hasInvalidCustomDistance
                ? 'Custom distance is invalid. Correct it or clear the field to use the standard slider.'
                : '${selectedDistanceKm.toStringAsFixed(1)} kilometers${_customTargetDistanceKm == null ? '' : ', custom target active'}',
            child: ExcludeSemantics(
              child: Text.rich(
                hasInvalidCustomDistance
                    ? TextSpan(text: distanceDisplayText)
                    : TextSpan(
                        text: selectedDistanceKm.toStringAsFixed(1),
                        children: [
                          TextSpan(
                              text: ' km',
                              style: Theme.of(context).textTheme.titleLarge)
                        ],
                      ),
                style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: hasInvalidCustomDistance
                      ? colorScheme.onSurfaceVariant
                      : colorScheme.onSurface,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.xs, children: [
            for (final preset in _quickPresets)
              ChoiceChip(
                label: Text(preset.label),
                showCheckmark: false,
                selectedColor: KaripaPalette.coral,
                backgroundColor: colorScheme.brightness == Brightness.light
                    ? const Color(0xFFF0EFEB)
                    : colorScheme.surfaceContainerHighest,
                side: BorderSide.none,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                labelStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: selectedDistanceKm == preset.km &&
                            !hasInvalidCustomDistance
                        ? KaripaPalette.midnight
                        : colorScheme.onSurface),
                selected: !hasInvalidCustomDistance &&
                    selectedDistanceKm == preset.km,
                onSelected:
                    _isGenerating ? null : (_) => _selectPreset(preset.km),
              ),
          ]),
          const SizedBox(height: AppSpacing.sm),
          _buildDistanceSlider(context),
          const SizedBox(height: AppSpacing.lg),
          Text('Snaps to common distances.',
              style: Theme.of(context).textTheme.bodySmall),
          TextButton.icon(
            style: TextButton.styleFrom(
                alignment: AlignmentDirectional.centerStart,
                padding: EdgeInsets.zero,
                backgroundColor: Colors.transparent,
                foregroundColor: colorScheme.brightness == Brightness.light
                    ? const Color(0xFFAD340D)
                    : colorScheme.primary),
            onPressed: _isGenerating ? null : _toggleCustomDistance,
            icon: Icon(_showCustomDistance ? Icons.expand_less : Icons.add),
            label: Text(_showCustomDistance
                ? 'Hide custom distance'
                : 'Enter a custom distance'),
          ),
          if (!_showCustomDistance)
            Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 8),
                child: Text('30.5–100 km',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: colorScheme.onSurfaceVariant))),
          if (_showCustomDistance)
            TextField(
              controller: _customDistanceController,
              enabled: !_isGenerating,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.done,
              onChanged: _handleCustomDistanceChanged,
              decoration: InputDecoration(
                labelText: 'Custom distance (km)',
                hintText: 'e.g. 30.5',
                helperText: '30.5?100 km, in 0.5 km steps.',
                helperMaxLines: 3,
                errorText: _customDistanceError,
              ),
            ),
          if (hasCustomDistanceInput)
            TextButton(
              onPressed: _isGenerating ? null : _returnToSlider,
              child: const Text('Return to standard slider'),
            ),
          const Divider(height: AppSpacing.xl),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
                child: Text('Estimated time',
                    style: Theme.of(context).textTheme.bodyMedium)),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
                child: Text(
                    hasInvalidCustomDistance
                        ? 'Enter a valid distance'
                        : planningDuration(widget.activity, selectedDistanceKm)
                            .duration,
                    textAlign: TextAlign.end,
                    style: Theme.of(context).textTheme.titleMedium)),
          ]),
          const SizedBox(height: AppSpacing.xs),
          if (!hasInvalidCustomDistance)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(
                planningDuration(widget.activity, selectedDistanceKm)
                    .assumption,
                textAlign: TextAlign.end,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}
