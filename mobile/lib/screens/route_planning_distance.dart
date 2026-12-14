part of 'route_planning_screen.dart';

// Presentation shares the screen library; lifecycle and state stay on the State.
extension _RoutePlanningDistance on _RoutePlanningScreenState {
  Widget _buildDistanceCard(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final panel = _panelDecoration(context);
    final choice =
        KaripaGreenAccent.secondaryChoice(panel.color!, colorScheme.brightness);
    final chipText = theme.chipTheme.labelStyle?.color;
    final estimate = planningDuration(widget.activity, _targetDistanceKm);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GreenAccentIcon(
                icon: Icons.straighten,
                accent: KaripaGreenAccent.activityIcon(
                    panel.color!, colorScheme.brightness),
                size: 22,
                glyphSize: 18,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: ExcludeSemantics(
                  child: Text(
                    'Target distance',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            label: 'Target distance in kilometers',
            child: TextField(
              key: _distanceFieldKey,
              controller: _distanceController,
              focusNode: _distanceFocusNode,
              enabled: !_isGenerating,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.done,
              onChanged: _updateDistance,
              style: textTheme.headlineMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
                color: colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
              decoration: InputDecoration(
                fillColor: colorScheme.surface,
                suffixIcon: ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(
                        start: AppSpacing.sm, end: AppSpacing.lg),
                    child: Center(
                      widthFactor: 1,
                      child: Text('km',
                          style: textTheme.titleMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant)),
                    ),
                  ),
                ),
                errorText: _distanceError,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.xs, children: [
            for (final preset in _quickPresets)
              ChoiceChip(
                label: Text(preset.label),
                showCheckmark: true,
                backgroundColor: colorScheme.surface,
                selectedColor: choice.surface,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadii.control)),
                labelStyle: textTheme.labelLarge?.copyWith(
                    color: WidgetStateColor.resolveWith((states) {
                  if (states.contains(WidgetState.selected) &&
                      !states.contains(WidgetState.disabled)) {
                    return choice.foreground;
                  }
                  return WidgetStateProperty.resolveAs(chipText, states) ??
                      colorScheme.onSurface;
                })),
                checkmarkColor:
                    _isGenerating ? theme.disabledColor : choice.foreground,
                // Whole and half kilometers are exact doubles.
                selected:
                    _distanceInputIsValid && _targetDistanceKm == preset.km,
                onSelected:
                    _isGenerating ? null : (_) => _selectPreset(preset.km),
              ),
          ]),
          const Divider(height: AppSpacing.xl),
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            spacing: AppSpacing.sm,
            overflowSpacing: AppSpacing.xs,
            children: [
              Text('Estimated time', style: textTheme.bodyMedium),
              Text(_distanceInputIsValid ? estimate.duration : '—',
                  semanticsLabel: _distanceInputIsValid ? null : 'Unavailable',
                  style: textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            estimate.assumption,
            style: textTheme.bodySmall
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
