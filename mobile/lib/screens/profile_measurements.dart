part of 'profile_screen.dart';

// Presentation shares the screen library; lifecycle and state stay on the State.
extension _ProfileMeasurements on _ProfileScreenState {
  Widget _buildMeasurementsSection(
    AuthService authService,
    ThemeData theme,
    ColorScheme colorScheme,
    UnitPreferences units,
  ) {
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Body measurements', style: theme.textTheme.titleMedium),
        Text('Optional',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: colorScheme.onSurfaceVariant)),
      ],
    );
    final edit =
        authService.isAuthenticated && _profileLoaded && !_isEditingMeasurements
            ? TextButton(
                onPressed: _profileSaving ? null : _beginEditingMeasurements,
                child: const Text('Edit'),
              )
            : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, constraints) {
          if (edit != null &&
              constraints.maxWidth < 320 &&
              MediaQuery.textScalerOf(context).scale(14) > 18) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                heading,
                Align(alignment: AlignmentDirectional.centerEnd, child: edit),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: heading),
              if (edit != null) ...[
                const SizedBox(width: AppSpacing.sm),
                edit,
              ],
            ],
          );
        }),
        const SizedBox(height: AppSpacing.md),
        if (!authService.isAuthenticated) ...[
          const _MeasurementSummary(height: 'Not set', weight: 'Not set'),
          const SizedBox(height: 12),
          Text(
            'Sign in to save measurements to your account. You can still plan routes and track activities without them.',
            style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant),
          ),
        ] else if (_profileLoading) ...[
          const SizedBox(height: 16),
          const Center(child: CircularProgressIndicator()),
        ] else if (!_profileLoaded) ...[
          if (_profileError != null) ...[
            const SizedBox(height: 10),
            Text(_profileError!,
                style: TextStyle(color: colorScheme.error, fontSize: 13)),
          ],
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _profileLoading ? null : _loadMeasurements,
            child: const Text('Retry loading measurements'),
          ),
        ] else ...[
          if (!_isEditingMeasurements)
            _MeasurementSummary(
                height: _heightController.text.isEmpty
                    ? 'Not set'
                    : '${_heightController.text} ${units.heightUnit}',
                weight: _weightController.text.isEmpty
                    ? 'Not set'
                    : '${_weightController.text} ${units.weightUnit}')
          else
            Form(
              key: _profileFormKey,
              child: Column(
                children: [
                  TextFormField(
                    controller: _heightController,
                    enabled: _isEditingMeasurements && !_profileSaving,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (value) {
                      final parsed = double.tryParse(value.trim());
                      _draftHeightCm = parsed == null
                          ? null
                          : context.read<UnitPreferences>().heightToCm(parsed);
                    },
                    decoration: InputDecoration(
                      labelText: 'Height (${units.heightUnit})',
                      suffixText: units.heightUnit,
                      border: const OutlineInputBorder(),
                    ),
                    validator: (value) => _validateMeasurement(
                      value,
                      unit: units.heightUnit,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _weightController,
                    enabled: _isEditingMeasurements && !_profileSaving,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (value) {
                      final parsed = double.tryParse(value.trim());
                      _draftWeightKg = parsed == null
                          ? null
                          : context.read<UnitPreferences>().weightToKg(parsed);
                    },
                    decoration: InputDecoration(
                      labelText: 'Weight (${units.weightUnit})',
                      suffixText: units.weightUnit,
                      border: const OutlineInputBorder(),
                    ),
                    validator: (value) => _validateMeasurement(
                      value,
                      unit: units.weightUnit,
                    ),
                  ),
                ],
              ),
            ),
          if (_profileError != null) ...[
            const SizedBox(height: 10),
            Text(_profileError!,
                style: TextStyle(color: colorScheme.error, fontSize: 13)),
          ],
          const SizedBox(height: 12),
          if (_isEditingMeasurements) ...[
            LayoutBuilder(builder: (context, constraints) {
              final cancel = OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, AppSizes.buttonHeight),
                  side: BorderSide(
                      color: colorScheme.outline.withValues(alpha: 0.35)),
                ),
                onPressed: _profileSaving ? null : _cancelEditingMeasurements,
                child: const Text('Cancel'),
              );
              final save = FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, AppSizes.buttonHeight),
                  elevation: 0,
                ),
                onPressed: _profileSaving ? null : _saveMeasurements,
                child: _profileSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save'),
              );
              if (constraints.maxWidth <
                  240 * MediaQuery.textScalerOf(context).scale(14) / 14) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    cancel,
                    const SizedBox(height: AppSpacing.sm),
                    save,
                  ],
                );
              }
              return Row(children: [
                Expanded(child: cancel),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: save),
              ]);
            }),
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: colorScheme.onSurfaceVariant,
                    textStyle: theme.textTheme.labelMedium,
                    minimumSize:
                        const Size(AppSizes.touchTarget, AppSizes.touchTarget),
                    padding:
                        const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                  ),
                  onPressed: _profileSaving ? null : _clearMeasurements,
                  child: const Text('Clear values')),
            ),
          ],
        ],
        const SizedBox(height: AppSpacing.sm),
        Text('Weight supports eligible calorie estimates.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: colorScheme.onSurfaceVariant)),
        const _ProfileDisclosure(
            title: 'How measurements are used',
            details:
                'These measurements are optional. Weight supports provisional gross session calorie estimates using the published MET examples; adviser review is pending. Height is not used in the current calorie equation. Route planning and activity tracking work without them.'),
      ],
    );
  }
}
