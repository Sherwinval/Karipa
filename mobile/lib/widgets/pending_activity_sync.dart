import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../services/active_recording_draft_store.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/device_connectivity.dart';

class PendingActivitySync extends StatefulWidget {
  const PendingActivitySync({super.key, required this.child});

  final Widget child;

  @override
  State<PendingActivitySync> createState() => _PendingActivitySyncState();
}

class _PendingActivitySyncState extends State<PendingActivitySync>
    with WidgetsBindingObserver {
  late final AuthService _auth;
  late final StreamSubscription<bool> _connectivity;
  int? _generation;

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthService>();
    _auth.addListener(_sessionChanged);
    WidgetsBinding.instance.addObserver(this);
    ActiveRecordingDraftStore.isRecording.addListener(_sync);
    _connectivity = DeviceConnectivity.changes.listen(
      (online) {
        if (online) _sync();
      },
      onError: (Object _) {
        // Startup and foreground sync are still available without native events.
      },
    );
    unawaited(_auth.initialized.then((_) {
      if (mounted) _sessionChanged();
    }));
  }

  void _sessionChanged() {
    final generation = _auth.sessionGeneration;
    if (_generation == generation) return;
    _generation = generation;
    _sync();
  }

  void _sync() => unawaited(_syncWhenReady());

  Future<void> _syncWhenReady() async {
    await _auth.initialized;
    if (!mounted ||
        !_auth.isAuthenticated ||
        ActiveRecordingDraftStore.isRecording.value) {
      return;
    }
    try {
      final draft =
          await ActiveRecordingDraftStore(_auth.recordingOwner).load();
      if (!mounted || (draft != null && draft.completedAtUtc == null)) return;
      await ApiService.syncPendingActivities();
    } catch (error) {
      debugPrint('Unable to sync pending activities: $error');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sync();
  }

  @override
  void dispose() {
    unawaited(_connectivity.cancel());
    ActiveRecordingDraftStore.isRecording.removeListener(_sync);
    WidgetsBinding.instance.removeObserver(this);
    _auth.removeListener(_sessionChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
