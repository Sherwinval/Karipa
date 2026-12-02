import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/weekly_leaderboard.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/unit_preferences.dart';
import '../widgets/karipa_feedback.dart';
import '../widgets/main_tab_scope.dart';
import '../widgets/main_navigation_bar.dart';

class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key, this.now});

  final DateTime Function()? now;

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen>
    with WidgetsBindingObserver {
  bool _isLoading = true;
  bool _active = false;
  bool _guest = false;
  bool _needsSignIn = false;
  int _activityIndex = 0;
  static const _activityTabs = [
    'All',
    'Walking',
    'Jogging',
    'Running',
    'Cycling'
  ];
  String? get _activityType =>
      _activityIndex == 0 ? null : _activityTabs[_activityIndex].toLowerCase();
  String? _session;
  String? _loadedSession;
  String? _error;
  WeeklyLeaderboard? _board;
  Timer? _timer;
  int _requestId = 0;
  DateTime? _resetRetryAt;

  DateTime get _now => (widget.now?.call() ?? DateTime.now()).toUtc();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ApiService.activityRevision.addListener(_activityChanged);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = MainTabScope.maybeOf(context);
    final active =
        scope?.isActive(1) ?? (ModalRoute.isCurrentOf(context) ?? true);
    final auth = context.watch<AuthService>();
    final session = '${auth.userId}:${auth.isAuthenticated}:${auth.isGuest}';
    if ((active && !_active) ||
        (session != _session && session != _loadedSession)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadLeaderboard();
      });
    }
    _session = session;
    _active = active;
  }

  void _activityChanged() {
    if (mounted) _loadLeaderboard();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _active) _loadLeaderboard();
  }

  void _tick() {
    if (!mounted || !_active || _guest || _needsSignIn) return;
    final board = _board;
    if (board == null) return;
    if (!_now.isBefore(board.nextResetAt) &&
        !_isLoading &&
        (_resetRetryAt == null || !_now.isBefore(_resetRetryAt!))) {
      _resetRetryAt = _now.add(const Duration(seconds: 30));
      _loadLeaderboard();
    } else {
      setState(() {});
    }
  }

  Future<void> _loadLeaderboard() async {
    final requestId = ++_requestId;
    final auth = context.read<AuthService>();
    await auth.initialized;
    if (!mounted || requestId != _requestId) return;
    final guest = auth.isGuest || !auth.isAuthenticated;
    final session = '${auth.userId}:${auth.isAuthenticated}:${auth.isGuest}';
    setState(() {
      _guest = guest;
      _isLoading = !guest;
      _error = null;
      _needsSignIn = false;
      // Expired ranks must never carry over while the reset request is pending.
      if (guest ||
          session != _loadedSession ||
          (_board != null && !_now.isBefore(_board!.nextResetAt))) {
        _board = null;
      }
      _loadedSession = session;
    });
    if (guest) return;
    try {
      final board = WeeklyLeaderboard.fromJson(
          await ApiService.getWeeklyLeaderboard(activityType: _activityType));
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _board = board;
        _isLoading = false;
      });
    } on AuthenticationRequiredException {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _needsSignIn = true;
        _isLoading = false;
        _board = null;
      });
    } catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    ApiService.activityRevision.removeListener(_activityChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onNavigationTapped(int index) {
    final scope = MainTabScope.maybeOf(context);
    if (scope != null) {
      scope.select(index);
      return;
    }
    if (index == 1) return;
    final route = switch (index) {
      0 => '/home',
      2 => '/activity_history',
      3 => '/profile',
      _ => '/home',
    };
    Navigator.pushNamedAndRemoveUntil(context, route, (route) => false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final units = context.watch<UnitPreferences>();
    final board = _board;
    final current = board?.currentUser;
    return MainSection(
      appBar: AppBar(
        automaticallyImplyLeading: MainTabScope.maybeOf(context) == null,
        title: const Text('Weekly Leaderboard'),
        actions: [
          IconButton(
            tooltip: 'Refresh leaderboard',
            onPressed:
                _isLoading || _guest || _needsSignIn ? null : _loadLeaderboard,
            icon: const Icon(Icons.refresh),
          )
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, constraints) {
          final pinSummary = constraints.maxHeight >= 420;
          final summary =
              !_guest && !_isLoading && _error == null && current != null
                  ? _YourRankCard(
                      entry: current, units: units, activityType: _activityType)
                  : null;
          return Column(children: [
            Material(
              color: Colors.transparent,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(children: [
                  for (var index = 0; index < _activityTabs.length; index++)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(_activityTabs[index]),
                        selected: _activityIndex == index,
                        onSelected: (selected) {
                          if (!selected) return;
                          setState(() {
                            _activityIndex = index;
                            _board = null;
                          });
                          if (!_needsSignIn) _loadLeaderboard();
                        },
                      ),
                    ),
                ]),
              ),
            ),
            Expanded(
                child: RefreshIndicator(
              onRefresh: _loadLeaderboard,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: colors.inverseSurface,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: DefaultTextStyle(
                      style: theme.textTheme.bodyMedium!
                          .copyWith(color: colors.onInverseSurface),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.leaderboard,
                                color: colors.onInverseSurface, size: 32),
                            const SizedBox(height: 12),
                            Text('Move together this week',
                                style: theme.textTheme.titleLarge?.copyWith(
                                    color: colors.onInverseSurface,
                                    fontWeight: FontWeight.bold)),
                            const SizedBox(height: 8),
                            const Text(
                                'Walk, jog, run or cycle. Every positive distance counts for verified members.'),
                            const SizedBox(height: 12),
                            Text(board?.periodLabel ??
                                'Sunday–Saturday · Philippine time'),
                            const SizedBox(height: 8),
                            if (board != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  border: Border.all(
                                      color: colors.onInverseSurface),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Text(board.countdown(_now)),
                              ),
                            const SizedBox(height: 4),
                            const Text('Sun 12:00 AM PHT'),
                          ]),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (!pinSummary && summary != null) summary,
                  if (_needsSignIn)
                    KaripaFeedback(
                      title: 'Sign in again',
                      message:
                          'Your session has ended. Sign in again to see this week’s rankings and compete for a spot.',
                      kind: FeedbackKind.information,
                      actionLabel: 'Sign in',
                      onAction: () => Navigator.pushNamed(context, '/login'),
                    )
                  else if (_guest)
                    KaripaFeedback(
                      title: 'Join the weekly leaderboard',
                      message:
                          'Sign in and verify your account to compete. Guest activities stay on this device.',
                      kind: FeedbackKind.empty,
                      actionLabel: 'Sign in',
                      onAction: () => Navigator.pushNamed(context, '/login'),
                    )
                  else if (_isLoading)
                    const Center(
                        child: Padding(
                            padding: EdgeInsets.all(32),
                            child: CircularProgressIndicator()))
                  else if (_error != null)
                    KaripaFeedback(
                      title: 'Could not load the leaderboard',
                      message: _error!,
                      kind: FeedbackKind.error,
                      actionLabel: 'Retry',
                      onAction: _loadLeaderboard,
                    )
                  else if (board == null || board.entries.isEmpty)
                    KaripaFeedback(
                      title: 'A fresh week starts here',
                      message: _activityIndex == 0
                          ? 'Your chance to be up here! Complete and save an activity to claim a spot on this week’s board.'
                          : 'Your chance to be up here! No ${_activityType!} distances yet this week. Save a ${_activityType!} activity and lead the way.',
                      kind: FeedbackKind.empty,
                    )
                  else ...[
                    Text('This week’s podium',
                        style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    // A vertical podium keeps names and metrics readable at narrow
                    // widths and with enlarged accessibility text.
                    for (final entry in board.entries.take(3))
                      _EntryCard(entry: entry, units: units, podium: true),
                    if (board.entries.length > 3) ...[
                      const SizedBox(height: 16),
                      Text('Top members', style: theme.textTheme.titleMedium),
                      for (final entry in board.entries.skip(3))
                        _EntryCard(entry: entry, units: units),
                    ],
                    const SizedBox(height: 8),
                    Text(
                        'Profiles and weekly totals are public. Activity details are private.',
                        style: theme.textTheme.bodySmall),
                  ],
                ],
              ),
            )),
            if (pinSummary && summary != null) summary,
          ]);
        }),
      ),
      bottomNavigationBar:
          MainNavigationBar(currentIndex: 1, onTap: _onNavigationTapped),
    );
  }
}

class _EntryCard extends StatelessWidget {
  const _EntryCard(
      {required this.entry, required this.units, this.podium = false});
  final LeaderboardEntry entry;
  final UnitPreferences units;
  final bool podium;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const medals = [Color(0xFFD4AF37), Color(0xFFC0C0C0), Color(0xFFCD7F32)];
    return Card(
      key: ValueKey('leaderboard-rank-${entry.rank}'),
      color: entry.isCurrentUser
          ? colors.primaryContainer.withValues(alpha: 0.2)
          : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
            color:
                entry.isCurrentUser ? colors.primary : colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Column(children: [
            _ProfileAvatar(entry: entry),
            const SizedBox(height: 8),
            if (podium)
              Icon(Icons.emoji_events, color: medals[entry.rank! - 1]),
            Text('#${entry.rank}',
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(width: 16),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('${entry.name}${entry.isCurrentUser ? ' (You)' : ''}',
                    style: Theme.of(context).textTheme.titleMedium),
                Text(
                    '${entry.activityCount} ${entry.activityCount == 1 ? 'activity' : 'activities'}'),
                const SizedBox(height: 4),
                Text(units.formatDistance(entry.totalDistanceKm),
                    style: Theme.of(context).textTheme.titleLarge),
              ])),
        ]),
      ),
    );
  }
}

class _ProfileAvatar extends StatefulWidget {
  const _ProfileAvatar({required this.entry});
  final LeaderboardEntry entry;

  @override
  State<_ProfileAvatar> createState() => _ProfileAvatarState();
}

class _ProfileAvatarState extends State<_ProfileAvatar> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _decodePhoto();
  }

  @override
  void didUpdateWidget(_ProfileAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.profilePhoto != widget.entry.profilePhoto) {
      _decodePhoto();
    }
  }

  void _decodePhoto() {
    _bytes = null;
    try {
      final photo = widget.entry.profilePhoto;
      if (photo != null && photo.isNotEmpty) {
        _bytes = base64Decode(photo.contains(',')
            ? photo.substring(photo.indexOf(',') + 1)
            : photo);
      }
    } on FormatException {
      // Missing or malformed pictures retain the readable initials fallback.
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final name = entry.name.trim();
    final initials = name.isEmpty
        ? '?'
        : name
            .split(RegExp(r'\s+'))
            .take(2)
            .map((part) => part.characters.first.toUpperCase())
            .join();
    final fallback = Center(child: Text(initials));
    return Semantics(
      label: '${entry.name} profile picture',
      child: CircleAvatar(
          radius: 24,
          child: ClipOval(
            child: _bytes == null
                ? fallback
                : Image.memory(_bytes!,
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, error, stack) => fallback),
          )),
    );
  }
}

class _YourRankCard extends StatelessWidget {
  const _YourRankCard(
      {required this.entry, required this.units, this.activityType});
  final LeaderboardEntry entry;
  final UnitPreferences units;
  final String? activityType;

  @override
  Widget build(BuildContext context) {
    final gap = entry.distanceToNextRankKm;
    final gapLabel = gap == null
        ? null
        : '${((units.distanceFromKm(gap) * 100).ceil() / 100).toStringAsFixed(2)} ${units.distanceUnit}';
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Your weekly rank',
                  style: Theme.of(context).textTheme.titleSmall),
              if (entry.qualifies) ...[
                Text(
                    '#${entry.rank} · ${units.formatDistance(entry.totalDistanceKm)}'),
                Text(gap == null
                    ? 'You’re leading the way. Keep moving!'
                    : '$gapLabel to move ahead of the next rank'),
              ] else
                Text(activityType == null
                    ? 'Complete an activity to join this week’s board. Make sure your account is verified.'
                    : 'Complete a $activityType activity to join this week’s $activityType board. Make sure your account is verified.'),
            ],
          )),
    );
  }
}
