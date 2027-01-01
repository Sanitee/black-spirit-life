import 'dart:async';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/visual/components/app_tooltip.dart';
import 'package:bdo_gathering_companion/bdo_gathering_companion.dart';
import 'package:bdo_gathering_companion/domain/models.dart' as gathering;
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';

import '../../app_identity.dart';
import '../../data/catalog/catalog_repository.dart';
import '../../data/icons/custom_icon_store.dart';
import '../../data/market/daily_market_snapshot.dart';
import '../../data/market/shared_market_price_gateway.dart';
import '../../data/market/shared_market_repository.dart';
import '../../data/opportunities/opportunity_market_cache_store.dart';
import '../../data/opportunities/opportunity_market_service.dart';
import '../../data/persistence/personal_data_location_service.dart';
import '../../data/portable/portable_custom_icon_bridge.dart';
import '../../domain/catalog/item_name_presentation.dart';
import '../../domain/catalog/temporarily_archived_items.dart';
import '../../domain/formatting/planner_formatters.dart';
import '../../domain/gukbap_lab.dart';
import '../../domain/market/market_price_gateway.dart';
import '../../domain/market/market_price_models.dart';
import '../../domain/models/craft_mode.dart';
import '../../domain/planner/reviewed_acquisition_choices.dart';
import '../../domain/state/planner_state.dart';
import '../../features/about/about.dart';
import '../../features/appearance/appearance.dart';
import '../../features/appearance/appearance_scene_backdrop.dart';
import '../../features/appearance/planner_size_title_action.dart';
import '../../features/appearance/theme_reveal.dart';
import '../../features/data/data.dart';
import '../../features/editor/editor.dart';
import '../../features/fishing/finder_fish.dart';
import '../../features/fishing/fish_map_workspace.dart';
import '../../features/gathering/gathering_workspace.dart';
import '../../features/gathering/shared_gathering_market_loader.dart';
import '../../features/inventory/inventory.dart';
import '../../features/market/market_spirit_scene.dart';
import '../../features/market/market_workspace.dart';
import '../../features/opportunities/opportunities_controller.dart';
import '../../features/opportunities/opportunities_item_actions.dart';
import '../../features/opportunities/opportunities_size_title_action.dart';
import '../../features/opportunities/opportunities_workspace.dart';
import '../../features/planner/planner.dart';
import '../../features/planner/planner_choice_market.dart';
import '../../features/planner/planner_content_viewport.dart';
import '../../features/recipe_book/gukbap_guide.dart';
import '../../features/recipe_book/gukbap_worker_guide.dart';
import '../../features/recipe_book/recipe_book.dart';
import '../../features/resource_map/diagnostics/resource_map_frame_capture.dart';
import '../../features/resource_map/diagnostics/resource_map_redraw_diagnostic.dart';
import '../../features/resource_map/gukbap_lab_vendors.dart';
import '../../features/resource_map/recipe_worker_catalog.dart';
import '../../features/resource_map/recipe_worker_controller.dart';
import '../../features/resource_map/recipe_worker_panel.dart';
import '../../features/resource_map/resource_map_theme_adapter.dart';
import '../../features/resource_map/resource_map_workspace.dart';
import '../../features/shared/availability_game_icon.dart';
import '../../features/shared/custom_icon_store_scope.dart';
import '../../features/shared/inventory_count_badge.dart';
import '../../features/shared/item_name_copy_scope.dart';
import '../../features/shared/item_source_navigation_scope.dart';
import '../../features/shared/market_count_badges.dart';
import '../../features/shared/market_refresh_menu.dart';
import '../../features/shared/market_region_selector.dart';
import '../../features/shared/missing_count_badge.dart';
import '../../features/shared/mode_item_icon.dart';
import '../../features/shared/npc_source_marker.dart';
import '../../features/shared/processing_method_label.dart';
import '../../features/shared/shared_silver_amount.dart';
import '../../features/shell/shell.dart';
import '../../shared/overlays/anchored_popover.dart';
import '../../shared/overlays/draggable_overlay_surface.dart';
import '../../visual/components/studio_finish.dart';
import '../../visual/sakura_night_garden/sakura_motion.dart';
import '../../visual/visual.dart';
import '../../visual/water/water_motion.dart';
import '../application_bootstrap.dart';
import '../beta_setup_preview.dart';
import '../market/market_refresh_coordinator.dart';
import '../state/planner_application_controller.dart';
import '../update/beta_update.dart';
import '../update/beta_update_indicator.dart';
import '../update/beta_update_process_service.dart';
import '../window/app_title_bar.dart';
import '../window/app_title_bar_visual.dart';
import '../window/native_active_node_video_service.dart';
import '../window/native_clipboard_image_reader.dart';
import '../window/native_file_dialog_service.dart';
import '../window/native_inventory_ocr_service.dart';
import '../window/window_host_service.dart';
import 'application_appearance_theme.dart';
import 'application_copy_toast.dart';
import 'application_workspace_presentation.dart';
import 'planner_gather_checklist_bridge.dart';
import 'retained_workspace_viewport.dart';

part 'lantern_search.dart';

typedef _TopWorkspaceDestination = ApplicationWorkspaceDestination;
typedef _WorkspaceReturn = ({
  _TopWorkspaceDestination tab,
  _FindBookmark? search,
});

/// Connects an embedded workspace's persistence boundary to the Stable shell.
/// The participant checkpoints accepted writes, freezes new writes before a
/// data-root move/update, and resumes them if the outer operation fails.
@immutable
final class ApplicationWorkspaceDurabilityParticipant {
  const ApplicationWorkspaceDurabilityParticipant({
    required this.flushForLifecycle,
    required this.freezeAndFlush,
    required this.freezeAndFlushForApplicationExit,
    required this.resumeAfterFailure,
  });

  final AsyncCallback flushForLifecycle;
  final AsyncCallback freezeAndFlush;
  final AsyncCallback freezeAndFlushForApplicationExit;
  final AsyncCallback resumeAfterFailure;
}

class ApplicationWorkspace extends StatefulWidget {
  const ApplicationWorkspace({
    required this.bundle,
    this.marketGateway,
    this.sharedMarket,
    this.enableOpportunityAutoCheck = true,
    this.opportunityMarketServiceFactory,
    this.windowHost = const WindowHostService(),
    this.fileDialogs = const NativeFileDialogService(),
    this.resourceMapConfiguration = const ResourceMapWorkspaceConfiguration(),
    required this.fishMapWorkspace,
    this.diagnosticDeferFishPrewarm = false,
    this.gatheringDurabilityController,
    this.gatheringDurabilityParticipant,
    this.fishMapDurabilityParticipant,
    this.updateService,
    this.updateSource,
    this.enableBetaUpdates = AppIdentity.outOfProcessBetaUpdatesEnabled,
    super.key,
  });

  static const Key contentClipKey = ValueKey<String>(
    'application-workspace-content-clip',
  );
  static const Key gatheringContentClipKey = ValueKey<String>(
    'application-workspace-gathering-content-clip',
  );
  static const Key fishMapContentClipKey = ValueKey<String>(
    'application-workspace-fish-map-content-clip',
  );
  static const Key activityDataFolderShortcutKey = ValueKey<String>(
    'application-workspace-activity-data-folder-shortcut',
  );
  static Key focusGateKey(String destination) =>
      ValueKey<String>('application-workspace-$destination-focus-gate');
  static Key tickerModeKey(String destination) =>
      ValueKey<String>('application-workspace-$destination-ticker-mode');

  final ApplicationBundle bundle;
  final MarketPriceGateway? marketGateway;
  final SharedMarketRepository? sharedMarket;
  final bool enableOpportunityAutoCheck;
  final OpportunityMarketService Function(String region)?
  opportunityMarketServiceFactory;
  final WindowHostService windowHost;
  final NativeFileDialogService fileDialogs;
  final ResourceMapWorkspaceConfiguration resourceMapConfiguration;
  final Widget fishMapWorkspace;
  final bool diagnosticDeferFishPrewarm;
  final GatheringDurabilityController? gatheringDurabilityController;
  final ApplicationWorkspaceDurabilityParticipant?
  gatheringDurabilityParticipant;
  final ApplicationWorkspaceDurabilityParticipant? fishMapDurabilityParticipant;
  final BetaUpdateService? updateService;
  final String? updateSource;
  final bool enableBetaUpdates;

  @override
  State<ApplicationWorkspace> createState() => _ApplicationWorkspaceState();
}

Map<String, List<PlannerMarketRowDiagnostic>> mapPlannerMarketRowDiagnostics(
  Iterable<MarketRefreshDiagnostic> diagnostics,
) {
  final result = <String, List<PlannerMarketRowDiagnostic>>{};
  for (final diagnostic in diagnostics) {
    if (diagnostic.code == MarketRefreshDiagnosticCode.duplicateMaterialName) {
      continue;
    }
    final names = diagnostic.relatedMaterialNames.isNotEmpty
        ? diagnostic.relatedMaterialNames
        : diagnostic.materialName == null
        ? const <String>[]
        : <String>[diagnostic.materialName!];
    if (names.isEmpty) continue;
    final item = PlannerMarketRowDiagnostic(
      message: diagnostic.message,
      severity: switch (diagnostic.code) {
        MarketRefreshDiagnosticCode.duplicateMaterialName ||
        MarketRefreshDiagnosticCode.duplicateMarketId ||
        MarketRefreshDiagnosticCode.temporarilyArchived ||
        MarketRefreshDiagnosticCode.marketUnlisted =>
          PlannerMarketDiagnosticSeverity.info,
        MarketRefreshDiagnosticCode.rowFailure =>
          PlannerMarketDiagnosticSeverity.error,
        _ => PlannerMarketDiagnosticSeverity.warning,
      },
      isMarketUnlisted:
          diagnostic.code == MarketRefreshDiagnosticCode.marketUnlisted,
    );
    for (final name in names) {
      final key = name.trim().toLowerCase();
      if (key.isEmpty) continue;
      final entries = result.putIfAbsent(
        key,
        () => <PlannerMarketRowDiagnostic>[],
      );
      if (!entries.any((entry) => entry.message == item.message)) {
        entries.add(item);
      }
    }
  }
  return Map.unmodifiable({
    for (final entry in result.entries)
      entry.key: List<PlannerMarketRowDiagnostic>.unmodifiable(entry.value),
  });
}

PlannerMapLookupAvailability resolvePlannerMapLookupAvailability(
  BdoResourceMapDataset dataset,
  String materialName,
) {
  final normalizedName = _normalizeMapLookupText(materialName);
  final vendorListings = dataset.vendorListingsForItem(materialName);
  final listedVendorIds = vendorListings
      .map((listing) => listing.vendorId)
      .toSet();
  final mappedVendorCount = dataset
      .vendorNpcsForItem(materialName)
      .where((vendor) => listedVendorIds.contains(vendor.id))
      .map((vendor) => vendor.id)
      .toSet()
      .length;
  final matchingResourceIds = <String>{};
  if (normalizedName.isNotEmpty) {
    for (final resource in dataset.resources) {
      if (<String>[
        resource.id,
        resource.name,
        ...resource.aliases,
      ].any((value) => _normalizeMapLookupText(value) == normalizedName)) {
        matchingResourceIds.add(resource.id);
      }
    }
    for (final node in dataset.workerNodes.where(
      (node) => node.isResourceNode,
    )) {
      for (final output in node.outputs) {
        if (_normalizeMapLookupText(output.resourceId) == normalizedName ||
            _normalizeMapLookupText(output.name) == normalizedName) {
          matchingResourceIds.add(output.resourceId);
        }
      }
    }
  }

  final useBeehiveSource =
      normalizedName == 'cooking honey' &&
      (dataset.hasMappedManualSource('item:7701') ||
          dataset.fieldSourcesForResource('item:7701').isNotEmpty);
  final manualIds =
      <String>{...matchingResourceIds, if (useBeehiveSource) 'item:7701'}
          .where(
            (resourceId) =>
                dataset.hasMappedManualSource(resourceId) ||
                dataset.fieldSourcesForResource(resourceId).isNotEmpty,
          )
          .toList()
        ..sort();
  final workerIds = matchingResourceIds.where(dataset.hasWorkerSource).toList()
    ..sort();
  final manualLocationCount = manualIds.toSet().fold<int>(0, (total, id) {
    final fieldSources = dataset.fieldSourcesForResource(id).toList();
    final pointIds = <String>{
      ...dataset.gatheringPointsForResource(id).map((point) => point.id),
      for (final source in fieldSources)
        ...dataset
            .gatheringPointsForFieldSource(source.id)
            .map((point) => point.id),
    };
    final spotIds = <String>{
      ...dataset.gatheringSpotsForResource(id).map((spot) => spot.id),
      for (final source in fieldSources)
        ...dataset
            .gatheringSpotsForFieldSource(source.id)
            .map((spot) => spot.id),
    };
    final routeIds = dataset
        .gatheringRoutesForResource(id)
        .map((route) => route.id)
        .toSet();
    return total + pointIds.length + spotIds.length + routeIds.length;
  });
  final workerNodeCount = workerIds
      .expand(dataset.workerNodesForResource)
      .map((node) => node.id)
      .toSet()
      .length;
  return PlannerMapLookupAvailability(
    materialName: materialName.trim(),
    hasNpcVendors: mappedVendorCount > 0,
    npcVendorCount: mappedVendorCount,
    hasManualGathering: manualIds.isNotEmpty,
    manualResourceId: manualIds.length == 1 ? manualIds.single : null,
    manualMaterialName: useBeehiveSource ? 'Wild Beehives' : null,
    manualLocationCount: manualLocationCount,
    hasWorkerNodes: workerIds.isNotEmpty,
    workerResourceId: workerIds.length == 1 ? workerIds.single : null,
    workerNodeCount: workerNodeCount,
  );
}

String _normalizeMapLookupText(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

class _ApplicationWorkspaceState extends State<ApplicationWorkspace>
    with WidgetsBindingObserver {
  static const int _maximumMapScreenshotBytes = 40 * 1024 * 1024;
  static const NativeActiveNodeVideoService _activeNodeVideoService =
      NativeActiveNodeVideoService();
  final NativeInventoryOcrService _inventoryOcrService =
      NativeInventoryOcrService();

  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();
  final Map<CraftMode, GlobalKey> _modeKeys = <CraftMode, GlobalKey>{
    for (final mode in CraftMode.values) mode: GlobalKey(),
  };
  final _opportunitiesMaximum = ValueNotifier<double>(1.25);
  final Map<CraftMode, ValueNotifier<double>> _plannerMaximums = {
    for (final mode in CraftMode.values) mode: ValueNotifier<double>(1.25),
  };
  final Set<CraftMode> _visitedModes = <CraftMode>{};
  final Map<CraftMode, Widget> _modeWorkspaces = <CraftMode, Widget>{};

  late final CatalogRepository _catalogRepository;
  late final MarketRefreshCoordinator _marketCoordinator;
  late final SharedMarketRepository _sharedMarket;
  DailyMarketFeed? _regionalFeed;
  DailyMarketFeed get _regionalMarketPrices =>
      _regionalFeed ??= DailyMarketFeed(
        cacheDirectory: switch (_sharedMarket.cacheStore?.path) {
          final path? => Directory(
            '${File(path).parent.path}/market-snapshots',
          ),
          null => null,
        },
      );
  late final bool _ownsSharedMarket;
  final _gatheringMarkets = <String, SharedGatheringMarketLoader>{};
  StreamSubscription<SharedMarketReceipt>? _marketSubscription;
  Timer? _marketPublication;
  final _pendingMarketReceipts = <String, Map<String, OpportunityMarketItem>>{};
  final _watchedMarketNames = <CraftMode, Set<String>>{};
  final _plannerMarketStates = <CraftMode, ModeState>{};
  final _plannerMarketListeners = <CraftMode, VoidCallback>{};
  final _pendingPlannerMarketChecks = <CraftMode>{};
  final _plannerMarketWork = <CraftMode, Future<void>>{};
  final _plannerMarketCancellation =
      <CraftMode, MarketCancellationController>{};
  Timer? _plannerMarketTimer, _hourlyMarketCheck;
  late final InventorySessionController _inventorySessions;
  late final RecipeEditorSessionController _editorSessions;
  late final DataSessionController _dataSession;
  late final _failstacks = FailstackSession();
  late final CustomIconStore _iconStore;
  late final PortableCustomIconBridge _iconBridge;
  late final BdoResourceMapController _resourceMapController;
  late final ResourceMapDatasetCache _resourceMapDatasetCache;
  final _workerLodgingCache = ResourceMapLodgingCache();
  late final RecipeWorkerController _recipeWorkers;
  final _recipeChecklist = GatheringRecipeChecklistController();
  late final PlannerExternalActions _plannerActions;
  late final PlannerGatherChecklistBridge _gatherChecklistBridge;
  late final InventoryExternalActions _inventoryActions;
  late final EditorExternalActions _editorActions;
  late final BetaUpdateService _updateService;
  late final BetaUpdateController _updateController;
  late final bool _ownsUpdateService;
  bool _retryingSave = false;
  bool _oneClickUpdatePending = false;
  bool _ordinaryClosePending = false;
  bool _ordinaryCloseOwnsMutationFreeze = false;
  Future<void>? _ordinaryClosePreparation;
  Future<void>? _ordinaryCloseRecovery;
  bool _restartAndApplyPending = false;
  bool _personalDataMovePending = false;
  bool _personalDataRestartRequired = false;
  bool _personalDataCloseRetryPending = false;
  bool _personalDataCloseIssued = false;
  String? _personalDataRestartError;
  _ToastRequest? _activeToast;
  int _toastPresentation = 0;
  OverlayEntry? _copyToastOverlay;
  late final ApplicationWorkspacePresentationController _presentation;
  late final ApplicationAppearanceThemeController _appearanceTheme;
  _TopWorkspaceDestination _topWorkspace = _TopWorkspaceDestination.planner;
  final _fishPage = ValueNotifier<FishDestination?>(null);
  final _finder = _FinderIndex();
  bool _finding = false;
  final _itemReturns = <_TopWorkspaceDestination, VoidCallback>{};
  (_TopWorkspaceDestination, ShellDestination)? _toolOrigin;
  final List<_WorkspaceReturn> _returnTrail = [];
  Widget? _resourceMapWorkspace;
  Widget? _gatheringWorkspace;
  bool _marketVisited = false;
  bool _prepareMarketPicks = false;
  Timer? _marketPicksStartup;
  bool _fishMapVisited = false;

  PlannerApplicationController get _controller => widget.bundle.controller;

  Iterable<ApplicationWorkspaceDurabilityParticipant>
  get _embeddedDurabilityParticipants sync* {
    if (widget.gatheringDurabilityParticipant case final participant?) {
      yield participant;
    }
    if (widget.fishMapDurabilityParticipant case final participant?) {
      yield participant;
    }
  }

  @override
  void initState() {
    super.initState();
    _presentation = ApplicationWorkspacePresentationController(_controller);
    if (const bool.fromEnvironment('BSL_MARKET_TRIAL') &&
        !AppIdentity.localBeta) {
      _topWorkspace = _TopWorkspaceDestination.market;
      _marketVisited = true;
      _presentation.select(_topWorkspace);
    }
    _appearanceTheme = ApplicationAppearanceThemeController(_controller);
    WidgetsBinding.instance.addObserver(this);
    _catalogRepository = CatalogRepository.cached(widget.bundle.catalog);
    _gatherChecklistBridge = PlannerGatherChecklistBridge(
      controller: _controller,
      catalog: _catalogRepository,
    );
    _ownsSharedMarket = widget.sharedMarket == null;
    _sharedMarket =
        widget.sharedMarket ??
        SharedMarketRepository.application(
          cacheStore: OpportunityMarketCacheStore(
            directory: Directory(
              '${widget.bundle.runtimeRoot.path}'
              '${Platform.pathSeparator}opportunities',
            ),
          ),
        );
    if (_sharedMarket.cacheStore != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _marketPicksStartup = Timer(const Duration(seconds: 2), () {
          if (!mounted ||
              !_controller.active.state.value.inventory.values.any(
                (n) => n.isFinite && n >= 1,
              )) {
            return;
          }
          setState(() {
            _prepareMarketPicks = true;
            _marketVisited = true;
          });
        });
      });
    }
    final gateway =
        widget.marketGateway ??
        SharedMarketPriceGateway(repository: _sharedMarket);
    _marketCoordinator = MarketRefreshCoordinator(
      gateway: gateway,
      catalogRepository: _catalogRepository,
    );
    if (widget.marketGateway == null) {
      _marketSubscription = _sharedMarket.receipts.listen(_receiveSharedMarket);
    }
    _inventorySessions = InventorySessionController();
    _editorSessions = RecipeEditorSessionController();
    _dataSession = DataSessionController();
    _iconStore = CustomIconStore(
      applicationDirectory:
          widget.bundle.stateRepository.paths.applicationDirectory,
    );
    _iconBridge = PortableCustomIconBridge(iconStore: _iconStore);
    _resourceMapController = BdoResourceMapController();
    _resourceMapDatasetCache = ResourceMapDatasetCache(
      loader: () => BdoResourceMapLoader.loadBundled().then(withGukbapVendors),
    );
    _recipeWorkers = RecipeWorkerController(
      catalogBuilder: () => RecipeWorkerCatalog.fromModes({
        for (final entry in _controller.modes.entries)
          entry.key.key: entry.value.recipes,
      }, _controller.plannerRules),
      loadMap: _resourceMapDatasetCache.load,
      loadEconomics: BdoWorkerEconomicsLoader.loadBundled,
      loadLodging: _workerLodgingCache.load,
      workerSettings: () => _controller.resourceMapNodeNetworkPreferences.value,
      onBudgetChanged: !shareContributionPoints
          ? null
          : (cp) => _controller.setResourceMapNodeNetworkPreferences(
              _controller.resourceMapNodeNetworkPreferences.value.copyWith(
                contributionPointBudget: cp,
              ),
            ),
      initial:
          _controller.resourceMapNodeNetworkPreferences.value.recipeWorkers,
      onSave: (value) => _controller.setResourceMapNodeNetworkPreferences(
        _controller.resourceMapNodeNetworkPreferences.value.copyWith(
          recipeWorkers: value,
        ),
      ),
    );
    _controller.resourceMapNodeNetworkPreferences.addListener(_syncPlanBudget);
    _plannerActions = PlannerExternalActions(
      openRecipeBook: _openRecipeBook,
      copyName: _copyName,
      checkPrices: _checkPrices,
      ensurePrices: _queuePlannerMarketCheck,
      resolveMapLookup: _resolvePlannerMapLookup,
      openMapLookup: _openPlannerMapLookup,
      addToGatherChecklist: _addPlannerMaterialToGatherChecklist,
      addToPlannedNetwork: _addPlannerMaterialToPlannedNetwork,
      copyAfkLoad: _copyAfkLoad,
      openAfkWeightSettings: _openAfkWeightSettings,
      openPlannerTarget: _openPlannerTarget,
    );
    _inventoryActions = InventoryExternalActions(
      confirmClear: _confirmInventoryClear,
      confirmDelete: _confirmInventoryDelete,
      copyName: _copyName,
      reportTransaction: (notice) => _showToast(notice.message),
      offerUndo: _offerInventoryUndo,
      reportUndo: (result) =>
          _showToast(result.message, error: !result.restored),
      pasteScreenshot: _pasteInventoryScreenshot,
      chooseScreenshot: _chooseInventoryScreenshot,
      // Storage OCR is optional and uses a separately shipped executable.
      // Starting that child speculatively makes Windows Smart App Control
      // report "Part of this app has been blocked" in unsigned Beta builds.
      // Keep startup quiet and launch recognition only after the user chooses
      // or pastes a screenshot. A properly signed release can still use the
      // same on-demand helper without weakening Windows protection.
      prewarmScreenshotRecognition: null,
    );
    _editorActions = EditorExternalActions(
      // The running Avalonia editor deletes immediately and does not surface a
      // success toast or undo prompt. Keep the safer transaction machinery in
      // the feature layer, but match that observable production workflow here.
      confirmDelete: (_) async => true,
      reportTransaction: (_) {},
      offerUndo: (_) {},
      reportUndo: (_) {},
    );
    final resolvedUpdateSource =
        widget.updateSource ?? BetaUpdateSource.resolve();
    _ownsUpdateService = widget.updateService == null;
    _updateService =
        widget.updateService ??
        (widget.enableBetaUpdates
            ? ProcessBetaUpdateService(source: resolvedUpdateSource)
            : const PausedBetaUpdateService());
    _updateController = BetaUpdateController(
      service: _updateService,
      source: resolvedUpdateSource,
      enabled: widget.enableBetaUpdates,
    );
    _visitedModes.add(_controller.activeMode.value);
    _controller.activeMode.addListener(_activeModeChanged);
    for (final mode in CraftMode.values) {
      _plannerMarketStates[mode] = _controller.modes[mode]!.state.value;
      _plannerMarketListeners[mode] = () => _plannerMarketStateChanged(mode);
      _controller.modes[mode]!.state.addListener(
        _plannerMarketListeners[mode]!,
      );
    }
    _controller.saveError.addListener(_saveErrorChanged);
    widget.windowHost.installCloseRequestHandler(_flushBeforeClose);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.enableOpportunityAutoCheck) _ensureOpportunitiesController();
      _queuePlannerMarketCheck(_controller.active);
      _showStartupNotices();
      if (widget.enableBetaUpdates) {
        unawaited(_updateController.checkOnce());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached ||
        state == AppLifecycleState.paused) {
      unawaited(_controller.flush());
      unawaited(_flushFeatureStateForLifecycleTransition());
      unawaited(_flushSharedMarket());
    }
  }

  Future<void> _flushFeatureStateForLifecycleTransition() async {
    Future<void> ignoreFailure(Future<void> Function() flush) async {
      try {
        await flush();
      } on Object {
        // Explicit close/restart paths surface durable-write failures. A
        // best-effort pause/detach flush must not become an uncaught error.
      }
    }

    await Future.wait(<Future<void>>[
      for (final participant in _embeddedDurabilityParticipants)
        ignoreFailure(participant.flushForLifecycle),
      if (_opportunitiesController case final controller?)
        ignoreFailure(controller.flush),
    ]);
  }

  void _activeModeChanged() {
    if (!mounted) return;
    _toolOrigin = null;
    for (final key in _modeKeys.values) {
      (key.currentState as _ModeWorkspaceState?)?.closeRecipeBook();
      final modeContext =
          (key.currentState as _ModeWorkspaceState?)?.dialogContext;
      if (modeContext != null) {
        AppOverlayCoordinatorScope.maybeOf(modeContext)?.dismissTop();
      }
    }
    setState(() => _visitedModes.add(_controller.activeMode.value));
    _queuePlannerMarketCheck(_controller.active);
  }

  void _saveErrorChanged() {
    final error = _controller.saveError.value;
    if (!mounted || error == null || _retryingSave) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _controller.saveError.value != error) return;
      _showSaveError(error);
    });
  }

  void _showSaveError(String error) {
    _showToast(
      'Planner state could not be written to disk. No success has been assumed. $error',
      error: true,
      actionLabel: 'Retry',
      onAction: () => unawaited(_retryPendingSave()),
    );
  }

  Future<void> _retryPendingSave() async {
    if (_retryingSave) return;
    _retryingSave = true;
    try {
      await _controller.flush();
      if (!mounted) return;
      if (_controller.saveError.value case final error?) {
        _showSaveError(error);
      } else {
        _showToast('Planner state is safely synchronized to disk.');
      }
    } finally {
      _retryingSave = false;
    }
  }

  Future<void> _flushBeforeClose() {
    if (_ordinaryClosePreparation case final preparation?) {
      return preparation;
    }
    final preparation = _prepareOrdinaryClose();
    _ordinaryClosePreparation = preparation;
    unawaited(
      preparation.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {
          if (identical(_ordinaryClosePreparation, preparation)) {
            _ordinaryClosePreparation = null;
          }
        },
      ),
    );
    return preparation;
  }

  Future<void> _prepareOrdinaryClose() async {
    if (_personalDataMovePending) {
      throw StateError(
        'Wait for the personal-data move to finish before closing the app.',
      );
    }
    if (_restartAndApplyPending) {
      throw StateError('Wait for the update restart to finish.');
    }

    if (mounted) {
      setState(() => _ordinaryClosePending = true);
    } else {
      _ordinaryClosePending = true;
    }

    final deadline = DateTime.now().add(_ordinaryClosePreparationTimeout);
    try {
      FocusManager.instance.primaryFocus?.unfocus();
      await WidgetsBinding.instance.endOfFrame.timeout(
        _remainingClosePreparationTime(deadline),
      );
      if (!mounted) return;

      _controller.freezeMutationsForRestart();
      _ordinaryCloseOwnsMutationFreeze = true;
      await Future.wait(<Future<void>>[
        for (final participant in _embeddedDurabilityParticipants)
          participant.freezeAndFlushForApplicationExit(),
        _flushStateForRestart(),
      ]).timeout(_remainingClosePreparationTime(deadline));
    } on Object {
      await _resumeAfterOrdinaryCloseFailure();
      rethrow;
    }
  }

  Duration get _ordinaryClosePreparationTimeout {
    final hostMilliseconds = widget.windowHost.closeFlushTimeout.inMilliseconds;
    final reserveMilliseconds = hostMilliseconds > 1000
        ? 250
        : hostMilliseconds > 4
        ? hostMilliseconds ~/ 4
        : 1;
    final preparationMilliseconds = hostMilliseconds - reserveMilliseconds;
    return Duration(
      milliseconds: preparationMilliseconds > 0 ? preparationMilliseconds : 1,
    );
  }

  Duration _remainingClosePreparationTime(DateTime deadline) {
    final remaining = deadline.difference(DateTime.now());
    return remaining > Duration.zero
        ? remaining
        : const Duration(milliseconds: 1);
  }

  void _handleOrdinaryCloseError(Object error) {
    unawaited(_resumeAfterOrdinaryCloseFailure());
    _showToast(
      'Close canceled because the latest state could not be saved. $error',
      error: true,
    );
  }

  Future<void> _resumeAfterOrdinaryCloseFailure() {
    if (_ordinaryCloseRecovery case final recovery?) {
      return recovery;
    }
    final completer = Completer<void>();
    final recovery = completer.future;
    _ordinaryCloseRecovery = recovery;
    unawaited(_completeOrdinaryCloseRecovery(completer, recovery));
    return recovery;
  }

  Future<void> _completeOrdinaryCloseRecovery(
    Completer<void> completer,
    Future<void> recovery,
  ) async {
    try {
      await _performOrdinaryCloseRecovery();
      completer.complete();
    } on Object catch (error, stackTrace) {
      completer.completeError(error, stackTrace);
    } finally {
      if (identical(_ordinaryCloseRecovery, recovery)) {
        _ordinaryCloseRecovery = null;
      }
    }
  }

  Future<void> _performOrdinaryCloseRecovery() async {
    if (_ordinaryCloseOwnsMutationFreeze) {
      await _resumeEmbeddedDurabilityParticipants();
      _controller.resumeMutationsAfterRestartFailure();
      _ordinaryCloseOwnsMutationFreeze = false;
    }
    _ordinaryClosePreparation = null;
    if (mounted) {
      setState(() => _ordinaryClosePending = false);
    } else {
      _ordinaryClosePending = false;
    }
  }

  Future<void> _flushStateForRestart() async {
    _cancelPlannerMarketChecks();
    await _controller.flush();
    if (_controller.saveError.value case final error?) {
      throw StateError('The planner state could not be saved: $error');
    }
    await _opportunitiesController?.flush();
    await _flushSharedMarket();
  }

  Future<void> _freezeAndFlushEmbeddedDurabilityParticipants() async {
    await Future.wait(<Future<void>>[
      for (final participant in _embeddedDurabilityParticipants)
        participant.freezeAndFlush(),
    ]);
  }

  Future<void> _resumeEmbeddedDurabilityParticipants() async {
    Future<void> resumeParticipant(
      ApplicationWorkspaceDurabilityParticipant participant,
    ) async {
      try {
        await participant.resumeAfterFailure();
      } on Object catch (error, stackTrace) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'Black Spirit Life workspace durability',
            context: ErrorDescription(
              'while resuming an embedded workspace after a canceled '
              'close, update, or personal-data move',
            ),
          ),
        );
      }
    }

    await Future.wait(<Future<void>>[
      for (final participant in _embeddedDurabilityParticipants)
        resumeParticipant(participant),
    ]);
  }

  Future<void> _flushSharedMarket() async {
    _cancelPlannerMarketChecks();
    try {
      await _sharedMarket.flush();
    } on Object {
      // Prices can be fetched again. A cache-write failure must not prevent
      // saving personal state or closing/restarting the application.
    }
  }

  @override
  void dispose() {
    _regionalFeed?.close();
    _marketPicksStartup?.cancel();
    _hourlyMarketCheck?.cancel();
    _gatherChecklistBridge.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _activeToast = null;
    _toastPresentation += 1;
    _removeCopyToast();
    _appearanceTheme.dispose();
    _presentation.dispose();
    for (final maximum in _plannerMaximums.values) {
      maximum.dispose();
    }
    _opportunitiesMaximum.dispose();
    _inventoryOcrService.dispose();
    widget.windowHost.removeCloseRequestHandler();
    _controller.activeMode.removeListener(_activeModeChanged);
    _cancelPlannerMarketChecks();
    for (final entry in _plannerMarketListeners.entries) {
      _controller.modes[entry.key]!.state.removeListener(entry.value);
    }
    _controller.saveError.removeListener(_saveErrorChanged);
    _inventorySessions.dispose();
    _editorSessions.dispose();
    _dataSession.dispose();
    _iconStore.dispose();
    _resourceMapController.dispose();
    _controller.resourceMapNodeNetworkPreferences.removeListener(
      _syncPlanBudget,
    );
    _fishPage.dispose();
    _recipeWorkers.dispose();
    _recipeChecklist.dispose();
    _opportunitiesController?.dispose();
    _marketPublication?.cancel();
    unawaited(_marketSubscription?.cancel());
    _updateController.dispose();
    if (_ownsUpdateService) unawaited(_updateService.dispose());
    if (_ownsSharedMarket) unawaited(_sharedMarket.close());
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _controller.activeMode.value;
    final restartPending =
        _ordinaryClosePending ||
        _restartAndApplyPending ||
        _personalDataMovePending;
    return PlannerChoiceMarketScope(
      repository: widget.sharedMarket != null || widget.marketGateway == null
          ? _sharedMarket
          : null,
      child: ItemNameCopyScope(
        copyName: _copyName,
        copyText: _copyText,
        child: ItemSourceNavigationScope(
          openMap: _openPlannerMapLookup,
          workerGuide: _workerGuide,
          onVisit: _visitItemSource,
          child: MarketConfirmationScope(
            onConfirmed: (message, region) =>
                _showCopyToast(message, region: region),
            child: ValueListenableBuilder<ApplicationWorkspacePresentation>(
              valueListenable: _presentation,
              child: WaterMotionScope(
                notifier: _controller.waterMotion,
                child: CallbackShortcuts(
                  bindings: {
                    if (studioTrial && !restartPending)
                      const SingleActivator(
                        LogicalKeyboardKey.keyK,
                        control: true,
                      ): _find,
                  },
                  child: FocusScope(
                    autofocus: studioTrial,
                    child: _buildOverlayHost(active, restartPending),
                  ),
                ),
              ),
              builder: (context, presentation, child) {
                final spec = _appearanceTheme.value;
                return ThemeSpecScope(
                  spec: spec,
                  child: StandardVisualScope(
                    settings: presentation.standardSettings,
                    child: Theme(data: spec.materialTheme(), child: child!),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverlayHost(CraftMode active, bool restartPending) {
    return AppOverlayCoordinatorHost(
      child: ScaffoldMessenger(
        key: _messengerKey,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              ExcludeFocus(
                excluding: restartPending,
                child: AbsorbPointer(
                  key: const ValueKey<String>('application-mutation-guard'),
                  absorbing: restartPending,
                  child: Column(
                    children: <Widget>[
                      _ApplicationTitleStrip(
                        onFind: _find,
                        onFailstacks: _openFailstacks,
                        onTool: _toggleTool,
                        presentation: _presentation,
                        controller: _controller,
                        plannerMaximum: _plannerMaximums[active]!,
                        opportunitiesMaximum: _opportunitiesMaximum,
                        opportunitiesController: _opportunitiesController,
                        updateController: _updateController,
                        onOpenPlannerSize: _openPlannerSize,
                        windowHost: widget.windowHost,
                        beforeClose: _flushBeforeClose,
                        activeWorkspace: _topWorkspace,
                        onWorkspaceChanged: _selectTopWorkspace,
                        returnDestination: _inTool && _toolOrigin != null
                            ? (tab: _toolOrigin!.$1, search: null)
                            : _returnTrail.lastOrNull,
                        onReturn: _returnToPreviousWorkspace,
                        personalDataPath: widget
                            .bundle
                            .personalDataLocation
                            .applicationDirectory
                            .path,
                        onOpenActivityDataFolder: _openActivityDataFolder,
                        onCloseError: _handleOrdinaryCloseError,
                      ),
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            _retainedTopWorkspace(
                              destination: _TopWorkspaceDestination.planner,
                              child: Stack(
                                fit: StackFit.expand,
                                children: <Widget>[
                                  for (final mode in CraftMode.values)
                                    if (_visitedModes.contains(mode))
                                      RetainedWorkspaceViewport(
                                        key: ValueKey<CraftMode>(mode),
                                        offstage: mode != active,
                                        child: TickerMode(
                                          enabled: mode == active,
                                          // Portals must paint inside their own offstage boundary.
                                          child: _itemSurface(
                                            _modeWorkspaceFor(mode),
                                          ),
                                        ),
                                      ),
                                ],
                              ),
                            ),
                            if (_resourceMapWorkspace != null)
                              _retainedTopWorkspace(
                                destination:
                                    _TopWorkspaceDestination.resourceMap,
                                child: ClipRect(
                                  key: ApplicationWorkspace.contentClipKey,
                                  clipBehavior: Clip.hardEdge,
                                  child: ResourceMapThemeBinding(
                                    controller: _controller,
                                    child: resourceFrameCaptureEnabled
                                        ? ResourceMapFrameCapture(
                                            active:
                                                _topWorkspace ==
                                                _TopWorkspaceDestination
                                                    .resourceMap,
                                            child: _resourceMapWorkspace!,
                                          )
                                        : resourceRedrawDiagnosticEnabled
                                        ? ResourceMapRedrawDiagnostic(
                                            active:
                                                _topWorkspace ==
                                                _TopWorkspaceDestination
                                                    .resourceMap,
                                            child: _resourceMapWorkspace!,
                                          )
                                        : _resourceMapWorkspace!,
                                  ),
                                ),
                              ),
                            if (_gatheringWorkspace != null)
                              _retainedTopWorkspace(
                                destination: _TopWorkspaceDestination.gathering,
                                child: ClipRect(
                                  key: ApplicationWorkspace
                                      .gatheringContentClipKey,
                                  clipBehavior: Clip.hardEdge,
                                  child: _gatheringWorkspace!,
                                ),
                              ),
                            if (!widget.diagnosticDeferFishPrewarm ||
                                _fishMapVisited)
                              _retainedTopWorkspace(
                                destination: _TopWorkspaceDestination.fishMap,
                                child: ClipRect(
                                  key: ApplicationWorkspace
                                      .fishMapContentClipKey,
                                  clipBehavior: Clip.hardEdge,
                                  child: LoadingSpiritScope(
                                    selection: _controller.marketLoadingSpirit,
                                    child: studioTrial
                                        ? FishPageScope(
                                            page: _fishPage,
                                            child: widget.fishMapWorkspace,
                                          )
                                        : widget.fishMapWorkspace,
                                  ),
                                ),
                              ),
                            if (_marketVisited)
                              _retainedTopWorkspace(
                                destination: _TopWorkspaceDestination.market,
                                child: _itemSurface(_marketPane()),
                              ),
                            if (_opportunitiesVisited)
                              _retainedTopWorkspace(
                                destination:
                                    _TopWorkspaceDestination.opportunities,
                                child: _itemSurface(_exchangePane()),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_personalDataRestartRequired)
                Positioned.fill(
                  child: BlockSemantics(
                    child: _PersonalDataRestartOverlay(
                      closePending: _personalDataCloseRetryPending,
                      closeIssued: _personalDataCloseIssued,
                      error: _personalDataRestartError,
                      onRetryClose: _retryPersonalDataClose,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openFailstacks() async {
    if (!mounted ||
        _personalDataRestartRequired ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    await _failstacks.open(
      context,
      spec: _appearanceTheme.value,
      app: _controller,
      market: _sharedMarket,
    );
    if (mounted) {
      _dataSession.setFailstackRange(_failstacks.base, _failstacks.goal);
    }
  }

  Widget _itemSurface(Widget child) =>
      AppOverlayCoordinatorHost(child: Overlay.wrap(child: child));

  Future<void> _find({_FindBookmark? resume}) async {
    if (_finding ||
        !mounted ||
        _personalDataRestartRequired ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    _finding = true;
    final spec = _appearanceTheme.value;
    final store = CustomIconStoreScope.maybeOf(context);
    try {
      final selection = await showGeneralDialog<_FindSelection>(
        context: context,
        barrierLabel: 'Close search',
        barrierDismissible: true,
        barrierColor: Colors.black54,
        transitionDuration: motionAllowed(context)
            ? const Duration(milliseconds: 220)
            : Duration.zero,
        transitionBuilder: (_, t, _, child) {
          final progress = t.drive(CurveTween(curve: Curves.easeOutCubic));
          return FadeTransition(
            opacity: progress,
            child: ScaleTransition(
              scale: Tween(begin: .975, end: 1.0).animate(progress),
              alignment: const Alignment(.45, -.76),
              child: child,
            ),
          );
        },
        pageBuilder: (_, _, _) {
          final panel = ThemeSpecScope(
            spec: spec,
            child: Theme(
              data: spec.materialTheme(),
              child: _FindPanel(
                resume: resume,
                app: _controller,
                index: _finder,
                catalog: _catalogRepository,
                lookup: (name) async => resolvePlannerMapLookupAvailability(
                  await _resourceMapDatasetCache.load(),
                  name,
                ),
              ),
            ),
          );
          return ItemNameCopyScope(
            copyName: _copyName,
            copyText: _copyText,
            child: ItemSourceNavigationScope(
              openMap: _openPlannerMapLookup,
              onVisit: _visitItemSource,
              child: store == null
                  ? panel
                  : CustomIconStoreScope(store: store, child: panel),
            ),
          );
        },
      );
      if (!mounted || selection == null || _personalDataRestartRequired) return;
      final result = selection.link;
      final bookmark = selection.bookmark;
      final item = result.item;
      _finder.remember(item);
      switch (result.route) {
        case _FindRoute.copy:
          await _copyName(item);
        case _FindRoute.sources:
          _openPlannerMapLookup(result.map!, search: bookmark);
        case _FindRoute.gather:
          _recipeChecklist.openMaterial(item);
          _jumpToTopWorkspace(
            _TopWorkspaceDestination.gathering,
            search: bookmark,
          );
        case _FindRoute.fish:
          _fishPage.value = FishLookup(result.fishId!);
          _jumpToTopWorkspace(
            _TopWorkspaceDestination.fishMap,
            search: bookmark,
          );
        case _FindRoute.market:
          setState(
            () => _marketDestination = MarketDestination(
              result.market!,
              item: item,
            ),
          );
          _jumpToTopWorkspace(
            _TopWorkspaceDestination.market,
            search: bookmark,
          );
        case _FindRoute.target:
          _openPlannerTarget(result.target!);
        case _FindRoute.planner:
        case _FindRoute.inventory:
        case _FindRoute.recipe:
          final mode = result.mode ?? _controller.activeMode.value;
          final destination = result.route == _FindRoute.inventory
              ? ShellDestination.inventory
              : ShellDestination.planner;
          _toolOrigin = null;
          if (destination == ShellDestination.inventory) {
            _inventorySessions.forMode(mode).showItem(item);
          }
          _controller.switchMode(mode);
          _jumpToTopWorkspace(
            _TopWorkspaceDestination.planner,
            search: bookmark,
          );
          void select() {
            if (!mounted ||
                _controller.activeMode.value != mode ||
                _topWorkspace != _TopWorkspaceDestination.planner) {
              return;
            }
            final state = _modeKeys[mode]?.currentState as _ModeWorkspaceState?;
            if (state == null) return;
            state._selectDestination(destination);
            if (result.route == _FindRoute.recipe) {
              final controller = _controller.modes[mode]!;
              state.openRecipeBook(
                RecipeBookRequest(
                  controller: controller,
                  context: RecipeBookCallingContext.planner,
                  allowedTargets: controller.craftableNames,
                ),
                initialSearch: itemDisplayName(item),
                preview: item,
              );
            }
          }
          if (_modeKeys[mode]?.currentState == null) {
            WidgetsBinding.instance.addPostFrameCallback((_) => select());
          } else {
            select();
          }
      }
    } finally {
      _finding = false;
    }
  }

  MarketDestination? _marketDestination;
  // Keep the pane identity across unrelated tab switches. A new search
  // destination needs delivery even when Market is already active.
  MarketWorkspace? _marketPaneWidget;
  MarketWorkspace _marketPane() {
    final active = _topWorkspace == _TopWorkspaceDestination.market;
    final previous = _marketPaneWidget;
    if (previous != null &&
        previous.active == active &&
        previous.destination == _marketDestination &&
        previous.preparePicks == _prepareMarketPicks) {
      return previous;
    }
    return _marketPaneWidget = MarketWorkspace(
      destination: _marketDestination,
      walletController: previewMarketExchange
          ? _ensureOpportunitiesController()
          : null,
      app: _controller,
      catalog: _catalogRepository,
      market: _sharedMarket,
      dailyFeed: _regionalMarketPrices,
      preparePicks: _prepareMarketPicks,
      loadGuideMap: _resourceMapDatasetCache.load,
      openGuideGathering: (name) {
        _recipeChecklist.openMaterial(
          name,
          returnTo: (
            label: 'Assistant',
            action: () {
              if (_returnTrail.lastOrNull?.tab ==
                  _TopWorkspaceDestination.market) {
                _returnToPreviousWorkspace();
              } else {
                _selectTopWorkspace(_TopWorkspaceDestination.market);
              }
            },
          ),
        );
        _jumpToTopWorkspace(_TopWorkspaceDestination.gathering);
      },
      itemActions: _plannerActions,
      active: active,
    );
  }

  final _exchangePanes = <bool, Widget>{};
  Widget _exchangePane() {
    final active = _topWorkspace == _TopWorkspaceDestination.opportunities;
    if (previewRewards) {
      return _exchangePanes.putIfAbsent(
        active,
        () => MarketWorkspace(
          walletController: _ensureOpportunitiesController(),
          app: _controller,
          catalog: _catalogRepository,
          market: _sharedMarket,
          dailyFeed: _regionalMarketPrices,
          itemActions: _plannerActions,
          active: active,
          rewards: true,
        ),
      );
    }
    return _exchangePanes.putIfAbsent(
      active,
      () => CustomIconStoreScope(
        store: _iconStore,
        child: OpportunityItemActionsScope(
          externalActions: _plannerActions,
          child: OpportunitiesWorkspace(
            controller: _opportunitiesController!,
            theme: _appearanceTheme,
            onContentMaximumChanged: (value) {
              if (mounted) _opportunitiesMaximum.value = value;
            },
            active: active,
          ),
        ),
      ),
    );
  }

  Widget _modeWorkspaceFor(CraftMode mode) => _modeWorkspaces.putIfAbsent(
    mode,
    () => _ModeWorkspace(
      key: _modeKeys[mode],
      onLeaveTool: () {
        if (_toolOrigin != null) setState(() => _toolOrigin = null);
      },
      trialMarket: _sharedMarket,
      onFailstacks: _openFailstacks,
      appController: _controller,
      modeController: _controller.modes[mode]!,
      plannerMaximum: _plannerMaximums[mode]!,
      catalogRepository: _catalogRepository,
      plannerActions: _plannerActions,
      inventoryActions: _inventoryActions,
      editorActions: _editorActions,
      inventorySessions: _inventorySessions,
      editorSessions: _editorSessions,
      dataSession: _dataSession,
      personalDataPath:
          widget.bundle.personalDataLocation.applicationDirectory.path,
      onMovePersonalData: widget.bundle.personalDataLocation.moveSupported
          ? _movePersonalData
          : null,
      updateController: _updateController,
      onUpdateNow: _updateNow,
      onTestUpdate: AppIdentity.developerUpdateTestEnabled
          ? _showTestUpdate
          : null,
      fileDialogs: widget.fileDialogs,
      iconStore: _iconStore,
      iconBridge: _iconBridge,
    ),
  );

  Widget _retainedTopWorkspace({
    required _TopWorkspaceDestination destination,
    required Widget child,
  }) {
    final active = _topWorkspace == destination;
    return RetainedWorkspaceViewport(
      key: ValueKey<_TopWorkspaceDestination>(destination),
      offstage: !active,
      child: ExcludeFocus(
        key: ApplicationWorkspace.focusGateKey(destination.name),
        excluding: !active,
        child: TickerMode(
          key: ApplicationWorkspace.tickerModeKey(destination.name),
          enabled: active,
          child: studioTrial
              ? StudioEntrance(
                  active: active,
                  page: destination,
                  enabled:
                      destination == _TopWorkspaceDestination.planner ||
                      destination == _TopWorkspaceDestination.market,
                  distance:
                      destination == _TopWorkspaceDestination.market ||
                          destination == _TopWorkspaceDestination.planner
                      ? 9
                      : 0,
                  child: child,
                )
              : child,
        ),
      ),
    );
  }

  Future<Uint8List?> _pickResourceMapScreenshot() async {
    final path = await widget.fileDialogs.pickImageToOpen();
    if (path == null) {
      return null;
    }
    final file = File(path);
    final byteLength = await file.length();
    if (byteLength > _maximumMapScreenshotBytes) {
      throw const FormatException(
        'That screenshot is larger than 40 MB. Crop it to one map region or '
        'town and try again.',
      );
    }
    return file.readAsBytes();
  }

  Future<Uint8List?> _pasteResourceMapScreenshot() =>
      const NativeClipboardImageReader().readPng();

  Future<InventoryScreenshotAnalysis?> _pasteInventoryScreenshot() async {
    final bytes = await const NativeClipboardImageReader().readPng();
    if (bytes == null) return null;
    return _inventoryOcrService.scanPngBytes(
      bytes,
      catalog: widget.bundle.catalog,
    );
  }

  Future<InventoryScreenshotAnalysis?> _chooseInventoryScreenshot() async {
    final path = await widget.fileDialogs.pickImageToOpen();
    if (path == null) return null;
    return _inventoryOcrService.scanPath(path, catalog: widget.bundle.catalog);
  }

  Future<String?> _pickActiveNodeRecording() =>
      widget.fileDialogs.pickVideoToOpen();

  _ModeWorkspaceState? get _activePane =>
      _modeKeys[_controller.activeMode.value]?.currentState
          as _ModeWorkspaceState?;

  bool get _inTool =>
      _topWorkspace == _TopWorkspaceDestination.planner &&
      (_activePane?._destination == ShellDestination.appearance ||
          _activePane?._destination == ShellDestination.data);

  void _releaseFieldFocus() {
    final focus = FocusManager.instance.primaryFocus;
    // Dropping the workspace scope itself moves Ctrl+K outside its shortcuts.
    if (studioTrial && focus is FocusScopeNode) return;
    focus?.unfocus();
  }

  // Utilities are a detour, independent of the item-to-map return history.
  void _toggleTool(ShellDestination tool) {
    final pane = _activePane;
    if (pane == null) return;
    _releaseFieldFocus();
    if (_inTool && pane._destination == tool) {
      _closeTool();
      return;
    }
    if (!_inTool) {
      final prior = pane._destination;
      _toolOrigin = (
        _topWorkspace,
        prior == ShellDestination.data || prior == ShellDestination.appearance
            ? ShellDestination.planner
            : prior,
      );
    }
    _setTopWorkspace(_TopWorkspaceDestination.planner);
    setState(() => pane._selectDestination(tool));
  }

  void _closeTool({bool restoreTab = true}) {
    final origin = _toolOrigin;
    setState(() => _toolOrigin = null);
    final previous = origin?.$2 ?? ShellDestination.planner;
    _activePane?._selectDestination(
      previous.isVisibleFor(
            _controller.activeMode.value,
            showAdvanced: _controller.deleteToolsEnabled.value,
          )
          ? previous
          : ShellDestination.planner,
    );
    if (restoreTab && origin != null) _setTopWorkspace(origin.$1);
  }

  void _selectTopWorkspace(_TopWorkspaceDestination destination) {
    if (studioTrial && _inTool) {
      _closeTool(restoreTab: false);
    }
    _toolOrigin = null;
    // A deliberate tab click starts a new route, including the active tab.
    if (_returnTrail.isNotEmpty) setState(_returnTrail.clear);
    _setTopWorkspace(destination);
  }

  void _jumpToTopWorkspace(
    _TopWorkspaceDestination destination, {
    _FindBookmark? search,
  }) {
    if (_topWorkspace == destination && search == null) return;
    // A search result can open inside the current tab. The search dialog
    // itself is the return point, even when the underlying tab is unchanged.
    setState(() {
      final existing = _returnTrail.lastIndexWhere((e) => e.tab == destination);
      if (search == null && existing >= 0) {
        _returnTrail.removeRange(existing, _returnTrail.length);
      } else {
        if (_returnTrail.length == 16) _returnTrail.removeAt(0);
        _returnTrail.add((tab: _topWorkspace, search: search));
      }
    });
    _setTopWorkspace(destination);
  }

  void _returnToPreviousWorkspace() {
    if (_inTool && _toolOrigin != null) {
      _closeTool();
      return;
    }
    if (_returnTrail.isEmpty) return;
    // Only navigate. Keep the mounted view and any edits made during the visit.
    final previous = _returnTrail.last;
    setState(_returnTrail.removeLast);
    _setTopWorkspace(previous.tab);
    if (previous.search case final bookmark?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _topWorkspace == previous.tab) _find(resume: bookmark);
      });
    }
  }

  void _setTopWorkspace(_TopWorkspaceDestination destination) {
    if (_topWorkspace == destination) return;
    final modeContext = _modeContext(_controller.activeMode.value);
    if (_topWorkspace == _TopWorkspaceDestination.planner &&
        !_itemReturns.containsKey(_topWorkspace) &&
        modeContext != null) {
      AppOverlayCoordinatorScope.maybeOf(modeContext)?.dismissTop();
    }
    _releaseFieldFocus();
    setState(() {
      _topWorkspace = destination;
      _presentation.select(destination);
      switch (destination) {
        case _TopWorkspaceDestination.planner:
          _queuePlannerMarketCheck(_controller.active);
          break;
        case _TopWorkspaceDestination.resourceMap:
          _ensureResourceMapWorkspace();
          break;
        case _TopWorkspaceDestination.gathering:
          _ensureGatheringWorkspace();
          break;
        case _TopWorkspaceDestination.market:
          _marketVisited = true;
          break;
        case _TopWorkspaceDestination.fishMap:
          _fishMapVisited = true;
          break;
        case _TopWorkspaceDestination.opportunities:
          _opportunitiesVisited = true;
          final opportunities = _ensureOpportunitiesController();
          opportunities.setWorkspaceActive(true);
          opportunities.ensureMarketCurrent();
          break;
      }
      _opportunitiesController?.setWorkspaceActive(
        destination == _TopWorkspaceDestination.opportunities,
      );
    });
    _scheduleHourlyMarketCheck();
    if (_itemReturns.remove(destination) case final restore?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _topWorkspace == destination) restore();
      });
    }
  }

  void _openPlannerSize() {
    (_modeKeys[_controller.activeMode.value]?.currentState
            as _ModeWorkspaceState?)
        ?.closeRecipeBook();
  }

  void _ensureResourceMapWorkspace() {
    _resourceMapWorkspace ??= ResourceMapWorkspace(
      onOpenGatheringGuide: studioTrial
          ? (name) {
              _recipeChecklist.openMaterial(name, fromResourceMap: true);
              _jumpToTopWorkspace(_TopWorkspaceDestination.gathering);
            }
          : null,
      fallbackApplicationDirectory:
          widget.bundle.stateRepository.paths.applicationDirectory,
      appController: _controller,
      catalogRepository: _catalogRepository,
      configuration: widget.resourceMapConfiguration,
      gatherChecklistBridge: _gatherChecklistBridge,
      recipeWorkers: _recipeWorkers,
      controller: _resourceMapController,
      datasetCache: _resourceMapDatasetCache,
      lodgingCache: _workerLodgingCache,
      screenshotPicker: _pickResourceMapScreenshot,
      screenshotClipboardReader: _pasteResourceMapScreenshot,
      activeNodeRecordingLauncher:
          _activeNodeVideoService.launchRectangleRecording,
      activeNodeRecordingFinder: (modifiedAfter) => _activeNodeVideoService
          .findLatestRecording(modifiedAfter: modifiedAfter),
      activeNodeRecordingPicker: _pickActiveNodeRecording,
      activeNodeRecordingScanner: _activeNodeVideoService.scanRecording,
      onRefreshMarketEvidence: _refreshResourceMapMarketEvidence,
    );
  }

  void _ensureGatheringWorkspace() {
    _gatheringWorkspace ??= ValueListenableBuilder<CraftMode>(
      valueListenable: _controller.activeMode,
      builder: (_, mode, _) => ValueListenableBuilder<String>(
        valueListenable: _controller.modes[mode]!.marketRegion,
        builder: (_, region, _) {
          final market = _gatheringMarkets.putIfAbsent(
            region,
            () => SharedGatheringMarketLoader(
              repository: _sharedMarket,
              region: region,
            ),
          );
          return _buildGatheringWorkspace(market);
        },
      ),
    );
  }

  Widget _buildGatheringWorkspace(
    SharedGatheringMarketLoader market,
  ) => GatheringWorkspace(
    loadGuideMap: _resourceMapDatasetCache.load,
    guideArtwork: (name, size) => ModeItemIcon(
      controller: _controller.active,
      name: name,
      size: size,
      catalogRepository: _catalogRepository,
      searchAcrossModes: true,
    ),
    onReturnToResourceMap: studioTrial
        ? () => _jumpToTopWorkspace(_TopWorkspaceDestination.resourceMap)
        : null,
    itemLabel: (name, label) =>
        itemNameWithVendor(_controller.active, name, label),
    recipeChecklistController: _recipeChecklist,
    recipeChecklistBuilder: (context, hasSpot, onSpot, close, showLocations) =>
        ValueListenableBuilder<ThemeSpec>(
          valueListenable: _appearanceTheme,
          builder: (context, spec, _) => ResourceMapThemeAdapter(
            spec: spec,
            child: RecipeWorkerPanel(
              controller: _recipeWorkers,
              checklist: true,
              onClose: close,
              hasSpot: (name) =>
                  hasSpot(name) || _recipeWorkers.pointsFor(name).isNotEmpty,
              onSpot: (name) {
                if (hasSpot(name)) {
                  onSpot(name);
                  return;
                }
                final points = _recipeWorkers.pointsFor(name);
                if (points.isEmpty) return;
                showLocations(
                  GatheringRecipeLocations(
                    item: name,
                    sourceNote: _recipeWorkers.pointSourceNote(name),
                    points: [
                      for (final point in points)
                        GatheringRecipePoint(
                          id: point.id,
                          x: point.location.x,
                          z: point.location.z,
                          label: point.label,
                        ),
                    ],
                  ),
                );
              },
              artwork: (name, size) => ModeItemIcon(
                controller: _controller.active,
                name: name,
                size: size,
                catalogRepository: _catalogRepository,
                searchAcrossModes: true,
              ),
            ),
          ),
        ),
    theme: _appearanceTheme,
    durabilityController: widget.gatheringDurabilityController,
    marketRegion: market.region,
    sharedMarketLoader: market.load,
    sharedMarketUpdates: market.updates,
    marketFreshFor: sharedMarketFreshness,
    dataDirectory: Directory(
      '${widget.bundle.stateRepository.paths.applicationDirectory.path}${Platform.pathSeparator}gathering',
    ),
  );

  OpportunitiesController? _opportunitiesController;
  bool _opportunitiesVisited = false;

  OpportunitiesController _ensureOpportunitiesController() {
    if (_opportunitiesController case final existing?) return existing;
    final result = _opportunitiesController = OpportunitiesController(
      exchangesOnly: true,
      autoCheck: widget.enableOpportunityAutoCheck,
      prefetchAll: true,
      sharedPrices: widget.opportunityMarketServiceFactory == null
          ? _regionalMarketPrices
          : null,
      serviceFactory: widget.opportunityMarketServiceFactory,
      sharedMarket: widget.opportunityMarketServiceFactory == null
          ? _sharedMarket
          : null,
      appController: _controller,
      catalog: _catalogRepository,
      marketCacheStore: OpportunityMarketCacheStore(
        directory: Directory('${widget.bundle.runtimeRoot.path}/opportunities'),
      ),
      directory: Directory(
        '${widget.bundle.stateRepository.paths.applicationDirectory.path}'
        '${Platform.pathSeparator}opportunities',
      ),
    );
    return result;
  }

  Future<PlannerMapLookupAvailability> _resolvePlannerMapLookup(
    String materialName,
  ) async {
    try {
      final dataset = await _resourceMapDatasetCache.load();
      return resolvePlannerMapLookupAvailability(dataset, materialName);
    } on Object catch (error) {
      _resourceMapDatasetCache.invalidate();
      if (mounted) {
        _showToast(
          'Map sources could not be checked. Please try again. $error',
          error: true,
        );
      }
      return PlannerMapLookupAvailability(materialName: materialName);
    }
  }

  Widget _workerGuide(String dish, VoidCallback close) => GukbapWorkerGuide(
    name: dish,
    loadMap: _resourceMapDatasetCache.load,
    onClose: close,
    artwork: (name, size) => ModeItemIcon(
      controller: _controller.modes[CraftMode.cooking]!,
      name: name,
      size: size,
      catalogRepository: _catalogRepository,
    ),
    open: (request) {
      close();
      _openPlannerMapLookup(request);
    },
  );

  void _visitItemSource(BuildContext source, PlannerMapLookupRequest request) {
    if (!mounted || !source.mounted || request.materialName.trim().isEmpty) {
      return;
    }
    final origin = _topWorkspace;
    final search = source.findAncestorStateOfType<_FindPanelState>();
    if (origin != _TopWorkspaceDestination.resourceMap) {
      if (search != null) {
        // Search is a window-level dialog. Restore its exact query, selection
        // and hovered artwork independently of the Planner's current recipe.
        final bookmark = search.bookmark(source);
        _itemReturns[origin] = () => _find(resume: bookmark);
      } else {
        // Local popovers remain mounted. A mouse exit while the tab is away
        // can still time out its tooltip, so resume that specific anchor.
        final focus = FocusScope.of(source);
        final tip = source.findAncestorStateOfType<TooltipState>();
        final original = source
            .findAncestorWidgetOfExactType<ItemReferenceCard>()
            ?.name;
        _itemReturns[origin] = () {
          // Give Escape back to this panel rather than the title strip.
          if (focus.context?.mounted == true && focus.canRequestFocus) {
            focus.requestFocus();
          }
          if (tip == null ||
              !tip.mounted ||
              !TickerMode.getValuesNotifier(tip.context).value.enabled) {
            return;
          }
          final current =
              tip.context
                  .findAncestorWidgetOfExactType<RecipeBookItemInfoHover>()
                  ?.name ??
              tip.context
                  .findAncestorWidgetOfExactType<RecipeBookItemIcon>()
                  ?.name;
          if (current == original) tip.ensureTooltipVisible();
        };
      }
    }
    // Only window-level dialogs can cover another workspace. Nested
    // navigators (e.g. Market) own their own retained dialog history.
    final root = Navigator.of(source, rootNavigator: true);
    if (root == Navigator.of(source)) {
      root.popUntil((r) => r is! PopupRoute);
    }
    _openPlannerMapLookup(request);
  }

  void _openPlannerMapLookup(
    PlannerMapLookupRequest request, {
    _FindBookmark? search,
  }) {
    final materialName = request.materialName.trim();
    if (materialName.isEmpty) return;
    _resourceMapController.focus(
      BdoResourceMapFocusRequest(
        materialName: materialName,
        resourceId: request.resourceId,
        vendorId: request.vendorId,
        workerNodeId: request.workerNodeId,
        source: switch (request.source) {
          PlannerMapLookupSource.npcVendors =>
            BdoResourceMapFocusSource.npcVendors,
          PlannerMapLookupSource.manualGathering =>
            BdoResourceMapFocusSource.manualGathering,
          PlannerMapLookupSource.workerNodes =>
            BdoResourceMapFocusSource.workerNodePlanner,
        },
      ),
    );
    _jumpToTopWorkspace(_TopWorkspaceDestination.resourceMap, search: search);
  }

  void _syncPlanBudget() {
    _recipeWorkers.receiveWorkerSettings(
      _controller.resourceMapNodeNetworkPreferences.value,
      sharedBudget: shareContributionPoints,
    );
  }

  void _openPlannerTarget(PlannerTargetRequest request) {
    final destination = _controller.modes[request.mode]!;
    final recipe = destination.recipes[request.exactName];
    if (recipe == null ||
        !recipe.isCraftable ||
        isTemporarilyArchivedItem(recipe.name, itemId: recipe.marketId) ||
        (request.variantId != null &&
            recipe.variantById(request.variantId!) == null)) {
      _showToast('This recipe is no longer available.', error: true);
      return;
    }
    final selected =
        request.variantId == null && request.ingredientSelections.isEmpty
        ? destination.selectTarget(request.exactName)
        : destination.selectTargetVariant(
            request.exactName,
            variantId: request.variantId,
            ingredientSelections: request.ingredientSelections,
          );
    if (!selected) return;
    if (request.quantity case final quantity?) {
      destination.commitAmount(quantity.toString());
    }
    destination.showEstimatedInputs(
      request.estimatedInputs,
      owned: request.estimatedOwned,
      quantities: request.estimatedQuantities,
      source: request.estimateSource,
    );
    destination.setMarketBatches(request.marketBatches);
    destination.navigate('plan');
    (_modeKeys[request.mode]?.currentState as _ModeWorkspaceState?)
        ?.closeRecipeBook();
    _controller.switchMode(request.mode);
    _jumpToTopWorkspace(_TopWorkspaceDestination.planner);
  }

  void _addPlannerMaterialToGatherChecklist(
    PlannerGatherChecklistRequest request,
  ) {
    try {
      _gatherChecklistBridge.add(request);
      _showToast(
        '${request.availability.materialName} added to the to-do list.',
      );
    } on StateError catch (error) {
      _showToast(error.message, error: true);
    }
  }

  void _addPlannerMaterialToPlannedNetwork(
    PlannerMapLookupAvailability availability,
  ) {
    final resourceId = availability.workerResourceId;
    if (resourceId == null) {
      _showToast(
        'This material matches more than one worker resource. Open the map '
        'and choose the exact material first.',
        error: true,
      );
      return;
    }
    final current = _controller.resourceMapNodeNetworkPreferences.value;
    final currentCount = current.desiredResourceNodeCounts[resourceId] ?? 0;
    final plannedCount = currentCount > 0 ? currentCount : 1;
    final desiredCounts = <String, int>{
      ...current.desiredResourceNodeCounts,
      resourceId: plannedCount,
    };
    _controller.setResourceMapNodeNetworkPreferences(
      current.copyWith(desiredResourceNodeCounts: desiredCounts),
    );
    final focusRequest = BdoResourceMapFocusRequest(
      materialName: availability.materialName,
      resourceId: resourceId,
      source: BdoResourceMapFocusSource.workerNodePlanner,
    );
    _jumpToTopWorkspace(_TopWorkspaceDestination.resourceMap);
    // Let the map receive the newly persisted preferences before opening the
    // target editor. Otherwise an already mounted offstage map could briefly
    // reuse its previous local count and lower a larger saved target.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _resourceMapController.focus(focusRequest);
      }
    });
    final nodeLabel = plannedCount == 1 ? 'node' : 'nodes';
    _showToast(
      currentCount > 0
          ? '${availability.materialName} is already planned for '
                '$plannedCount $nodeLabel.'
          : '${availability.materialName} added to your planned network '
                '(1 node).',
    );
  }

  Future<String> _refreshResourceMapMarketEvidence(
    Set<String> outputNames,
  ) async {
    final mode = _controller.activeMode.value;
    final modeController = _controller.modes[mode]!;
    _watchMarketNames(mode, outputNames);
    final result = await _marketCoordinator.refresh(
      mode: mode,
      assembledRecipes: modeController.recipes,
      currentMarket: modeController.state.value.market,
      missingMaterialNames: outputNames,
      forceRefresh: false,
      latestMarket: () => modeController.state.value.market,
    );
    if (!mounted ||
        modeController.state.value.market.region != result.market.region) {
      return 'Region changed.';
    }
    modeController.replaceMarketValues(
      prices: result.prices,
      stock: result.stock,
      preorderPrices: result.preorderPrices,
      preorderObservedAt: result.preorderObservedAt,
      tradeMarketIds: result.tradeMarketIds,
      totalTrades: result.totalTrades,
      tradeObservedAt: result.tradeObservedAt,
      observedDailyTrades: result.observedDailyTrades,
      tradeObservationHours: result.tradeObservationHours,
      lastSoldAtEpochSeconds: result.lastSoldAtEpochSeconds,
      unlistedItemNames: result.market.unlistedItemNames,
      fetchedAt: result.fetchedAt,
      region: result.market.region,
    );
    return result.summary.message;
  }

  BuildContext? _modeContext(CraftMode mode) =>
      (_modeKeys[mode]?.currentState as _ModeWorkspaceState?)?.dialogContext;

  void _openRecipeBook(RecipeBookRequest request) {
    final state = _modeKeys[request.controller.mode]?.currentState;
    if (state is! _ModeWorkspaceState) {
      _showToast(
        'Recipe Book could not open. Switch modes and try again.',
        error: true,
      );
      return;
    }
    state.openRecipeBook(request);
  }

  Future<void> _copyName(String exactName) async {
    try {
      await Clipboard.setData(ClipboardData(text: itemDisplayName(exactName)));
      _showCopyToast('Copied ${itemDisplayName(exactName)}');
    } on Object catch (error) {
      _showToast(
        '“$exactName” could not be copied because the Windows clipboard is unavailable. $error',
        error: true,
      );
    }
  }

  Future<void> _copyAfkLoad(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      _showCopyToast('AFK batch list copied');
    } on Object catch (error) {
      _showToast(
        'The AFK batch list could not be copied because the Windows clipboard '
        'is unavailable. $error',
        error: true,
      );
    }
  }

  Future<void> _copyText(String text, String confirmation) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      _showCopyToast(confirmation);
    } on Object catch (error) {
      _showToast(
        'The list could not be copied because the Windows clipboard is unavailable. $error',
        error: true,
      );
    }
  }

  void _openAfkWeightSettings() {
    _dataSession.showAfkWeightSettings();
    _jumpToTopWorkspace(_TopWorkspaceDestination.planner);
    _controller.active.navigate('data');
  }

  void _openActivityDataFolder() {
    _jumpToTopWorkspace(_TopWorkspaceDestination.planner);
    _controller.active.navigate('data');
  }

  void _showCopyToast(String message, {String? region}) {
    if (!mounted) return;
    _removeCopyToast();
    // Above dialog barriers and item hover overlays, not behind them in the
    // workspace's Stack. IgnorePointer in the surface preserves all input.
    late final OverlayEntry entry;
    entry = _copyToastOverlay = OverlayEntry(
      builder: (_) => Positioned.fill(
        child: IgnorePointer(
          child: Material(
            type: MaterialType.transparency,
            child: ValueListenableBuilder<ApplicationWorkspacePresentation>(
              valueListenable: _presentation,
              builder: (context, presentation, _) =>
                  ApplicationCopyToastOverlay(
                    message: message,
                    region: region,
                    onDismissed: () {
                      if (identical(_copyToastOverlay, entry)) {
                        _removeCopyToast();
                      }
                    },
                    spec: presentation.spec,
                    standardSettings: presentation.standardSettings,
                  ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(entry);
  }

  void _removeCopyToast() {
    _copyToastOverlay?.remove();
    _copyToastOverlay?.dispose();
    _copyToastOverlay = null;
  }

  void _plannerMarketStateChanged(CraftMode mode) {
    final current = _controller.modes[mode]!.state.value;
    final previous = _plannerMarketStates[mode];
    _plannerMarketStates[mode] = current;
    if (previous == null ||
        (previous.target == current.target &&
            previous.want == current.want &&
            previous.view == current.view &&
            previous.market.region == current.market.region &&
            previous.ignoreTargetInventory == current.ignoreTargetInventory &&
            previous.ignoreIngredientInventory ==
                current.ignoreIngredientInventory &&
            mapEquals(previous.inventory, current.inventory) &&
            mapEquals(previous.substituteChoices, current.substituteChoices) &&
            mapEquals(previous.ingredientGrades, current.ingredientGrades) &&
            setEquals(
              selectedProcessingAcquisitions(previous),
              selectedProcessingAcquisitions(current),
            ) &&
            mapEquals(
              previous.recipeVariantChoices,
              current.recipeVariantChoices,
            ) &&
            setEquals(previous.completedSteps, current.completedSteps))) {
      return;
    }
    _queuePlannerMarketCheck(_controller.modes[mode]!);
  }

  bool _plannerMarketIsActive(ModeFeatureController controller) =>
      mounted &&
      _topWorkspace == _TopWorkspaceDestination.planner &&
      _controller.activeMode.value == controller.mode &&
      controller.state.value.view == 'plan';

  void _scheduleHourlyMarketCheck({DateTime? lastReading}) {
    _hourlyMarketCheck?.cancel();
    if (_topWorkspace != _TopWorkspaceDestination.planner &&
        _topWorkspace != _TopWorkspaceDestination.opportunities) {
      return;
    }
    final interval = sharedMarketFreshness + const Duration(milliseconds: 1);
    final remaining = lastReading?.add(interval).difference(_sharedMarket.now);
    _hourlyMarketCheck = Timer(
      remaining != null && remaining > Duration.zero && remaining < interval
          ? remaining
          : interval,
      () {
        if (!mounted) return;
        _scheduleHourlyMarketCheck();
        if (_topWorkspace == _TopWorkspaceDestination.planner) {
          _queuePlannerMarketCheck(_controller.active);
        } else if (_topWorkspace == _TopWorkspaceDestination.opportunities) {
          final controller = _opportunitiesController;
          if (controller != null && !controller.scanning) {
            controller.ensureMarketCurrent();
            final last = _sharedMarket.lastReading(
              controller.preferences.region,
            );
            if (last != null) _scheduleHourlyMarketCheck(lastReading: last);
          }
        }
      },
    );
  }

  void _queuePlannerMarketCheck(ModeFeatureController controller) {
    if (!_plannerMarketIsActive(controller)) return;
    _pendingPlannerMarketChecks.add(controller.mode);
    _plannerMarketTimer?.cancel();
    // User edits coalesce; market-only receipt notifications never enter here.
    _plannerMarketTimer = Timer(const Duration(milliseconds: 150), () {
      _plannerMarketTimer = null;
      if (!_plannerMarketIsActive(controller)) {
        _pendingPlannerMarketChecks.remove(controller.mode);
        return;
      }
      if (_plannerMarketWork.containsKey(controller.mode)) return;
      final work = _drainPlannerMarketChecks(controller);
      _plannerMarketWork[controller.mode] = work;
      unawaited(
        work.whenComplete(() {
          if (identical(_plannerMarketWork[controller.mode], work)) {
            _plannerMarketWork.remove(controller.mode);
          }
        }),
      );
    });
  }

  Future<void> _drainPlannerMarketChecks(
    ModeFeatureController controller,
  ) async {
    while (_pendingPlannerMarketChecks.remove(controller.mode)) {
      if (!_plannerMarketIsActive(controller)) return;
      final plan = controller.plan.value;
      final cancellation = MarketCancellationController();
      _plannerMarketCancellation[controller.mode] = cancellation;
      try {
        final result = await _checkPrices(
          PlannerMarketRequest(
            controller: controller,
            materials: plan.missing,
            materialNames: controller
                .recipeRouteMarketNamesForPlan(plan)
                .toList(),
          ),
          cancellationToken: cancellation.token,
        );
        if (!mounted ||
            cancellation.token.isCancelled ||
            result.region != controller.state.value.market.region) {
          continue;
        }
        controller.replaceMarketValues(
          prices: result.prices,
          stock: result.stock,
          preorderPrices: result.preorderPrices,
          preorderObservedAt: result.preorderObservedAt,
          tradeMarketIds: result.tradeMarketIds,
          totalTrades: result.totalTrades,
          tradeObservedAt: result.tradeObservedAt,
          observedDailyTrades: result.observedDailyTrades,
          tradeObservationHours: result.tradeObservationHours,
          lastSoldAtEpochSeconds: result.lastSoldAtEpochSeconds,
          unlistedItemNames: result.unlistedItemNames,
          fetchedAt: result.fetchedAt,
          region: result.region,
        );
        if (_plannerMarketIsActive(controller)) {
          _scheduleHourlyMarketCheck(
            lastReading: result.fetchedAt > 0
                ? DateTime.fromMillisecondsSinceEpoch(result.fetchedAt)
                : null,
          );
        }
      } on Object catch (error, stack) {
        // Automatic price maintenance has no user-facing action to report.
        // Keep the existing readings. Explicit checks report in Need First.
        if (kDebugMode && !cancellation.token.isCancelled) {
          debugPrintStack(
            label: 'Planner cache refresh: $error',
            stackTrace: stack,
          );
        }
      } finally {
        if (identical(
          _plannerMarketCancellation[controller.mode],
          cancellation,
        )) {
          _plannerMarketCancellation.remove(controller.mode);
        }
      }
    }
  }

  void _cancelPlannerMarketChecks() {
    _plannerMarketTimer?.cancel();
    _plannerMarketTimer = null;
    _pendingPlannerMarketChecks.clear();
    for (final cancellation in _plannerMarketCancellation.values) {
      cancellation.cancel();
    }
  }

  Future<PlannerMarketRefresh> _checkPrices(
    PlannerMarketRequest request, {
    MarketCancellationToken? cancellationToken,
  }) async {
    _watchMarketNames(request.controller.mode, request.namesForRefresh);
    final result = await _marketCoordinator.refresh(
      mode: request.controller.mode,
      assembledRecipes: request.controller.recipes,
      currentMarket: request.controller.state.value.market,
      missingMaterialNames: request.namesForRefresh,
      forceRefresh: request.forceRefresh,
      cancellationToken: cancellationToken,
      latestMarket: () => request.controller.state.value.market,
    );
    return PlannerMarketRefresh(
      prices: result.prices,
      stock: result.stock,
      unlistedItemNames: result.market.unlistedItemNames,
      preorderPrices: result.preorderPrices,
      preorderObservedAt: result.preorderObservedAt,
      fetchedAt: result.fetchedAt,
      summary: result.summary.message,
      region: result.market.region,
      tradeMarketIds: result.tradeMarketIds,
      totalTrades: result.totalTrades,
      tradeObservedAt: result.tradeObservedAt,
      observedDailyTrades: result.observedDailyTrades,
      tradeObservationHours: result.tradeObservationHours,
      lastSoldAtEpochSeconds: result.lastSoldAtEpochSeconds,
      rowDiagnostics: mapPlannerMarketRowDiagnostics(result.diagnostics),
    );
  }

  void _watchMarketNames(CraftMode mode, Iterable<String> names) {
    _watchedMarketNames.putIfAbsent(mode, () => <String>{}).addAll(names);
  }

  void _receiveSharedMarket(SharedMarketReceipt receipt) {
    if (receipt.fromCache || !mounted) {
      return;
    }
    _pendingMarketReceipts.putIfAbsent(
          receipt.key.region,
          () => {},
        )[receipt.key.itemId] =
        _sharedMarket.cachedItem(receipt.key) ?? receipt.item;
    _marketPublication ??= Timer(
      const Duration(milliseconds: 200),
      _publishSharedMarket,
    );
  }

  void _publishSharedMarket() {
    _marketPublication = null;
    if (!mounted) return;
    final pending = Map<String, Map<String, OpportunityMarketItem>>.of(
      _pendingMarketReceipts,
    );
    _pendingMarketReceipts.clear();
    for (final mode in CraftMode.values) {
      final controller = _controller.modes[mode]!;
      final current = controller.state.value.market;
      final items = pending[current.region.toLowerCase()];
      if (items == null || items.isEmpty) continue;
      final names = <String>{
        ...current.prices.keys,
        ...current.stock.keys,
        ...?_watchedMarketNames[mode],
      };
      if (names.isEmpty) continue;
      final rows = items.values
          .map((item) => sharedMarketPriceRow(item, name: item.itemId))
          .toList();
      final result = _marketCoordinator.mergeAvailable(
        mode: mode,
        assembledRecipes: controller.recipes,
        currentMarket: current,
        names: names,
        fetched: MarketPriceFetchResult(
          region: current.region,
          language: 'en',
          fetchedAt: rows
              .map((row) => row.fetchedAt)
              .reduce((a, b) => a.isBefore(b) ? a : b),
          items: rows,
          attemptedSources: const [MarketPriceSource.pearlAbyssCentralMarket],
        ),
      );
      if (result == null ||
          (!result.summary.hasUpdates &&
              result.summary.unlistedRequestCount == 0)) {
        continue;
      }
      controller.replaceMarketValues(
        prices: result.prices,
        stock: result.stock,
        preorderPrices: result.preorderPrices,
        preorderObservedAt: result.preorderObservedAt,
        tradeMarketIds: result.tradeMarketIds,
        totalTrades: result.totalTrades,
        tradeObservedAt: result.tradeObservedAt,
        observedDailyTrades: result.observedDailyTrades,
        tradeObservationHours: result.tradeObservationHours,
        lastSoldAtEpochSeconds: result.lastSoldAtEpochSeconds,
        unlistedItemNames: result.market.unlistedItemNames,
        fetchedAt: result.fetchedAt,
        region: result.market.region,
      );
    }
  }

  Future<bool> _confirmInventoryClear(
    InventoryClearRequest request,
  ) => _confirm(
    mode: request.mode,
    title: 'Clear Inventory',
    message:
        'Remove all ${request.entryCount} saved inventory entries for ${request.mode.label}?',
    actionLabel: 'Clear',
  );

  Future<bool> _confirmInventoryDelete(
    InventoryDeleteRequest request,
  ) => _confirm(
    mode: request.mode,
    title: '${request.actionLabel} Item',
    message: request.bundledItem
        ? 'Hide “${request.itemName}” from ${request.mode.label}? It can be restored from Craft Profile.'
        : 'Delete the custom item “${request.itemName}” and its owned values?',
    actionLabel: request.actionLabel,
  );

  Future<bool> _confirm({
    required CraftMode mode,
    required String title,
    required String message,
    required String actionLabel,
  }) async {
    final context = _modeContext(mode);
    if (context == null) return false;
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => DraggableModalRouteSurface(
            overlayId: 'inventory-confirm:${mode.key}:$title',
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: AppSurface(
                role: AppSurfaceRole.modal,
                tone: AppSurfaceTone.warning,
                semanticLabel: title,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    DraggableOverlayDragRegion(
                      key: const ValueKey<String>('inventory-confirm-drag'),
                      child: SectionHeader(title: title),
                    ),
                    const SizedBox(height: 12),
                    Text(message),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        AppButton.label(
                          'Cancel',
                          autofocus: true,
                          onPressed: () => Navigator.pop(dialogContext, false),
                        ),
                        const SizedBox(width: 8),
                        AppButton.label(
                          actionLabel,
                          role: AppButtonRole.danger,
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

  void _offerInventoryUndo(InventoryUndoOffer offer) {
    _showToast(
      offer.message,
      actionLabel: 'Undo',
      onAction: () => unawaited(offer.undo()),
    );
  }

  void _showStartupNotices() {
    final notices = <String>[
      ...widget.bundle.stateLoad.notices,
      ...widget.bundle.startupNotices,
    ];
    if (!mounted || notices.isEmpty) return;
    _showToast(notices.join(' '));
  }

  Future<void> _updateNow() async {
    if (_oneClickUpdatePending ||
        _updateController.operationPending ||
        _personalDataMovePending ||
        _ordinaryClosePending ||
        _ordinaryClosePreparation != null) {
      return;
    }
    _oneClickUpdatePending = true;
    try {
      if (_updateController.snapshot.testOnly) {
        final completed = await _updateController.runTestUpdateDemo();
        if (mounted && completed) {
          _showToast(
            'Update test complete. Real updates save your work and restart automatically.',
          );
        }
        return;
      }
      switch (_updateController.snapshot.phase) {
        case BetaUpdatePhase.available:
          await _updateController.download();
          if (_updateController.snapshot.phase == BetaUpdatePhase.ready) {
            await _restartAndApplyUpdate();
          } else if (_updateController.snapshot.phase ==
                  BetaUpdatePhase.offline ||
              _updateController.snapshot.phase == BetaUpdatePhase.error) {
            _showToast(
              _updateController.snapshot.message.isEmpty
                  ? 'The update could not be downloaded. Please try again later.'
                  : _updateController.snapshot.message,
              error: true,
            );
          }
          return;
        case BetaUpdatePhase.ready:
          await _restartAndApplyUpdate();
          return;
        default:
          return;
      }
    } finally {
      _oneClickUpdatePending = false;
    }
  }

  void _showTestUpdate() {
    final shown = _updateController.showTestUpdate(
      currentVersion: AppIdentity.applicationVersion,
    );
    _showToast(
      shown
          ? 'Click Update now beneath the spirit in the Craft Planner sidebar.'
          : 'A real update is already active. Finish it before running the preview.',
      error: !shown,
    );
  }

  Future<void> _restartAndApplyUpdate() async {
    if (_restartAndApplyPending ||
        _personalDataMovePending ||
        _ordinaryClosePending ||
        _ordinaryClosePreparation != null) {
      return;
    }
    setState(() => _restartAndApplyPending = true);
    var closeIssued = false;
    var mutationsFrozen = false;
    try {
      FocusManager.instance.primaryFocus?.unfocus();
      // Focus-loss commits are delivered with the next frame. Keep input
      // absorbed while those final drafts enter the document, then freeze the
      // mutation surface before the durable restart flush.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted ||
          _ordinaryClosePending ||
          _ordinaryClosePreparation != null) {
        return;
      }
      _controller.freezeMutationsForRestart();
      mutationsFrozen = true;
      await _freezeAndFlushEmbeddedDurabilityParticipants();
      await _flushStateForRestart();
      final prepared = await _updateController.prepareRestart();
      if (!mounted) return;
      if (!prepared) {
        _showToast(
          _updateController.snapshot.message.isEmpty
              ? 'The update could not be prepared. Black Spirit Life remains open.'
              : _updateController.snapshot.message,
          error: true,
        );
        return;
      }
      await widget.windowHost.close();
      closeIssued = true;
    } on Object catch (error) {
      if (!mounted) return;
      _showToast(
        'Restart canceled because the latest planner state or update could not be prepared. $error',
        error: true,
      );
    } finally {
      if (!closeIssued) {
        if (mutationsFrozen) {
          await _resumeEmbeddedDurabilityParticipants();
          _controller.resumeMutationsAfterRestartFailure();
        }
        if (mounted) {
          setState(() => _restartAndApplyPending = false);
        } else {
          _restartAndApplyPending = false;
        }
      }
    }
  }

  Future<void> _movePersonalData(String destinationPath) async {
    if (_personalDataMovePending ||
        _restartAndApplyPending ||
        _ordinaryClosePending ||
        _ordinaryClosePreparation != null ||
        _updateController.operationPending ||
        _dataSession.profileIoBusy) {
      throw StateError(
        'Finish the current update, restart, import, or export before moving personal data.',
      );
    }
    setState(() => _personalDataMovePending = true);
    var closeIssued = false;
    var mutationsFrozen = false;
    var locationSwitched = false;
    try {
      FocusManager.instance.primaryFocus?.unfocus();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted ||
          _ordinaryClosePending ||
          _ordinaryClosePreparation != null) {
        return;
      }
      _controller.freezeMutationsForRestart();
      mutationsFrozen = true;
      await _freezeAndFlushEmbeddedDurabilityParticipants();
      await _flushStateForRestart();
      final result = await widget.bundle.personalDataLocation.moveTo(
        destinationPath,
      );
      locationSwitched = true;
      if (result.cleanupPending) {
        _showToast(
          'The new personal-data folder is verified. Old-folder cleanup will finish at the next start.',
        );
      }
      closeIssued = await _closeAfterPersonalDataMove();
    } on PersonalDataMoveException catch (error) {
      locationSwitched = error.locationSwitched;
      if (locationSwitched) {
        closeIssued = await _closeAfterPersonalDataMove();
        return;
      }
      rethrow;
    } finally {
      if (!closeIssued && !locationSwitched) {
        if (mutationsFrozen) {
          await _resumeEmbeddedDurabilityParticipants();
          _controller.resumeMutationsAfterRestartFailure();
        }
        if (mounted) {
          setState(() => _personalDataMovePending = false);
        } else {
          _personalDataMovePending = false;
        }
      }
    }
  }

  Future<bool> _closeAfterPersonalDataMove() async {
    try {
      await widget.windowHost.close();
      return true;
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _personalDataRestartRequired = true;
          _personalDataCloseIssued = false;
          _personalDataRestartError = '$error';
        });
      }
      return false;
    }
  }

  Future<void> _retryPersonalDataClose() async {
    if (_personalDataCloseRetryPending || _personalDataCloseIssued) return;
    setState(() {
      _personalDataCloseRetryPending = true;
      _personalDataRestartError = null;
    });
    try {
      await widget.windowHost.close();
      if (!mounted) return;
      setState(() {
        _personalDataCloseIssued = true;
        _personalDataCloseRetryPending = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _personalDataCloseRetryPending = false;
        _personalDataRestartError = '$error';
      });
    }
  }

  void _showToast(
    String message, {
    bool error = false,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) {
    if (_messengerKey.currentState == null) return;
    final toast = _ToastRequest(
      message: message,
      error: error,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
    );
    _activeToast = toast;
    _presentToast(toast);
  }

  void _presentToast(_ToastRequest toast, {bool replaceImmediately = false}) {
    final messenger = _messengerKey.currentState;
    if (messenger == null || !identical(_activeToast, toast)) return;
    final presentation = ++_toastPresentation;
    messenger.clearSnackBars();
    if (replaceImmediately) {
      messenger.removeCurrentSnackBar();
    }
    final feature = messenger.showSnackBar(
      SnackBar(
        duration:
            toast.duration ??
            (toast.actionLabel == null
                ? const Duration(seconds: 4)
                : const Duration(seconds: 8)),
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(280, 0, 24, 20),
        elevation: 0,
        backgroundColor: Colors.transparent,
        padding: EdgeInsets.zero,
        content: ValueListenableBuilder<ApplicationWorkspacePresentation>(
          valueListenable: _presentation,
          builder: (context, presentation, _) => ThemeSpecScope(
            spec: presentation.spec,
            child: StandardVisualScope(
              settings: presentation.standardSettings,
              child: Theme(
                data: presentation.spec.materialTheme(),
                child: AppSurface(
                  role: AppSurfaceRole.popup,
                  tone: toast.error
                      ? AppSurfaceTone.danger
                      : AppSurfaceTone.success,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  semanticLabel: toast.error
                      ? 'Operation error'
                      : 'Operation status',
                  child: Row(
                    children: <Widget>[
                      Icon(
                        toast.error
                            ? Icons.error_outline
                            : Icons.check_circle_outline,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          toast.message,
                          style: presentation.spec.typography.body.copyWith(
                            color: presentation.spec.palette.text,
                          ),
                        ),
                      ),
                      if (toast.actionLabel != null &&
                          toast.onAction != null) ...<Widget>[
                        const SizedBox(width: 12),
                        AppButton.label(
                          toast.actionLabel!,
                          minimumSize: const Size(72, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          onPressed: toast.onAction,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    unawaited(
      feature.closed.then((_) {
        if (!mounted || presentation != _toastPresentation) return;
        _activeToast = null;
      }),
    );
  }
}

class _ToastRequest {
  const _ToastRequest({
    required this.message,
    required this.error,
    required this.actionLabel,
    required this.onAction,
    required this.duration,
  });

  final String message;
  final bool error;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration? duration;
}

class _PersonalDataRestartOverlay extends StatelessWidget {
  const _PersonalDataRestartOverlay({
    required this.closePending,
    required this.closeIssued,
    required this.error,
    required this.onRetryClose,
  });

  final bool closePending;
  final bool closeIssued;
  final String? error;
  final Future<void> Function() onRetryClose;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xD9000000),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: AppSurface(
          role: AppSurfaceRole.modal,
          semanticLabel: 'Personal data moved; restart required',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const SectionHeader(title: 'Restart Black Spirit Life'),
              const SizedBox(height: 12),
              const Text(
                'Your personal data is safely stored in the new folder. Black Spirit Life must restart before anything else can be changed.',
              ),
              if (error case final message?) ...<Widget>[
                const SizedBox(height: 10),
                Text('The window did not close: $message'),
              ],
              const SizedBox(height: 18),
              Align(
                alignment: Alignment.centerRight,
                child: AppButton.label(
                  closeIssued
                      ? 'Closing...'
                      : closePending
                      ? 'Retrying...'
                      : 'Retry close',
                  key: const ValueKey<String>(
                    'personal-data-restart-retry-close',
                  ),
                  role: AppButtonRole.primary,
                  onPressed: null,
                  onPressedAsync: closePending || closeIssued
                      ? null
                      : onRetryClose,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ApplicationTitleStrip extends StatelessWidget {
  const _ApplicationTitleStrip({
    required this.onFind,
    required this.onFailstacks,
    required this.onTool,
    required this.presentation,
    required this.controller,
    required this.plannerMaximum,
    required this.onOpenPlannerSize,
    required this.opportunitiesMaximum,
    required this.opportunitiesController,
    required this.updateController,
    required this.windowHost,
    required this.beforeClose,
    required this.onCloseError,
    required this.activeWorkspace,
    required this.onWorkspaceChanged,
    required this.returnDestination,
    required this.onReturn,
    required this.personalDataPath,
    required this.onOpenActivityDataFolder,
  });

  final ValueListenable<ApplicationWorkspacePresentation> presentation;
  final PlannerApplicationController controller;
  final ValueListenable<double> plannerMaximum;
  final ValueListenable<double> opportunitiesMaximum;
  final OpportunitiesController? opportunitiesController;
  final BetaUpdateController updateController;
  final VoidCallback onOpenPlannerSize;
  final WindowHostService windowHost;
  final Future<void> Function() beforeClose;
  final ValueChanged<Object> onCloseError;
  final _TopWorkspaceDestination activeWorkspace;
  final ValueChanged<_TopWorkspaceDestination> onWorkspaceChanged;
  final _WorkspaceReturn? returnDestination;
  final VoidCallback onReturn;
  final VoidCallback onFind;
  final VoidCallback onFailstacks;
  final ValueChanged<ShellDestination> onTool;
  final String personalDataPath;
  final VoidCallback onOpenActivityDataFolder;

  @override
  Widget build(
    BuildContext context,
  ) => ValueListenableBuilder<ApplicationWorkspacePresentation>(
    valueListenable: presentation,
    builder: (context, presentation, _) {
      final spec = presentation.spec;
      final workspaceAction =
          !studioTrial && activeWorkspace == _TopWorkspaceDestination.planner
          ? ValueListenableBuilder<ModeState>(
              valueListenable: controller.active.state,
              child: PlannerSizeTitleAction(
                key: ValueKey(
                  'planner-size-title-${controller.active.mode.key}',
                ),
                controller: controller,
                maximum: plannerMaximum,
                onOpen: onOpenPlannerSize,
              ),
              builder: (context, state, child) =>
                  state.view == 'plan' ? child! : const SizedBox.shrink(),
            )
          : activeWorkspace == _TopWorkspaceDestination.opportunities &&
                opportunitiesController != null
          ? OpportunitiesSizeTitleAction(
              controller: opportunitiesController!,
              maximum: opportunitiesMaximum,
            )
          : activeWorkspace == _TopWorkspaceDestination.gathering ||
                activeWorkspace == _TopWorkspaceDestination.fishMap
          ? _ActivityDataFolderTitleAction(
              personalDataPath: personalDataPath,
              onPressed: onOpenActivityDataFolder,
            )
          : null;
      return ThemeSpecScope(
        spec: spec,
        child: StandardVisualScope(
          settings: presentation.standardSettings,
          child: Theme(
            data: spec.materialTheme(),
            child: AppTitleBar(
              windowHost: windowHost,
              beforeClose: beforeClose,
              onCloseError: onCloseError,
              workspaceNavigation: ValueListenableBuilder<bool>(
                valueListenable: updateController.indicatorVisible,
                builder: (context, visible, _) => _WorkspaceNavigation(
                  updateVisible: visible,
                  active: activeWorkspace,
                  onChanged: onWorkspaceChanged,
                  returnDestination: returnDestination,
                  onReturn: onReturn,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (activeWorkspace == _TopWorkspaceDestination.resourceMap ||
                      activeWorkspace == _TopWorkspaceDestination.gathering)
                    ModeMarketRegionSelector(controller.active),
                  if (activeWorkspace == _TopWorkspaceDestination.planner)
                    ValueListenableBuilder<ModeState>(
                      valueListenable: controller.active.state,
                      child: ModeMarketRegionSelector(controller.active),
                      builder: (_, state, child) => state.view == 'inventory'
                          ? child!
                          : const SizedBox.shrink(),
                    ),
                  ?workspaceAction,
                  if (studioTrial)
                    ValueListenableBuilder<ModeState>(
                      valueListenable: controller.active.state,
                      builder: (context, mode, _) => _TitleTools(
                        controller: controller,
                        plannerMaximum: plannerMaximum,
                        onOpenPlannerSize: onOpenPlannerSize,
                        view:
                            activeWorkspace == _TopWorkspaceDestination.planner
                            ? mode.view
                            : '',
                        onFind: onFind,
                        onFailstacks: onFailstacks,
                        onTool: onTool,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _ActivityDataFolderTitleAction extends StatelessWidget {
  const _ActivityDataFolderTitleAction({
    required this.personalDataPath,
    required this.onPressed,
  });

  final String personalDataPath;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final visual = AppTitleBarVisualScope.maybeOf(context);
    final spec = ThemeSpecScope.maybeOf(context) ?? StandardSpec.theme;
    final label =
        'Save folder for Gathering sessions and Fishing hauls. '
        'Current folder: $personalDataPath. Open Craft Planner > Data.';
    final foreground = visual?.foreground ?? spec.palette.text;
    final hover =
        visual?.captionHoverSurface ?? spec.palette.primary.withAlpha(38);
    final pressed =
        visual?.captionPressedSurface ?? spec.palette.primary.withAlpha(64);

    return AppTooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        key: ApplicationWorkspace.activityDataFolderShortcutKey,
        button: true,
        label: label,
        child: QuietIconButton(
          onPressed: onPressed,
          style: ButtonStyle(
            fixedSize: const WidgetStatePropertyAll(Size(40, 40)),
            minimumSize: const WidgetStatePropertyAll(Size.zero),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
            foregroundColor: WidgetStatePropertyAll(foreground),
            overlayColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.pressed)) return pressed;
              if (states.contains(WidgetState.hovered) ||
                  states.contains(WidgetState.focused)) {
                return hover;
              }
              return Colors.transparent;
            }),
          ),
          icon: const Icon(Icons.folder_open_rounded, size: 20),
        ),
      ),
    );
  }
}

class _WorkspaceNavigation extends StatelessWidget {
  const _WorkspaceNavigation({
    required this.updateVisible,
    required this.active,
    required this.onChanged,
    required this.returnDestination,
    required this.onReturn,
  });

  final bool updateVisible;

  static const plannerKey = ValueKey<String>('top-workspace-tab-planner');
  static const resourceMapKey = ValueKey<String>(
    'top-workspace-tab-resource-map',
  );
  static const gatheringKey = ValueKey<String>('top-workspace-tab-gathering');
  static const fishMapKey = ValueKey<String>('top-workspace-tab-fish-map');

  final _TopWorkspaceDestination active;
  final ValueChanged<_TopWorkspaceDestination> onChanged;
  final _WorkspaceReturn? returnDestination;
  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) {
    return AppTitleTabStrip(
      showAllLabels: studioTrial || active != _TopWorkspaceDestination.planner,
      returnLabel: returnDestination?.search != null
          ? 'Back to Search'
          : switch (returnDestination?.tab) {
              _TopWorkspaceDestination.planner => 'Back to Planner',
              _TopWorkspaceDestination.opportunities => 'Back to Exchanges',
              _TopWorkspaceDestination.resourceMap => 'Back to Resource Map',
              _TopWorkspaceDestination.gathering => 'Back to Gathering',
              _TopWorkspaceDestination.fishMap => 'Back to Fish Map',
              _TopWorkspaceDestination.market => 'Back to Market',
              null => null,
            },
      onReturn: returnDestination == null ? null : onReturn,
      tabs: <AppTitleTab>[
        AppTitleTab(
          tabKey: plannerKey,
          artworkAssetPath:
              'packages/bdo_map_core/assets/images/node_icons/14.png',
          inactiveArtworkAssetPath: active == _TopWorkspaceDestination.market
              ? null
              : 'packages/bdo_map_core/assets/images/node_icons/gray/14.png',
          label: updateVisible && active != _TopWorkspaceDestination.planner
              ? 'Craft Planner · Update'
              : 'Craft Planner',
          selected: active == _TopWorkspaceDestination.planner,
          onPressed: () => onChanged(_TopWorkspaceDestination.planner),
        ),
        AppTitleTab(
          tabKey: const ValueKey<String>("top-workspace-tab-market"),
          artwork: AvailabilityGameIcon(
            artwork: AvailabilityArtwork.stock,
            size: 26,
            color: active == _TopWorkspaceDestination.market
                ? context.visualTheme.palette.primaryBright
                : context.visualTheme.palette.textMuted,
          ),
          label: "Market",
          selected: active == _TopWorkspaceDestination.market,
          onPressed: () => onChanged(_TopWorkspaceDestination.market),
        ),
        AppTitleTab(
          tabKey: resourceMapKey,
          artworkAssetPath:
              'packages/bdo_map_core/assets/images/node_icons/0.png',
          inactiveArtworkAssetPath: active == _TopWorkspaceDestination.market
              ? null
              : 'packages/bdo_map_core/assets/images/node_icons/gray/0.png',
          artworkScale: 1.16,
          label: 'Resource Map',
          selected: active == _TopWorkspaceDestination.resourceMap,
          onPressed: () => onChanged(_TopWorkspaceDestination.resourceMap),
        ),
        AppTitleTab(
          tabKey: gatheringKey,
          artworkAssetPath:
              'packages/bdo_map_core/assets/images/node_icons/6.png',
          inactiveArtworkAssetPath: active == _TopWorkspaceDestination.market
              ? null
              : 'packages/bdo_map_core/assets/images/node_icons/gray/6.png',
          label: 'Gathering',
          selected: active == _TopWorkspaceDestination.gathering,
          onPressed: () => onChanged(_TopWorkspaceDestination.gathering),
        ),
        AppTitleTab(
          tabKey: fishMapKey,
          artworkAssetPath:
              'packages/bdo_fishing_core/assets/fish_companion/static/fishystuff.png',
          label: 'Fish Map',
          selected: active == _TopWorkspaceDestination.fishMap,
          onPressed: () => onChanged(_TopWorkspaceDestination.fishMap),
        ),
        if (!previewMarketExchange)
          AppTitleTab(
            tabKey: const ValueKey<String>('top-workspace-tab-opportunities'),
            artworkAssetPath: 'assets/opportunities/items/66771.webp',
            label: previewRewards ? 'Rewards' : 'Exchanges',
            selected: active == _TopWorkspaceDestination.opportunities,
            onPressed: () => onChanged(_TopWorkspaceDestination.opportunities),
          ),
      ],
    );
  }
}

class _ModeWorkspace extends StatefulWidget {
  const _ModeWorkspace({
    required this.onLeaveTool,
    required this.onFailstacks,
    required this.trialMarket,
    required this.appController,
    required this.modeController,
    required this.plannerMaximum,
    required this.catalogRepository,
    required this.plannerActions,
    required this.inventoryActions,
    required this.editorActions,
    required this.inventorySessions,
    required this.editorSessions,
    required this.dataSession,
    required this.personalDataPath,
    required this.onMovePersonalData,
    required this.onTestUpdate,
    required this.updateController,
    required this.onUpdateNow,
    required this.fileDialogs,
    required this.iconStore,
    required this.iconBridge,
    super.key,
  });

  final PlannerApplicationController appController;
  final SharedMarketRepository trialMarket;
  final VoidCallback onFailstacks;
  final VoidCallback onLeaveTool;
  final ModeFeatureController modeController;
  final ValueNotifier<double> plannerMaximum;
  final CatalogRepository catalogRepository;
  final PlannerExternalActions plannerActions;
  final InventoryExternalActions inventoryActions;
  final EditorExternalActions editorActions;
  final InventorySessionController inventorySessions;
  final RecipeEditorSessionController editorSessions;
  final DataSessionController dataSession;
  final String personalDataPath;
  final Future<void> Function(String destinationPath)? onMovePersonalData;
  final VoidCallback? onTestUpdate;
  final BetaUpdateController updateController;
  final Future<void> Function() onUpdateNow;
  final NativeFileDialogService fileDialogs;
  final CustomIconStore iconStore;
  final PortableCustomIconBridge iconBridge;

  @override
  State<_ModeWorkspace> createState() => _ModeWorkspaceState();
}

typedef _RecipeBookPlace = ({
  String search,
  bool byIngredient,
  bool favorites,
  RecipeBookMarketSort sort,
  ProcessingRecipeGroup group,
  RecipeBookDensity density,
  double offset,
});

class _ModeWorkspaceState extends State<_ModeWorkspace> {
  final GlobalKey _dialogContextKey = GlobalKey();
  late ShellDestination _destination;
  late AppearanceSettings _appearance;
  late bool _showAdvancedDestinations;
  final Set<ShellDestination> _visited = <ShellDestination>{};
  final Map<ShellDestination, Widget> _featureWidgets =
      <ShellDestination, Widget>{};
  RecipeBookController? _recipeBook;
  final _bookPlaces = <RecipeBookCallingContext, _RecipeBookPlace>{};
  String? _linkedRecipeQuery;

  BuildContext? get dialogContext => _dialogContextKey.currentContext;

  @override
  void initState() {
    super.initState();
    final state = widget.modeController.state.value;
    _showAdvancedDestinations = widget.appController.deleteToolsEnabled.value;
    _destination = _destinationFor(
      state.view,
      widget.modeController.mode,
      showAdvanced: _showAdvancedDestinations,
    );
    _appearance = state.appearance;
    _visited.add(_destination);
    widget.modeController.state.addListener(_modeStateChanged);
    widget.appController.deleteToolsEnabled.addListener(
      _advancedDestinationVisibilityChanged,
    );
  }

  void _modeStateChanged() {
    final state = widget.modeController.state.value;
    final destination = _destinationFor(
      state.view,
      widget.modeController.mode,
      showAdvanced: _showAdvancedDestinations,
    );
    final appearance = state.appearance;
    if (destination == _destination && identical(appearance, _appearance)) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _destination = destination;
      _appearance = appearance;
      _visited.add(destination);
    });
  }

  void _advancedDestinationVisibilityChanged() {
    final showAdvanced = widget.appController.deleteToolsEnabled.value;
    if (showAdvanced == _showAdvancedDestinations) return;
    final hiddenDestination = !showAdvanced && _destination.isAdvanced;
    if (mounted) {
      setState(() {
        _showAdvancedDestinations = showAdvanced;
        if (hiddenDestination) {
          _destination = ShellDestination.planner;
          _visited.add(_destination);
        }
      });
    } else {
      _showAdvancedDestinations = showAdvanced;
    }
    if (hiddenDestination) {
      widget.modeController.navigate('plan');
    }
  }

  @override
  void didUpdateWidget(_ModeWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.modeController, widget.modeController) ||
        !identical(oldWidget.plannerActions, widget.plannerActions) ||
        !identical(oldWidget.inventoryActions, widget.inventoryActions) ||
        !identical(oldWidget.editorActions, widget.editorActions) ||
        !identical(oldWidget.inventorySessions, widget.inventorySessions) ||
        !identical(oldWidget.editorSessions, widget.editorSessions) ||
        !identical(oldWidget.dataSession, widget.dataSession) ||
        oldWidget.onTestUpdate != widget.onTestUpdate ||
        !identical(oldWidget.fileDialogs, widget.fileDialogs) ||
        !identical(oldWidget.iconStore, widget.iconStore) ||
        !identical(oldWidget.iconBridge, widget.iconBridge)) {
      _featureWidgets.clear();
    }
    if (!identical(oldWidget.appController, widget.appController)) {
      oldWidget.appController.deleteToolsEnabled.removeListener(
        _advancedDestinationVisibilityChanged,
      );
      _showAdvancedDestinations = widget.appController.deleteToolsEnabled.value;
      widget.appController.deleteToolsEnabled.addListener(
        _advancedDestinationVisibilityChanged,
      );
    }
  }

  @override
  void dispose() {
    widget.modeController.state.removeListener(_modeStateChanged);
    widget.appController.deleteToolsEnabled.removeListener(
      _advancedDestinationVisibilityChanged,
    );
    _recipeBook?.dispose();
    super.dispose();
  }

  void openRecipeBook(
    RecipeBookRequest request, {
    String? initialSearch,
    String? preview,
  }) {
    if (request.controller != widget.modeController) return;
    AppOverlayCoordinatorScope.maybeOf(context)?.dismissTop();
    if (_recipeBook case final current?) {
      _rememberBookPlace(current);
      current.dispose();
    }
    final place = initialSearch == null ? _bookPlaces[request.context] : null;
    _linkedRecipeQuery = initialSearch;
    setState(() {
      final book = _recipeBook = RecipeBookController(
        modeController: widget.modeController,
        catalogRepository: widget.catalogRepository,
        callingContext: request.context,
        allowedTargets: request.allowedTargets,
        initialSearch: initialSearch ?? place?.search ?? '',
        checkPrices: widget.plannerActions.checkPrices,
      );
      if (place != null) {
        book
          ..setGroup(place.group)
          ..setDensity(place.density)
          ..setMarketSort(place.sort);
        if (place.byIngredient == book.searchByIngredient &&
            place.favorites == book.favoritesOnly) {
          book.recordScrollOffset(place.offset);
        }
      }
      if (preview != null) {
        book.openPreview(preview, mode: request.controller.mode);
      }
    });
  }

  void _rememberBookPlace(RecipeBookController book) {
    // A one-off link from Search must not replace an earlier browsing session.
    if (_linkedRecipeQuery == book.search &&
        _bookPlaces.containsKey(book.callingContext)) {
      return;
    }
    _bookPlaces[book.callingContext] = (
      search: book.search,
      byIngredient: book.searchByIngredient,
      favorites: book.favoritesOnly,
      sort: book.marketSort,
      group: book.group,
      density: book.density,
      // Price checks are explicit. Their temporary filters are unavailable
      // until the next check, so a filtered list position would be misleading.
      offset: book.outOfStockOnly || book.profitableOnly
          ? 0.0
          : book.scrollOffset,
    );
  }

  void closeRecipeBook() {
    final controller = _recipeBook;
    if (controller == null) return;
    _rememberBookPlace(controller);
    _recipeBook = null;
    controller.dispose();
    if (mounted) setState(() {});
  }

  void _selectDestination(ShellDestination destination) {
    AppOverlayCoordinatorScope.maybeOf(context)?.dismissTop();
    closeRecipeBook();
    if (previewMarketExchange &&
        (destination == ShellDestination.treasure ||
            _destination == ShellDestination.treasure)) {
      if (studioTrial &&
          destination == ShellDestination.treasure &&
          (_destination == ShellDestination.data ||
              _destination == ShellDestination.appearance)) {
        widget.modeController.navigate('plan');
      }
      setState(() {
        _destination = destination;
        _visited.add(destination);
      });
      if (destination == ShellDestination.treasure) return;
    }
    widget.modeController.navigate(_viewFor(destination));
  }

  @override
  Widget build(BuildContext context) {
    final spec = RetainedThemeRegistry.resolve(
      backgroundId: _appearance.background,
    );
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shell = ValueListenableBuilder<bool>(
      valueListenable: widget.updateController.indicatorVisible,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          for (final destination in ShellDestination.values)
            if (_visited.contains(destination) &&
                destination.isVisibleFor(
                  widget.modeController.mode,
                  showAdvanced: _showAdvancedDestinations,
                ))
              RetainedWorkspaceViewport(
                key: ValueKey<ShellDestination>(destination),
                offstage: destination != _destination,
                child: TickerMode(
                  enabled: destination == _destination,
                  child: KeyedSubtree(
                    key: ValueKey<String>(
                      '${widget.modeController.mode.key}:${destination.name}',
                    ),
                    child: _featureFor(destination),
                  ),
                ),
              ),
        ],
      ),
      builder: (context, visible, content) => WorkspaceShell(
        instrument: visible
            ? BetaUpdateIndicator(
                controller: widget.updateController,
                onUpdateNow: widget.onUpdateNow,
              )
            : null,
        mode: widget.modeController.mode,
        destination: _destination,
        showAdvancedDestinations: _showAdvancedDestinations,
        transition: _transitionFor(_appearance),
        transitionSpeed: _transitionSpeedFor(_appearance),
        reduceMotion: reducedMotion || (spec.isWater && _recipeBook != null),
        onModeChanged: (mode) {
          AppOverlayCoordinatorScope.maybeOf(context)?.dismissTop();
          widget.appController.switchMode(mode);
        },
        onDestinationChanged: (destination) {
          if (studioTrial) widget.onLeaveTool();
          _selectDestination(destination);
        },
        child: content!,
      ),
    );
    // Avalonia's Recipe Book is a client-area modal: it dims and spans both
    // the shell rail and the active workspace. Keep it above WorkspaceShell
    // rather than constraining it to the shell's content pane.
    final workspace = CustomIconStoreScope(
      store: widget.iconStore,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          shell,
          if (_recipeBook case final book?)
            Positioned.fill(
              child: RecipeBookModal(
                controller: book,
                externalActions: widget.plannerActions,
                onClose: closeRecipeBook,
                onActivated: (_) => closeRecipeBook(),
              ),
            ),
        ],
      ),
    );
    final effects = ButtonEffectVisualSettings(
      effect: _appearance.buttonEffect,
      intensity: _appearance.buttonEffectIntensity,
      speed: _appearance.buttonEffectSpeed,
      blur: _appearance.buttonEffectBlur,
      activeOnly: _appearance.buttonEffectActiveOnly,
      hue: _appearance.buttonEffectHue,
      rainbow: _appearance.buttonEffectRainbow,
      neon: _appearance.buttonEffectNeon,
    );
    final themedWorkspace = ButtonEffectHost(
      settings: effects,
      reduceMotion: reducedMotion,
      child: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: workspace,
      ),
    );
    final ledgerFold = _ledgerFoldFor(_destination);
    // Keep the live workspace in a stable sibling slot while the visual
    // backdrop changes. Swapping a StandardBackdrop wrapper for a
    // LedgerBackdrop wrapper used to unmount every feature and lose transient
    // state (notably Appearance's open Themes section and scroll offsets).
    final backdrop = Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Positioned.fill(
          child: switch (spec.family) {
            RetainedVisualFamily.illuminatedLedger => LedgerBackdrop(
              showCenterFold: ledgerFold.show,
              showMarginalia: false,
              centerFoldX: ledgerFold.x,
              centerFoldRatio: ledgerFold.ratio,
              centerFoldWidth: ledgerFold.width,
            ),
            RetainedVisualFamily.sakuraNightGarden =>
              const SakuraNightGardenBackdrop(),
            RetainedVisualFamily.water => WaterScene(
              spec,
              active: _recipeBook == null,
            ),
            RetainedVisualFamily.standard => appearanceSceneBackdrop(
              _appearance,
              reducedMotion: reducedMotion,
            ),
          },
        ),
        Positioned.fill(child: themedWorkspace),
      ],
    );
    return ThemeSpecScope(
      spec: spec,
      child: StandardVisualScope(
        settings: StandardVisualSettings(
          backgroundId: _appearance.background,
          accentHue: _appearance.accentHue,
          rainbow: _appearance.rainbow,
          neon: _appearance.neon,
        ),
        child: Theme(
          data: spec.materialTheme(),
          child: Builder(
            key: _dialogContextKey,
            builder: (context) => SakuraMotionHost(
              active: spec.isSakuraNightGarden && _recipeBook == null,
              settings: widget.appController.sakuraMotion,
              child: studioTrial
                  ? ThemeReveal(
                      active: _destination == ShellDestination.appearance &&
                          _appearance.tabFade &&
                          _appearance.tabTransition != 'off' &&
                          _recipeBook == null,
                      child: backdrop,
                    )
                  : backdrop,
            ),
          ),
        ),
      ),
    );
  }

  Widget _featureFor(ShellDestination destination) => _featureWidgets
      .putIfAbsent(destination, () => _buildFeature(destination));

  Widget _buildFeature(ShellDestination destination) => switch (destination) {
    ShellDestination.planner => PlannerContentViewport(
      scale: widget.appController.plannerContentScale,
      controller: widget.modeController,
      onMaximumChanged: (maximum) {
        if (mounted) widget.plannerMaximum.value = maximum;
      },
      child: PlannerView(
        controller: widget.modeController,
        externalActions: widget.plannerActions,
      ),
    ),
    ShellDestination.bonusRecipes => BonusView(
      controller: widget.modeController,
      externalActions: widget.plannerActions,
    ),
    ShellDestination.treasure => MarketWorkspace(
      app: widget.appController,
      catalog: widget.catalogRepository,
      market: widget.trialMarket,
      itemActions: widget.plannerActions,
      active: true,
      treasureOnly: true,
    ),
    ShellDestination.inventory => InventoryView(
      controller: widget.modeController,
      externalActions: widget.inventoryActions,
      sessionController: widget.inventorySessions,
    ),
    ShellDestination.recipeEditor => RecipeEditorView(
      controller: widget.modeController,
      externalActions: widget.editorActions,
      fileDialogs: widget.fileDialogs,
      iconStore: widget.iconStore,
      sessionController: widget.editorSessions,
    ),
    ShellDestination.appearance => AppearanceView(
      controller: widget.appController,
      modeController: widget.modeController,
    ),
    ShellDestination.data => DataView(
      controller: widget.appController,
      onFailstacks: studioTrial ? widget.onFailstacks : null,
      sessionController: widget.dataSession,
      fileDialogs: widget.fileDialogs,
      iconBridge: widget.iconBridge,
      onTestUpdate: widget.onTestUpdate,
      onTestSetup: BetaSetupPreview.enabled
          ? () => BetaSetupPreview.open(
              context,
              widget.appController.documentSnapshot,
            )
          : null,
      personalDataPath: widget.personalDataPath,
      onMovePersonalData: widget.onMovePersonalData,
    ),
    ShellDestination.about => const AboutView(),
  };
}

ShellDestination _destinationFor(
  String view,
  CraftMode mode, {
  required bool showAdvanced,
}) {
  final destination = switch (view) {
    'bonus' => ShellDestination.bonusRecipes,
    'inventory' => ShellDestination.inventory,
    'editor' => ShellDestination.recipeEditor,
    'appearance' => ShellDestination.appearance,
    'data' => ShellDestination.data,
    'about' => ShellDestination.about,
    _ => ShellDestination.planner,
  };
  return destination.isVisibleFor(mode, showAdvanced: showAdvanced)
      ? destination
      : ShellDestination.planner;
}

String _viewFor(ShellDestination destination) => switch (destination) {
  ShellDestination.planner => 'plan',
  ShellDestination.bonusRecipes => 'bonus',
  ShellDestination.treasure => throw StateError('Preview only'),
  ShellDestination.inventory => 'inventory',
  ShellDestination.recipeEditor => 'editor',
  ShellDestination.appearance => 'appearance',
  ShellDestination.data => 'data',
  ShellDestination.about => 'about',
};

ShellContentTransition _transitionFor(AppearanceSettings appearance) {
  if (!appearance.tabFade) return ShellContentTransition.off;
  return switch (appearance.tabTransition) {
    'fade' => ShellContentTransition.fade,
    'lift' => ShellContentTransition.lift,
    'off' => ShellContentTransition.off,
    _ => ShellContentTransition.slide,
  };
}

ShellContentTransitionSpeed _transitionSpeedFor(
  AppearanceSettings appearance,
) => switch (appearance.tabTransitionSpeed) {
  'slow' => ShellContentTransitionSpeed.slow,
  'fast' => ShellContentTransitionSpeed.fast,
  _ => ShellContentTransitionSpeed.normal,
};

({bool show, double? x, double ratio, double width}) _ledgerFoldFor(
  ShellDestination destination,
) => switch (destination) {
  // These are the view-specific live Avalonia Ledger coordinates. Ratio folds
  // follow responsive two-column gutters; fixed folds follow fixed-width
  // editor/inventory/data rails.
  ShellDestination.planner || ShellDestination.bonusRecipes => (
    show: true,
    x: null,
    ratio: .575,
    // Flutter's fold shader has a broader visible shoulder than Avalonia's
    // retained painter. An 18 px footprint produces the same compact seam
    // while preserving the responsive .575 page split.
    width: 18,
  ),
  ShellDestination.inventory => (show: true, x: 548, ratio: 0, width: 30),
  ShellDestination.recipeEditor => (show: true, x: 620, ratio: 0, width: 30),
  ShellDestination.appearance => (show: true, x: null, ratio: .659, width: 18),
  ShellDestination.data => (show: true, x: 649, ratio: 0, width: 24),
  ShellDestination.treasure ||
  ShellDestination.about => (show: false, x: null, ratio: 0, width: 0),
};
