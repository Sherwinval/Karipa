import 'package:flutter/material.dart';
import '../theme/design_tokens.dart';
import '../widgets/karipa_logo.dart';
import 'package:provider/provider.dart';
import '../services/auth_service.dart';
import '../services/active_recording_draft_store.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _fadeAnimation =
        CurvedAnimation(parent: _animController, curve: Curves.easeInOut);
    _animController.forward();

    _checkSession();
  }

  Future<void> _checkSession() async {
    final auth = Provider.of<AuthService>(context, listen: false);
    await auth.initialized;
    if (!mounted) return;

    if (auth.isAuthenticated || auth.isGuest) {
      final draft = await ActiveRecordingDraftStore(auth.recordingOwner).load();
      if (!mounted) return;
      final navigator = Navigator.of(context);
      if (draft == null) {
        navigator.pushReplacementNamed('/home');
      } else {
        navigator.pushReplacementNamed('/active_tracking', arguments: {
          'draft': draft,
          'route': draft.route,
          'activity': draft.activityType,
          'recordingMode':
              draft.recordingMode == 'free' ? 'free_recording' : 'plan_route',
        });
      }
    } else {
      Navigator.pushReplacementNamed(context, '/login');
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - AppSpacing.xxl * 1.5)
                    .clamp(0.0, double.infinity),
              ),
              child: Center(
                child: FadeTransition(
                  opacity: MediaQuery.disableAnimationsOf(context)
                      ? const AlwaysStoppedAnimation<double>(1)
                      : _fadeAnimation,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const KaripaLogo(width: 280),
                      const SizedBox(height: AppSpacing.xl),
                      Text(
                        'Smart Route Generation & Tracking',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: AppSpacing.xxl),
                      const SizedBox.square(
                        dimension: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          semanticsLabel: 'Loading Karipa',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
