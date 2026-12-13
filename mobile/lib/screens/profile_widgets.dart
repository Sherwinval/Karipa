part of 'profile_screen.dart';

class _ProfileSettingsIcon extends StatelessWidget {
  const _ProfileSettingsIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent =
        KaripaGreenAccent.supportingIcon(scheme.surface, scheme.brightness);
    const tileSize = AppSizes.icon + AppSpacing.sm;
    return SizedBox.square(
      dimension: AppSizes.icon,
      // Keep the original leading slot so every settings label stays aligned.
      child: OverflowBox(
        alignment: AlignmentDirectional.centerStart,
        minWidth: tileSize,
        maxWidth: tileSize,
        minHeight: tileSize,
        maxHeight: tileSize,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: accent.surface,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Icon(icon, size: AppSizes.icon, color: accent.foreground),
        ),
      ),
    );
  }
}

class _MeasurementSummary extends StatelessWidget {
  const _MeasurementSummary({required this.height, required this.weight});
  final String height;
  final String weight;
  @override
  Widget build(BuildContext context) {
    Widget metric(String label, String value) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: AppSpacing.xs),
          Text(value,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ]);
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 340 &&
          MediaQuery.textScalerOf(context).scale(14) > 18) {
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          metric('Height', height),
          const SizedBox(height: AppSpacing.md),
          metric('Weight', weight)
        ]);
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: metric('Height', height)),
        const SizedBox(width: AppSpacing.lg),
        Expanded(child: metric('Weight', weight))
      ]);
    });
  }
}

class _ProfileDisclosure extends StatelessWidget {
  const _ProfileDisclosure({required this.title, required this.details});
  final String title;
  final String details;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: AppSpacing.md),
      shape: const Border(),
      collapsedShape: const Border(),
      minTileHeight: AppSizes.touchTarget,
      backgroundColor: Colors.transparent,
      collapsedBackgroundColor: Colors.transparent,
      iconColor: scheme.primary,
      collapsedIconColor: scheme.primary,
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      title: Text(title,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600)),
      children: [
        Text(details,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant))
      ],
    );
  }
}

class _EditProfileNameDialog extends StatefulWidget {
  const _EditProfileNameDialog({
    required this.initialName,
    required this.onSave,
  });

  final String initialName;
  final Future<void> Function(String name) onSave;

  @override
  State<_EditProfileNameDialog> createState() => _EditProfileNameDialogState();
}

class _EditProfileNameDialogState extends State<_EditProfileNameDialog> {
  late final TextEditingController _controller;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(name);
      if (mounted) Navigator.pop(context, true);
    } on SessionExpiredException {
      if (mounted) setState(() => _saving = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit profile name'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            maxLength: 80,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Name',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save'),
        ),
      ],
    );
  }
}
