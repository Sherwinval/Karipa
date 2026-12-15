import 'package:flutter/material.dart';
import '../theme/design_tokens.dart';
import 'package:intl/intl.dart';
import '../services/api_service.dart';
import '../services/device_connectivity.dart';
import '../models/activity_model.dart';
import 'package:provider/provider.dart';
import '../services/unit_preferences.dart';
import '../widgets/main_tab_scope.dart';
import '../widgets/green_accent_icon.dart';

class ActivityHistoryScreen extends StatefulWidget {
  const ActivityHistoryScreen({super.key});

  @override
  State<ActivityHistoryScreen> createState() => _ActivityHistoryScreenState();
}

class _ActivityHistoryScreenState extends State<ActivityHistoryScreen> {
  bool _isLoading = true;
  bool _wasActive = true;
  List<ActivityModel> _activities = [];
  String? _errorMessage;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    ApiService.activityRevision.addListener(_fetchHistory);
    _fetchHistory();
  }

  @override
  void dispose() {
    ApiService.activityRevision.removeListener(_fetchHistory);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = MainTabScope.maybeOf(context);
    final active = scope == null || scope.index == 2;
    if (active && !_wasActive && !_isLoading) _fetchHistory();
    _wasActive = active;
  }

  Future<void> _fetchHistory() async {
    final request = ++_request;
    setState(() => _isLoading = _activities.isEmpty);
    List<ActivityModel> pending = [];
    try {
      pending = await ApiService.getPendingActivities();
      if (!mounted || request != _request) return;
      if (pending.isNotEmpty) {
        setState(() {
          _activities = pending;
          _errorMessage = null;
          _isLoading = false;
        });
      }
      if (pending.isNotEmpty && await DeviceConnectivity.isOffline()) return;
      final saved = await ApiService.getActivities();
      final list = [
        ...saved,
        ...pending.where((item) => !saved.any((savedItem) =>
            savedItem.startedAt.millisecondsSinceEpoch ==
                item.startedAt.millisecondsSinceEpoch &&
            savedItem.completedAt.millisecondsSinceEpoch ==
                item.completedAt.millisecondsSinceEpoch &&
            savedItem.activityType == item.activityType)),
      ]..sort((a, b) => b.completedAt.compareTo(a.completedAt));
      if (mounted && request == _request) {
        setState(() {
          _activities = list;
          _errorMessage = null;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted && request == _request) {
        setState(() {
          if (pending.isEmpty) {
            _errorMessage = e.toString().replaceFirst('Exception: ', '');
          }
          _isLoading = false;
        });
      }
    }
  }

  IconData _getActivityIcon(String type) {
    switch (type.toLowerCase()) {
      case 'cycling':
        return Icons.directions_bike;
      case 'walking':
        return Icons.directions_walk;
      case 'jogging':
      case 'running':
      default:
        return Icons.directions_run;
    }
  }

  @override
  Widget build(BuildContext context) {
    final units = context.watch<UnitPreferences>();
    final tabScope = MainTabScope.maybeOf(context);
    final clearance =
        tabScope == null ? 0.0 : MediaQuery.paddingOf(context).bottom;
    return MainSection(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: tabScope != null
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Back',
                onPressed: () => Navigator.of(context)
                    .pushNamedAndRemoveUntil('/home', (route) => false),
              ),
        title: const Text('Activity History',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Theme.of(context).colorScheme.surface,
        elevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: _fetchHistory,
        color: Theme.of(context).colorScheme.onSurface,
        child: _isLoading
            ? Center(
                child: CircularProgressIndicator(
                    color: Theme.of(context).colorScheme.onSurface))
            : _errorMessage != null
                ? Center(
                    child: SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        child: Padding(
                          padding:
                              EdgeInsets.fromLTRB(32, 32, 32, 32 + clearance),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                _errorMessage!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 16),
                              ElevatedButton(
                                onPressed: _fetchHistory,
                                child: const Text('Try Again'),
                              ),
                            ],
                          ),
                        )),
                  )
                : _activities.isEmpty
                    ? Center(
                        child: SingleChildScrollView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(
                                  32, 32, 32, 32 + clearance),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.history_toggle_off,
                                      size: 64,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface),
                                  const SizedBox(height: 16),
                                  const Text(
                                    'No Activities Found',
                                    style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Completed outdoor workouts recorded through GPS will be saved here automatically.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                        fontSize: 13),
                                  ),
                                  const SizedBox(height: 24),
                                  ElevatedButton(
                                    onPressed: () {
                                      Navigator.pushNamed(
                                          context, '/activity_selection');
                                    },
                                    style: ElevatedButton.styleFrom(
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(12)),
                                    ),
                                    child: const Text('Start an Activity'),
                                  ),
                                ],
                              ),
                            )),
                      )
                    : ListView.builder(
                        padding:
                            EdgeInsets.fromLTRB(16, 16, 16, 16 + clearance),
                        itemCount: _activities.length,
                        itemBuilder: (context, index) {
                          final item = _activities[index];
                          final scheme = Theme.of(context).colorScheme;
                          final accent = KaripaGreenAccent.activityIcon(
                              CardTheme.of(context).color ??
                                  scheme.surfaceContainerLow,
                              scheme.brightness);
                          final dateFormatted =
                              DateFormat('MMMM d, yyyy • h:mm a')
                                  .format(item.startedAt);

                          return Card(
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                              side: BorderSide(
                                  color: Theme.of(context).colorScheme.outline),
                            ),
                            margin: const EdgeInsets.only(bottom: 14),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(18),
                              onTap: () {
                                Navigator.pushNamed(
                                  context,
                                  '/activity_details',
                                  arguments: {'activity': item},
                                ).then((_) => _fetchHistory());
                              },
                              child: Padding(
                                padding: const EdgeInsets.all(16.0),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        GreenAccentIcon(
                                          icon: _getActivityIcon(
                                              item.activityType),
                                          accent: accent,
                                          size: 42,
                                          glyphSize: 22,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                item.activityType.toUpperCase(),
                                                style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 16,
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .primary,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                item.recordingMode ==
                                                        'free_recording'
                                                    ? 'Free Recording'
                                                    : 'Plan a Route',
                                                style: TextStyle(
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                    fontSize: 12),
                                              ),
                                              if (item.id
                                                  .startsWith('pending-'))
                                                Text(
                                                  'Pending sync',
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .labelSmall,
                                                ),
                                              Text(
                                                dateFormatted,
                                                style: TextStyle(
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                    fontSize: 12),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Icon(Icons.chevron_right,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurface),
                                      ],
                                    ),
                                    const SizedBox(height: 14),
                                    const Divider(height: 1),
                                    const SizedBox(height: 14),
                                    Wrap(
                                      spacing: AppSpacing.lg,
                                      runSpacing: AppSpacing.md,
                                      children: [
                                        _buildMetricCol(
                                            'DISTANCE',
                                            units.formatDistance(
                                                item.distanceKm)),
                                        _buildMetricCol(
                                            'ACTIVE', item.formattedDuration),
                                        _buildMetricCol(
                                          item.activityType.toLowerCase() ==
                                                  'cycling'
                                              ? 'SPEED'
                                              : 'PACE',
                                          item.activityType.toLowerCase() ==
                                                  'cycling'
                                              ? units.formatSpeed(
                                                  item.averageSpeedKmh ?? 0)
                                              : units.formatPace(
                                                  item.averagePaceMinPerKm ??
                                                      0),
                                        ),
                                        _buildMetricCol(
                                          'EST. GROSS CALORIES · PROVISIONAL',
                                          item.calories == null
                                              ? 'Unavailable'
                                              : '${item.calories!.toStringAsFixed(0)} kcal',
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'Total elapsed: ${_formatDuration(item.totalElapsedSeconds)}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
      ),
    );
  }

  Widget _buildMetricCol(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ],
    );
  }

  String _formatDuration(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final remainder = seconds % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
  }
}
