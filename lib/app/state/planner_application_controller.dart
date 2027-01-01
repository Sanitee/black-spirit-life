import 'dart:async';

import 'package:bdo_map_core/bdo_map_core.dart'
    show
        BdoGatherChecklist,
        BdoNodeNetworkPreferences,
        BdoRecipeWorkerPreferences,
        ResourceMapUiOpacity,
        ResourceMapInterfaceStyle;
import 'package:flutter/foundation.dart';

import '../../data/catalog/catalog_repository.dart';
import '../../domain/catalog/temporarily_archived_items.dart';
import '../../domain/formatting/planner_formatters.dart';
import '../../domain/models/catalog_models.dart';
import '../../domain/models/craft_mode.dart';
import '../../domain/planner/afk_weight_calculator.dart';
import '../../domain/planner/ingredient_quality.dart';
import '../../domain/planner/item_acquisition_resolution.dart' as acquisition;
import '../../domain/planner/planner_models.dart' as planning;
import '../../domain/planner/recipe_route_economics.dart';
import '../../domain/planner/reviewed_acquisition_choices.dart';
import '../../domain/planner/source_resolution.dart';
import '../../domain/state/actual_batch_output.dart';
import '../../domain/state/craft_completion.dart';
import '../../domain/state/inventory_storage.dart';
import '../../domain/state/planner_content_scale.dart';
import '../../domain/state/planner_state.dart';
import '../../domain/state/recipe_search_recents.dart';
import '../../domain/state/reopened_crafts.dart';
import '../../domain/state/sakura_motion_settings.dart';
import '../../domain/state/state_copy.dart';
import '../../domain/state/user_source_notes.dart';
import '../../domain/state/water_motion_settings.dart';
import '../first_run_setup.dart';
import '../planning/planner_assembly.dart';
import 'mode_content_listenable.dart';

typedef SavePlannerState = Future<PlannerState> Function(PlannerState state);

// Imperial and both Resource Map editors use the same total family CP.
const shareContributionPoints =
    bool.fromEnvironment('BSL_WELCOME_TRIAL') ||
    bool.fromEnvironment('BSL_IMPERIAL_PREVIEW', defaultValue: true);

const _resourceMapExtensionKey = 'resourceMap';
const _resourceMapFavoriteIdsKey = 'favoriteResourceIds';
const _resourceMapNodeNetworkKey = 'nodeNetwork';
const _resourceMapGatherChecklistKey = 'gatherChecklist';
const _resourceMapInterfaceStyleKey = 'interfaceStyle';
const _resourceMapUiOpacityKey = 'uiOpacity';

enum _BatchFit { coveredByInventory, fits, overLimit }

/// Coordinates mode-local controllers and serialized persistence. Each feature
/// listens only to the notifier it owns, so a quantity edit does not rebuild
/// the title bar, sidebar, other modes, or unrelated overlays.
final class PlannerApplicationController {
  PlannerApplicationController({
    required this.catalog,
    required PlannerState initialState,
    required this.saveState,
    this.saveDebounce = const Duration(milliseconds: 240),
    this.assembly = const PlannerAssembly(),
  }) : _document = migrateToSharedInventory(initialState),
       activeMode = ValueNotifier(initialState.activeMode),
       deleteToolsEnabled = ValueNotifier(initialState.showDeleteTools),
       marketTax = ValueNotifier(initialState.marketTax),
       afkWeightProfile = ValueNotifier(initialState.afkWeightProfile),
       marketLoadingSpirit = ValueNotifier(initialState.marketLoadingSpirit),
       plannerContentScale = ValueNotifier(initialState.plannerContentScale),
       sakuraMotion = ValueNotifier(initialState.sakuraMotion),
       waterMotion = ValueNotifier(initialState.waterMotion),
       resourceMapFavoriteIds = ValueNotifier(
         _resourceMapFavoriteIdsFrom(initialState),
       ),
       resourceMapNodeNetworkPreferences = ValueNotifier(
         _resourceMapNodeNetworkPreferencesFrom(initialState),
       ),
       resourceMapGatherChecklist = ValueNotifier(
         _resourceMapGatherChecklistFrom(initialState),
       ),
       resourceMapInterfaceStyle = ValueNotifier(
         _resourceMapInterfaceStyleFrom(initialState),
       ),
       resourceMapUiOpacity = ValueNotifier(
         _resourceMapUiOpacityFrom(initialState),
       ) {
    modes = {
      for (final mode in CraftMode.values)
        mode: ModeFeatureController._(
          owner: this,
          mode: mode,
          initialState: _document.forMode(mode),
        ),
    };
  }

  final CatalogSnapshot catalog;
  final PlannerAssembly assembly;
  late final planning.PlannerRules plannerRules = assembly.plannerRules(
    catalog.supportingData,
    npcPurchasePrices: CatalogRepository.cached(catalog).npcPurchasePrices,
  );
  final Duration saveDebounce;
  final SavePlannerState saveState;
  final ValueNotifier<CraftMode> activeMode;
  final ValueNotifier<bool> deleteToolsEnabled;
  final ValueNotifier<MarketTax> marketTax;
  final ValueNotifier<AfkWeightProfile> afkWeightProfile;
  final ValueNotifier<MarketLoadingSpirit> marketLoadingSpirit;
  final ValueNotifier<double> plannerContentScale;
  final ValueNotifier<SakuraMotionSettings> sakuraMotion;
  final ValueNotifier<WaterMotionSettings> waterMotion;
  final ValueNotifier<Set<String>> resourceMapFavoriteIds;
  final ValueNotifier<BdoNodeNetworkPreferences>
  resourceMapNodeNetworkPreferences;
  final ValueNotifier<BdoGatherChecklist> resourceMapGatherChecklist;
  final ValueNotifier<ResourceMapInterfaceStyle> resourceMapInterfaceStyle;
  final ValueNotifier<double> resourceMapUiOpacity;
  final ValueNotifier<bool> saving = ValueNotifier(false);
  final ValueNotifier<String?> saveError = ValueNotifier(null);
  late final Map<CraftMode, ModeFeatureController> modes;

  PlannerState _document;
  ({int revision, PlannerState state})? _pendingSave;
  int _saveRevision = 0;
  Timer? _saveTimer;
  Future<void>? _saveTail;
  Future<void>? _disposeFuture;
  bool _mutationsFrozen = false;
  bool _disposed = false;

  PlannerState get documentSnapshot => _document;
  ModeFeatureController get active => modes[activeMode.value]!;
  bool get mutationsFrozen => _mutationsFrozen;

  /// Prevents planner mutations while a prepared updater is waiting for this
  /// process to close. Existing pending state can still be flushed safely.
  void freezeMutationsForRestart() {
    if (_disposed) throw StateError('The planner controller is disposed.');
    commitResourceMapUiOpacity();
    _mutationsFrozen = true;
  }

  /// Re-enables edits when update preparation or restart was rejected.
  void resumeMutationsAfterRestartFailure() {
    if (_disposed) return;
    _mutationsFrozen = false;
  }

  void switchMode(CraftMode mode) {
    if (_disposed || _mutationsFrozen || activeMode.value == mode) return;
    final controller = modes[mode]!;
    if (mode == CraftMode.processing &&
        controller.state.value.view == 'bonus') {
      controller._replaceState(
        controller.state.value.copyWith(view: 'plan'),
        persist: false,
      );
      _document = _withMode(_document, mode, controller.state.value);
    }
    _document = _document.copyWith(activeMode: mode);
    // Listeners may commit a pending display preference while closing a panel.
    // Give those reentrant document edits the newly selected mode as well.
    activeMode.value = mode;
    _scheduleSave(immediate: true);
  }

  /// Both Craft Profile and the AFK batch view edit the same utensil time.
  void setUtensilSeconds(CraftMode skill, double seconds) {
    if (skill == CraftMode.processing || !seconds.isFinite || seconds < 0) {
      return;
    }
    updateDocument((document) {
      final profile = document.afkWeightProfile;
      return document.copyWith(
        afkWeightProfile: skill == CraftMode.cooking
            ? profile.copyWith(cookingSeconds: seconds)
            : profile.copyWith(alchemySeconds: seconds),
      );
    });
  }

  void updateDocument(
    PlannerState Function(PlannerState current) update, {
    bool immediate = false,
  }) {
    if (_disposed || _mutationsFrozen) return;
    final previous = _document;
    var next = update(previous);
    for (final mode in CraftMode.values) {
      final source = next.forMode(mode);
      var capped = capCraftCreditsToInventory(source);
      final before = previous.forMode(mode);
      if (before.target != source.target || before.want != source.want) {
        capped = clearReopenedCrafts(capped);
      }
      if (!identical(source, capped)) next = _withMode(next, mode, capped);
    }
    _document = next;
    if (next.activeMode != activeMode.value) {
      activeMode.value = next.activeMode;
    }
    if (next.showDeleteTools != deleteToolsEnabled.value) {
      deleteToolsEnabled.value = next.showDeleteTools;
    }
    if (!identical(next.marketTax, marketTax.value)) {
      marketTax.value = next.marketTax;
    }
    if (!identical(next.afkWeightProfile, afkWeightProfile.value)) {
      afkWeightProfile.value = next.afkWeightProfile;
    }
    // An unrelated save must not cancel an in-progress reading-size preview.
    if (previous.plannerContentScale != next.plannerContentScale) {
      plannerContentScale.value = next.plannerContentScale;
    }
    marketLoadingSpirit.value = next.marketLoadingSpirit;
    sakuraMotion.value = next.sakuraMotion;
    waterMotion.value = next.waterMotion;
    _syncResourceMapFavoriteIds(next);
    _syncResourceMapNodeNetworkPreferences(next);
    _syncResourceMapGatherChecklist(next);
    _syncResourceMapInterfaceStyle(next);
    if (_resourceMapUiOpacityFrom(previous) !=
        _resourceMapUiOpacityFrom(next)) {
      _syncResourceMapUiOpacity(next);
    }
    final planningGlobalsChanged = !identical(
      previous.processingYields,
      next.processingYields,
    );
    for (final mode in CraftMode.values) {
      final oldMode = previous.forMode(mode);
      final newMode = next.forMode(mode);
      if (!identical(oldMode, newMode) || planningGlobalsChanged) {
        modes[mode]!._replaceState(newMode, persist: false);
      }
    }
    _scheduleSave(immediate: immediate);
  }

  /// Never invalidate plans or rebuild the workspace on a petal slider drag.
  void setSakuraMotion(SakuraMotionSettings settings) {
    if (_disposed || _mutationsFrozen) return;
    _document = _document.copyWith(sakuraMotion: settings);
    sakuraMotion.value = settings;
    _scheduleSave(immediate: false);
  }

  /// Keep water animation adjustments independent of plan calculation.
  void setWaterMotion(String id, WaterMotion motion) {
    if (_disposed || _mutationsFrozen) return;
    final settings = _document.waterMotion.withTheme(id, motion);
    _document = _document.copyWith(waterMotion: settings);
    waterMotion.value = settings;
    _scheduleSave(immediate: false);
  }

  /// Updates only the Planner's reading surface while the slider is moving.
  /// The durable document and all mode/plan notifiers remain unchanged.
  void previewPlannerContentScale(double value) {
    if (_disposed || _mutationsFrozen) return;
    plannerContentScale.value = PlannerContentScale.normalize(value);
  }

  /// Commits one completed drag, keyboard edit, or reset without recalculation.
  void commitPlannerContentScale([double? value]) {
    if (_disposed || _mutationsFrozen) return;
    final scale = PlannerContentScale.normalize(
      value ?? plannerContentScale.value,
    );
    plannerContentScale.value = scale;
    if (_document.plannerContentScale == scale) return;
    updateDocument(
      (document) => document.copyWith(plannerContentScale: scale),
      immediate: true,
    );
  }

  void cancelPlannerContentScalePreview() {
    if (_disposed) return;
    plannerContentScale.value = _document.plannerContentScale;
  }

  void setResourceMapFavoriteIds(Set<String> favoriteIds) {
    if (_disposed) return;
    final normalized = _normalizedResourceMapFavoriteIds(favoriteIds);
    if (setEquals(resourceMapFavoriteIds.value, normalized)) return;
    updateDocument((document) {
      final extensions = Map<String, Object?>.of(document.extensions);
      final currentResourceMap = extensions[_resourceMapExtensionKey];
      final resourceMap = currentResourceMap is Map
          ? <String, Object?>{
              for (final entry in currentResourceMap.entries)
                entry.key.toString(): entry.value,
            }
          : <String, Object?>{};
      if (normalized.isEmpty) {
        resourceMap.remove(_resourceMapFavoriteIdsKey);
      } else {
        resourceMap[_resourceMapFavoriteIdsKey] = normalized.toList()..sort();
      }
      if (resourceMap.isEmpty) {
        extensions.remove(_resourceMapExtensionKey);
      } else {
        extensions[_resourceMapExtensionKey] = resourceMap;
      }
      return document.copyWith(extensions: extensions);
    }, immediate: true);
  }

  void setResourceMapNodeNetworkPreferences(
    BdoNodeNetworkPreferences preferences,
  ) {
    if (shareContributionPoints) {
      final old = resourceMapNodeNetworkPreferences.value;
      final mapCp = preferences.contributionPointBudget;
      final workerCp = preferences.recipeWorkers.budget;
      // Replacing a network can also supply a default worker budget. Prefer
      // the incoming map value then, but allow a deliberate reset from Plan.
      final mapSuppliedBudget =
          mapCp != old.contributionPointBudget &&
          workerCp == BdoNodeNetworkPreferences.defaultContributionPointBudget;
      final cp = !mapSuppliedBudget && workerCp != old.recipeWorkers.budget
          ? workerCp
          : mapCp;
      preferences = _withSharedCp(preferences, cp);
    }
    if (_disposed ||
        resourceMapNodeNetworkPreferences.value.sameValuesAs(preferences)) {
      return;
    }
    updateDocument((document) {
      final extensions = Map<String, Object?>.of(document.extensions);
      final currentResourceMap = extensions[_resourceMapExtensionKey];
      final resourceMap = currentResourceMap is Map
          ? <String, Object?>{
              for (final entry in currentResourceMap.entries)
                entry.key.toString(): entry.value,
            }
          : <String, Object?>{};
      if (preferences.isDefault) {
        resourceMap.remove(_resourceMapNodeNetworkKey);
      } else {
        resourceMap[_resourceMapNodeNetworkKey] = preferences.toJson();
      }
      if (resourceMap.isEmpty) {
        extensions.remove(_resourceMapExtensionKey);
      } else {
        extensions[_resourceMapExtensionKey] = resourceMap;
      }
      return document.copyWith(extensions: extensions);
    }, immediate: true);
  }

  void setResourceMapGatherChecklist(BdoGatherChecklist checklist) {
    if (_disposed || resourceMapGatherChecklist.value == checklist) return;
    updateDocument((document) {
      final extensions = Map<String, Object?>.of(document.extensions);
      final currentResourceMap = extensions[_resourceMapExtensionKey];
      final resourceMap = currentResourceMap is Map
          ? <String, Object?>{
              for (final entry in currentResourceMap.entries)
                entry.key.toString(): entry.value,
            }
          : <String, Object?>{};
      if (checklist.isEmpty) {
        resourceMap.remove(_resourceMapGatherChecklistKey);
      } else {
        resourceMap[_resourceMapGatherChecklistKey] = checklist.toJson();
      }
      if (resourceMap.isEmpty) {
        extensions.remove(_resourceMapExtensionKey);
      } else {
        extensions[_resourceMapExtensionKey] = resourceMap;
      }
      return document.copyWith(extensions: extensions);
    }, immediate: true);
  }

  void setResourceMapInterfaceStyle(ResourceMapInterfaceStyle style) {
    if (_disposed || resourceMapInterfaceStyle.value == style) return;
    updateDocument((document) {
      final extensions = Map<String, Object?>.of(document.extensions);
      final currentResourceMap = extensions[_resourceMapExtensionKey];
      final resourceMap = currentResourceMap is Map
          ? <String, Object?>{
              for (final entry in currentResourceMap.entries)
                entry.key.toString(): entry.value,
            }
          : <String, Object?>{};
      if (style == ResourceMapInterfaceStyle.glassDock) {
        resourceMap.remove(_resourceMapInterfaceStyleKey);
      } else {
        resourceMap[_resourceMapInterfaceStyleKey] = style.id;
      }
      if (resourceMap.isEmpty) {
        extensions.remove(_resourceMapExtensionKey);
      } else {
        extensions[_resourceMapExtensionKey] = resourceMap;
      }
      return document.copyWith(extensions: extensions);
    }, immediate: true);
  }

  /// A drag updates presentation only, without rewriting the plan document.
  void previewResourceMapUiOpacity(double value) {
    if (_disposed || _mutationsFrozen) return;
    resourceMapUiOpacity.value = ResourceMapUiOpacity.normalize(value);
  }

  void commitResourceMapUiOpacity([double? value]) =>
      setResourceMapUiOpacity(value ?? resourceMapUiOpacity.value);

  void setResourceMapUiOpacity(double value) {
    if (_disposed || _mutationsFrozen) return;
    final opacity = ResourceMapUiOpacity.normalize(value);
    resourceMapUiOpacity.value = opacity;
    if (_resourceMapUiOpacityFrom(_document) == opacity) return;
    updateDocument((document) {
      final extensions = Map<String, Object?>.of(document.extensions);
      final existing = extensions[_resourceMapExtensionKey];
      final resourceMap = existing is Map
          ? <String, Object?>{
              for (final entry in existing.entries)
                entry.key.toString(): entry.value,
            }
          : <String, Object?>{};
      if (opacity == ResourceMapUiOpacity.defaultValue) {
        resourceMap.remove(_resourceMapUiOpacityKey);
      } else {
        resourceMap[_resourceMapUiOpacityKey] = opacity;
      }
      if (resourceMap.isEmpty) {
        extensions.remove(_resourceMapExtensionKey);
      } else {
        extensions[_resourceMapExtensionKey] = resourceMap;
      }
      return document.copyWith(extensions: extensions);
    });
  }

  /// Applies a document replacement only if its durable save succeeds.
  ///
  /// This is reserved for all-or-nothing operations such as portable imports.
  /// Ordinary field edits continue to use the debounced [updateDocument] path.
  Future<void> updateDocumentDurably(
    PlannerState Function(PlannerState current) update,
  ) async {
    if (_disposed) throw StateError('The planner controller is disposed.');
    if (_mutationsFrozen) {
      throw StateError('Planner edits are paused while an update restarts.');
    }
    final previous = _document;
    updateDocument(update, immediate: true);
    // Imports replace preferences even when the imported value matches the
    // stored one but a drag is still previewing a different value.
    _syncResourceMapUiOpacity(_document);
    await flush();
    final error = saveError.value;
    if (error == null) return;

    _saveTimer?.cancel();
    _saveTimer = null;
    _pendingSave = (revision: ++_saveRevision, state: previous);
    _restoreDocument(previous);
    throw StateError('The planner state could not be saved: $error');
  }

  Future<void> finishFirstRunSetup(
    FirstRunSetupAnswers answers, {
    required Iterable<FirstRunSetupGroup> groups,
    String completedForApplicationVersion = '',
  }) => updateDocumentDurably(
    (document) => completeFirstRunSetupDocument(
      document,
      answers,
      groups: groups,
      completedForApplicationVersion: completedForApplicationVersion,
    ),
  );

  /// Dismisses setup for this process only.
  ///
  /// Skip must remain available even when the profile is read-only or the disk
  /// is full. The app owns the session-only dismissal flag; no state is
  /// rewritten here.
  Future<void> skipFirstRunSetup() async {
    if (_disposed) throw StateError('The planner controller is disposed.');
  }

  void updateAllModes(
    ModeState Function(CraftMode mode, ModeState current) update, {
    bool immediate = false,
  }) {
    updateDocument(
      (document) => document.copyWith(
        alchemy: update(CraftMode.alchemy, document.alchemy),
        cooking: update(CraftMode.cooking, document.cooking),
        processing: update(CraftMode.processing, document.processing),
      ),
      immediate: immediate,
    );
  }

  Future<void> flush() async {
    if (_disposed) return;
    commitResourceMapUiOpacity();
    _saveTimer?.cancel();
    _saveTimer = null;
    _enqueuePendingSave();
    final tail = _saveTail;
    if (tail != null) await tail;
  }

  void _replaceMode(CraftMode mode, ModeState next, {bool immediate = false}) {
    if (_disposed || _mutationsFrozen) return;
    final before = _document.forMode(mode);
    if (before.target != next.target || before.want != next.want) {
      next = clearReopenedCrafts(next);
    }
    next = capCraftCreditsToInventory(next);
    _document = _withMode(_document, mode, next);
    modes[mode]!._replaceState(next, persist: false);
    _scheduleSave(immediate: immediate);
  }

  void _restoreDocument(PlannerState state) {
    _document = state;
    if (activeMode.value != state.activeMode) {
      activeMode.value = state.activeMode;
    }
    if (deleteToolsEnabled.value != state.showDeleteTools) {
      deleteToolsEnabled.value = state.showDeleteTools;
    }
    if (!identical(marketTax.value, state.marketTax)) {
      marketTax.value = state.marketTax;
    }
    if (!identical(afkWeightProfile.value, state.afkWeightProfile)) {
      afkWeightProfile.value = state.afkWeightProfile;
    }
    marketLoadingSpirit.value = state.marketLoadingSpirit;
    plannerContentScale.value = state.plannerContentScale;
    sakuraMotion.value = state.sakuraMotion;
    waterMotion.value = state.waterMotion;
    _syncResourceMapFavoriteIds(state);
    _syncResourceMapNodeNetworkPreferences(state);
    _syncResourceMapGatherChecklist(state);
    _syncResourceMapInterfaceStyle(state);
    _syncResourceMapUiOpacity(state);
    for (final mode in CraftMode.values) {
      modes[mode]!._replaceState(state.forMode(mode), persist: false);
    }
  }

  void _syncResourceMapUiOpacity(PlannerState state) {
    final opacity = _resourceMapUiOpacityFrom(state);
    if (resourceMapUiOpacity.value != opacity) {
      resourceMapUiOpacity.value = opacity;
    }
  }

  void _syncResourceMapFavoriteIds(PlannerState state) {
    final next = _resourceMapFavoriteIdsFrom(state);
    if (!setEquals(resourceMapFavoriteIds.value, next)) {
      resourceMapFavoriteIds.value = next;
    }
  }

  void _syncResourceMapNodeNetworkPreferences(PlannerState state) {
    final next = _resourceMapNodeNetworkPreferencesFrom(state);
    if (!resourceMapNodeNetworkPreferences.value.sameValuesAs(next)) {
      resourceMapNodeNetworkPreferences.value = next;
    }
  }

  void _syncResourceMapGatherChecklist(PlannerState state) {
    final next = _resourceMapGatherChecklistFrom(state);
    if (resourceMapGatherChecklist.value != next) {
      resourceMapGatherChecklist.value = next;
    }
  }

  void _syncResourceMapInterfaceStyle(PlannerState state) {
    final next = _resourceMapInterfaceStyleFrom(state);
    if (resourceMapInterfaceStyle.value != next) {
      resourceMapInterfaceStyle.value = next;
    }
  }

  void _scheduleSave({required bool immediate}) {
    _pendingSave = (revision: ++_saveRevision, state: _document);
    _saveTimer?.cancel();
    _saveTimer = null;
    if (immediate || saveDebounce == Duration.zero) {
      _enqueuePendingSave();
      return;
    }
    _saveTimer = Timer(saveDebounce, _enqueuePendingSave);
  }

  void _enqueuePendingSave() {
    if (_disposed && _pendingSave == null) return;
    final pending = _pendingSave;
    if (pending == null) return;
    _pendingSave = null;
    final previous = _saveTail ?? Future<void>.value();
    final next = previous.then((_) async {
      saving.value = true;
      try {
        final committed = await saveState(pending.state);
        saveError.value = null;
        if (identical(_document, pending.state)) _document = committed;
      } on Object catch (error) {
        saveError.value = '$error';
        if (_pendingSave == null && pending.revision == _saveRevision) {
          _pendingSave = pending;
        }
      } finally {
        saving.value = false;
      }
    });
    _saveTail = next;
    unawaited(
      next.whenComplete(() {
        if (identical(_saveTail, next)) _saveTail = null;
      }),
    );
  }

  Future<void> dispose() => _disposeFuture ??= _dispose();

  Future<void> _dispose() async {
    if (_disposed) return;
    await flush();
    _disposed = true;
    _saveTimer?.cancel();
    activeMode.dispose();
    deleteToolsEnabled.dispose();
    marketTax.dispose();
    afkWeightProfile.dispose();
    marketLoadingSpirit.dispose();
    plannerContentScale.dispose();
    sakuraMotion.dispose();
    waterMotion.dispose();
    resourceMapFavoriteIds.dispose();
    resourceMapNodeNetworkPreferences.dispose();
    resourceMapGatherChecklist.dispose();
    resourceMapInterfaceStyle.dispose();
    resourceMapUiOpacity.dispose();
    saving.dispose();
    saveError.dispose();
    for (final controller in modes.values) {
      controller.dispose();
    }
  }
}

Set<String> _resourceMapFavoriteIdsFrom(PlannerState state) {
  final resourceMap = state.extensions[_resourceMapExtensionKey];
  if (resourceMap is! Map) return const <String>{};
  final favoriteIds = resourceMap[_resourceMapFavoriteIdsKey];
  if (favoriteIds is! Iterable || favoriteIds is String) {
    return const <String>{};
  }
  return _normalizedResourceMapFavoriteIds(favoriteIds.whereType<String>());
}

BdoNodeNetworkPreferences _withSharedCp(
  BdoNodeNetworkPreferences value,
  int cp,
) {
  if (value.recipeWorkers.budget == cp && value.contributionPointBudget == cp) {
    return value;
  }
  return value.copyWith(
    contributionPointBudget: cp,
    recipeWorkers: BdoRecipeWorkerPreferences.fromJson({
      ...value.recipeWorkers.toJson(),
      'budget': cp,
    }),
  );
}

BdoNodeNetworkPreferences _resourceMapNodeNetworkPreferencesFrom(
  PlannerState state,
) {
  final resourceMap = state.extensions[_resourceMapExtensionKey];
  if (resourceMap is! Map) return BdoNodeNetworkPreferences();
  final preferences = BdoNodeNetworkPreferences.fromJson(
    resourceMap[_resourceMapNodeNetworkKey],
  );
  if (!shareContributionPoints) return preferences;
  // Older profiles kept two budgets. Prefer the map's explicit total over a
  // stale recipe plan, but retain Plan-only edits on an untouched network.
  final total = preferences.contributionPointBudget;
  return _withSharedCp(
    preferences,
    total == BdoNodeNetworkPreferences.defaultContributionPointBudget
        ? preferences.recipeWorkers.budget
        : total,
  );
}

BdoGatherChecklist _resourceMapGatherChecklistFrom(PlannerState state) {
  final resourceMap = state.extensions[_resourceMapExtensionKey];
  if (resourceMap is! Map) return BdoGatherChecklist();
  return BdoGatherChecklist.fromJson(
    resourceMap[_resourceMapGatherChecklistKey],
  );
}

double _resourceMapUiOpacityFrom(PlannerState state) {
  final resourceMap = state.extensions[_resourceMapExtensionKey];
  return ResourceMapUiOpacity.normalize(
    resourceMap is Map ? resourceMap[_resourceMapUiOpacityKey] : null,
  );
}

ResourceMapInterfaceStyle _resourceMapInterfaceStyleFrom(PlannerState state) {
  final resourceMap = state.extensions[_resourceMapExtensionKey];
  if (resourceMap is! Map) return ResourceMapInterfaceStyle.glassDock;
  return ResourceMapInterfaceStyle.fromId(
    resourceMap[_resourceMapInterfaceStyleKey],
  );
}

Set<String> _normalizedResourceMapFavoriteIds(Iterable<String> favoriteIds) =>
    Set<String>.unmodifiable(
      favoriteIds.map((id) => id.trim()).where((id) => id.isNotEmpty),
    );

final class RecipeTargetIngredientSelection {
  const RecipeTargetIngredientSelection({
    required this.ingredientName,
    required this.selectedIngredientName,
    this.grade = 'normal',
  });

  final String ingredientName;
  final String selectedIngredientName;
  final String grade;
}

typedef PlannerInputEstimate = ({
  String source,
  Map<String, ({String name, int? owned, int? quantity})> inputs,
});

final class ModeFeatureController {
  ModeFeatureController._({
    required this.owner,
    required this.mode,
    required ModeState initialState,
  }) : state = ValueNotifier(initialState),
       marketRegion = ValueNotifier(initialState.market.region),
       expandedSteps = ValueNotifier(const <String>{}),
       priceRowsVisible = ValueNotifier(false) {
    contentState = ModeContentListenable(state);
    plan = ValueNotifier(_buildPlan(initialState));
  }

  final PlannerApplicationController owner;
  final CraftMode mode;
  final ValueNotifier<ModeState> state;
  final ValueNotifier<String> marketRegion;
  late final ModeContentListenable contentState;
  late final ValueNotifier<planning.PlanResult> plan;
  final ValueNotifier<Set<String>> expandedSteps;
  // Bonus checkmarks track this session's batch only. Never write these to
  // the main queue's completion history or the player's shared inventory.
  final bonusCompleted = ValueNotifier<Set<String>>(const {});
  final ValueNotifier<bool> priceRowsVisible;
  final _inputEstimate = ValueNotifier<PlannerInputEstimate?>(null);
  // Session only. Quoted grades never overwrite the recipe's saved choices.
  List<planning.PlannerMarketBatch> _marketBatches = const [];
  List<planning.PlannerMarketBatch> get marketBatches => _marketBatches;

  void setMarketBatches(List<planning.PlannerMarketBatch> batches) {
    if (batches.isEmpty && _marketBatches.isEmpty) return;
    _marketBatches = List.unmodifiable(batches);
    _inputEstimate.value = null;
    _planProjection = _completedPlanProjection = null;
    plan.value = _buildPlan(state.value);
  }

  /// A one-batch reference for comparing the market quote with this plan.
  /// It never enters the saved profile or affects the planner's calculations.
  ValueListenable<PlannerInputEstimate?> get inputEstimate => _inputEstimate;

  void showEstimatedInputs(
    Map<String, String> inputs, {
    Map<String, int> owned = const {},
    Map<String, int> quantities = const {},
    String source = 'Imperial',
  }) {
    _inputEstimate.value = inputs.isEmpty
        ? null
        : (
            source: source,
            inputs: Map.unmodifiable({
              for (final entry in inputs.entries)
                entry.key: (
                  name: entry.value,
                  owned: owned[entry.key],
                  quantity: quantities[entry.key],
                ),
            }),
          );
  }

  Map<String, Recipe>? _recipesCache;
  Map<String, RecipeState?>? _recipeEditsSource;
  Map<String, IngredientMetadata>? _ingredientMetaSource;
  Set<String>? _hiddenItemsSource;
  Set<String>? _processingAcquisitionsSource;
  Map<String, Recipe>? _craftableNamesRecipes;
  List<String>? _craftableNamesCache;
  _PlanProjection? _planProjection;
  _PlanProjection? _bonusProjection;
  ModeState? _bonusInput;
  // When Auto would switch away from the entered stack, keep that selection
  // local to this bonus batch. Never overwrite the main Planner's preferences.
  ({
    String target,
    int amount,
    planning.PlanStepIngredient ingredient,
    String? variant,
  })?
  _bonusPin;
  _PlanProjection? _completedPlanProjection;
  _PlanProjection? _substituteProjection;
  bool _substitutePreviewIsBonus = false;
  final Map<
    (String, Ingredient, String),
    ({String name, double owned, double missing, double needed})
  >
  _substituteAmounts = {};

  /// The full recipe reference used beside a partially completed queue.
  /// Expanding a row or repainting a receipt must not assemble it again.
  planning.PlanResult get completedPlan {
    final source = state.value;
    if (source.completedSteps.isEmpty) return plan.value;
    final recipes = _recipesFor(source);
    final cached = _completedPlanProjection;
    if (cached != null &&
        cached.matches(source, recipes, ignoreCompleted: true)) {
      return cached.result;
    }
    final result = owner.assembly.engine.buildPlan(
      mode: mode,
      recipes: recipes,
      marketBatches: _marketBatches,
      state: owner.assembly.plannerState(
        source.copyWith(completedSteps: const <String>{}),
        includeReopenedCrafts: true,
      ),
      rules: owner.plannerRules,
    );
    _completedPlanProjection = _PlanProjection(source, recipes, result);
    return result;
  }

  Map<String, Recipe> get recipes => _recipesFor(state.value);

  Recipe? recipeDefinition(String name) {
    final key = _exactOrFolded(recipes, name);
    return key == null ? null : recipes[key];
  }

  Recipe? selectedRecipe(String name) {
    final recipe = recipeDefinition(name);
    if (recipe == null) return null;
    return recipe.resolveVariant(selectedRecipeVariantId(name));
  }

  Recipe? optionalProcessingRecipe(String name) {
    final folded = _fold(name);
    if (state.value.hiddenItems.any((item) => _fold(item) == folded) ||
        state.value.recipeEdits.entries.any(
          (entry) => _fold(entry.key) == folded && entry.value == null,
        )) {
      return null;
    }
    return reviewedProcessingAcquisition(
      catalog: owner.catalog,
      mode: mode,
      name: name,
    );
  }

  bool processesAcquisition(String name) =>
      selectedProcessingAcquisitions(state.value).contains(_fold(name));

  bool selectProcessingAcquisition(String name, {required bool process}) {
    final recipe = optionalProcessingRecipe(name);
    if (recipe == null) return false;
    if (processesAcquisition(name) == process) return true;
    final choices = {
      for (final selected in selectedProcessingAcquisitions(state.value))
        if (selected != _fold(recipe.name)) selected: 'process',
      if (process) _fold(recipe.name): 'process',
    };
    final extensions = Map<String, Object?>.of(state.value.extensions);
    if (choices.isEmpty) {
      extensions.remove(processingAcquisitionChoicesKey);
    } else {
      extensions[processingAcquisitionChoicesKey] = choices;
    }
    final variants = Map<String, String>.of(state.value.recipeVariantChoices)
      ..removeWhere((key, _) => _fold(key) == _fold(recipe.name));
    final progress = Map<String, AfkCraftProgress>.of(
      state.value.afkCraftProgress,
    )..removeWhere((_, value) => _fold(value.recipeName) == _fold(recipe.name));
    _commit(
      state.value.copyWith(
        extensions: extensions,
        recipeVariantChoices: variants,
        completedSteps: state.value.completedSteps.where(
          (item) => _fold(item) != _fold(recipe.name),
        ),
        afkCraftProgress: progress,
      ),
      immediate: true,
    );
    return true;
  }

  planning.RecipeRouteSelection? recipeRouteSelection(
    String name, {
    double? requestedOutput,
  }) {
    final recipe = recipeDefinition(name);
    if (recipe == null || !recipe.hasRecipeVariants) return null;
    if (requestedOutput == null) {
      final active = _foldedValue(plan.value.routeSelections, recipe.name);
      if (active != null) return active;
    }
    return resolveRecipeRoute(
      recipe: recipe,
      recipes: recipes,
      state: owner.assembly.plannerState(state.value),
      rules: owner.plannerRules,
      requestedOutput: requestedOutput,
    );
  }

  Iterable<String> recipeRouteMarketNamesForPlan(
    planning.PlanResult value,
  ) => <String>{
    for (final selection in value.routeSelections.values)
      for (final option in selection.options)
        if (!option.npcBuyable) option.ingredientName,
    // Automatic selection needs prices/stock for every supported quality,
    // including tiers not currently displayed in Need First.
    for (final step in value.steps)
      for (final ingredient in step.ingredients)
        for (final base in {ingredient.baseName, ...ingredient.options}) ...{
          base,
          if (qualityProfile(
                parentName: step.name,
                selectedName: base,
              ).family !=
              IngredientQualityFamily.none)
            for (final quality in ingredientQualityAlternatives(
              rules: owner.plannerRules,
              ingredientName: base,
            ))
              quality.name,
        },
  };

  /// Resolves one real recipe attempt with the same substitute and quality
  /// rules as the active plan. Presentation code uses this for learning labels
  /// instead of dividing a rounded multi-attempt total back down.
  /// When a plan row is supplied, keep its actual material and grade: automatic
  /// selection for one attempt can differ from selection for the full batch.
  /// These preview-only choices never change the user's saved selections.
  planning.PlanStepIngredient previewIngredientSelection({
    required String parentName,
    required Ingredient ingredient,
    planning.PlanStepIngredient? selectedIngredient,
  }) {
    var previewState = state.value;
    if (selectedIngredient != null) {
      final engine = owner.assembly.engine;
      final variantId = selectedRecipeVariantId(parentName);
      previewState = previewState.copyWith(
        substituteChoices: <String, String>{
          ...previewState.substituteChoices,
          engine.substituteChoiceKey(parentName, ingredient):
              selectedIngredient.baseName,
        },
        ingredientGrades: <String, String>{
          ...previewState.ingredientGrades,
          engine.gradeChoiceKey(parentName, ingredient.name):
              selectedIngredient.grade,
        },
        recipeVariantChoices: <String, String>{
          ...previewState.recipeVariantChoices,
          parentName: ?variantId,
        },
      );
    }
    return owner.assembly.engine.previewIngredientSelection(
      recipes: recipes,
      state: owner.assembly.plannerState(previewState),
      parentName: parentName,
      ingredient: ingredient,
      rules: owner.plannerRules,
    );
  }

  String? selectedRecipeVariantId(String name) {
    final recipe = recipeDefinition(name);
    if (recipe == null) return null;
    return recipeRouteSelection(name)?.selectedVariantId ??
        recipe.resolvedVariantId(
          _foldedValue(state.value.recipeVariantChoices, recipe.name),
        );
  }

  List<String> get craftableNames {
    final assembled = recipes;
    if (identical(_craftableNamesRecipes, assembled)) {
      return _craftableNamesCache!;
    }
    final names =
        assembled.entries
            .where(
              (entry) =>
                  entry.value.isCraftable &&
                  !isTemporarilyArchivedItem(
                    entry.key,
                    itemId: entry.value.marketId,
                  ),
            )
            .map((entry) => entry.key)
            .toList()
          ..sort(_compareNames);
    _craftableNamesRecipes = assembled;
    return _craftableNamesCache = List<String>.unmodifiable(names);
  }

  planning.ResolvedSourceInfo resolveItemSource(String name, {Recipe? recipe}) {
    final assembled = recipe == null ? recipes : const <String, Recipe>{};
    final recipeKey = recipe == null ? _exactOrFolded(assembled, name) : null;
    final resolved = resolveSourceInfo(
      name: name,
      recipe: recipe ?? (recipeKey == null ? null : assembled[recipeKey]),
      rules: owner.plannerRules,
    );
    return planning.ResolvedSourceInfo(
      sourceNote: displayableUserSourceNote(state.value, name),
      vendor: resolved.vendor,
      role: resolved.role,
      location: resolved.location,
      npcPrice: resolved.npcPrice,
    );
  }

  planning.ItemAcquisitionRule? resolveItemAcquisition(String name) =>
      acquisition.resolveItemAcquisition(name: name, rules: owner.plannerRules);

  bool get advancedEditorEnabled => owner.deleteToolsEnabled.value;

  void navigate(String view) {
    const valid = {
      'plan',
      'bonus',
      'inventory',
      'editor',
      'appearance',
      'data',
    };
    var destination = valid.contains(view) ? view : 'plan';
    if (!advancedEditorEnabled && destination == 'editor') {
      destination = 'plan';
    }
    if (mode == CraftMode.processing && destination == 'bonus') return;
    if (state.value.view == destination) return;
    _commit(state.value.copyWith(view: destination), immediate: true);
  }

  bool selectTarget(String name) {
    final match = _exactOrFolded(recipes, name);
    if (match == null ||
        !recipes[match]!.isCraftable ||
        isTemporarilyArchivedItem(match, itemId: recipes[match]!.marketId)) {
      return false;
    }
    setMarketBatches(const []);
    expandedSteps.value = const <String>{};
    _commit(
      state.value.copyWith(target: match, completedSteps: const <String>{}),
      immediate: true,
    );
    return true;
  }

  List<String> recentRecipeChoices(String scope) =>
      recipeSearchRecents(state.value, scope);

  void rememberRecipeChoice(String scope, String name) =>
      _changeRecentRecipe(scope, name, remove: false);

  void forgetRecipeChoice(String scope, String name) =>
      _changeRecentRecipe(scope, name, remove: true);

  void _changeRecentRecipe(String scope, String name, {required bool remove}) {
    if (scope != 'main' && scope != 'bonus') return;
    final next = changeRecipeSearchRecent(
      state.value,
      scope,
      name,
      remove: remove,
    );
    if (!identical(next, state.value)) _commit(next);
  }

  /// Selects a target and one of its complete recipe variants in one state
  /// commit. Used In results can therefore open a route or batch that actually
  /// contains the queried material instead of briefly targeting the saved
  /// default formula first.
  bool selectTargetVariant(
    String name, {
    String? variantId,
    bool bonus = false,
    Iterable<RecipeTargetIngredientSelection> ingredientSelections =
        const <RecipeTargetIngredientSelection>[],
  }) {
    final match = _exactOrFolded(recipes, name);
    if (match == null) return false;
    final recipe = recipes[match]!;
    if (!recipe.isCraftable ||
        isTemporarilyArchivedItem(match, itemId: recipe.marketId)) {
      return false;
    }

    RecipeVariant? selected;
    final requestedVariant = variantId?.trim();
    if (requestedVariant != null && requestedVariant.isNotEmpty) {
      selected = recipe.variantById(requestedVariant);
      if (selected == null) return false;
    }

    final choices = Map<String, String>.of(state.value.recipeVariantChoices)
      ..removeWhere((recipeName, _) => _fold(recipeName) == _fold(match));
    if (selected != null) choices[match] = selected.id;
    final effectiveRecipe = recipe.resolveVariant(selected?.id);
    final substitutes = Map<String, String>.of(state.value.substituteChoices);
    final grades = Map<String, String>.of(state.value.ingredientGrades);
    for (final requested in ingredientSelections) {
      Ingredient? ingredient;
      for (final candidate in effectiveRecipe.ingredients) {
        if (_fold(candidate.name) == _fold(requested.ingredientName)) {
          ingredient = candidate;
          break;
        }
      }
      if (ingredient == null) return false;

      final selectableNames = ingredient.options.isEmpty
          ? <String>[ingredient.name]
          : ingredient.options;
      String? selectedName;
      for (final candidate in selectableNames) {
        if (_fold(candidate) == _fold(requested.selectedIngredientName)) {
          selectedName = candidate;
          break;
        }
      }
      if (selectedName == null) return false;

      final substituteKey =
          'recipe:$match:${ingredient.substituteGroup ?? ingredient.name}';
      substitutes.removeWhere((key, _) => _fold(key) == _fold(substituteKey));
      if (ingredient.options.isNotEmpty) {
        substitutes[substituteKey] = selectedName;
      }

      final normalizedGrade = recipeHasAuthoritativeQualityVariants(match)
          ? 'normal'
          : normalizeIngredientQualityGrade(requested.grade);
      final quality = ingredientQualityProfile(
        rules: owner.plannerRules,
        parentIsProcessing:
            effectiveRecipe.type.trim().toLowerCase() == 'processing',
        ingredientName: selectedName,
      );
      if (normalizedGrade != 'normal' &&
          !quality.grades.contains(normalizedGrade)) {
        return false;
      }
      final gradeKey = 'recipe:$match:${ingredient.name}';
      grades.removeWhere((key, _) => _fold(key) == _fold(gradeKey));
      if (normalizedGrade != 'normal') {
        grades[gradeKey] = normalizedGrade;
      }
    }
    if (!bonus) {
      setMarketBatches(const []);
      expandedSteps.value = const <String>{};
    }
    _commit(
      state.value.copyWith(
        target: bonus ? state.value.target : match,
        bonusTarget: bonus ? match : state.value.bonusTarget,
        recipeVariantChoices: choices,
        substituteChoices: substitutes,
        ingredientGrades: grades,
        completedSteps: bonus ? state.value.completedSteps : const <String>{},
      ),
      immediate: true,
    );
    return true;
  }

  bool commitAmount(String text, {bool bonus = false}) {
    final value = parsePlannerNumber(text);
    if (value == null) return false;
    final amount = value.floor().clamp(1, 0x7fffffff);
    if (!bonus) expandedSteps.value = const <String>{};
    _commit(
      bonus
          ? state.value.copyWith(bonusWant: amount)
          : _withTargetAmount(state.value, amount),
      immediate: true,
    );
    return true;
  }

  ModeState _withTargetAmount(ModeState source, int amount) => source.copyWith(
    want: amount,
    completedSteps: const <String>{},
    market: source.market.copyWith(amount: amount),
  );

  // The screen, swap previews, inline edits and AFK receipts must use the
  // same selection, even when the saved recipe has disappeared.
  List<String> get bonusTargets {
    final names = switch (mode) {
      CraftMode.cooking => const [
        'Beer',
        'Grilled Bird Meat',
        'Pickled Vegetables',
      ],
      CraftMode.alchemy => const [
        'Clear Liquid Reagent',
        'Pure Powder Reagent',
        "Clown's Blood",
      ],
      CraftMode.processing => const <String>[],
    };
    final available = craftableNames;
    return [for (final name in names) ?_foldedIn(available, name)];
  }

  String resolveBonusTarget([List<String>? choices]) {
    final pool = choices ?? bonusTargets;
    final saved = state.value.bonusTarget;
    return _foldedIn(pool, saved) ??
        pool.firstOrNull ??
        _foldedIn(craftableNames, saved) ??
        '';
  }

  // All options in the same open chooser share one immutable batch.
  // Avoid copying the player's inventory and resolving the recipe per option.
  _PlanProjection _bonusBatch() {
    final saved = state.value;
    final previous = _bonusProjection;
    if (previous != null &&
        identical(saved, _bonusInput) &&
        setEquals(previous.source.completedSteps, bonusCompleted.value)) {
      return previous;
    }
    final target = resolveBonusTarget();
    final source = saved.copyWith(
      target: target,
      want: saved.bonusWant,
      completedSteps: bonusCompleted.value,
    );
    final pin = _bonusPin;
    _buildPlan(
      pin == null || pin.target != target
          ? source
          : _holdIngredient(source, pin.ingredient, pin.variant),
      bonus: true,
    );
    _bonusInput = saved;
    return _bonusProjection!;
  }

  planning.PlanResult get bonusPlan => _bonusBatch().result;

  ModeState _holdIngredient(
    ModeState current,
    planning.PlanStepIngredient ingredient,
    String? variant,
  ) {
    final parent = ingredient.parentName;
    return current.copyWith(
      substituteChoices: {
        ...current.substituteChoices,
        if (ingredient.options.isNotEmpty)
          'recipe:$parent:${ingredient.substituteGroup}': ingredient.baseName,
      },
      ingredientGrades: {
        ...current.ingredientGrades,
        'recipe:$parent:${ingredient.original}': ingredient.grade,
      },
      recipeVariantChoices: {...current.recipeVariantChoices, parent: ?variant},
    );
  }

  /// Resize the existing target, including recipes upstream of its final step.
  /// Only the winning amount is committed. Probes must never move inventory.
  String? resizeFromIngredient({
    required String target,
    required planning.PlanStepIngredient ingredient,
    required int units,
    bool bonus = false,
  }) {
    final saved = state.value;
    final activePlan = bonus ? bonusPlan : plan.value;
    final current = bonus
        ? saved.copyWith(target: target, want: saved.bonusWant)
        : saved;
    final parent = ingredient.parentName;
    final originalStep = activePlan.steps
        .where((s) => s.name == parent)
        .firstOrNull;
    if (activePlan.target != target ||
        originalStep == null ||
        !originalStep.ingredients.contains(ingredient)) {
      return 'The recipe changed. Try the amount again.';
    }

    final each = ingredient.need / originalStep.count;
    if (!each.isFinite || each <= 0) {
      return 'This ingredient has no quantity per craft.';
    }
    if (units < each) {
      return 'One craft needs ${formatQuantity(each)} ${ingredient.name}.';
    }
    final definition = recipeDefinition(parent)!;
    final variant =
        activePlan.routeSelections[parent]?.selectedVariantId ??
        definition.resolvedVariantId(
          _foldedValue(current.recipeVariantChoices, parent),
        );
    final profile = owner.afkWeightProfile.value;
    final rules = owner.plannerRules;
    final catalog = recipes;
    // Hold the clicked item and route while finding the limit. Keep Auto
    // afterwards whenever it naturally produces the same usable batch.
    final explicit = _holdIngredient(current, ingredient, variant);
    String? weightIssue;
    _BatchFit check(ModeState candidate) {
      final result = owner.assembly.engine.buildPlan(
        mode: mode,
        recipes: catalog,
        rules: rules,
        state: owner.assembly.plannerState(
          candidate,
          includeReopenedCrafts: !bonus,
        ),
      );
      final step = result.steps.where((s) => s.name == parent).firstOrNull;
      if (step == null) {
        return candidate.want < current.want
            ? _BatchFit.coveredByInventory
            : _BatchFit.overLimit;
      }
      final candidateVariant =
          result.routeSelections[parent]?.selectedVariantId ??
          definition.resolvedVariantId(
            _foldedValue(candidate.recipeVariantChoices, parent),
          );
      if (candidateVariant != variant) return _BatchFit.overLimit;
      if (!step.ingredients.any(
        (i) => i.original == ingredient.original && i.name == ingredient.name,
      )) {
        return _BatchFit.overLimit;
      }
      final used = result.steps
          .expand((s) => s.ingredients)
          .where((i) => i.name == ingredient.name)
          .fold(0.0, (total, i) => total + i.need);
      if (used > units) return _BatchFit.overLimit;
      if (profile.isConfigured) {
        final capacity = const AfkWeightCalculator().calculate(
          mode: mode,
          step: step,
          recipe: definition.resolveVariant(candidateVariant),
          rules: rules,
          profile: profile,
          expectedOutputPerAttempt: step.produced / step.count,
        );
        if (!capacity.available || !capacity.queueFits) {
          weightIssue = capacity.missingWeightItems.isEmpty
              ? 'This batch exceeds your available AFK weight.'
              : 'Weight is unknown for ${capacity.missingWeightItems.join(', ')}.';
          return _BatchFit.overLimit;
        }
      }
      return _BatchFit.fits;
    }

    const largestTarget = 0x7fffffff;
    var low = 0;
    var high = (current.want * (units / ingredient.need))
        .clamp(1, largestTarget)
        .ceil();
    var best = 0;
    while (true) {
      final fit = check(_withTargetAmount(explicit, high));
      if (fit == _BatchFit.overLimit) break;
      if (fit == _BatchFit.fits) best = high;
      low = high;
      if (high == largestTarget) break;
      high = (high * 2).clamp(1, largestTarget);
    }
    while (high - low > 1) {
      final middle = low + (high - low) ~/ 2;
      final fit = check(_withTargetAmount(explicit, middle));
      if (fit == _BatchFit.overLimit) {
        high = middle;
      } else {
        low = middle;
        if (fit == _BatchFit.fits) best = middle;
      }
    }
    if (best == 0) {
      return weightIssue ??
          'There is too little ${ingredient.name} for this plan.';
    }
    final automatic = _withTargetAmount(current, best);
    final autoFits = check(automatic) == _BatchFit.fits;
    if (bonus) {
      _bonusPin = autoFits
          ? null
          : (
              target: target,
              amount: best,
              ingredient: ingredient,
              variant: variant,
            );
      _commit(saved.copyWith(bonusWant: best), immediate: true);
    } else {
      _commit(
        autoFits ? automatic : _withTargetAmount(explicit, best),
        immediate: true,
      );
    }
    return null;
  }

  void setFullTargetAmount(bool fullAmount) => _commit(
    state.value.copyWith(ignoreTargetInventory: fullAmount),
    immediate: true,
  );

  void setIgnoreOwnedIngredients(bool ignore) => _commit(
    state.value.copyWith(ignoreIngredientInventory: ignore),
    immediate: true,
  );

  bool markBonusMade(planning.PlanStep step) {
    if (owner._disposed || owner._mutationsFrozen) return false;
    final marks = bonusCompleted.value;
    if (_foldedIn(marks, step.name) != null) return false;
    bonusCompleted.value = Set.unmodifiable({...marks, step.name});
    return true;
  }

  void restoreBonusStep(String name) {
    final marks = bonusCompleted.value;
    // Reopen any later marks as well, so a finished parent cannot keep
    // the requested ingredient hidden from the queue.
    final match = _foldedIn(marks, name);
    if (match == null) return;
    bonusCompleted.value = Set.unmodifiable(marks.takeWhile((s) => s != match));
  }

  void resetCompleted() => _commit(
    state.value.copyWith(
      completedSteps: const <String>{},
      afkCraftProgress: const {},
      extensions: Map<String, Object?>.of(state.value.extensions)
        ..remove(craftCreditsKey)
        ..remove(reopenedCraftsKey),
    ),
    immediate: true,
  );

  void toggleCompleted(String recipeName) {
    final completed = Set<String>.of(state.value.completedSteps);
    final existing = _foldedIn(completed, recipeName);
    if (existing == null) {
      completed.add(recipeName);
    } else {
      completed.remove(existing);
    }
    _commit(state.value.copyWith(completedSteps: completed), immediate: true);
  }

  /// Finishes a queue step once, consumes its selected direct ingredients,
  /// adds the produced item, and mirrors the result into shared Inventory.
  bool completeStep(planning.PlanStep step) {
    if (owner._disposed || owner._mutationsFrozen) return false;
    if (_foldedIn(state.value.completedSteps, step.name) != null) return false;
    // Reject a stale click from a card showing an older quantity/formula.
    if (!plan.value.steps.contains(step)) return false;
    owner.updateDocument(
      (document) => recordCraftCompletion(
        document: document,
        mode: mode,
        step: step,
        target: state.value.target,
        want: state.value.want,
        markComplete: true,
      ),
      immediate: true,
    );
    return true;
  }

  String? get lastCompletionName =>
      latestCraftCompletion(owner.documentSnapshot, mode)?['recipe'] as String?;

  CraftCompletionReview? get completionReview =>
      CraftCompletionReview.from(owner.documentSnapshot, mode);

  bool hasRecipeCompletion(String recipeName) =>
      recipeCraftCompletion(owner.documentSnapshot, mode, recipeName) != null;

  /// Re-add covered work without editing stock or manufacturing an Undo receipt.
  bool reopenCoveredStep(
    planning.PlanStep step, {
    required planning.PlanResult expectedPlan,
  }) {
    if (owner._disposed ||
        owner._mutationsFrozen ||
        !identical(plan.value, expectedPlan) ||
        hasRecipeCompletion(step.name) ||
        !step.demand.isFinite ||
        step.demand <= 0 ||
        recipeDefinition(step.name)?.isCraftable != true ||
        plan.value.steps.any((row) => _fold(row.name) == _fold(step.name))) {
      return false;
    }
    final next = reopenCraft(state.value, step);
    final preview = _buildPlan(next);
    if (!preview.steps.any((row) => _fold(row.name) == _fold(step.name))) {
      return false;
    }
    _commit(next, immediate: true);
    return true;
  }

  CraftCompletionReview? recipeCompletionReview(String recipeName) =>
      CraftCompletionReview.forRecipe(owner.documentSnapshot, mode, recipeName);

  bool undoRecipeCompletion(
    String recipeName, {
    required String expectedReceipt,
  }) {
    if (owner._disposed || owner._mutationsFrozen) return false;
    final review = recipeCompletionReview(recipeName);
    if (review == null || review.blocked || review.token != expectedReceipt) {
      return false;
    }
    final restored = undoRecipeCraftCompletion(
      owner.documentSnapshot,
      mode,
      recipeName,
    );
    if (restored == null) return false;
    owner.updateDocument((_) => restored, immediate: true);
    return true;
  }

  bool canUndoCompletion({String? progressKey}) {
    final receipt = latestCraftCompletion(owner.documentSnapshot, mode);
    return receipt != null &&
        (progressKey == null || receipt['progressKey'] == progressKey);
  }

  bool undoCompletion({String? progressKey, String? expectedReceipt}) {
    if (owner._disposed ||
        owner._mutationsFrozen ||
        !canUndoCompletion(progressKey: progressKey) ||
        (expectedReceipt != null &&
            completionReview?.token != expectedReceipt)) {
      return false;
    }
    final restored = undoCraftCompletion(owner.documentSnapshot, mode);
    if (restored == null) return false;
    owner.updateDocument((_) => restored, immediate: true);
    return true;
  }

  String afkPlanSignature(planning.PlanStep step) {
    final recipe = selectedRecipe(step.name)!;
    return [
      recipe.name,
      selectedRecipeVariantId(recipe.name) ?? '',
      recipe.type,
      recipe.method ?? '',
      step.batchSize,
      (step.produced / step.count).toStringAsFixed(8),
      for (final item in recipe.ingredients)
        '${item.name}:${item.quantity.toStringAsFixed(8)}',
      for (final item in step.ingredients)
        '${item.key}:${item.name}:${item.grade}',
    ].join('|');
  }

  AfkCraftProgress inventoryBatchProgress({
    required planning.PlanStep step,
    required String target,
    required int want,
    required String progressKey,
    required int attemptsPerRound,
  }) {
    final signature = afkPlanSignature(step);
    final saved = state.value.afkCraftProgress[progressKey];
    // Historical progress-only ticks never silently create inventory.
    final compatible =
        saved != null &&
        saved.extensions[inventoryBatchVersionKey] == 1 &&
        saved.targetName == target &&
        saved.targetAmount == want &&
        saved.planSignature == signature;
    final completed = compatible ? saved.completedAttempts : 0;
    return AfkCraftProgress(
      stepKey: progressKey,
      targetName: target,
      targetAmount: want,
      recipeName: step.name,
      planSignature: signature,
      totalAttempts: step.count.ceil() + completed,
      completedAttempts: completed,
      attemptsPerRound: attemptsPerRound,
      extensions: const {inventoryBatchVersionKey: 1},
    );
  }

  bool completeInventoryBatch({
    required planning.PlanStep step,
    required AfkCraftProgress progress,
    required int completedBefore,
    required int completedAfter,
    bool bonus = false,
    int? actualOutput,
    bool lowOutputConfirmed = false,
  }) {
    if (owner._disposed || owner._mutationsFrozen) return false;
    if (actualOutput != null &&
        (actualOutput < 0 || actualOutput > maxActualBatchOutput)) {
      return false;
    }
    // Validate against what is still on screen, never a reconstruction
    // built from the receipt's own target and amount.
    final currentPlan = bonus ? bonusPlan : plan.value;
    final current = currentPlan.steps
        .where((item) => item.name == step.name)
        .firstOrNull;
    if (current == null ||
        current.count != step.count ||
        afkPlanSignature(current) != progress.planSignature ||
        currentPlan.target != progress.targetName ||
        currentPlan.want != progress.targetAmount) {
      return false;
    }
    final expected = inventoryBatchProgress(
      step: current,
      target: progress.targetName,
      want: progress.targetAmount,
      progressKey: progress.stepKey,
      attemptsPerRound: progress.attemptsPerRound,
    );
    final attempts = completedAfter - completedBefore;
    if (expected.completedAttempts != completedBefore ||
        attempts <= 0 ||
        attempts > current.count ||
        attempts > progress.attemptsPerRound) {
      return false;
    }
    final batch = scaleCraftStep(current, attempts.toDouble());
    if (!lowOutputConfirmed &&
        actualBatchOutputNeedsConfirmation(actualOutput, batch.produced)) {
      return false;
    }
    final measured = actualOutput != null && actualOutput > 0;
    final nextProgress = expected.copyWith(completedAttempts: completedAfter);
    owner.updateDocument(
      (document) => recordCraftCompletion(
        document: document,
        mode: mode,
        step: batch,
        target: progress.targetName,
        want: progress.targetAmount,
        // An actual shortfall must remain in the queue, even on the final load.
        markComplete:
            !bonus &&
            (measured
                ? actualOutput >= current.net
                : attempts == current.count),
        roundIngredients: true,
        progress: nextProgress,
        actualOutput: actualOutput,
      ),
      immediate: true,
    );
    return true;
  }

  bool undoAllInventoryBatches(String progressKey) {
    if (owner._disposed || owner._mutationsFrozen) return false;
    var next = owner.documentSnapshot;
    while (next
                .forMode(mode)
                .afkCraftProgress[progressKey]
                ?.extensions[inventoryBatchVersionKey] ==
            1 &&
        (next.forMode(mode).afkCraftProgress[progressKey]?.completedAttempts ??
                0) >
            0) {
      if (latestCraftCompletion(next, mode)?['progressKey'] != progressKey) {
        return false;
      }
      final restored = undoCraftCompletion(next, mode);
      if (restored == null) return false;
      next = restored;
    }
    owner.updateDocument((_) => next, immediate: true);
    return true;
  }

  void toggleIngredients(String recipeName) {
    final next = Set<String>.of(expandedSteps.value);
    final existing = _foldedIn(next, recipeName);
    if (existing == null) {
      next.add(recipeName);
    } else {
      next.remove(existing);
    }
    expandedSteps.value = Set.unmodifiable(next);
  }

  void selectSubstitute({
    required String parentName,
    required Ingredient ingredient,
    required String selection,
  }) {
    if (!ingredient.options.any(
      (option) => _fold(option) == _fold(selection),
    )) {
      return;
    }
    final choices = Map<String, String>.of(state.value.substituteChoices);
    choices['recipe:$parentName:${ingredient.substituteGroup ?? ingredient.name}'] =
        selection;
    _commit(state.value.copyWith(substituteChoices: choices), immediate: true);
  }

  /// Uses the same full-plan projection as selecting this option, without
  /// committing it, changing Auto/quality, or sharing the active plan cache.
  ({String name, double owned, double missing, double needed})
  previewSubstituteAmounts({
    required String parentName,
    required Ingredient ingredient,
    required String selection,
    bool bonus = false,
  }) {
    final batch = bonus ? _bonusBatch() : null;
    final current = batch?.source ?? state.value;
    final recipes = _recipesFor(current);
    final previous = _substituteProjection;
    if (previous == null ||
        _substitutePreviewIsBonus != bonus ||
        !previous.matches(current, recipes)) {
      _substituteAmounts.clear();
      _substitutePreviewIsBonus = bonus;
      _substituteProjection =
          batch ?? _PlanProjection(current, recipes, plan.value);
    }
    final key = (_fold(parentName), ingredient, _fold(selection));
    final cached = _substituteAmounts[key];
    if (cached != null) return cached;
    final source = current.copyWith(
      substituteChoices: {
        ...current.substituteChoices,
        owner.assembly.engine.substituteChoiceKey(parentName, ingredient):
            selection,
      },
    );
    final projected = owner.assembly.engine.buildPlan(
      mode: mode,
      recipes: _recipesFor(source),
      state: owner.assembly.plannerState(source, includeReopenedCrafts: !bonus),
      rules: owner.plannerRules,
    );
    final input = projected.steps
        .where((step) => _fold(step.name) == _fold(parentName))
        .expand((step) => step.ingredients)
        .where((row) => _fold(row.original) == _fold(ingredient.name))
        .firstOrNull;
    final name = input?.name ?? selection;
    final missing = projected.missing
        .where((row) => _fold(row.name) == _fold(name))
        .firstOrNull;
    final result = (
      name: name,
      owned: _foldedValue(source.inventory, name) ?? 0,
      missing: missing?.missing ?? input?.missing ?? 0,
      needed: missing?.need ?? input?.need ?? 0,
    );
    // Bound the per-input cache even if many different groups are inspected.
    // Reopening or repainting the same chooser must not rebuild every plan.
    if (_substituteAmounts.length >= 512) _substituteAmounts.clear();
    _substituteAmounts[key] = result;
    return result;
  }

  bool selectRecipeVariant({
    required String recipeName,
    required String variantId,
  }) {
    final recipe = recipeDefinition(recipeName);
    final selected = recipe?.variantById(variantId);
    if (recipe == null || !recipe.hasRecipeVariants || selected == null) {
      return false;
    }
    final choices = Map<String, String>.of(state.value.recipeVariantChoices)
      ..removeWhere((name, _) => _fold(name) == _fold(recipe.name));
    choices[recipe.name] = selected.id;
    final completed = state.value.completedSteps
        .where((name) => _fold(name) != _fold(recipe.name))
        .toSet();
    _commit(
      state.value.copyWith(
        recipeVariantChoices: choices,
        completedSteps: completed,
      ),
      immediate: true,
    );
    return true;
  }

  bool selectAutomaticRecipeRoute(String name, {int? batchMultiplier}) {
    final recipe = recipeDefinition(name);
    final selection = recipeRouteSelection(name);
    if (recipe == null || selection == null || selection.options.length < 2) {
      return false;
    }
    final current = recipe.variantById(selection.selectedVariantId);
    final batch = batchMultiplier ?? current?.batchMultiplier ?? 1;
    if (!recipe.variantBatchMultipliers.contains(batch)) return false;
    final choices = Map<String, String>.of(state.value.recipeVariantChoices)
      ..removeWhere((key, _) => _fold(key) == _fold(recipe.name));
    choices[recipe.name] = autoRecipeRouteChoice(batch);
    _commit(
      state.value.copyWith(
        recipeVariantChoices: choices,
        completedSteps: state.value.completedSteps
            .where((key) => _fold(key) != _fold(recipe.name))
            .toSet(),
      ),
      immediate: true,
    );
    return true;
  }

  void selectIngredientGrade({
    required String parentName,
    required String ingredientName,
    required String grade,
    String? selectedName,
  }) {
    _commit(
      _withIngredientGrade(
        state.value,
        parentName,
        ingredientName,
        grade,
        selectedName: selectedName,
      ),
      immediate: true,
    );
  }

  /// Need First combines demand from several recipes. Edit every contributing
  /// compatible ingredient together, without an intermediate partial plan.
  void selectNeededIngredientGrade(
    Iterable<planning.PlanStepIngredient> ingredients,
    String grade,
  ) {
    var next = state.value;
    for (final ingredient in ingredients) {
      if (grade != 'auto' &&
          !availableIngredientGrades(
            parentName: ingredient.parentName,
            selectedName: ingredient.baseName,
          ).contains(grade)) {
        continue;
      }
      next = _withIngredientGrade(
        next,
        ingredient.parentName,
        ingredient.original,
        grade,
        selectedName: ingredient.baseName,
      );
    }
    _commit(next, immediate: true);
  }

  bool hasManualIngredientChoice({
    required String parentName,
    required String ingredientName,
    required String selectedName,
  }) {
    final ingredient = selectedRecipe(parentName)?.ingredients
        .where((value) => _fold(value.name) == _fold(ingredientName))
        .firstOrNull;
    final substitute = _foldedValue(
      state.value.substituteChoices,
      'recipe:$parentName:${ingredient?.substituteGroup ?? ingredientName}',
    );
    final grade =
        _foldedValue(
          state.value.ingredientGrades,
          'recipe:$parentName:$ingredientName',
        ) ??
        _foldedValue(state.value.ingredientGrades, selectedName);
    return substitute != null || (grade != null && grade != 'auto');
  }

  ModeState _withIngredientGrade(
    ModeState source,
    String parentName,
    String ingredientName,
    String grade, {
    String? selectedName,
  }) {
    if (recipeHasAuthoritativeQualityVariants(parentName)) return source;
    const allowed = {'normal', 'high', 'special', 'blue', 'auto'};
    final normalized = grade.trim().toLowerCase();
    if (!allowed.contains(normalized)) return source;
    final key = 'recipe:$parentName:$ingredientName';
    final grades = Map<String, String>.of(source.ingredientGrades)
      ..removeWhere((name, _) => _fold(name) == _fold(key));
    // Explicit Auto masks old global quality preferences for this slot only.
    grades[key] = normalized;
    final ingredient = selectedRecipe(parentName)?.ingredients
        .where((value) => _fold(value.name) == _fold(ingredientName))
        .firstOrNull;
    final choiceKey =
        'recipe:$parentName:${ingredient?.substituteGroup ?? ingredientName}';
    final choices = Map<String, String>.of(source.substituteChoices);
    final declaredPair = declaredBlueIngredientPair(
      parentName: parentName,
      ingredientName: ingredientName,
    );
    if (normalized == 'auto') {
      choices.removeWhere((name, _) => _fold(name) == _fold(choiceKey));
    } else if (declaredPair != null &&
        (normalized == 'normal' || normalized == 'blue')) {
      // This formula already declares the rare item's complete 3:1 ratio.
      // Select its option without applying a second quality conversion.
      grades[key] = 'normal';
      choices.removeWhere((name, _) => _fold(name) == _fold(choiceKey));
      choices[choiceKey] = normalized == 'blue'
          ? declaredPair.blue
          : declaredPair.normal;
    } else if (selectedName != null &&
        ingredient != null &&
        ingredient.options.any((name) => _fold(name) == _fold(selectedName))) {
      choices.removeWhere((name, _) => _fold(name) == _fold(choiceKey));
      choices[choiceKey] = selectedName;
    }
    return source.copyWith(
      ingredientGrades: grades,
      substituteChoices: choices,
    );
  }

  /// Recognizes a declared two-option elixir pair without changing its formula.
  /// Other substitutes retain their full chooser, including custom ratios.
  ({String normal, String blue})? declaredBlueIngredientPair({
    required String parentName,
    String? ingredientName,
    String? selectedName,
  }) {
    final parent = selectedRecipe(parentName);
    if (parent == null || recipeHasAuthoritativeQualityVariants(parentName)) {
      return null;
    }
    final catalog = CatalogRepository.cached(owner.catalog);
    for (final ingredient in parent.ingredients) {
      if (ingredientName != null &&
          _fold(ingredient.name) != _fold(ingredientName)) {
        continue;
      }
      if (selectedName != null &&
          !ingredient.options.any(
            (name) => _fold(name) == _fold(selectedName),
          )) {
        continue;
      }
      final options = {
        for (final name in ingredient.options) _fold(name): name,
      };
      final normal = options[_fold(ingredient.name)];
      if (normal == null || options.length != 2) continue;
      final blue = options.entries
          .firstWhere((entry) => entry.key != _fold(normal))
          .value;
      final normalRatio = _foldedValue(ingredient.substituteRatios, normal);
      final blueRatio = _foldedValue(ingredient.substituteRatios, blue);
      if (normalRatio == null ||
          blueRatio == null ||
          (normalRatio - 1).abs() > 0.000001 ||
          (blueRatio - 1 / 3).abs() > 0.000001) {
        continue;
      }
      final pair = catalog.elixirQualityPair([
        (name: normal, quantity: normalRatio),
        (name: blue, quantity: blueRatio),
      ]);
      if (pair != null) return pair;
    }
    return null;
  }

  IngredientQualityProfile qualityProfile({
    required String parentName,
    required String selectedName,
  }) {
    if (recipeHasAuthoritativeQualityVariants(parentName)) {
      return IngredientQualityProfile.none;
    }
    if (declaredBlueIngredientPair(
          parentName: parentName,
          selectedName: selectedName,
        ) !=
        null) {
      return IngredientQualityProfile.blue;
    }
    final parent = selectedRecipe(parentName);
    return ingredientQualityProfile(
      rules: owner.plannerRules,
      parentIsProcessing: parent?.type.trim().toLowerCase() == 'processing',
      ingredientName: selectedName,
    );
  }

  List<String> availableIngredientGrades({
    required String parentName,
    required String selectedName,
  }) =>
      qualityProfile(parentName: parentName, selectedName: selectedName).grades;

  String selectedIngredientGrade({
    required String parentName,
    required String ingredientName,
    required String selectedName,
  }) {
    if (recipeHasAuthoritativeQualityVariants(parentName)) return 'normal';
    final pair = declaredBlueIngredientPair(
      parentName: parentName,
      ingredientName: ingredientName,
      selectedName: selectedName,
    );
    if (pair != null) {
      final ingredient = selectedRecipe(parentName)!.ingredients.firstWhere(
        (value) => _fold(value.name) == _fold(ingredientName),
      );
      final selected = _foldedValue(
        state.value.substituteChoices,
        'recipe:$parentName:${ingredient.substituteGroup ?? ingredientName}',
      );
      if (_fold(selected ?? selectedName) == _fold(pair.blue)) return 'blue';
      if (selected != null) return 'normal';
      // Older saved plans can express the same choice as a quality preference.
      return selectedIngredientQualityGrade(
        rules: owner.plannerRules,
        parentIsProcessing: selectedRecipe(parentName)?.type == 'processing',
        parentName: parentName,
        originalIngredientName: ingredientName,
        selectedIngredientName: selectedName,
        savedGrades: state.value.ingredientGrades,
      );
    }
    final parent = selectedRecipe(parentName);
    return selectedIngredientQualityGrade(
      rules: owner.plannerRules,
      parentIsProcessing: parent?.type.trim().toLowerCase() == 'processing',
      parentName: parentName,
      originalIngredientName: ingredientName,
      selectedIngredientName: selectedName,
      savedGrades: state.value.ingredientGrades,
    );
  }

  bool commitInventory(String name, String text) {
    final value = parsePlannerNumber(text);
    if (value == null || value < 0) return false;
    owner.updateDocument(
      (document) =>
          setSharedInventoryAmounts(document, <String, double>{name: value}),
    );
    return true;
  }

  /// Sets the owned total from a queue card and immediately uses it in this
  /// plan. Inventory is shared, but the planning toggles remain mode-local.
  bool commitQueueInventory(String name, String text) {
    if (owner._disposed || owner._mutationsFrozen || name.trim().isEmpty) {
      return false;
    }
    final value = parsePlannerNumber(text);
    if (value == null || !value.isFinite || value < 0) return false;
    owner.updateDocument((document) {
      final withInventory = setSharedInventoryAmounts(
        document,
        <String, double>{name: value},
      );
      final activeState = withInventory.forMode(mode);
      return _withMode(
        withInventory,
        mode,
        activeState.copyWith(
          ignoreIngredientInventory: false,
          ignoreTargetInventory: _fold(name) == _fold(activeState.target)
              ? false
              : activeState.ignoreTargetInventory,
        ),
      );
    }, immediate: true);
    return true;
  }

  bool addMissingAmount(String name, double amount) {
    if (!amount.isFinite || amount <= 0) return false;
    if (owner._disposed || owner._mutationsFrozen) return false;
    owner.updateDocument((document) {
      final withInventory = setSharedInventoryAmounts(
        document,
        <String, double>{name: amount},
        add: true,
      );
      final activeState = withInventory.forMode(mode);
      return _withMode(
        withInventory,
        mode,
        activeState.copyWith(ignoreIngredientInventory: false),
      );
    }, immediate: true);
    return true;
  }

  InventoryStorageState get inventoryStorage =>
      InventoryStorageState.fromModeState(state.value);

  String ensureInventoryStorageLocation(String name) {
    final ensured = inventoryStorage.ensureLocation(name);
    _commit(ensured.state.applyTo(state.value), immediate: true);
    return ensured.location.id;
  }

  void selectInventoryStorageLocation(String locationId) {
    final current = inventoryStorage;
    final next = current.select(locationId);
    if (identical(next, current)) return;
    _commit(next.applyTo(state.value));
  }

  bool setInventoryStorageQuantity({
    required String locationId,
    required String itemName,
    required String text,
  }) {
    final value = parsePlannerNumber(text);
    if (value == null || value < 0) return false;
    final next = inventoryStorage.setQuantity(
      locationId: locationId,
      itemName: itemName,
      quantity: value,
    );
    _commit(next.applyTo(state.value));
    return true;
  }

  void applyReviewedInventoryScreenshot({
    required String locationId,
    required Map<String, double> quantities,
    bool replaceMatchingUnassigned = false,
  }) {
    final next = inventoryStorage.applyReviewedScreenshot(
      locationId: locationId,
      quantities: quantities,
      replaceMatchingUnassigned: replaceMatchingUnassigned,
    );
    _commit(next.applyTo(state.value), immediate: true);
  }

  String applyReviewedInventoryScreenshotToLocation({
    required String locationName,
    required Map<String, double> quantities,
  }) {
    final current = inventoryStorage;
    final ensured = current.ensureLocation(locationName);
    final next = ensured.state.applyReviewedScreenshot(
      locationId: ensured.location.id,
      quantities: quantities,
      replaceMatchingUnassigned: !current.hadPersistedLedger,
    );
    _commit(next.applyTo(state.value), immediate: true);
    return ensured.location.id;
  }

  Future<String> applyReviewedInventoryScreenshotToLocationDurably({
    required String locationName,
    required Map<String, double> quantities,
  }) async {
    var locationId = inventoryUnassignedLocationId;
    await owner.updateDocumentDurably((document) {
      final modeState = document.forMode(mode);
      final current = InventoryStorageState.fromModeState(modeState);
      final ensured = current.ensureLocation(locationName);
      locationId = ensured.location.id;
      final next = ensured.state.applyReviewedScreenshot(
        locationId: locationId,
        quantities: quantities,
        replaceMatchingUnassigned: !current.hadPersistedLedger,
      );
      return _withMode(document, mode, next.applyTo(modeState));
    });
    return locationId;
  }

  void renameInventoryStorageLocation(String locationId, String name) {
    final next = inventoryStorage.renameLocation(locationId, name);
    _commit(next.applyTo(state.value), immediate: true);
  }

  void removeInventoryStorageLocation(String locationId) {
    final next = inventoryStorage.removeLocation(locationId);
    _commit(next.applyTo(state.value), immediate: true);
  }

  void clearInventoryStorage() {
    final next = inventoryStorage.clearQuantities();
    _commit(next.applyTo(state.value), immediate: true);
  }

  void clearInventoryStorageLocation(String locationId) {
    final next = inventoryStorage.clearLocation(locationId);
    _commit(next.applyTo(state.value), immediate: true);
  }

  /// Prices and demand observations belong to one region; user inputs do not.
  bool setMarketRegion(String region) {
    final nextRegion = region.trim().toLowerCase();
    if (owner._disposed ||
        owner._mutationsFrozen ||
        !const {'na', 'eu'}.contains(nextRegion) ||
        state.value.market.region == nextRegion) {
      return false;
    }
    _commit(
      state.value.copyWith(
        market: state.value.market.copyWith(
          region: nextRegion,
          prices: const {},
          stock: const {},
          preorderPrices: const {},
          preorderObservedAt: const {},
          tradeMarketIds: const {},
          totalTrades: const {},
          tradeObservedAt: const {},
          observedDailyTrades: const {},
          tradeObservationHours: const {},
          lastSoldAtEpochSeconds: const {},
          unlistedItemNames: const {},
          fetchedAt: 0,
        ),
      ),
      immediate: true,
    );
    return true;
  }

  void replaceMarketValues({
    required Map<String, double> prices,
    required Map<String, double> stock,
    Map<String, double>? preorderPrices,
    Map<String, int>? preorderObservedAt,
    required Iterable<String> unlistedItemNames,
    required int fetchedAt,
    Map<String, String>? tradeMarketIds,
    Map<String, int>? totalTrades,
    Map<String, int>? tradeObservedAt,
    Map<String, double>? observedDailyTrades,
    Map<String, double>? tradeObservationHours,
    Map<String, int>? lastSoldAtEpochSeconds,
    String? region,
  }) => _commit(
    state.value.copyWith(
      market: state.value.market.copyWith(
        prices: prices,
        stock: stock,
        preorderPrices: preorderPrices,
        preorderObservedAt: preorderObservedAt,
        tradeMarketIds: tradeMarketIds,
        totalTrades: totalTrades,
        tradeObservedAt: tradeObservedAt,
        observedDailyTrades: observedDailyTrades,
        tradeObservationHours: tradeObservationHours,
        lastSoldAtEpochSeconds: lastSoldAtEpochSeconds,
        unlistedItemNames: unlistedItemNames,
        fetchedAt: fetchedAt,
        region: region ?? state.value.market.region,
      ),
    ),
    immediate: true,
  );

  void setPricesVisible(bool visible) => priceRowsVisible.value = visible;

  void toggleFavorite(String recipeName) {
    final favorites = Set<String>.of(state.value.favoriteRecipes);
    final existing = _foldedIn(favorites, recipeName);
    if (existing == null) {
      favorites.add(recipeName);
    } else {
      favorites.remove(existing);
    }
    final sorted = favorites.toList()..sort(_compareNames);
    _commit(state.value.copyWith(favoriteRecipes: sorted), immediate: true);
  }

  void recalculate() =>
      _replaceState(state.value, persist: false, forcePlan: true);

  void updateState(
    ModeState Function(ModeState current) update, {
    bool immediate = false,
  }) => _commit(update(state.value), immediate: immediate);

  void _commit(ModeState next, {bool immediate = false}) =>
      owner._replaceMode(mode, next, immediate: immediate);

  void _replaceState(
    ModeState next, {
    required bool persist,
    bool forcePlan = false,
  }) {
    if (state.value.target != next.target || state.value.want != next.want) {
      _inputEstimate.value = null;
    }
    if (_marketBatches.isNotEmpty &&
        (state.value.target != next.target ||
            state.value.want != next.want ||
            !identical(_recipesFor(next), _planProjection?.recipes) ||
            !mapEquals(
              state.value.recipeVariantChoices,
              next.recipeVariantChoices,
            ))) {
      _marketBatches = const [];
      _planProjection = _completedPlanProjection = null;
    }
    final pin = _bonusPin;
    if (pin != null &&
        (state.value.bonusTarget != next.bonusTarget ||
            pin.amount != next.bonusWant ||
            !mapEquals(state.value.substituteChoices, next.substituteChoices) ||
            !mapEquals(state.value.ingredientGrades, next.ingredientGrades) ||
            !mapEquals(
              state.value.recipeVariantChoices,
              next.recipeVariantChoices,
            ))) {
      _bonusPin = null;
    }
    if (state.value.bonusTarget != next.bonusTarget ||
        state.value.bonusWant != next.bonusWant) {
      bonusCompleted.value = const {};
    }
    state.value = next;
    marketRegion.value = next.market.region;
    plan.value = _buildPlan(next, force: forcePlan);
    if (persist) owner._replaceMode(mode, next);
  }

  Map<String, Recipe> _recipesFor(ModeState source) {
    final cached = _recipesCache;
    if (cached != null &&
        mapEquals(_recipeEditsSource, source.recipeEdits) &&
        mapEquals(_ingredientMetaSource, source.ingredientMeta) &&
        setEquals(
          _processingAcquisitionsSource,
          selectedProcessingAcquisitions(source),
        ) &&
        setEquals(_hiddenItemsSource, source.hiddenItems)) {
      return cached;
    }
    final assembled = owner.assembly.assembleRecipes(
      catalog: owner.catalog.forMode(mode),
      state: source,
      supportingData: owner.catalog.supportingData,
      sharedMetadata: owner.catalog.alchemy.metadata,
      mode: mode,
      processingRecipes: owner.catalog.processing.items,
    );
    _recipeEditsSource = source.recipeEdits;
    _ingredientMetaSource = source.ingredientMeta;
    _hiddenItemsSource = source.hiddenItems;
    _processingAcquisitionsSource = selectedProcessingAcquisitions(source);
    _recipesCache = assembled;
    _craftableNamesRecipes = null;
    _craftableNamesCache = null;
    return assembled;
  }

  planning.PlanResult _buildPlan(
    ModeState source, {
    bool force = false,
    bool bonus = false,
  }) {
    final recipes = _recipesFor(source);
    final cached = bonus ? _bonusProjection : _planProjection;
    if (!force && cached != null && cached.matches(source, recipes)) {
      return cached.result;
    }
    final result = owner.assembly.engine.buildPlan(
      mode: mode,
      recipes: recipes,
      marketBatches: bonus ? const [] : _marketBatches,
      state: owner.assembly.plannerState(source, includeReopenedCrafts: !bonus),
      rules: owner.plannerRules,
    );
    final projection = _PlanProjection(source, recipes, result);
    if (bonus) {
      _bonusProjection = projection;
    } else {
      _planProjection = projection;
    }
    return result;
  }

  void dispose() {
    _inputEstimate.dispose();
    marketRegion.dispose();
    contentState.dispose();
    state.dispose();
    plan.dispose();
    expandedSteps.dispose();
    bonusCompleted.dispose();
    priceRowsVisible.dispose();
  }
}

/// Mirrors every input in PlannerAssembly.plannerState, plus the assembled
/// recipes (which already include edits, metadata and processing choices).
/// Presentation settings and market receipt timestamps are not plan inputs.
final class _PlanProjection {
  const _PlanProjection(this.source, this.recipes, this.result);

  final ModeState source;
  final Map<String, Recipe> recipes;
  final planning.PlanResult result;

  bool matches(
    ModeState next,
    Map<String, Recipe> nextRecipes, {
    bool ignoreCompleted = false,
  }) =>
      identical(recipes, nextRecipes) &&
      source.target == next.target &&
      source.want == next.want &&
      source.ignoreTargetInventory == next.ignoreTargetInventory &&
      source.ignoreIngredientInventory == next.ignoreIngredientInventory &&
      source.alchemyMastery == next.alchemyMastery &&
      source.cookingMastery == next.cookingMastery &&
      source.processingMastery == next.processingMastery &&
      source.useMassProcessing == next.useMassProcessing &&
      mapEquals(source.inventory, next.inventory) &&
      mapEquals(craftCredits(source), craftCredits(next)) &&
      mapEquals(reopenedCrafts(source), reopenedCrafts(next)) &&
      (ignoreCompleted ||
          setEquals(source.completedSteps, next.completedSteps)) &&
      mapEquals(source.substituteChoices, next.substituteChoices) &&
      mapEquals(source.ingredientGrades, next.ingredientGrades) &&
      mapEquals(source.recipeVariantChoices, next.recipeVariantChoices) &&
      mapEquals(source.market.prices, next.market.prices) &&
      mapEquals(source.market.preorderPrices, next.market.preorderPrices) &&
      mapEquals(source.market.stock, next.market.stock);
}

PlannerState _withMode(
  PlannerState document,
  CraftMode mode,
  ModeState value,
) => switch (mode) {
  CraftMode.alchemy => document.copyWith(alchemy: value),
  CraftMode.cooking => document.copyWith(cooking: value),
  CraftMode.processing => document.copyWith(processing: value),
};

String? _exactOrFolded<T>(Map<String, T> values, String name) {
  if (values.containsKey(name)) return name;
  for (final key in values.keys) {
    if (_fold(key) == _fold(name)) return key;
  }
  return null;
}

String? _foldedIn(Iterable<String> values, String name) {
  for (final value in values) {
    if (_fold(value) == _fold(name)) return value;
  }
  return null;
}

String _fold(String value) => value.trim().toLowerCase();

int _compareNames(String left, String right) =>
    left.toLowerCase().compareTo(right.toLowerCase());

T? _foldedValue<T>(Map<String, T> values, String name) {
  final exact = values[name];
  if (exact != null) return exact;
  for (final entry in values.entries) {
    if (_fold(entry.key) == _fold(name)) return entry.value;
  }
  return null;
}
