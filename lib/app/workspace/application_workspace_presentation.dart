import 'package:flutter/material.dart';

import '../../domain/state/planner_state.dart';
import '../../visual/foundations/application_theme.dart';
import '../../visual/visual.dart';
import '../state/planner_application_controller.dart';

enum ApplicationWorkspaceDestination {
  planner,
  resourceMap,
  gathering,
  fishMap,
  opportunities,
  market,
}

/// Presentation only: never writes a Planner or standalone appearance setting.
@immutable
class ApplicationWorkspacePresentation {
  const ApplicationWorkspacePresentation({
    required this.spec,
    required this.standardSettings,
  });
  factory ApplicationWorkspacePresentation.resolve({
    required ApplicationWorkspaceDestination destination,
    required AppearanceSettings appearance,
  }) {
    return ApplicationWorkspacePresentation(
      spec: destination == ApplicationWorkspaceDestination.planner
          ? RetainedThemeRegistry.resolve(backgroundId: appearance.background)
          : applicationThemeForAppearance(appearance),
      standardSettings: StandardVisualSettings(
        backgroundId: appearance.background,
        accentHue: appearance.accentHue,
        rainbow: appearance.rainbow,
        neon: appearance.neon,
      ),
    );
  }

  final ThemeSpec spec;
  final StandardVisualSettings standardSettings;
}

/// One observable source for shared chrome, including overlays already open.
/// Only appearance/destination changes notify; market receipts and planning do
/// not re-theme the shell, and there is no animation or polling timer here.
class ApplicationWorkspacePresentationController
    extends ValueNotifier<ApplicationWorkspacePresentation> {
  ApplicationWorkspacePresentationController(this.controller)
    : super(
        ApplicationWorkspacePresentation.resolve(
          destination: ApplicationWorkspaceDestination.planner,
          appearance: controller.active.state.value.appearance,
        ),
      ) {
    _mode = controller.active;
    controller.activeMode.addListener(_modeChanged);
    _mode.state.addListener(_refresh);
    _refresh();
  }
  final PlannerApplicationController controller;
  late ModeFeatureController _mode;
  ApplicationWorkspaceDestination _destination =
      ApplicationWorkspaceDestination.planner;
  Object? _identity;
  void select(ApplicationWorkspaceDestination destination) {
    if (_destination == destination) return;
    _destination = destination;
    _refresh();
  }

  void _modeChanged() {
    _mode.state.removeListener(_refresh);
    _mode = controller.active;
    _mode.state.addListener(_refresh);
    _refresh();
  }

  void _refresh() {
    final appearance = _mode.state.value.appearance;
    final identity = (
      _destination,
      _destination == ApplicationWorkspaceDestination.planner
          ? appearance
          : (
              appearance.background,
              appearance.accentHue,
              appearance.neon,
              appearance.rainbow,
            ),
    );
    if (_identity == identity) return;
    _identity = identity;
    value = ApplicationWorkspacePresentation.resolve(
      destination: _destination,
      appearance: appearance,
    );
  }

  @override
  void dispose() {
    controller.activeMode.removeListener(_modeChanged);
    _mode.state.removeListener(_refresh);
    super.dispose();
  }
}
