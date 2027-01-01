import 'dart:async';
import 'dart:io';

import 'package:bdo_fishing_core/bdo_fishing_core.dart';
import 'package:bdo_gathering_companion/bdo_gathering_companion.dart';
import 'package:flutter/material.dart';

import '../app_identity.dart';
import '../data/persistence/planner_state_repository.dart';
import '../domain/market/market_price_gateway.dart';
import '../domain/state/planner_state.dart' show MarketLoadingSpirit;
import '../features/fishing/fish_map_workspace.dart';
import '../features/market/market_spirit_scene.dart';
import '../features/resource_map/resource_map_workspace.dart';
import '../shared/overlays/draggable_overlay_surface.dart';
import '../visual/components/app_button.dart';
import '../visual/components/app_surface.dart';
import '../visual/components/section_header.dart';
import '../visual/foundations/app_scroll_behavior.dart';
import '../visual/foundations/theme_spec.dart';
import '../visual/sakura_night_garden/sakura_motion.dart';
import '../visual/sakura_night_garden/sakura_spec.dart';
import '../visual/standard/standard_spec.dart';
import '../visual/water/water_motion.dart';
import '../visual/water/water_themes.dart';
import 'application_bootstrap.dart';
import 'first_launch_migration_view.dart';
import 'first_run_setup.dart';
import 'first_run_setup_view.dart';
import 'trial_welcome.dart';
import 'update/beta_update.dart';
import 'window/app_startup_frame.dart';
import 'window/window_host_service.dart';
import 'workspace/application_workspace.dart';
import 'workspace/application_workspace_presentation.dart';
import 'workspace/retained_workspace_viewport.dart';

/// Creates the app-owned Fish service host without waiting for the full
/// application bundle. The service starts as soon as the validated personal
/// data directory is available, while the normal app bootstrap continues.
FishCompanionRuntimeHost createApplicationFishCompanionRuntimeHost({
  required Future<Directory> Function() applicationDirectory,
  Future<Directory> Function()? webViewDataDirectory,
  Directory? referenceCacheDirectory,
  FishCompanionRuntimeStarter? starter,
}) {
  return FishCompanionRuntimeHost.withStarter((cancellation) async {
    final directory = await _waitForFishStartupValue(
      applicationDirectory(),
      cancellation,
    );
    if (starter != null) return starter(cancellation);
    return FishCompanionRuntime(
      personalDataRoot: directory,
      webViewDataRoot: webViewDataDirectory == null
          ? Directory(
              '${directory.absolute.path}${Platform.pathSeparator}webview2',
            )
          : await _waitForFishStartupValue(
              webViewDataDirectory(),
              cancellation,
            ),
      referenceCacheRoot:
          referenceCacheDirectory ?? applicationFishReferenceCacheDirectory(),
    ).start(cancellation: cancellation);
  });
}

Future<T> _waitForFishStartupValue<T>(
  Future<T> value,
  FishCompanionStartupCancellation cancellation,
) {
  cancellation.throwIfCanceled();
  final result = Completer<T>();
  var settled = false;
  unawaited(
    value.then<void>(
      (resolved) {
        if (settled) return;
        settled = true;
        result.complete(resolved);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (settled) return;
        settled = true;
        result.completeError(error, stackTrace);
      },
    ),
  );
  unawaited(
    cancellation.whenCanceled.then<void>((_) {
      if (settled) return;
      settled = true;
      result.completeError(const FishCompanionStartupCanceled());
    }),
  );
  return result.future;
}

/// Resolves disposable Fish reference data outside the movable personal-data
/// root. The runtime still receives this directory explicitly and will reject
/// it if a user-selected personal root overlaps it.
Directory applicationFishReferenceCacheDirectory({
  Map<String, String>? environment,
}) {
  final localAppData = (environment ?? Platform.environment)['LOCALAPPDATA']
      ?.trim();
  if (localAppData == null || localAppData.isEmpty) {
    throw StateError(
      'LOCALAPPDATA is unavailable; the Fish reference cache cannot be '
      'resolved.',
    );
  }
  return Directory(
    <String>[
      localAppData,
      AppIdentity.localCacheDirectoryName,
      'Reference Cache',
      'Fish Companion',
    ].join(Platform.pathSeparator),
  );
}

class BdoCraftPlannerApp extends StatelessWidget {
  const BdoCraftPlannerApp({
    required this.applicationFuture,
    this.startupArtwork,
    this.marketGateway,
    this.resourceMapConfiguration = const ResourceMapWorkspaceConfiguration(),
    this.fishCompanionRuntimeHost,
    this.fishCompanionRuntimeStarter,
    this.fishCompanionPageReadinessOverride,
    this.diagnosticDeferFishPrewarm = false,
    this.updateService,
    this.updateSource,
    this.enableBetaUpdates = AppIdentity.outOfProcessBetaUpdatesEnabled,
    this.enableOpportunityAutoCheck = true,
    this.repeatFullSetupEveryApplicationVersion =
        AppIdentity.repeatFullSetupEveryApplicationVersion,
    this.windowHost = const WindowHostService(),
    super.key,
  }) : assert(
         fishCompanionRuntimeHost == null ||
             fishCompanionRuntimeStarter == null,
         'Provide either a Fish runtime host or a starter, not both.',
       );

  final Future<ApplicationBundle> applicationFuture;
  final Future<String?>? startupArtwork;
  final MarketPriceGateway? marketGateway;
  final ResourceMapWorkspaceConfiguration resourceMapConfiguration;
  final FishCompanionRuntimeHost? fishCompanionRuntimeHost;
  final FishCompanionRuntimeStarter? fishCompanionRuntimeStarter;
  final FishCompanionPageReadinessOverride? fishCompanionPageReadinessOverride;
  final bool diagnosticDeferFishPrewarm;
  final BetaUpdateService? updateService;
  final String? updateSource;
  final bool enableBetaUpdates;
  final bool enableOpportunityAutoCheck;
  final bool repeatFullSetupEveryApplicationVersion;
  final WindowHostService windowHost;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: AppIdentity.displayName,
    debugShowCheckedModeBanner: false,
    scrollBehavior: const AppScrollBehavior(),
    builder: (_, child) => TooltipVisibility(visible: false, child: child!),
    theme: SakuraNightGardenSpec.theme.materialTheme(),
    home: ThemeSpecScope(
      spec: SakuraNightGardenSpec.theme,
      child: StandardVisualScope(
        settings: const StandardVisualSettings(
          backgroundId: SakuraNightGardenSpec.backgroundId,
          accentHue: 341,
        ),
        child: _BootstrapGate(
          applicationFuture: applicationFuture,
          startupArtwork: startupArtwork,
          marketGateway: marketGateway,
          resourceMapConfiguration: resourceMapConfiguration,
          fishCompanionRuntimeHost: fishCompanionRuntimeHost,
          fishCompanionRuntimeStarter: fishCompanionRuntimeStarter,
          fishCompanionPageReadinessOverride:
              fishCompanionPageReadinessOverride,
          diagnosticDeferFishPrewarm: diagnosticDeferFishPrewarm,
          updateService: updateService,
          updateSource: updateSource,
          enableBetaUpdates: enableBetaUpdates,
          enableOpportunityAutoCheck: enableOpportunityAutoCheck,
          repeatFullSetupEveryApplicationVersion:
              repeatFullSetupEveryApplicationVersion,
          windowHost: windowHost,
        ),
      ),
    ),
  );
}

class _BootstrapGate extends StatefulWidget {
  const _BootstrapGate({
    required this.applicationFuture,
    required this.startupArtwork,
    required this.marketGateway,
    required this.resourceMapConfiguration,
    required this.fishCompanionRuntimeHost,
    required this.fishCompanionRuntimeStarter,
    required this.fishCompanionPageReadinessOverride,
    required this.diagnosticDeferFishPrewarm,
    required this.updateService,
    required this.updateSource,
    required this.enableBetaUpdates,
    required this.enableOpportunityAutoCheck,
    required this.repeatFullSetupEveryApplicationVersion,
    required this.windowHost,
  });

  final Future<ApplicationBundle> applicationFuture;
  final Future<String?>? startupArtwork;
  final MarketPriceGateway? marketGateway;
  final ResourceMapWorkspaceConfiguration resourceMapConfiguration;
  final FishCompanionRuntimeHost? fishCompanionRuntimeHost;
  final FishCompanionRuntimeStarter? fishCompanionRuntimeStarter;
  final FishCompanionPageReadinessOverride? fishCompanionPageReadinessOverride;
  final bool diagnosticDeferFishPrewarm;
  final BetaUpdateService? updateService;
  final String? updateSource;
  final bool enableBetaUpdates;
  final bool enableOpportunityAutoCheck;
  final bool repeatFullSetupEveryApplicationVersion;
  final WindowHostService windowHost;

  @override
  State<_BootstrapGate> createState() => _BootstrapGateState();
}

class _BootstrapGateState extends State<_BootstrapGate> {
  final GatheringDurabilityController _gatheringDurabilityController =
      GatheringDurabilityController();
  late FishCompanionRuntimeHost _fishCompanionRuntimeHost;
  late FishMapWorkspace _fishMapWorkspace;
  int _fishMapWorkspaceGeneration = 0;
  ApplicationBundle? _resolvedBundle;
  FirstLaunchMigrationResolution? _migrationOutcome;
  bool _resolvingMigration = false;
  Object? _migrationError;
  bool _setupDismissedForSession = false;
  bool _setupBusy = false;
  bool _setupCompletionPending = false;
  Object? _setupError;

  @override
  void initState() {
    super.initState();
    _fishCompanionRuntimeHost = _createFishCompanionRuntimeHost();
    _recreateFishMapWorkspace();
    _prewarmFishCompanion();
  }

  @override
  void didUpdateWidget(_BootstrapGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    final externalFishHostChanged = !identical(
      oldWidget.fishCompanionRuntimeHost,
      widget.fishCompanionRuntimeHost,
    );
    final ownedFishHostConfigurationChanged =
        oldWidget.fishCompanionRuntimeHost == null &&
        widget.fishCompanionRuntimeHost == null &&
        (!identical(oldWidget.applicationFuture, widget.applicationFuture) ||
            !identical(
              oldWidget.fishCompanionRuntimeStarter,
              widget.fishCompanionRuntimeStarter,
            ));
    final fishRuntimeChanged =
        externalFishHostChanged || ownedFishHostConfigurationChanged;
    if (fishRuntimeChanged) {
      _fishCompanionRuntimeHost.dispose();
      _fishCompanionRuntimeHost = _createFishCompanionRuntimeHost();
      _prewarmFishCompanion();
    }
    if (fishRuntimeChanged ||
        !identical(
          oldWidget.fishCompanionPageReadinessOverride,
          widget.fishCompanionPageReadinessOverride,
        )) {
      _recreateFishMapWorkspace();
    }
    if (!identical(oldWidget.applicationFuture, widget.applicationFuture)) {
      _resolvedBundle = null;
      _migrationOutcome = null;
      _resolvingMigration = false;
      _migrationError = null;
      _setupDismissedForSession = false;
      _setupBusy = false;
      _setupCompletionPending = false;
      _setupError = null;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ApplicationBundle>(
    future: widget.applicationFuture,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return _withPrewarmedFishMap(_StartupFailure(error: snapshot.error));
      }
      final bundle = _resolvedBundle ?? snapshot.data;
      if (bundle == null) {
        final hint = widget.startupArtwork;
        return _withPrewarmedFishMap(
          hint == null
              ? const _StartupLoading()
              : FutureBuilder<String?>(
                  future: hint,
                  builder: (context, result) {
                    if (result.connectionState == ConnectionState.waiting) {
                      return AppStartupFrame(
                        backgroundColor: context.visualTheme.palette.canvasDeep,
                        child: const SizedBox.expand(),
                      );
                    }
                    final fields = result.data?.split('/');
                    final theme = WaterThemes.all
                        .where((spec) => spec.id == fields?.first)
                        .firstOrNull;
                    if (theme == null) return const _StartupLoading();
                    return ThemeSpecScope(
                      spec: theme,
                      child: _StartupLoading(
                        selected: MarketLoadingSpirit.fromName(fields?.last),
                      ),
                    );
                  },
                ),
        );
      }
      if (_migrationOutcome case final outcome?) {
        return _withPrewarmedFishMap(
          FirstLaunchMigrationReportView(
            outcome: outcome,
            onContinue: () => setState(() => _migrationOutcome = null),
          ),
        );
      }
      if (bundle.firstLaunchMigration case final migration?) {
        return _withPrewarmedFishMap(
          FirstLaunchMigrationPreviewView(
            migration: migration,
            busy: _resolvingMigration,
            error: _migrationError,
            onImport: migration.preview.canImport
                ? () => _resolveMigration(bundle, import: true)
                : null,
            onStartFresh: () => _resolveMigration(bundle, import: false),
          ),
        );
      }
      final setupProgress = FirstRunSetupProgress.fromDocument(
        bundle.controller.documentSnapshot,
        repeatForApplicationVersion:
            widget.repeatFullSetupEveryApplicationVersion
            ? AppIdentity.applicationVersion
            : '',
      );
      final groups = setupProgress.pendingGroups;
      // Local Beta tests setup from Editor Settings, even on a fresh profile.
      if (!AppIdentity.localBeta &&
          !_setupDismissedForSession &&
          (groups.isNotEmpty || _setupCompletionPending)) {
        final controller = bundle.controller;
        if (const bool.fromEnvironment('BSL_WELCOME_TRIAL', defaultValue: true)) {
          return _withPrewarmedFishMap(
            TrialWelcome(
              document: controller.documentSnapshot,
              groups: groups,
              busy: _setupBusy,
              error: _setupError,
              onSkip: () => _skipSetup(bundle),
              onFinish: (answers, choice) =>
                  _finishSetup(bundle, groups, answers, choice: choice),
            ),
          );
        }
        final presentation = ApplicationWorkspacePresentation.resolve(
          destination: ApplicationWorkspaceDestination.planner,
          appearance: controller.active.state.value.appearance,
        );
        final spec = presentation.spec;
        final setup = FirstRunSetupView(
          document: controller.documentSnapshot,
          groups: groups,
          busy: _setupBusy,
          error: _setupError,
          onSkip: () => _skipSetup(bundle),
          onFinish: (answers) => _finishSetup(bundle, groups, answers),
        );
        return _withPrewarmedFishMap(
          ThemeSpecScope(
            spec: spec,
            child: StandardVisualScope(
              settings: presentation.standardSettings,
              child: Theme(
                data: spec.materialTheme(),
                child: spec.isWater
                    ? WaterMotionScope(
                        notifier: controller.waterMotion,
                        child: setup,
                      )
                    : SakuraMotionHost(
                        active: spec.isSakuraNightGarden,
                        settings: controller.sakuraMotion,
                        child: setup,
                      ),
              ),
            ),
          ),
        );
      }
      return ApplicationWorkspace(
        bundle: bundle,
        marketGateway: widget.marketGateway,
        resourceMapConfiguration: widget.resourceMapConfiguration,
        fishMapWorkspace: _fishMapWorkspace,
        diagnosticDeferFishPrewarm: widget.diagnosticDeferFishPrewarm,
        gatheringDurabilityController: _gatheringDurabilityController,
        gatheringDurabilityParticipant:
            ApplicationWorkspaceDurabilityParticipant(
              flushForLifecycle: _gatheringDurabilityController.flush,
              freezeAndFlush: _gatheringDurabilityController.freezeAndFlush,
              freezeAndFlushForApplicationExit:
                  _gatheringDurabilityController.freezeAndFlush,
              resumeAfterFailure: _gatheringDurabilityController.resume,
            ),
        fishMapDurabilityParticipant: ApplicationWorkspaceDurabilityParticipant(
          flushForLifecycle: _fishCompanionRuntimeHost.flushForLifecycle,
          freezeAndFlush: _fishCompanionRuntimeHost.freezeAndFlush,
          freezeAndFlushForApplicationExit:
              _fishCompanionRuntimeHost.freezeAndFlushForApplicationExit,
          resumeAfterFailure: _fishCompanionRuntimeHost.resumeAfterFailure,
        ),
        updateService: widget.updateService,
        updateSource: widget.updateSource,
        enableBetaUpdates: widget.enableBetaUpdates,
        enableOpportunityAutoCheck: widget.enableOpportunityAutoCheck,
        windowHost: widget.windowHost,
      );
    },
  );

  Widget _withPrewarmedFishMap(Widget foreground) => Stack(
    fit: StackFit.expand,
    children: <Widget>[
      if (!widget.diagnosticDeferFishPrewarm)
        RetainedWorkspaceViewport(
          offstage: true,
          child: ExcludeFocus(
            excluding: true,
            child: TickerMode(enabled: false, child: _fishMapWorkspace),
          ),
        ),
      foreground,
    ],
  );

  FishCompanionRuntimeHost _createFishCompanionRuntimeHost() {
    return widget.fishCompanionRuntimeHost ??
        createApplicationFishCompanionRuntimeHost(
          applicationDirectory: () async => (await widget.applicationFuture)
              .stateRepository
              .paths
              .applicationDirectory,
          starter: widget.fishCompanionRuntimeStarter,
        );
  }

  void _recreateFishMapWorkspace() {
    _fishMapWorkspaceGeneration += 1;
    _fishMapWorkspace = FishMapWorkspace(
      key: GlobalKey(
        debugLabel: 'bootstrap-fish-map-workspace-$_fishMapWorkspaceGeneration',
      ),
      runtimeHost: _fishCompanionRuntimeHost,
      pageReadinessOverride: widget.fishCompanionPageReadinessOverride,
    );
  }

  void _prewarmFishCompanion() {
    if (widget.diagnosticDeferFishPrewarm) return;
    if (widget.fishCompanionRuntimeHost != null ||
        widget.fishCompanionRuntimeStarter != null ||
        Platform.environment['FLUTTER_TEST'] != 'true') {
      unawaited(_fishCompanionRuntimeHost.prewarm());
    }
  }

  @override
  void dispose() {
    _fishCompanionRuntimeHost.dispose();
    super.dispose();
  }

  Future<void> _resolveMigration(
    ApplicationBundle source, {
    required bool import,
  }) async {
    if (_resolvingMigration) return;
    final migration = source.firstLaunchMigration!;
    final confirmed = await _confirmMigrationChoice(
      migration.preview,
      import: import,
    );
    if (!mounted || !confirmed) return;
    setState(() {
      _resolvingMigration = true;
      _migrationError = null;
    });
    try {
      final resolved = import
          ? await migration.accept()
          : await migration.startFresh();
      if (!mounted) return;
      setState(() {
        _resolvedBundle = resolved;
        _migrationOutcome = FirstLaunchMigrationResolution(
          imported: import,
          preview: migration.preview,
          bundle: resolved,
        );
        _setupDismissedForSession = false;
        _setupError = null;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _migrationError = error);
    } finally {
      if (mounted) setState(() => _resolvingMigration = false);
    }
  }

  Future<void> _skipSetup(ApplicationBundle bundle) async {
    if (_setupBusy) return;
    setState(() {
      _setupBusy = true;
      _setupError = null;
    });
    try {
      await bundle.controller.skipFirstRunSetup();
      if (!mounted) return;
      setState(() {
        _setupDismissedForSession = true;
        _setupBusy = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _setupError = error;
        _setupBusy = false;
      });
    }
  }

  Future<void> _finishSetup(
    ApplicationBundle bundle,
    List<FirstRunSetupGroup> groups,
    FirstRunSetupAnswers answers, {
    TrialThemeChoice? choice,
  }) async {
    if (_setupBusy) return;
    setState(() {
      _setupBusy = true;
      _setupCompletionPending = true;
      _setupError = null;
    });
    try {
      if (choice != null) {
        await bundle.controller.updateDocumentDurably(
          (document) => completeFirstRunSetupDocument(
            choice.apply(document),
            answers,
            groups: groups,
            completedForApplicationVersion:
                widget.repeatFullSetupEveryApplicationVersion
                ? AppIdentity.applicationVersion
                : '',
          ),
        );
        if (mounted) {
          setState(() {
            _setupDismissedForSession = true;
            _setupBusy = false;
            _setupCompletionPending = false;
          });
        }
        return;
      }
      await bundle.controller.finishFirstRunSetup(
        answers,
        groups: groups,
        completedForApplicationVersion:
            widget.repeatFullSetupEveryApplicationVersion
            ? AppIdentity.applicationVersion
            : '',
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _setupError = error;
        _setupBusy = false;
        _setupCompletionPending = false;
      });
      return;
    }
    if (!mounted) return;
    final bool acknowledged;
    try {
      acknowledged = await _showSetupSettingsLocation();
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Black Spirit Life first-run setup',
          context: ErrorDescription(
            'while showing the saved setup settings-location notice',
          ),
        ),
      );
      if (mounted) setState(() => _setupBusy = false);
      return;
    }
    if (!mounted || !acknowledged) {
      if (mounted) setState(() => _setupBusy = false);
      return;
    }
    setState(() {
      _setupDismissedForSession = true;
      _setupBusy = false;
      _setupCompletionPending = false;
    });
  }

  Future<bool> _showSetupSettingsLocation() async =>
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => PopScope(
          canPop: false,
          child: DraggableModalRouteSurface(
            overlayId: 'first-run-setup-settings-location',
            insetPadding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AppSurface(
                key: const ValueKey<String>('first-run-setup-location-notice'),
                role: AppSurfaceRole.modal,
                padding: const EdgeInsets.all(20),
                semanticLabel: 'Setup settings location',
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const Text(
                      'You can change these settings later in Craft Profile.',
                    ),
                    const SizedBox(height: 18),
                    Align(
                      alignment: Alignment.centerRight,
                      child: AppButton.label(
                        'Okay',
                        key: const ValueKey<String>(
                          'first-run-setup-location-okay',
                        ),
                        autofocus: true,
                        role: AppButtonRole.primary,
                        onPressed: () => Navigator.pop(dialogContext, true),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ) ??
      false;

  Future<bool> _confirmMigrationChoice(
    PlannerStateMigrationPreview preview, {
    required bool import,
  }) async =>
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => DraggableModalRouteSurface(
          overlayId: import
              ? 'confirm-migration-import'
              : 'confirm-clean-profile',
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: AppSurface(
              role: AppSurfaceRole.modal,
              tone: AppSurfaceTone.warning,
              semanticLabel: import
                  ? 'Confirm state import'
                  : 'Start clean profile',
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  DraggableOverlayDragRegion(
                    key: const ValueKey<String>('migration-confirm-drag'),
                    child: SectionHeader(
                      title: import
                          ? 'Confirm state import'
                          : 'Start clean profile?',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    import
                        ? 'Import the previewed ${preview.sourceByteCount} byte copy into ${AppIdentity.productName}? The Avalonia file remains untouched.'
                        : 'Create a clean Flutter profile without importing the Avalonia state? The Avalonia file remains available and untouched.',
                  ),
                  const SizedBox(height: 20),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      AppButton.label(
                        'Cancel',
                        key: const ValueKey<String>('migration-confirm-cancel'),
                        autofocus: true,
                        onPressed: () => Navigator.pop(dialogContext, false),
                      ),
                      AppButton.label(
                        import ? 'Import Copy' : 'Start Fresh',
                        key: ValueKey<String>(
                          import
                              ? 'migration-confirm-import'
                              : 'migration-confirm-fresh',
                        ),
                        role: AppButtonRole.primary,
                        onPressed: () => Navigator.pop(dialogContext, true),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ) ??
      false;
}

class _StartupLoading extends StatelessWidget {
  const _StartupLoading({this.selected});
  final MarketLoadingSpirit? selected;

  @override
  Widget build(BuildContext context) {
    return AppStartupFrame(
      backgroundColor: context.visualTheme.palette.surface,
      child: Semantics(
        key: const ValueKey<String>('startup-loading-indicator'),
        liveRegion: true,
        label: 'Loading the complete BDO catalog and planner state',
        child: Center(
          child: selected == null
              ? const ApplicationLoadingSpirit()
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: MarketSpiritScene(spirit: selected!, preview: true),
                ),
        ),
      ),
    );
  }
}

class _StartupFailure extends StatelessWidget {
  const _StartupFailure({required this.error});

  final Object? error;

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    return _StartupFrame(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: AppSurface(
              role: AppSurfaceRole.modal,
              tone: AppSurfaceTone.danger,
              padding: const EdgeInsets.all(24),
              semanticLabel: 'Planner startup failed',
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const SectionHeader(
                    title: '${AppIdentity.displayName} could not start.',
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'No test or fallback data was substituted. Restore or reconnect the folder or packaged file named below, then reopen the application.',
                    style: spec.typography.body.copyWith(
                      color: spec.palette.textMuted,
                    ),
                  ),
                  const SizedBox(height: 14),
                  AppSurface(
                    role: AppSurfaceRole.row,
                    tone: AppSurfaceTone.danger,
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(
                          Icons.error_outline,
                          color: spec.palette.danger,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SelectableText(
                            '$error',
                            style: spec.typography.body,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StartupFrame extends StatelessWidget {
  const _StartupFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => AppStartupFrame(child: child);
}
