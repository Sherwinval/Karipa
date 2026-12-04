import 'package:flutter/material.dart';
import '../theme/design_tokens.dart';
import '../widgets/activity_selection_card.dart';
import '../widgets/karipa_button.dart';
import '../widgets/karipa_feedback.dart';

enum _RecordingMode { planRoute, freeRecording }

class ActivitySelectionScreen extends StatefulWidget {
  const ActivitySelectionScreen({super.key});

  @override
  State<ActivitySelectionScreen> createState() =>
      _ActivitySelectionScreenState();
}

class _ActivitySelectionScreenState extends State<ActivitySelectionScreen> {
  String _selectedActivity = 'running';
  String _selectedRunType = 'running';
  String get _selectedCategory =>
      _selectedActivity == 'jogging' ? 'running' : _selectedActivity;
  _RecordingMode _mode = _RecordingMode.planRoute;
  bool _isNavigating = false;
  String? _navigationError;

  static const _activities = [
    (id: 'walking', label: 'Walking', icon: Icons.directions_walk),
    (id: 'running', label: 'Running', icon: Icons.directions_run_outlined),
    (id: 'cycling', label: 'Cycling', icon: Icons.directions_bike),
  ];

  Future<void> _continue() async {
    if (_isNavigating ||
        !_activities.any((item) => item.id == _selectedCategory)) return;
    setState(() {
      _isNavigating = true;
      _navigationError = null;
    });
    try {
      if (_mode == _RecordingMode.planRoute) {
        await Navigator.pushNamed(context, '/route_planning',
            arguments: {'activity': _selectedActivity});
      } else {
        await Navigator.pushNamed(context, '/active_tracking', arguments: {
          'activity': _selectedActivity,
          'recordingMode': 'free_recording',
        });
      }
    } catch (_) {
      if (mounted)
        setState(() => _navigationError =
            'Could not open the next screen. Please try again.');
    } finally {
      if (mounted) setState(() => _isNavigating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final margin = AppSpacing.pageMargin(MediaQuery.sizeOf(context).width);
    final scheme = theme.colorScheme;
    final shortScreen = MediaQuery.sizeOf(context).height < 500;
    final canvas = theme.brightness == Brightness.light
        ? Color.alphaBlend(
            scheme.surfaceContainer.withValues(alpha: 0.24), scheme.surface)
        : scheme.surface;
    return Scaffold(
      backgroundColor: canvas,
      appBar:
          AppBar(title: const Text('Start activity'), backgroundColor: canvas),
      body: SafeArea(
        top: false,
        bottom: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.all(margin),
          child: Center(
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(maxWidth: AppSizes.contentMaxWidth),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        decoration: BoxDecoration(
                            color: KaripaPalette.navy,
                            borderRadius:
                                BorderRadius.circular(AppRadii.panel)),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                  header: true,
                                  child: Text("What's your next move?",
                                      style: theme.textTheme.headlineSmall
                                          ?.copyWith(
                                              color: KaripaPalette.white))),
                              const SizedBox(height: AppSpacing.sm),
                              Text('Choose an activity and recording mode.',
                                  style: theme.textTheme.bodyMedium
                                      ?.copyWith(color: KaripaPalette.ivory)),
                            ])),
                    const SizedBox(height: AppSpacing.lg),
                    LayoutBuilder(builder: (context, constraints) {
                      final labelWidth = _labelWidth(
                          context,
                          _activities.map((activity) => activity.label),
                          theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800));
                      // Keep the existing icon/check row and scaled labels
                      // comfortable before putting all three cards in a row.
                      const iconRowWidth = 40.0 + 22.0;
                      final cardWidth = (labelWidth > iconRowWidth
                              ? labelWidth
                              : iconRowWidth) +
                          AppSpacing.md * 2;
                      final horizontal = constraints.maxWidth >=
                          cardWidth * 3 + AppSpacing.md * 2;
                      final cards = [
                        for (final activity in _activities)
                          ActivitySelectionCard(
                            label: activity.label,
                            icon: activity.icon,
                            selected: _selectedCategory == activity.id,
                            onTap: _isNavigating
                                ? null
                                : () => setState(() {
                                      _selectedActivity =
                                          activity.id == 'running'
                                              ? _selectedRunType
                                              : activity.id;
                                      _navigationError = null;
                                    }),
                          ),
                      ];
                      if (!horizontal) {
                        return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (int i = 0; i < cards.length; i++) ...[
                                if (i > 0)
                                  const SizedBox(height: AppSpacing.md),
                                cards[i],
                              ],
                            ]);
                      }
                      return IntrinsicHeight(
                          child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                            for (int i = 0; i < cards.length; i++) ...[
                              if (i > 0) const SizedBox(width: AppSpacing.md),
                              Expanded(child: cards[i]),
                            ],
                          ]));
                    }),
                    if (_selectedCategory == 'running') ...[
                      const SizedBox(height: AppSpacing.lg),
                      Semantics(
                          header: true,
                          child: Text('Run type',
                              style: theme.textTheme.titleMedium)),
                      const SizedBox(height: AppSpacing.sm),
                      LayoutBuilder(builder: (context, constraints) {
                        final labelWidth = _labelWidth(context,
                            ['Jogging', 'Running'], theme.textTheme.labelLarge);
                        final horizontal = constraints.maxWidth >=
                            (labelWidth +
                                    24 +
                                    AppSpacing.sm +
                                    AppSpacing.lg * 2) *
                                2;
                        return SegmentedButton<String>(
                          direction:
                              horizontal ? Axis.horizontal : Axis.vertical,
                          expandedInsets: horizontal ? EdgeInsets.zero : null,
                          style: SegmentedButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.lg,
                                vertical: AppSpacing.md),
                            foregroundColor: scheme.onSurface,
                            selectedForegroundColor: scheme.onSurface,
                            selectedBackgroundColor: Color.alphaBlend(
                                scheme.primary.withValues(alpha: 0.08),
                                scheme.surface),
                            animationDuration:
                                MediaQuery.disableAnimationsOf(context)
                                    ? Duration.zero
                                    : const Duration(milliseconds: 180),
                          ),
                          segments: [
                            ButtonSegment(
                                value: 'jogging',
                                label: Semantics(
                                    label: 'Run type: Jogging',
                                    excludeSemantics: true,
                                    child: const Text('Jogging'))),
                            ButtonSegment(
                                value: 'running',
                                label: Semantics(
                                    label: 'Run type: Running',
                                    excludeSemantics: true,
                                    child: const Text('Running'))),
                          ],
                          selected: {_selectedRunType},
                          onSelectionChanged: _isNavigating
                              ? null
                              : (selection) => setState(() {
                                    _selectedRunType = selection.single;
                                    _selectedActivity = selection.single;
                                    _navigationError = null;
                                  }),
                        );
                      }),
                    ],
                    const SizedBox(height: AppSpacing.xl),
                    Semantics(
                        header: true,
                        child: Text('Recording mode',
                            style: theme.textTheme.titleLarge)),
                    const SizedBox(height: AppSpacing.lg),
                    _RecordingModeOption(
                      title: 'Plan a route',
                      description:
                          'Generate a route around your target distance.',
                      icon: Icons.route_outlined,
                      selected: _mode == _RecordingMode.planRoute,
                      onTap: _isNavigating
                          ? null
                          : () => setState(() {
                                _mode = _RecordingMode.planRoute;
                                _navigationError = null;
                              }),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _RecordingModeOption(
                      title: 'Free recording',
                      description: 'Track freely without a planned route.',
                      icon: Icons.my_location_outlined,
                      selected: _mode == _RecordingMode.freeRecording,
                      onTap: _isNavigating
                          ? null
                          : () => setState(() {
                                _mode = _RecordingMode.freeRecording;
                                _navigationError = null;
                              }),
                    ),
                    if (_navigationError != null) ...[
                      const SizedBox(height: AppSpacing.lg),
                      Semantics(
                          liveRegion: true,
                          child: KaripaFeedback(
                              title: 'Unable to continue',
                              message: _navigationError!,
                              kind: FeedbackKind.error)),
                    ],
                  ]),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              margin,
              shortScreen ? AppSpacing.xs : AppSpacing.md,
              margin,
              shortScreen ? AppSpacing.xs : AppSpacing.lg),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ConstrainedBox(
              constraints:
                  const BoxConstraints(maxWidth: AppSizes.contentMaxWidth),
              child: SizedBox(
                  width: double.infinity,
                  child: KaripaButton(
                    label: _mode == _RecordingMode.planRoute
                        ? 'Continue to route planning'
                        : 'Continue to free recording',
                    icon: shortScreen ? null : Icons.arrow_forward,
                    isLoading: _isNavigating,
                    onPressed: _isNavigating ? null : _continue,
                  )),
            ),
          ]),
        ),
      ),
    );
  }
}

double _labelWidth(
    BuildContext context, Iterable<String> labels, TextStyle? style) {
  var width = 0.0;
  for (final label in labels) {
    final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context))
      ..layout();
    if (painter.width > width) width = painter.width;
    painter.dispose();
  }
  return width;
}

class _RecordingModeOption extends StatelessWidget {
  const _RecordingModeOption(
      {required this.title,
      required this.description,
      required this.icon,
      required this.selected,
      required this.onTap});
  final String title;
  final String description;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      label: '$title. $description',
      checked: selected,
      inMutuallyExclusiveGroup: true,
      enabled: onTap != null,
      onTap: onTap,
      child: ExcludeSemantics(
          child: ActivitySelectionSurface(
        selected: selected,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(AppRadii.control)),
                child: Icon(icon, size: 24, color: scheme.onSurface)),
            const SizedBox(width: AppSpacing.md),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(title, style: theme.textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.xs),
                  Text(description,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant)),
                ])),
            const SizedBox(width: AppSpacing.sm),
            ActivitySelectionIndicator(selected: selected),
          ]),
        ),
      )),
    );
  }
}
