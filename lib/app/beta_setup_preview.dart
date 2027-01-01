import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_identity.dart';
import '../domain/state/planner_state.dart';
import '../visual/components/studio_finish.dart';
import 'first_run_setup.dart';
import 'trial_welcome.dart';

/// Exercise the real setup on a draft. The preview has no save callback and
/// leaves the underlying workspace mounted, including the unlocked tools.
abstract final class BetaSetupPreview {
  static const enabled =
      AppIdentity.localBeta && bool.fromEnvironment('BSL_BETA_SETUP_PREVIEW');

  static Future<void> open(BuildContext context, PlannerState document) async {
    if (!enabled || ModalRoute.of(context)?.isCurrent != true) return;
    final duration = motionAllowed(context)
        ? const Duration(milliseconds: 180)
        : Duration.zero;
    await Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        fullscreenDialog: true,
        transitionDuration: duration,
        reverseTransitionDuration: duration,
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: animation.drive(CurveTween(curve: Curves.easeOutCubic)),
          child: child,
        ),
        pageBuilder: (context, _, _) {
          void close() {
            if (ModalRoute.of(context)?.isCurrent == true) {
              Navigator.of(context).pop();
            }
          }

          return CallbackShortcuts(
            bindings: {const SingleActivator(LogicalKeyboardKey.escape): close},
            child: Focus(
              autofocus: true,
              child: TrialWelcome(
                document: document,
                groups: FirstRunSetupSchema.groups,
                preview: true,
                busy: false,
                error: null,
                onSkip: close,
                onFinish: (_, _) => close(),
              ),
            ),
          );
        },
      ),
    );
  }
}
