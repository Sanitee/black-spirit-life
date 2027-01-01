import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;

import '../../app/state/planner_application_controller.dart';
import '../../data/catalog/catalog_repository.dart';
import '../../data/market/shared_market_repository.dart';
import '../../data/opportunities/exchange_catalog.dart';
import '../../domain/catalog/item_name_presentation.dart';
import '../../domain/catalog/temporarily_archived_items.dart';
import '../../domain/market/market_calculations.dart';
import '../../domain/market/recipe_craft_comparison.dart';
import '../../domain/market/recipe_profitability.dart';
import '../../domain/models/catalog_models.dart';
import '../../domain/models/craft_mode.dart';
import '../../domain/planner/acquisition_recipe_resolution.dart';
import '../../domain/planner/planner_engine.dart';
import '../../domain/planner/planner_models.dart' as planning;
import '../../domain/planner/planner_models.dart' show ResolvedSourceInfo;
import '../../domain/state/planner_state.dart';
import '../../domain/state/state_copy.dart';
import '../../domain/state/transactions/state_transactions.dart';
import '../../visual/components/studio_finish.dart' show studioTrial;
import '../planner/planner_choice_market.dart';
import '../planner/planner_contracts.dart';
import '../shared/npc_vendor_hint.dart';
import 'exchange_reference_information.dart';
import 'plain_item_information.dart';
import 'recipe_book_item_info.dart';
import 'recipe_book_listing_identity.dart';
import 'recipe_book_models.dart';
import 'recipe_book_preview_routes.dart';
import 'recipe_book_usage.dart';
import 'reviewed_reference_facts.dart';

part 'recipe_book_availability.dart';

final Expando<Map<String, List<String>>> _processingConsumerIndexes =
    Expando<Map<String, List<String>>>('processing consumer indexes');
final Expando<Map<String, ProcessingRecipeGroup>> _processingGroupIndexes =
    Expando<Map<String, ProcessingRecipeGroup>>('processing group indexes');
const Duration _marketLoadingLeadIn = Duration(milliseconds: 48);
const RecipeProfitabilityCalculator _profitabilityCalculator =
    RecipeProfitabilityCalculator();

/// Dedicated session state and commands for one open Recipe Book.
///
/// Persisted choices are committed through [ModeFeatureController]; modal-only
/// state never enters the document.
final class RecipeBookController extends ChangeNotifier {
  RecipeBookController({
    required this.modeController,
    required this.catalogRepository,
    required this.callingContext,
    required Iterable<String> allowedTargets,
    String initialSearch = '',
    this.checkPrices,
    DeleteRecipeBookSelection? deleteSelection,
  }) : allowedTargets = List<String>.unmodifiable(allowedTargets),
       _query = _RecipeBookQuery(initialSearch),
       _deleteSelection =
           deleteSelection ??
           TransactionalRecipeBookDeletion(
             modeController: modeController,
           ).call {
    for (final controller in modeController.owner.modes.values) {
      controller.state.addListener(_documentStateChanged);
    }
    modeController.owner.deleteToolsEnabled.addListener(_editorOptionsChanged);
    modeController.owner.marketTax.addListener(_marketTaxChanged);
  }

  final ModeFeatureController modeController;
  final CatalogRepository catalogRepository;
  final RecipeBookCallingContext callingContext;
  final List<String> allowedTargets;
  final CheckPlannerPrices? checkPrices;
  final DeleteRecipeBookSelection _deleteSelection;

  _RecipeBookQuery _query;
  // Keep the text index local to this book and mode. Never cache a user's
  // grade, substitute, quantity, or market state in the text index.
  final _searchInputs = Map<Ingredient, List<String>>.identity();
  final _searchAliases = <String, List<String>>{};
  RecipeBookUsageIndex? _gradeIndex;
  String? _gradeQuery;
  final _gradeHits = <String, RecipeBookUseEntry>{};
  RecipeBookDensity _density = RecipeBookDensity.fourByThree;
  ProcessingRecipeGroup _group = ProcessingRecipeGroup.all;
  int _page = 0;
  double _scrollOffset = 0;
  int _scrollResetRevision = 0;
  String? _previewName;
  final Set<String> _manualSearchSubstituteKeys = <String>{};
  ModeState? _availabilityState;
  Map<String, Recipe>? _availabilityRecipes;
  PreparedIngredientPreview? _ingredientPreview;
  final Map<String, RecipeBookAvailability> _availabilityCache = {};
  final Map<String, RecipeProfitabilityQuote> _profitCache = {};
  final Map<String, List<RecipeBookIngredientChoice>> _selectionCache = {};
  final Map<(String, Ingredient, String), bool> _alternativesCache = {};
  final Map<String, Map<String, String>> _referenceChoices = {};

  Map<String, Map<String, String>> get _referenceSelectionStore =>
      (_routeHost ?? this)._referenceChoices;

  String _referenceChoiceKey(RecipeBookFormula formula) =>
      '${formula.mode?.key}|${_fold(formula.outputName)}|${formula.variantId}|'
      '${formula.routeId}|${recipeBookPreviewFormulaIdentity(formula)}';

  String? referenceIngredientName(
    RecipeBookFormula formula,
    Ingredient ingredient,
  ) =>
      _referenceSelectionStore[_referenceChoiceKey(formula)]?[_fold(
        ingredient.name,
      )];

  void selectReferenceIngredient(
    RecipeBookFormula formula,
    RecipeBookIngredientChoice choice,
  ) {
    _referenceSelectionStore.putIfAbsent(
      _referenceChoiceKey(formula),
      () => {},
    )[_fold(choice.ingredient.name)] = choice.name;
    notifyListeners();
    _routeHost?.notifyListeners();
  }

  RecipeBookFormula referenceFormulaForActivation(RecipeBookFormula formula) {
    final selected = _referenceSelectionStore[_referenceChoiceKey(formula)];
    if (selected == null || selected.isEmpty) return formula;
    return formula.copyWith(ingredientChoiceNames: Map.unmodifiable(selected));
  }

  List<RecipeTargetIngredientSelection> ingredientSelectionsForFormula(
    RecipeBookFormula formula,
  ) {
    final result = <RecipeTargetIngredientSelection>[];
    final mode = formula.mode;
    if (mode == null) return result;
    final book = controllerForMode(mode);
    for (final ingredient in formula.ingredients) {
      final name = formula.ingredientChoiceNames[_fold(ingredient.name)];
      if (name == null) continue;
      final choice = book
          .ingredientChoices(formula.outputName, ingredient)
          .where((choice) => _fold(choice.name) == _fold(name))
          .firstOrNull;
      if (choice == null) {
        throw StateError('Unavailable reference ingredient: $name');
      }
      result.add(
        RecipeTargetIngredientSelection(
          ingredientName: ingredient.name,
          selectedIngredientName: choice.baseName,
          grade: choice.grade,
        ),
      );
    }
    if (result.length != formula.ingredientChoiceNames.length) {
      throw StateError('Unknown reference ingredient');
    }
    return result;
  }

  final Map<String, ({Recipe? recipe, bool npc, String? marketId})>
  _identityCache = {};
  final Map<SharedMarketKey, Set<String>> _marketDependents = {};
  bool _marketRefreshPending = false;
  Timer? _scrollIdle;
  SharedMarketRepository? _availabilityMarket;
  StreamSubscription<SharedMarketReceipt>? _availabilitySubscription;
  Timer? _availabilityRefresh, _availabilityExpiry;
  final Set<String> _manualSearchVariantNames = <String>{};
  bool _deleteSelectionMode = false;
  final Set<String> _selectedForDeletion = <String>{};
  bool _deleteConfirmationVisible = false;
  bool _deletionInProgress = false;
  bool _showHidden = false;
  String? _restoringHiddenName;
  String? _deletionError;
  String? _statusMessage;
  bool _marketChecked = false;
  bool _marketLoading = false;
  bool _outOfStockOnly = false;
  bool _ingredientsAvailableOnly = false;
  bool _profitableOnly = false;
  RecipeBookMarketSort _marketSort = RecipeBookMarketSort.none;
  String? _marketMessage;
  Set<String>? _estimatedOutputNamesCache;
  RecipeBookDeletionOutcome? _lastDeletion;
  math.Point<double>? _pointerOrigin;
  bool _activationSuppressed = false;
  bool _searchRefreshScheduled = false;
  bool _documentRefreshScheduled = false;
  bool _disposed = false;
  Map<String, Recipe>? _poolRecipesSource;
  List<String>? _poolNamesCache;
  Map<String, RecipeState?>? _hiddenRecipeEditsSource;
  Map<String, IngredientMetadata>? _hiddenIngredientMetaSource;
  Set<String>? _hiddenItemsSource;
  Map<String, Recipe>? _hiddenRecipeCache;
  RecipeBookUsageIndex? _usageIndex;
  RecipeBookUsageIndex? _countIndex;
  final Map<String, int> _useCounts = {};
  // Only the active query. Never cache prices, stock, favorites or inventory.
  final _queryHits = Map<Recipe, _RecipeSearchEvaluation>.identity();
  int _displayUseCount(String name) {
    final index = _usageIndexForState();
    if (!identical(index, _countIndex)) {
      _countIndex = index;
      _useCounts.clear();
    }
    return _useCounts.putIfAbsent(name, () => usedInFor(name).recipeCount);
  }

  final Map<CraftMode, Map<String, Recipe>> _usageRecipeSources =
      <CraftMode, Map<String, Recipe>>{};
  // Hover and card rebuilds ask for the same immutable reference repeatedly.
  // Keep a bounded session cache; market timestamps do not change these facts.
  final Map<(String, CraftMode, bool), RecipeBookItemInfo?> _itemInfoCache = {};
  final Map<CraftMode, Map<String, Recipe>> _itemInfoRecipeSources = {};
  static const _itemInfoCacheLimit = 512;
  @visibleForTesting
  int get debugCachedItemInfoCount => _itemInfoCache.length;
  final Map<CraftMode, RecipeBookController> _routeControllers = {};
  RecipeBookController? _routeHost;
  CraftMode? _previewMode;
  final Map<String, String> _previewVariantOverrides = {};
  RecipeBookActivation? _lastRouteActivation;
  bool? _searchByIngredientOverride;
  bool? _favoritesOnlyOverride;

  RecipeBookActivation? get lastRouteActivation => _lastRouteActivation;
  RecipeBookController get previewController =>
      controllerForMode(_previewMode ?? modeController.mode);

  List<RecipeBookPreviewRoute> previewRoutesFor(String name) =>
      recipeBookPreviewRoutes([
        for (final mode in CraftMode.values)
          ...recipeBookFormulas(
            _foldedEntry(
              modeController.owner.modes[mode]!.recipes,
              name,
            )?.value,
            mode: mode,
          ).where(canActivateFormula),
      ]);

  /// Keep calculations and user choices owned by the recipe's real category.
  RecipeBookController controllerForMode(CraftMode mode) {
    if (mode == modeController.mode) return this;
    if (_routeHost != null) return _routeHost!.controllerForMode(mode);
    final child = _routeControllers.putIfAbsent(mode, () {
      final destination = modeController.owner.modes[mode]!;
      return RecipeBookController(
        modeController: destination,
        catalogRepository: catalogRepository,
        callingContext: callingContext,
        allowedTargets: destination.craftableNames,
        checkPrices: checkPrices,
      ).._routeHost = this;
    });
    if (child.search != search ||
        child._searchByIngredientOverride != searchByIngredient) {
      child._clearManualSearchSelections();
    }
    child
      ..connectAvailabilityMarket(_availabilityMarket)
      .._query = _query
      .._searchByIngredientOverride = searchByIngredient
      .._favoritesOnlyOverride = favoritesOnly
      .._density = _density
      .._group = _group
      .._marketChecked = _marketChecked
      .._outOfStockOnly = _outOfStockOnly
      .._ingredientsAvailableOnly = _ingredientsAvailableOnly
      .._profitableOnly = _profitableOnly
      .._marketSort = _marketSort;
    return child;
  }

  bool get _searchesAllModes =>
      _routeHost == null &&
      callingContext == RecipeBookCallingContext.planner &&
      (search.trim().isNotEmpty || favoritesOnly) &&
      !showHidden &&
      !deleteSelectionMode;

  RecipeBookActivation? activateInMode(
    String name,
    CraftMode mode, {
    bool useDisplayedIngredients = false,
  }) {
    if (_activationSuppressed) return null;
    if (callingContext == RecipeBookCallingContext.bonus &&
        mode != modeController.mode) {
      return null;
    }
    final activation = controllerForMode(
      mode,
    ).activate(name, useDisplayedIngredients: useDisplayedIngredients);
    if (activation == null) return null;
    if (mode != modeController.mode) {
      modeController.owner.modes[mode]!.navigate('plan');
      modeController.owner.switchMode(mode);
    }
    return activation;
  }

  bool canActivateFormula(RecipeBookFormula formula) {
    final mode = formula.mode;
    if (mode == null || _activationSuppressed) return false;
    final destination = modeController.owner.modes[mode]!;
    final recipe = _foldedEntry(destination.recipes, formula.outputName)?.value;
    if (recipe == null ||
        !recipe.isCraftable ||
        isTemporarilyArchivedItem(recipe.name, itemId: recipe.marketId)) {
      return false;
    }
    if (callingContext == RecipeBookCallingContext.bonus &&
        (mode != modeController.mode || _poolExactName(recipe.name) == null)) {
      return false;
    }
    if (recipe.variants.isNotEmpty &&
        recipe.variantById(formula.variantId) == null) {
      return false;
    }
    if (formula.ingredientChoiceNames.isNotEmpty) {
      try {
        ingredientSelectionsForFormula(formula);
      } on StateError {
        return false;
      }
    }
    final selected = recipe.resolveVariant(formula.variantId);
    return selected.ingredients.every(
      (ingredient) =>
          <String>{
            ingredient.name,
            ...ingredient.options,
            ...ingredient.substituteRatios.keys,
          }.any(
            (name) => !isTemporarilyArchivedItem(
              name,
              itemId: _foldedEntry(destination.recipes, name)?.value.marketId,
            ),
          ),
    );
  }

  RecipeBookActivation? activateFormula(RecipeBookFormula formula) {
    if (!canActivateFormula(formula)) return null;
    final mode = formula.mode!;
    final destination = modeController.owner.modes[mode]!;
    if (!destination.selectTargetVariant(
      formula.outputName,
      variantId: formula.variantId,
      bonus: callingContext == RecipeBookCallingContext.bonus,
      ingredientSelections: ingredientSelectionsForFormula(formula),
    )) {
      return null;
    }
    if (callingContext == RecipeBookCallingContext.planner) {
      destination.navigate('plan');
    }
    final activation = RecipeBookActivation(
      exactName: formula.outputName,
      context: callingContext,
      mode: mode,
      variantId: formula.variantId,
    );
    final host = _routeHost ?? this;
    host._lastRouteActivation = activation;
    host.notifyListeners();
    if (modeController.owner.activeMode.value != mode) {
      modeController.owner.switchMode(mode);
    }
    return activation;
  }

  String get search => _query.raw;
  RecipeBookDensity get density => _density;
  ProcessingRecipeGroup get group => _group;
  int get page => _page;
  double get scrollOffset => _scrollOffset;
  int get scrollResetRevision => _scrollResetRevision;
  String? get previewName => _previewName;
  bool get deleteToolsEnabled =>
      modeController.mode == CraftMode.processing &&
      callingContext == RecipeBookCallingContext.planner &&
      modeController.owner.deleteToolsEnabled.value;
  bool get editorOptionsEnabled =>
      callingContext == RecipeBookCallingContext.planner &&
      modeController.owner.deleteToolsEnabled.value;
  bool get deleteSelectionMode => _deleteSelectionMode && deleteToolsEnabled;
  int get selectedForDeletionCount =>
      deleteSelectionMode ? _selectedForDeletion.length : 0;
  Set<String> get selectedForDeletion =>
      Set<String>.unmodifiable(_selectedForDeletion);
  bool get deleteConfirmationVisible => _deleteConfirmationVisible;
  bool get deletionInProgress => _deletionInProgress;
  bool get showHidden => _showHidden && editorOptionsEnabled;
  int get hiddenItemCount => _hiddenRecipeMap().length;
  int get totalHiddenItemCount => CraftMode.values.fold<int>(
    0,
    (total, mode) => total + _hiddenRecipeMapForMode(mode).length,
  );
  bool get canShowHidden =>
      editorOptionsEnabled && !deleteSelectionMode && totalHiddenItemCount > 0;
  String? get restoringHiddenName => _restoringHiddenName;
  String? get deletionError => _deletionError;
  String? get statusMessage => _statusMessage;
  bool get marketChecked => _marketChecked;
  bool get marketLoading => _marketLoading;
  bool get marketControlsVisible => _marketChecked || _marketLoading;
  bool get outOfStockOnly => _outOfStockOnly;
  bool get ingredientsAvailableOnly => _ingredientsAvailableOnly;
  bool get profitableOnly => _profitableOnly;
  RecipeBookMarketSort get marketSort => _marketSort;
  String? get marketMessage => _marketMessage;
  bool get canUndoDeletion => _lastDeletion != null;
  bool get activationSuppressed => _activationSuppressed;

  bool isEstimatedOutput(String name) =>
      _estimatedOutputNames.contains(_fold(name));

  bool get usesProcessingPaging =>
      modeController.mode == CraftMode.processing &&
      callingContext == RecipeBookCallingContext.planner;

  bool get favoritesOnly =>
      _favoritesOnlyOverride ?? modeController.state.value.bookFavoritesOnly;
  bool get searchByIngredient =>
      _searchByIngredientOverride ??
      modeController.state.value.bookSearchIngredients;

  String get searchHint {
    if (searchByIngredient) {
      return usesProcessingPaging
          ? 'Ingredient name, for example Black Stone Powder'
          : 'Type an ingredient name';
    }
    return usesProcessingPaging
        ? 'Recipe name or keyword, for example sovereign'
        : 'Search recipes';
  }

  RecipeBookSnapshot get snapshot {
    final local = _localSnapshot;
    if (!_searchesAllModes) return local;
    final snapshots = <RecipeBookSnapshot>[
      local,
      for (final mode in CraftMode.values)
        if (mode != modeController.mode) controllerForMode(mode)._localSnapshot,
    ];
    // Prefer the original Alchemy/Cooking family for identical catalog copies,
    // independently of the mode from which the book was opened. Keep genuinely
    // different formulas as separate entries and all routes in Details.
    final distinct = <String, RecipeBookEntry>{};
    for (final mode in CraftMode.values) {
      for (final entry in snapshots.expand((value) => value.entries)) {
        if (entry.mode == mode) {
          distinct.putIfAbsent(_listingIdentity(entry.recipe), () => entry);
        }
      }
    }
    final entries = distinct.values.toList();
    entries.sort((a, b) {
      if (_marketSort.sortsAvailability) {
        final compared = controllerForMode(a.mode!)
            .availabilityFor(a.name)
            .compareTo(controllerForMode(b.mode!).availabilityFor(b.name));
        if (compared != 0) return compared;
      }
      if (_marketSort != RecipeBookMarketSort.none &&
          _marketSort != RecipeBookMarketSort.availability) {
        final compared = _compareOptionalNumber(
          _marketSort.sortsProfit
              ? a.profitability?.profitPerCraft
              : a.marketStock,
          _marketSort.sortsProfit
              ? b.profitability?.profitPerCraft
              : b.marketStock,
          ascending:
              _marketSort == RecipeBookMarketSort.stockLowToHigh ||
              _marketSort == RecipeBookMarketSort.profitLowToHigh,
        );
        if (compared != 0) return compared;
      }
      final nameOrder = _compareExactNames(a.name, b.name);
      if (nameOrder != 0) return nameOrder;
      return (a.mode!.index - b.mode!.index);
    });
    final poolGroups = <String, ProcessingRecipeGroup>{};
    for (final mode in CraftMode.values) {
      final book = controllerForMode(mode);
      final recipes = book.modeController.recipes;
      final groups = book._processingGroups(recipes);
      for (final name in book._poolNames(recipes)) {
        poolGroups.putIfAbsent(
          _listingIdentity(recipes[name]!),
          () => groups[name] ?? ProcessingRecipeGroup.other,
        );
      }
    }
    return RecipeBookSnapshot(
      entries: List.unmodifiable(entries),
      filteredCount: entries.length,
      poolCount: poolGroups.length,
      page: 0,
      pageCount: 1,
      groupCounts: [
        for (final group in ProcessingRecipeGroup.values)
          RecipeBookGroupCount(
            group: group,
            count: group == ProcessingRecipeGroup.all
                ? poolGroups.length
                : poolGroups.values.where((value) => value == group).length,
          ),
      ],
    );
  }

  RecipeBookSnapshot get _localSnapshot {
    final visibleRecipes = modeController.recipes;
    final hiddenRecipes = _hiddenRecipeMap();
    final hiddenNames = hiddenRecipes.keys.map(_fold).toSet();
    final recipes = showHidden
        ? Map<String, Recipe>.unmodifiable(<String, Recipe>{
            ...visibleRecipes,
            ...hiddenRecipes,
          })
        : visibleRecipes;
    final pool = _poolNames(recipes);
    final processingGroups = _processingGroups(recipes);
    final favorites = _favoriteIdentities();
    final groupCounts = <ProcessingRecipeGroup, int>{
      for (final group in ProcessingRecipeGroup.values) group: 0,
    };
    groupCounts[ProcessingRecipeGroup.all] = pool.length;
    for (final name in pool) {
      final group = processingGroups[name] ?? ProcessingRecipeGroup.other;
      groupCounts[group] = (groupCounts[group] ?? 0) + 1;
    }

    final filtered = <String>[];
    final profitability = <String, RecipeProfitabilityQuote>{};
    RecipeProfitabilityQuote quoteFor(String name, Recipe recipe) =>
        profitability.putIfAbsent(name, () => _calculateProfitability(recipe));
    for (final name in pool) {
      final recipe = recipes[name]!;
      final hidden = hiddenNames.contains(_fold(name));
      if (!hidden &&
          favoritesOnly &&
          !favorites.contains(_listingIdentity(recipe))) {
        continue;
      }
      if ((usesProcessingPaging ||
              (_routeHost?.usesProcessingPaging ?? false)) &&
          _group != ProcessingRecipeGroup.all &&
          processingGroups[name] != _group) {
        continue;
      }
      if (!_evaluateSearch(name, recipe).matches) continue;
      if (!hidden &&
          _outOfStockOnly &&
          marketControlsVisible &&
          !_knownOutOfStock(name)) {
        continue;
      }
      if (!hidden &&
          _ingredientsAvailableOnly &&
          marketControlsVisible &&
          !availabilityFor(name).canBuyMissing) {
        continue;
      }
      if (!hidden && _profitableOnly && marketControlsVisible) {
        if (!_hasProfitabilityMarketIds(recipe, recipes)) continue;
        final quote = quoteFor(name, recipe);
        if (!quote.isProfitable) continue;
      }
      if (!hidden && _marketSort.sortsProfit) quoteFor(name, recipe);
      filtered.add(name);
    }
    filtered.sort((left, right) {
      if (showHidden) {
        final leftHidden = hiddenNames.contains(_fold(left));
        final rightHidden = hiddenNames.contains(_fold(right));
        if (leftHidden != rightHidden) return leftHidden ? -1 : 1;
        if (leftHidden) return _compareExactNames(left, right);
      }
      return _compareSnapshotNames(left, right, profitability);
    });

    // The grid is virtualized by visible row, so even the full Processing
    // catalog can remain one continuous, lightweight scroll surface. Keeping
    // every filtered entry here avoids an extra page-size choice and the
    // disorienting Previous/Next hop that the other Recipe Books do not use.
    const pageCount = 1;
    const boundedPage = 0;
    final pageNames = filtered;
    return RecipeBookSnapshot(
      entries: List<RecipeBookEntry>.unmodifiable(
        pageNames.map((name) {
          final recipe = recipes[name]!;
          final isHidden = hiddenNames.contains(_fold(name));
          return RecipeBookEntry(
            mode: modeController.mode,
            name: name,
            recipe: recipe,
            favorite: favorites.contains(_listingIdentity(recipe)),
            selectedForDeletion: _containsFolded(_selectedForDeletion, name),
            hidden: isHidden,
            processingGroup:
                processingGroups[name] ?? ProcessingRecipeGroup.other,
            usedInCount: _displayUseCount(name),
            marketStock:
                !isHidden && (marketControlsVisible || _marketSort.sortsStock)
                ? marketStockFor(name)
                : null,
            profitability:
                !isHidden && (_profitableOnly || _marketSort.sortsProfit)
                ? quoteFor(name, recipe)
                : null,
          );
        }),
      ),
      filteredCount: filtered.length,
      poolCount: pool.length,
      page: boundedPage,
      pageCount: pageCount,
      groupCounts: List<RecipeBookGroupCount>.unmodifiable(
        ProcessingRecipeGroup.values
            .where(
              (group) =>
                  group == ProcessingRecipeGroup.all ||
                  (groupCounts[group] ?? 0) > 0,
            )
            .map(
              (group) => RecipeBookGroupCount(
                group: group,
                count: groupCounts[group] ?? 0,
              ),
            ),
      ),
    );
  }

  Recipe? recipeDefinitionFor(String name) => _foldedEntry(
    showHidden
        ? <String, Recipe>{...modeController.recipes, ..._hiddenRecipeMap()}
        : modeController.recipes,
    name,
  )?.value;

  Recipe? recipeFor(String name) {
    final recipe = recipeDefinitionFor(name);
    if (recipe == null) return null;
    final contextualVariant = _ingredientSearchMatch(name, recipe)?.variantId;
    return recipe.resolveVariant(
      _previewVariantOverrides[_fold(name)] ??
          contextualVariant ??
          _methodSearchVariantId(recipe) ??
          _gradeSearchEntry(
            name,
          )?.preferredVariantId(_savedRecipeVariantId(recipe)) ??
          modeController.selectedRecipeVariantId(name) ??
          _savedRecipeVariantId(recipe),
    );
  }

  String? selectedRecipeVariantId(String name) {
    final recipe = recipeDefinitionFor(name);
    if (recipe == null) return null;
    return _previewVariantOverrides[_fold(name)] ??
        _ingredientSearchMatch(name, recipe)?.variantId ??
        _methodSearchVariantId(recipe) ??
        _gradeSearchEntry(
          name,
        )?.preferredVariantId(_savedRecipeVariantId(recipe)) ??
        modeController.selectedRecipeVariantId(name) ??
        recipe.resolvedVariantId(_savedRecipeVariantId(recipe));
  }

  RecipeBookUseSnapshot usedInFor(String name) {
    final snapshot = _usageIndexForState().snapshotFor(
      name,
      currentMode: modeController.mode,
    );
    return displayUses(snapshot, catalogRepository);
  }

  /// Item search and the book must count identical formulas the same way.
  static RecipeBookUseSnapshot displayUses(
    RecipeBookUseSnapshot snapshot,
    CatalogRepository catalog,
  ) {
    if (!studioTrial || snapshot.entries.length < 2) return snapshot;
    return snapshot.groupCopies((recipe) => _identityOf(recipe, catalog));
  }

  bool canActivateUsedIn(RecipeBookUseEntry entry) =>
      !entry.hidden &&
      !isTemporarilyArchivedItem(entry.name, itemId: entry.recipe.marketId) &&
      entry.routes.any((route) => _canActivateUseRoute(entry, route)) &&
      (callingContext == RecipeBookCallingContext.planner ||
          (entry.mode == modeController.mode &&
              _poolExactName(entry.name) != null));

  RecipeBookActivation? activateUsedIn(
    RecipeBookUseEntry entry, {
    String? variantId,
  }) {
    if (!canActivateUsedIn(entry)) return null;
    final destination = modeController.owner.modes[entry.mode]!;
    RecipeBookUseRoute? route;
    final requestedVariantId = variantId?.trim();
    if (requestedVariantId != null && requestedVariantId.isNotEmpty) {
      for (final candidate in entry.routes) {
        if (_fold(candidate.variantId ?? '') == _fold(requestedVariantId)) {
          route = candidate;
          break;
        }
      }
      if (route == null) return null;
    } else {
      route = entry.preferredRoute(
        destination.selectedRecipeVariantId(entry.name),
      );
    }
    if (route == null || !_canActivateUseRoute(entry, route)) return null;
    final resolvedVariantId = route.variantId;
    final ingredientSelections = route.matches
        .map(
          (match) => RecipeTargetIngredientSelection(
            ingredientName: match.ingredientName,
            selectedIngredientName: match.selectedIngredientName,
            grade: match.grade,
          ),
        )
        .toList(growable: true);
    // An alternate target uses the choices from the single visible table.
    // Validate them against the destination rather than silently reverting.
    final displayed = entry.sharedTable;
    final chosenFormula = referenceFormulaForActivation(
      recipeBookUseRouteFormula(
        entry.name,
        displayed?.mode ?? entry.mode,
        displayed?.preferredRoute(route.variantId) ?? route,
      ),
    ).copyWith(mode: entry.mode);
    if (chosenFormula.ingredientChoiceNames.isNotEmpty) {
      List<RecipeTargetIngredientSelection> explicit;
      try {
        explicit = ingredientSelectionsForFormula(chosenFormula);
      } on StateError {
        return null;
      }
      for (final choice in explicit) {
        ingredientSelections.removeWhere(
          (old) => _fold(old.ingredientName) == _fold(choice.ingredientName),
        );
        ingredientSelections.add(choice);
      }
    }

    if (entry.mode == modeController.mode) {
      final exact = _poolExactName(entry.name);
      if (exact == null) return null;
      if (callingContext == RecipeBookCallingContext.bonus) {
        if (!destination.selectTargetVariant(
          exact,
          variantId: resolvedVariantId,
          bonus: true,
          ingredientSelections: ingredientSelections,
        )) {
          return null;
        }
      } else if (!destination.selectTargetVariant(
        exact,
        variantId: resolvedVariantId,
        ingredientSelections: ingredientSelections,
      )) {
        return null;
      }
      _clearUndo();
      return RecipeBookActivation(
        exactName: exact,
        context: callingContext,
        mode: entry.mode,
        variantId: resolvedVariantId,
      );
    }

    if (callingContext != RecipeBookCallingContext.planner ||
        !destination.selectTargetVariant(
          entry.name,
          variantId: resolvedVariantId,
          ingredientSelections: ingredientSelections,
        )) {
      return null;
    }
    destination.navigate('plan');
    _clearUndo();
    final activation = RecipeBookActivation(
      exactName: entry.name,
      context: callingContext,
      mode: entry.mode,
      variantId: resolvedVariantId,
    );
    modeController.owner.switchMode(entry.mode);
    return activation;
  }

  bool _canActivateUseRoute(
    RecipeBookUseEntry entry,
    RecipeBookUseRoute route,
  ) {
    final recipes = modeController.owner.modes[entry.mode]!.recipes;
    return route.matches.every(
      (match) => !isTemporarilyArchivedItem(
        match.selectedIngredientName,
        itemId: _foldedEntry(
          recipes,
          match.selectedIngredientName,
        )?.value.marketId,
      ),
    );
  }

  bool selectRecipeVariant(String name, String variantId) {
    _clearUndo();
    final removedPreviewOverride =
        _previewVariantOverrides.remove(_fold(name)) != null;
    final changed = modeController.selectRecipeVariant(
      recipeName: name,
      variantId: variantId,
    );
    if (changed) {
      _manualSearchVariantNames.add(_fold(name));
      _queryHits.clear();
    }
    if (removedPreviewOverride && !changed) notifyListeners();
    return changed;
  }

  bool isHiddenRecipe(String name) =>
      _foldedEntry(_hiddenRecipeMap(), name) != null;

  RecipeBookItemInfo? itemInfoFor(String name, {CraftMode? mode}) {
    if (!modeController.recipes.containsKey(name)) name = stableItemName(name);
    final preferredMode = mode ?? modeController.mode;
    var changed = false;
    for (final sourceMode in CraftMode.values) {
      final source = modeController.owner.modes[sourceMode]!.recipes;
      if (!identical(_itemInfoRecipeSources[sourceMode], source)) {
        _itemInfoRecipeSources[sourceMode] = source;
        changed = true;
      }
    }
    if (changed) _itemInfoCache.clear();
    final key = (name, preferredMode, showHidden);
    if (_itemInfoCache.containsKey(key)) {
      // Reinsertion keeps the most recently viewed references in the cache.
      final cached = _itemInfoCache.remove(key);
      _itemInfoCache[key] = cached;
      return cached;
    }
    final info = _buildItemInfo(name, preferredMode: preferredMode);
    _itemInfoCache[key] = info;
    if (_itemInfoCache.length > _itemInfoCacheLimit) {
      _itemInfoCache.remove(_itemInfoCache.keys.first);
    }
    return info;
  }

  RecipeBookItemInfo? _buildItemInfo(
    String name, {
    required CraftMode preferredMode,
  }) {
    final recipesByMode = <CraftMode, Map<String, Recipe>>{
      for (final mode in CraftMode.values)
        mode: showHidden
            ? <String, Recipe>{
                ...modeController.owner.modes[mode]!.recipes,
                ..._hiddenRecipeMapForMode(mode),
              }
            : modeController.owner.modes[mode]!.recipes,
    };
    final resolved = _itemInfoRecipe(
      name,
      recipesByMode,
      preferredMode: _sharedInformationMode(name, recipesByMode, preferredMode),
    );
    final resolvedName = resolved?.name ?? name;
    final resolvedMode = resolved?.mode ?? CraftMode.alchemy;
    final resolvedController = modeController.owner.modes[resolvedMode]!;
    final resolvedSource = resolvedController.resolveItemSource(
      resolvedName,
      recipe: resolved?.recipe,
    );
    final acquisitionRecipe = _withResolvedAcquisitionSource(
      name: resolvedName,
      recipe: resolved?.recipe,
      source: resolvedSource,
    );
    final consumerRecipes = recipesByMode.values.expand((recipes) {
      final consumerIndex = _processingConsumers(recipes);
      return (consumerIndex[_fold(name)] ?? const <String>[])
          .map((consumer) => _foldedEntry(recipes, consumer)?.value)
          .whereType<Recipe>();
    });
    final info = recipeBookInfoFor(
      name: resolvedName,
      recipe: acquisitionRecipe,
      searchTerms: _processingSearchTerms(resolvedName, mode: resolvedMode),
      consumerRecipes: consumerRecipes,
    );
    if (info == null) return null;
    final allFormulas = <RecipeBookFormula>[
      for (final sourceMode in <CraftMode>[
        preferredMode,
        ...CraftMode.values.where((mode) => mode != preferredMode),
      ])
        ...recipeBookFormulas(
          _foldedEntry(recipesByMode[sourceMode]!, resolvedName)?.value,
          mode: sourceMode,
        ),
    ];
    final completeInfo = info.copyWith(
      acquisitionFormulas: allFormulas.isEmpty
          ? info.acquisitionFormulas
          : allFormulas,
      craftUses: [
        for (final use in info.craftUses)
          use.copyWith(
            formulas: [
              for (final sourceMode in CraftMode.values)
                ...recipeBookFormulas(
                  _foldedEntry(recipesByMode[sourceMode]!, use.output)?.value,
                  mode: sourceMode,
                ),
            ],
          ),
      ],
    );
    final itemId =
        acquisitionRecipe?.marketId ??
        catalogRepository.bundledMarketId(resolvedName);
    var acquisition = resolvedController.resolveItemAcquisition(resolvedName);
    if (acquisition == null && itemId != null) {
      final matches = modeController.owner.plannerRules.acquisitionInfo.values
          .where((entry) => entry.itemId?.toString() == itemId)
          .toList(growable: false);
      if (matches.length == 1) {
        acquisition = resolvedController.resolveItemAcquisition(
          matches.single.canonicalName,
        );
      }
    }
    final researched = withResearchedAcquisition(
      withVisibleRecipeBookFormulas(
        completeInfo,
        itemIdFor: (candidate) =>
            _foldedEntry(
              resolvedController.recipes,
              candidate,
            )?.value.marketId ??
            catalogRepository.bundledMarketId(candidate),
      ),
      acquisition?.displayableSummaries ?? const <String>[],
      vendor: resolvedSource.vendor,
      location: resolvedSource.location,
      sourceNote: resolvedSource.sourceNote,
    );
    final exchangeMatches = exchangeItems.values
        .where(
          (item) =>
              _fold(item.name) == _fold(resolvedName) &&
              (itemId == null || item.id.toString() == itemId),
        )
        .toList();
    final shared = exchangeMatches.length == 1
        ? withExchangeReferenceInformation(researched, exchangeMatches.single)
        : researched;
    return withEstimatedRecipeBookOutputs(
      withPlainItemInformation(
        withReviewedReferenceFacts(
          withReadableRecipeBookSections(
            withReviewedUnlistedReferenceSources(
              shared,
              recipe: resolved?.recipe,
            ),
          ),
          itemId: itemId,
        ),
        itemId: itemId,
        reviewedRoutes: acquisition?.displayableSummaries,
      ),
      _estimatedOutputNames,
    );
  }

  // Bundled facts must not depend on which tab opened the shared item card.
  // Keep explicit per-mode edits/deletions and hidden-reference review local.
  CraftMode _sharedInformationMode(
    String name,
    Map<CraftMode, Map<String, Recipe>> recipesByMode,
    CraftMode preferredMode,
  ) {
    if (showHidden ||
        CraftMode.values.any(
          (mode) => modeController
              .owner
              .modes[mode]!
              .state
              .value
              .recipeEdits
              .keys
              .any((key) => _fold(key) == _fold(name)),
        )) {
      return preferredMode;
    }
    for (final mode in CraftMode.values) {
      final recipe = _foldedEntry(recipesByMode[mode]!, name)?.value;
      if (recipe != null &&
          recipe.isCraftable &&
          (recipe.type == mode.key ||
              mode == CraftMode.processing && recipe.method != null)) {
        return mode;
      }
    }
    return CraftMode.alchemy;
  }

  ResolvedAcquisitionRecipe? _itemInfoRecipe(
    String name,
    Map<CraftMode, Map<String, Recipe>> recipesByMode, {
    required CraftMode preferredMode,
  }) {
    final foldedName = _fold(name);
    final hidden = showHidden
        ? _foldedEntry(_hiddenRecipeMapForMode(preferredMode), name)
        : null;
    final suppressedModes = <CraftMode>{
      for (final mode in CraftMode.values)
        if (!(mode == preferredMode && hidden != null) &&
            modeController.owner.modes[mode]!.state.value.recipeEdits.entries
                .any(
                  (entry) =>
                      _fold(entry.key) == foldedName && entry.value == null,
                ))
          mode,
    };
    final preferredReference = _foldedEntry(
      recipesByMode[preferredMode]!,
      hidden?.key ?? name,
    );
    if (preferredReference != null &&
        isBrowsableRecipeBookReference(preferredReference.value)) {
      return ResolvedAcquisitionRecipe(
        name: preferredReference.key,
        recipe: preferredReference.value,
        mode: preferredMode,
      );
    }
    final resolved = resolveAcquisitionRecipe(
      name: hidden?.key ?? name,
      currentMode: preferredMode,
      recipesByMode: recipesByMode,
      suppressedModes: suppressedModes,
    );
    return resolved;
  }

  String? iconDataUriFor(String name) {
    return iconDataUriForMode(modeController.mode, name);
  }

  String? iconDataUriForMode(CraftMode mode, String name) {
    final aliases = modeController.owner.modes[mode]!.state.value.iconAliases;
    final alias = _foldedValue(aliases, name);
    return catalogRepository.iconDataUriAcrossModes(
      mode,
      name,
      aliases: alias == null ? const <String>[] : <String>[alias],
      preferCleanArtwork: true,
    );
  }

  void setSearch(String value) {
    if (search == value) return;
    _query = _RecipeBookQuery(value);
    _clearManualSearchSelections();
    _resetPageAndScroll(notify: false);
    _scheduleSearchRefresh();
  }

  /// Windows sends editable-text updates through the platform text-input
  /// channel. Rebuilding the complete modal synchronously from TextField's
  /// `onChanged` can race that update and restore the preceding editing value.
  /// A microtask is still part of the current platform callback, so defer the
  /// visual refresh to the next event-loop turn. The query itself remains
  /// authoritative immediately.
  void _scheduleSearchRefresh() {
    if (_searchRefreshScheduled) return;
    _searchRefreshScheduled = true;
    Timer.run(() {
      _searchRefreshScheduled = false;
      if (!_disposed) notifyListeners();
    });
  }

  void setFavoritesOnly(bool value) {
    if (favoritesOnly == value) return;
    _clearUndo();
    modeController.updateState(
      (state) => state.copyWith(bookFavoritesOnly: value),
      immediate: true,
    );
    _resetPageAndScroll(notify: false);
  }

  void setShowHidden(bool value) {
    if (_showHidden == value ||
        (value && (!canShowHidden || deleteSelectionMode))) {
      return;
    }
    _showHidden = value;
    _queryHits.clear();
    _usageIndex = null;
    if (!value && _previewName != null) {
      final hidden = _foldedEntry(_hiddenRecipeMap(), _previewName!);
      if (hidden != null) _previewName = null;
    }
    _resetPageAndScroll();
  }

  Future<void> restoreHiddenItem(String name, {CraftMode? mode}) async {
    if (!editorOptionsEnabled || _restoringHiddenName != null) return;
    final targetMode = mode ?? modeController.mode;
    final entry = _foldedEntry(_hiddenRecipeMapForMode(targetMode), name);
    if (entry == null) return;
    final exact = entry.key;
    _clearUndo();
    _restoringHiddenName = exact;
    _deletionError = null;
    notifyListeners();
    try {
      final owner = modeController.owner;
      await owner.updateDocumentDurably(
        (current) => const PlannerStateTransactions()
            .restoreHiddenItems(
              state: current,
              mode: targetMode,
              itemNames: <String>[exact],
            )
            .state,
      );
      _synchronizeDocumentSettings();
      _statusMessage = '$exact restored.';
      if (targetMode == modeController.mode &&
          _previewName != null &&
          _sameName(_previewName!, exact)) {
        _previewName = null;
      }
    } on Object catch (error) {
      _deletionError = '$exact could not be restored. $error';
    } finally {
      _restoringHiddenName = null;
      if (!_disposed) notifyListeners();
    }
  }

  void setSearchByIngredient(bool value) {
    if (searchByIngredient == value) return;
    _clearUndo();
    _clearManualSearchSelections();
    _resetPageAndScroll(notify: false);
    modeController.updateState(
      (state) => state.copyWith(bookSearchIngredients: value),
      immediate: true,
    );
  }

  void setDensity(RecipeBookDensity value) {
    if (!usesProcessingPaging || _density == value) return;
    _density = value;
    _resetPageAndScroll();
  }

  void setGroup(ProcessingRecipeGroup value) {
    if (!usesProcessingPaging || _group == value) return;
    _group = value;
    _resetPageAndScroll();
  }

  void setOutOfStockOnly(bool value) {
    if (!marketControlsVisible || _outOfStockOnly == value) return;
    _outOfStockOnly = value;
    _resetPageAndScroll();
  }

  void setIngredientsAvailableOnly(bool value) {
    if (!marketControlsVisible || _ingredientsAvailableOnly == value) return;
    _ingredientsAvailableOnly = value;
    _resetPageAndScroll();
  }

  void setProfitableOnly(bool value) {
    if (!marketControlsVisible || _profitableOnly == value) return;
    _profitableOnly = value;
    if (value) {
      _marketSort = RecipeBookMarketSort.profitHighToLow;
    } else if (_marketSort.sortsProfit) {
      _marketSort = RecipeBookMarketSort.none;
    }
    _resetPageAndScroll();
  }

  void setMarketSort(RecipeBookMarketSort value) {
    if (_marketSort == value) {
      return;
    }
    _marketSort = value;
    _resetPageAndScroll();
  }

  void hideMarket() {
    if (!marketControlsVisible) return;
    _marketChecked = false;
    _outOfStockOnly = false;
    _ingredientsAvailableOnly = false;
    _profitableOnly = false;
    _marketSort = RecipeBookMarketSort.none;
    _marketMessage = null;
    _resetPageAndScroll();
  }

  double? marketStockFor(String name) {
    final item = availabilityMarketFor(name, dependent: name);
    final now = DateTime.now();
    if (item != null) {
      return item.stockFor(now, sharedMarketFreshness)?.toDouble();
    }
    final market = modeController.state.value.market;
    // Retain offline callers' saved-stock behaviour. Live cards must not turn
    // expired or absent quotes into a known stock count (especially zero).
    final age = now.millisecondsSinceEpoch - market.fetchedAt;
    if (_availabilityMarket != null &&
        (market.fetchedAt <= 0 ||
            (_availabilityMarket!.sessionOnly &&
                market.fetchedAt <
                    _availabilityMarket!
                        .sessionStartedAt
                        .millisecondsSinceEpoch) ||
            age < 0 ||
            age > sharedMarketFreshness.inMilliseconds)) {
      return null;
    }
    return _foldedValue(market.stock, name);
  }

  bool showsMarketStockFor(String name) {
    final recipe = recipeDefinitionFor(name);
    return (marketControlsVisible || _marketSort.sortsStock) &&
        recipe != null &&
        !isBrowsableRecipeBookReference(recipe) &&
        !modeController.state.value.market.isItemUnlisted(name) &&
        modeController.resolveItemSource(name, recipe: recipe).npcPrice <= 0 &&
        _hasMarketId(name, recipe);
  }

  RecipeProfitabilityQuote? profitabilityFor(String name) {
    final recipe = recipeDefinitionFor(name);
    if (recipe == null) return null;
    return _calculateProfitability(recipe);
  }

  Future<void> checkMarket() async {
    final refresh = checkPrices;
    if (_marketLoading) return;
    if (refresh == null) {
      _marketChecked = true;
      _marketMessage =
          'Market checking is unavailable in this Recipe Book session.';
      notifyListeners();
      return;
    }
    final requests = <ModeFeatureController, List<String>>{
      modeController: _marketRefreshNames(),
      if (_searchesAllModes)
        for (final mode in CraftMode.values)
          if (mode != modeController.mode)
            modeController.owner.modes[mode]!: controllerForMode(
              mode,
            )._marketRefreshNames(),
    }..removeWhere((_, names) => names.isEmpty);
    if (requests.isEmpty) {
      _marketChecked = true;
      _marketMessage =
          'No market-listed recipe results are visible for this search.';
      notifyListeners();
      return;
    }
    _marketLoading = true;
    _marketChecked = true;
    _marketMessage = 'Checking current market stock...';
    notifyListeners();
    try {
      // Give Flutter enough time to paint the loading controls before a large
      // catalog is resolved and hundreds of market rows begin refreshing.
      await Future<void>.delayed(_marketLoadingLeadIn);
      final summaries = await Future.wait(
        requests.entries.map((request) async {
          final result = await refresh(
            PlannerMarketRequest(
              controller: request.key,
              materials: const [],
              materialNames: request.value,
            ),
          );
          request.key.replaceMarketValues(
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
          return result.summary;
        }),
      );
      _marketMessage = summaries.toSet().join(' ');
    } on Object catch (error) {
      _marketMessage =
          'Market check failed. Cached stock is still available. $error';
    } finally {
      _marketLoading = false;
      if (!_disposed) notifyListeners();
    }
  }

  void previousPage() {
    if (_page <= 0) return;
    _page -= 1;
    _resetScroll();
  }

  void nextPage() {
    final current = snapshot;
    if (!current.hasNextPage) return;
    _page += 1;
    _resetScroll();
  }

  void recordScrollOffset(double value) {
    if (!value.isFinite || value < 0) return;
    _scrollOffset = value;
    if (_availabilityMarket == null ||
        !(_marketSort.sortsAvailability ||
            _marketSort.sortsProfit ||
            _ingredientsAvailableOnly ||
            _profitableOnly)) {
      return;
    }
    _scrollIdle?.cancel();
    _scrollIdle = Timer(const Duration(milliseconds: 250), () {
      _scrollIdle = null;
      _flushMarketRefresh();
    });
  }

  void openPreview(String name, {CraftMode? mode}) {
    final requestedMode = mode ?? modeController.mode;
    final route = previewRoutesFor(name)
        .where((route) => route.equivalentModes.contains(requestedMode))
        .firstOrNull;
    final destination = route?.mode ?? requestedMode;
    final exact = controllerForMode(destination)._poolExactName(name);
    if (exact == null ||
        (_previewName == exact && _previewMode == destination)) {
      return;
    }
    if (_previewName != null) {
      previewController._previewVariantOverrides.remove(_fold(_previewName!));
    }
    _previewMode = destination;
    _previewName = exact;
    if (destination != requestedMode && route != null) {
      final source = controllerForMode(requestedMode);
      final selected = source.selectedRecipeVariantId(exact);
      final formula = recipeBookFormulas(
        source.recipeDefinitionFor(exact),
        mode: requestedMode,
      ).where((formula) => formula.variantId == selected).firstOrNull;
      if (formula != null) {
        final matching = route.formulas
            .where(
              (candidate) =>
                  recipeBookPreviewFormulaIdentity(candidate) ==
                  recipeBookPreviewFormulaIdentity(formula),
            )
            .firstOrNull;
        if (matching?.variantId != null) {
          controllerForMode(
            destination,
          )._previewVariantOverrides[_fold(exact)] = matching!.variantId!;
        }
      }
    }
    if (destination != modeController.mode) {
      controllerForMode(destination)._previewName = exact;
    }
    notifyListeners();
  }

  void closePreview() {
    if (_routeHost != null) {
      _routeHost!.closePreview();
      return;
    }
    if (_previewName == null) return;
    previewController._previewVariantOverrides.remove(_fold(_previewName!));
    if (_previewMode != null && _previewMode != modeController.mode) {
      _routeControllers[_previewMode]?._previewName = null;
    }
    _previewName = null;
    _previewMode = null;
    notifyListeners();
  }

  RecipeBookActivation? activate(
    String name, {
    bool useDisplayedIngredients = false,
  }) {
    if (_activationSuppressed) return null;
    final exact = _poolExactName(name);
    if (exact == null || _foldedEntry(_hiddenRecipeMap(), exact) != null) {
      return null;
    }
    final recipe = recipeDefinitionFor(exact);
    if (recipe == null || !recipe.isCraftable) return null;
    final context = _ingredientSearchMatch(exact, recipe);
    final gradeMatch = context == null ? _gradeSearchEntry(exact) : null;
    final previewVariant = _previewVariantOverrides[_fold(exact)];
    if (gradeMatch != null) {
      return activateUsedIn(gradeMatch, variantId: previewVariant);
    }
    if (useDisplayedIngredients) {
      final selected = _pricingStateFor(exact);
      modeController.updateState(
        (state) => state.copyWith(
          substituteChoices: selected.substituteChoices,
          ingredientGrades: selected.ingredientGrades,
        ),
        immediate: true,
      );
    }
    final methodVariant = previewVariant ?? _methodSearchVariantId(recipe);
    final ingredientSelections = context == null
        ? const <RecipeTargetIngredientSelection>[]
        : _targetIngredientSelections(exact, recipe, context);
    final changed = context == null && methodVariant == null
        ? switch (callingContext) {
            RecipeBookCallingContext.planner => modeController.selectTarget(
              exact,
            ),
            RecipeBookCallingContext.bonus => _selectBonusTarget(exact),
          }
        : modeController.selectTargetVariant(
            exact,
            variantId: previewVariant ?? context?.variantId ?? methodVariant,
            bonus: callingContext == RecipeBookCallingContext.bonus,
            ingredientSelections: ingredientSelections,
          );
    if (!changed) return null;
    _clearUndo();
    return RecipeBookActivation(
      exactName: exact,
      context: callingContext,
      mode: modeController.mode,
      variantId: modeController.selectedRecipeVariantId(exact),
    );
  }

  void toggleFavorite(String name) {
    final exact = _poolExactName(name);
    if (exact == null || _foldedEntry(_hiddenRecipeMap(), exact) != null) {
      return;
    }
    final recipe = recipeDefinitionFor(exact);
    if (recipe == null || !recipe.isCraftable) return;
    _clearUndo();
    final identity = _listingIdentity(recipe);
    final alreadyFavorite = _favoriteIdentities().contains(identity);
    // Keep existing saves readable without a migration. Removing a shared star
    // clears old equivalent copies atomically; adding stores one normal favorite.
    modeController.owner.updateDocument((document) {
      ModeState update(CraftMode mode) {
        final state = document.forMode(mode);
        if (!alreadyFavorite && mode != modeController.mode) return state;
        final book = controllerForMode(mode);
        final distinct = <String, String>{};
        for (final favorite in state.favoriteRecipes) {
          final savedRecipe = _foldedEntry(
            book.modeController.recipes,
            favorite,
          )?.value;
          if (alreadyFavorite &&
              savedRecipe != null &&
              _listingIdentity(savedRecipe) == identity) {
            continue;
          }
          final canonical = book._canonicalCraftableName(favorite) ?? favorite;
          distinct.putIfAbsent(_fold(canonical), () => canonical);
        }
        if (!alreadyFavorite) distinct[_fold(exact)] = exact;
        final sorted = distinct.values.toList()..sort(_compareExactNames);
        return listEquals(sorted, state.favoriteRecipes)
            ? state
            : state.copyWith(favoriteRecipes: sorted);
      }

      return document.copyWith(
        alchemy: update(CraftMode.alchemy),
        cooking: update(CraftMode.cooking),
        processing: update(CraftMode.processing),
      );
    }, immediate: true);
  }

  String _listingIdentity(Recipe recipe) =>
      _identityOf(recipe, catalogRepository);
  static String _identityOf(Recipe recipe, CatalogRepository catalog) =>
      recipeBookListingIdentity(
        recipe,
        marketId: recipe.marketId ?? catalog.bundledMarketId(recipe.name),
      );

  Set<String> _favoriteIdentities() => {
    for (final source in modeController.owner.modes.values)
      for (final name in source.state.value.favoriteRecipes)
        if (_foldedEntry(source.recipes, name)?.value case final Recipe recipe)
          if (recipe.isCraftable) _listingIdentity(recipe),
  };

  void beginDeleteSelection() {
    if (!deleteToolsEnabled || _deleteSelectionMode) return;
    _clearUndo();
    _showHidden = false;
    _deleteSelectionMode = true;
    _selectedForDeletion.clear();
    _statusMessage = null;
    notifyListeners();
  }

  void cancelDeleteSelection() {
    if (!_deleteSelectionMode && _selectedForDeletion.isEmpty) return;
    _deleteSelectionMode = false;
    _selectedForDeletion.clear();
    _deleteConfirmationVisible = false;
    _deletionError = null;
    notifyListeners();
  }

  void toggleDeleteSelection(String name) {
    if (!deleteSelectionMode) return;
    final exact = _poolExactName(name);
    if (exact == null) return;
    final recipe = recipeDefinitionFor(exact);
    if (recipe == null || !recipe.isCraftable) return;
    final existing = _foldedIn(_selectedForDeletion, exact);
    if (existing == null) {
      _selectedForDeletion.add(exact);
    } else {
      _selectedForDeletion.remove(existing);
    }
    _deletionError = null;
    notifyListeners();
  }

  void requestDeleteConfirmation() {
    if (!deleteSelectionMode || _selectedForDeletion.isEmpty) return;
    _deleteConfirmationVisible = true;
    _deletionError = null;
    notifyListeners();
  }

  void cancelDeleteConfirmation() {
    if (!_deleteConfirmationVisible || _deletionInProgress) return;
    _deleteConfirmationVisible = false;
    _deletionError = null;
    notifyListeners();
  }

  Future<RecipeBookDeletionOutcome?> confirmDeleteSelection() async {
    if (!deleteSelectionMode ||
        !_deleteConfirmationVisible ||
        _deletionInProgress ||
        _selectedForDeletion.isEmpty) {
      return null;
    }
    final names = _selectedForDeletion.toList()..sort(_compareExactNames);
    _deletionInProgress = true;
    _deletionError = null;
    notifyListeners();
    try {
      final outcome = await _deleteSelection(
        RecipeBookDeletionRequest(
          exactNames: List<String>.unmodifiable(names),
          expectedCount: names.length,
        ),
      );
      if (outcome.hiddenCount != names.length ||
          !_sameNameSet(outcome.hiddenNames, names)) {
        throw StateError(
          'Deletion completed for ${outcome.hiddenCount} of ${names.length} selected recipes.',
        );
      }
      _lastDeletion = outcome;
      _statusMessage = outcome.message;
      _deleteSelectionMode = false;
      _selectedForDeletion.clear();
      _deleteConfirmationVisible = false;
      _deletionError = null;
      _page = 0;
      _resetScroll(notify: false);
      return outcome;
    } on Object catch (error) {
      _deletionError =
          'The selected recipes were not hidden. Review the conflict and try again. $error';
      return null;
    } finally {
      _deletionInProgress = false;
      notifyListeners();
    }
  }

  Future<void> undoLastDeletion() async {
    final outcome = _lastDeletion;
    if (outcome == null || _deletionInProgress) return;
    _deletionInProgress = true;
    notifyListeners();
    try {
      await outcome.undo();
      _statusMessage = '${outcome.hiddenCount} processing recipes restored.';
      _lastDeletion = null;
      _deletionError = null;
    } on Object catch (error) {
      _deletionError = 'The deleted recipes could not be restored. $error';
    } finally {
      _deletionInProgress = false;
      notifyListeners();
    }
  }

  void synchronizeDocumentSettings() {
    if (!_synchronizeDocumentSettings()) return;
    notifyListeners();
  }

  bool _synchronizeDocumentSettings() {
    var changed = false;
    if ((!editorOptionsEnabled || totalHiddenItemCount == 0) && _showHidden) {
      _showHidden = false;
      _queryHits.clear();
      _usageIndex = null;
      changed = true;
    }
    if (!deleteToolsEnabled &&
        (_deleteSelectionMode ||
            _selectedForDeletion.isNotEmpty ||
            _deleteConfirmationVisible)) {
      _deleteSelectionMode = false;
      _selectedForDeletion.clear();
      _deleteConfirmationVisible = false;
      _deletionError = null;
      changed = true;
    }
    return changed;
  }

  List<String> substituteOptions(Ingredient ingredient) {
    final recipes = modeController.recipes;
    bool archived(String name) => isTemporarilyArchivedItem(
      name,
      itemId: _foldedEntry(recipes, name)?.value.marketId,
    );
    if (ingredient.options.isEmpty) {
      return archived(ingredient.name)
          ? const <String>[]
          : <String>[ingredient.name];
    }
    final unavailable = modeController.owner.plannerRules.legacyUnavailableItems
        .map(_fold)
        .toSet();
    final seen = <String>{};
    final result = <String>[];
    for (final option in ingredient.options) {
      final entry = _foldedEntry(recipes, option);
      if (entry == null ||
          unavailable.contains(_fold(option)) ||
          archived(option) ||
          !seen.add(_fold(entry.key))) {
        continue;
      }
      result.add(entry.key);
    }
    return result.isEmpty && !archived(ingredient.name)
        ? <String>[ingredient.name]
        : result;
  }

  String selectedSubstitute(String parentName, Ingredient ingredient) {
    final options = substituteOptions(ingredient);
    // A saved/reference-only formula can still show its original material,
    // without offering that archived material as a new selection.
    if (options.isEmpty) return ingredient.name;
    final key = _substituteDocumentKey(parentName, ingredient);
    final sessionKey = _searchSubstituteKey(parentName, ingredient);
    if (!_manualSearchSubstituteKeys.contains(sessionKey) &&
        _previewName != null &&
        _sameName(_previewName!, parentName)) {
      final recipe = recipeDefinitionFor(parentName);
      final context = recipe == null
          ? null
          : _ingredientSearchMatch(parentName, recipe);
      if (context != null &&
          _sameName(context.ingredientName, ingredient.name)) {
        final contextual = _foldedIn(options, context.selectedIngredientName);
        if (contextual != null) return contextual;
      }
    }
    final saved = _foldedValue(
      modeController.state.value.substituteChoices,
      key,
    );
    if (saved != null) {
      final selected = _foldedIn(options, saved);
      if (selected != null) return selected;
    }
    final base = _foldedIn(options, ingredient.name);
    return base ?? options.first;
  }

  void selectSubstitute({
    required String parentName,
    required Ingredient ingredient,
    required String selection,
  }) {
    if (_foldedIn(substituteOptions(ingredient), selection) == null) return;
    _clearUndo();
    _manualSearchSubstituteKeys.add(
      _searchSubstituteKey(parentName, ingredient),
    );
    modeController.selectSubstitute(
      parentName: parentName,
      ingredient: ingredient,
      selection: selection,
    );
  }

  List<String> qualityGrades({
    required String parentName,
    required Ingredient ingredient,
    required String selectedName,
  }) {
    return modeController.availableIngredientGrades(
      parentName: parentName,
      selectedName: selectedName,
    );
  }

  String selectedQuality({
    required String parentName,
    required Ingredient ingredient,
    required String selectedName,
  }) {
    return modeController.selectedIngredientGrade(
      parentName: parentName,
      ingredientName: ingredient.name,
      selectedName: selectedName,
    );
  }

  void selectQuality({
    required String parentName,
    required Ingredient ingredient,
    required String grade,
  }) {
    _clearUndo();
    modeController.selectIngredientGrade(
      parentName: parentName,
      ingredientName: ingredient.name,
      grade: grade,
    );
  }

  double substituteRatio(Ingredient ingredient, String selection) {
    final ratio = _foldedValue(ingredient.substituteRatios, selection);
    return ratio == null || ratio < .0001 ? 1 : ratio;
  }

  ProcessingRecipeGroup processingGroupFor(String name, Recipe recipe) {
    final alias = _processingAlias(name);
    final foldedName = _fold(name);
    final text = '$name $alias ${recipe.group ?? ''} ${recipe.method ?? ''}'
        .toLowerCase();
    bool hasAny(Iterable<String> values) =>
        values.any((value) => text.contains(value.toLowerCase()));
    if (foldedName == 'black stone powder') {
      return ProcessingRecipeGroup.alchemy;
    }
    if (RegExp(
      r'^pure (copper|gold|iron|lead|mythril|nickel|noc|platinum|silver|tin|titanium|vanadium|zinc) crystal$',
    ).hasMatch(foldedName)) {
      return ProcessingRecipeGroup.metals;
    }
    if (foldedName == 'concentrated boss crystal' ||
        RegExp(
          r'^concentrated (bheg|dim tree spirit|giath|griffon|karanda|kutum|leebur|muskan|nouver|offin tett|red nose|urugon) crystal$',
        ).hasMatch(foldedName)) {
      return ProcessingRecipeGroup.enhancement;
    }
    if (hasAny(const <String>[
      'Mystic Beast',
      'Mystical Beast',
      'Blessing of Mystic',
      'Remnants of Mystic',
    ])) {
      return ProcessingRecipeGroup.buffs;
    }
    if (hasAny(const <String>[
      'Cup of ',
      'Black Stone',
      'Black Gem',
      'Ancient Spirit Dust',
      'Caphras',
      'Magical Shard',
      'Hard Black Crystal Shard',
      'Sharp Black Crystal Shard',
      'Memory Fragment',
      'Origin of Dark Hunger',
      'Reform Stone',
      'Soul Fragment',
      'Fallen God',
      'Blackstar',
      'Sovereign',
      'Causality Shardstone',
      'Twilight of the End',
    ])) {
      return ProcessingRecipeGroup.enhancement;
    }
    if (hasAny(const <String>['Lightstone'])) {
      return ProcessingRecipeGroup.lightstones;
    }
    if (hasAny(const <String>[
      'Crystal',
      'Girin',
      'Bonghwang',
      'Haetae',
      "Ah'krad",
      'Olucas',
      'Elkarr',
      'Hoom',
      'Gervish',
      'Macalod',
    ])) {
      return ProcessingRecipeGroup.crystals;
    }
    if (hasAny(const <String>[
      'Draught',
      'Elixir',
      'Perfume',
      'Reagent',
      'Oil',
      'Solvent',
      'Polisher',
    ])) {
      return ProcessingRecipeGroup.alchemy;
    }
    if (hasAny(const <String>[
      'Flour',
      'Dough',
      'Cream',
      'Butter',
      'Cheese',
      'Cooking Honey',
      'Distilled Water',
      'Purified Water',
    ])) {
      return ProcessingRecipeGroup.cooking;
    }
    if (hasAny(const <String>['Plank', 'Plywood', 'Timber', 'Timber Square'])) {
      return ProcessingRecipeGroup.wood;
    }
    if (hasAny(const <String>['Ingot', 'Melted', 'Ore', 'Metal'])) {
      return ProcessingRecipeGroup.metals;
    }
    if (hasAny(const <String>[
      'Fabric',
      'Thread',
      'Yarn',
      'Leather',
      'Hide',
      'Pelt',
    ])) {
      return ProcessingRecipeGroup.cloth;
    }
    return ProcessingRecipeGroup.other;
  }

  void beginPointer(double x, double y) {
    _pointerOrigin = math.Point<double>(x, y);
    _activationSuppressed = false;
  }

  void updatePointer(double x, double y) {
    final origin = _pointerOrigin;
    if (origin == null || _activationSuppressed) return;
    final distance = origin.distanceTo(math.Point<double>(x, y));
    if (distance >= 7) _activationSuppressed = true;
  }

  void endPointer() {
    _pointerOrigin = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _activationSuppressed = false;
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _availabilitySubscription?.cancel();
    _availabilityRefresh?.cancel();
    _availabilityExpiry?.cancel();
    _scrollIdle?.cancel();
    for (final child in _routeControllers.values) {
      child.dispose();
    }
    _routeControllers.clear();
    _itemInfoCache.clear();
    _itemInfoRecipeSources.clear();
    for (final controller in modeController.owner.modes.values) {
      controller.state.removeListener(_documentStateChanged);
    }
    modeController.owner.deleteToolsEnabled.removeListener(
      _editorOptionsChanged,
    );
    modeController.owner.marketTax.removeListener(_marketTaxChanged);
    super.dispose();
  }

  bool _selectBonusTarget(String exact) {
    if (_sameName(modeController.state.value.bonusTarget, exact)) return true;
    modeController.updateState(
      (state) => state.copyWith(bonusTarget: exact),
      immediate: true,
    );
    return true;
  }

  RecipeBookUsageIndex _usageIndexForState() {
    final cached = _usageIndex;
    if (cached != null) return cached;
    final recipesByMode = <CraftMode, Map<String, Recipe>>{};
    final hiddenNamesByMode = <CraftMode, Set<String>>{};
    _usageRecipeSources.clear();
    for (final mode in CraftMode.values) {
      final visible = modeController.owner.modes[mode]!.recipes;
      _usageRecipeSources[mode] = visible;
      if (!showHidden) {
        recipesByMode[mode] = visible;
        continue;
      }
      final hidden = _hiddenRecipeMapForMode(mode);
      recipesByMode[mode] = hidden.isEmpty
          ? visible
          : Map<String, Recipe>.unmodifiable(<String, Recipe>{
              ...visible,
              ...hidden,
            });
      if (hidden.isNotEmpty) {
        hiddenNamesByMode[mode] = Set<String>.unmodifiable(
          hidden.keys.map(_fold),
        );
      }
    }
    return _usageIndex = RecipeBookUsageIndex.build(
      recipesByMode: recipesByMode,
      rules: modeController.owner.plannerRules,
      hiddenNamesByMode: hiddenNamesByMode,
    );
  }

  Map<String, Recipe> _hiddenRecipeMap() {
    final state = modeController.state.value;
    final cached = _hiddenRecipeCache;
    if (cached != null &&
        mapEquals(_hiddenRecipeEditsSource, state.recipeEdits) &&
        mapEquals(_hiddenIngredientMetaSource, state.ingredientMeta) &&
        setEquals(_hiddenItemsSource, state.hiddenItems)) {
      return cached;
    }

    final hiddenNames = <String>{
      ...state.hiddenItems.map(_fold),
      for (final entry in state.recipeEdits.entries)
        if (entry.value == null) _fold(entry.key),
    }..remove('');
    if (hiddenNames.isEmpty) {
      _hiddenRecipeEditsSource = state.recipeEdits;
      _hiddenIngredientMetaSource = state.ingredientMeta;
      _hiddenItemsSource = state.hiddenItems;
      return _hiddenRecipeCache = const <String, Recipe>{};
    }

    final restoredEdits = <String, RecipeState?>{
      for (final entry in state.recipeEdits.entries)
        if (!(entry.value == null && hiddenNames.contains(_fold(entry.key))))
          entry.key: entry.value,
    };
    final recoverable = modeController.owner.assembly.assembleRecipes(
      catalog: modeController.owner.catalog.forMode(modeController.mode),
      state: state.copyWith(
        hiddenItems: const <String>[],
        recipeEdits: restoredEdits,
      ),
      supportingData: modeController.owner.catalog.supportingData,
      sharedMetadata: modeController.owner.catalog.alchemy.metadata,
      mode: modeController.mode,
    );
    final result = <String, Recipe>{
      for (final entry in recoverable.entries)
        if (hiddenNames.contains(_fold(entry.key)) && entry.value.isCraftable)
          entry.key: entry.value,
    };
    _hiddenRecipeEditsSource = state.recipeEdits;
    _hiddenIngredientMetaSource = state.ingredientMeta;
    _hiddenItemsSource = state.hiddenItems;
    return _hiddenRecipeCache = Map<String, Recipe>.unmodifiable(result);
  }

  Map<String, Recipe> _hiddenRecipeMapForMode(CraftMode mode) {
    if (mode == modeController.mode) return _hiddenRecipeMap();
    final controller = modeController.owner.modes[mode]!;
    final state = controller.state.value;
    final hiddenNames = <String>{
      ...state.hiddenItems.map(_fold),
      for (final entry in state.recipeEdits.entries)
        if (entry.value == null) _fold(entry.key),
    }..remove('');
    if (hiddenNames.isEmpty) return const <String, Recipe>{};

    final restoredEdits = <String, RecipeState?>{
      for (final entry in state.recipeEdits.entries)
        if (!(entry.value == null && hiddenNames.contains(_fold(entry.key))))
          entry.key: entry.value,
    };
    final recoverable = modeController.owner.assembly.assembleRecipes(
      catalog: modeController.owner.catalog.forMode(mode),
      state: state.copyWith(
        hiddenItems: const <String>[],
        recipeEdits: restoredEdits,
      ),
      supportingData: modeController.owner.catalog.supportingData,
      sharedMetadata: modeController.owner.catalog.alchemy.metadata,
      mode: mode,
    );
    return Map<String, Recipe>.unmodifiable(<String, Recipe>{
      for (final entry in recoverable.entries)
        if (hiddenNames.contains(_fold(entry.key)) && entry.value.isCraftable)
          entry.key: entry.value,
    });
  }

  List<String> _poolNames(Map<String, Recipe> recipes) {
    if (identical(_poolRecipesSource, recipes)) return _poolNamesCache!;
    final values = <String, String>{};
    final candidates = <String>[
      if (callingContext == RecipeBookCallingContext.planner)
        ...modeController.craftableNames,
      if (callingContext == RecipeBookCallingContext.planner &&
          modeController.mode == CraftMode.processing)
        ...recipes.entries
            .where((entry) => isBrowsableRecipeBookReference(entry.value))
            .map((entry) => entry.key)
      else
        ...allowedTargets,
      if (showHidden) ..._hiddenRecipeMap().keys,
    ];
    for (final allowed in candidates) {
      final entry = _foldedEntry(recipes, allowed);
      if (entry == null ||
          isTemporarilyArchivedItem(entry.key, itemId: entry.value.marketId) ||
          // Keep acquisition facts available to item info, not as recipes.
          const {
            'item reform',
            'quest exchange',
          }.contains(_fold(entry.value.method ?? '')) ||
          (!entry.value.isCraftable &&
              !isBrowsableRecipeBookReference(entry.value))) {
        continue;
      }
      values.putIfAbsent(_fold(entry.key), () => entry.key);
    }
    final result = values.values.toList()..sort(_compareExactNames);
    _poolRecipesSource = recipes;
    return _poolNamesCache = List<String>.unmodifiable(result);
  }

  String? _poolExactName(String name) {
    final folded = _fold(name);
    final recipes = showHidden
        ? <String, Recipe>{...modeController.recipes, ..._hiddenRecipeMap()}
        : modeController.recipes;
    for (final candidate in _poolNames(recipes)) {
      if (_fold(candidate) == folded) return candidate;
    }
    return null;
  }

  String? _canonicalCraftableName(String name) {
    final folded = _fold(name);
    for (final candidate in modeController.craftableNames) {
      if (_fold(candidate) == folded) return candidate;
    }
    return null;
  }

  String? _savedRecipeVariantId(Recipe recipe) => _foldedValue(
    modeController.state.value.recipeVariantChoices,
    recipe.name,
  );

  _RecipeIngredientSearchMatch? _ingredientSearchMatch(
    String name,
    Recipe recipe,
  ) => searchByIngredient
      ? _evaluateSearch(name, recipe).ingredientContext
      : null;

  RecipeBookUseEntry? _gradeSearchEntry(String name) {
    if (!searchByIngredient ||
        search.trim().isEmpty ||
        _manualSearchVariantNames.contains(_fold(name))) {
      return null;
    }
    final index = _usageIndexForState();
    final term = search.trim();
    if (!identical(index, _gradeIndex) || term != _gradeQuery) {
      _gradeIndex = index;
      _gradeQuery = term;
      _gradeHits.clear();
      for (final entry in usedInFor(term).entries) {
        if (entry.mode == modeController.mode &&
            !entry.hidden &&
            entry.kinds.contains(RecipeBookUseKind.qualitySubstitute)) {
          _gradeHits.putIfAbsent(_fold(entry.name), () => entry);
        }
      }
    }
    return _gradeHits[_fold(name)];
  }

  String? _methodSearchVariantId(Recipe recipe) {
    final query = _query.nameText;
    if (searchByIngredient ||
        query.isEmpty ||
        _manualSearchVariantNames.contains(_fold(recipe.name))) {
      return null;
    }
    final matches = recipe.variants
        .where(
          (variant) => <String>[
            variant.method ?? '',
            variant.label,
            _typeLabel(variant.type),
          ].any((value) => _fold(value).contains(query)),
        )
        .toList();
    if (matches.isEmpty) return null;
    final preferred = recipe.variantById(
      modeController.selectedRecipeVariantId(recipe.name),
    );
    if (preferred != null && matches.contains(preferred)) return preferred.id;
    for (final variant in matches) {
      if (variant.batchMultiplier == (preferred?.batchMultiplier ?? 1)) {
        return variant.id;
      }
    }
    return matches.first.id;
  }

  _RecipeIngredientSearchMatch? _concreteIngredientSearchMatch(
    String name,
    Recipe recipe,
  ) {
    if (_manualSearchVariantNames.contains(_fold(name))) return null;
    final formulas = <_RecipeSearchFormula>[];
    if (recipe.variants.isEmpty) {
      formulas.add(
        _RecipeSearchFormula(
          variantId: null,
          variantRouteId: null,
          ingredients: recipe.ingredients,
        ),
      );
    } else {
      final preferredId =
          modeController.selectedRecipeVariantId(name) ??
          recipe.resolvedVariantId(_savedRecipeVariantId(recipe));
      final preferred = recipe.variantById(preferredId);
      if (preferred != null) {
        formulas.add(
          _RecipeSearchFormula(
            variantId: preferred.id,
            variantRouteId: preferred.routeId,
            ingredients: preferred.ingredients,
          ),
        );
      }
      final orderedVariants = <RecipeVariant>[
        for (final variant in recipe.variants)
          if (variant.batchMultiplier == preferred?.batchMultiplier) variant,
        for (final variant in recipe.variants)
          if (variant.batchMultiplier != preferred?.batchMultiplier) variant,
      ];
      for (final variant in orderedVariants) {
        if (preferred != null && _sameName(variant.id, preferred.id)) continue;
        formulas.add(
          _RecipeSearchFormula(
            variantId: variant.id,
            variantRouteId: variant.routeId,
            ingredients: variant.ingredients,
          ),
        );
      }
    }

    final matches = <_RecipeIngredientSearchMatch>[];
    for (var formulaIndex = 0; formulaIndex < formulas.length; formulaIndex++) {
      final formula = formulas[formulaIndex];
      for (
        var ingredientIndex = 0;
        ingredientIndex < formula.ingredients.length;
        ingredientIndex++
      ) {
        final ingredient = formula.ingredients[ingredientIndex];
        final options = substituteOptions(ingredient);
        for (var optionIndex = 0; optionIndex < options.length; optionIndex++) {
          final rank = _inputRank(options[optionIndex]);
          if (rank == null) continue;
          final candidate = _RecipeIngredientSearchMatch(
            variantId: formula.variantId,
            variantRouteId: formula.variantRouteId,
            ingredientName: ingredient.name,
            selectedIngredientName: options[optionIndex],
            rank: rank,
            formulaIndex: formulaIndex,
            ingredientIndex: ingredientIndex,
            optionIndex: optionIndex,
          );
          matches.add(candidate);
        }
      }
    }
    if (matches.isEmpty) return null;
    final bestRank = matches
        .map((candidate) => candidate.rank)
        .reduce(math.min);
    final unique = <String, _RecipeIngredientSearchMatch>{};
    for (final candidate in matches.where(
      (candidate) => candidate.rank == bestRank,
    )) {
      final key = candidate.selectionIdentity;
      final current = unique[key];
      if (current == null || candidate.precedes(current)) {
        unique[key] = candidate;
      }
    }
    if (unique.length != 1) return null;
    return unique.values.single;
  }

  List<RecipeTargetIngredientSelection> _targetIngredientSelections(
    String parentName,
    Recipe recipe,
    _RecipeIngredientSearchMatch context,
  ) {
    final effectiveRecipe = recipe.resolveVariant(context.variantId);
    Ingredient? ingredient;
    for (final candidate in effectiveRecipe.ingredients) {
      if (_sameName(candidate.name, context.ingredientName)) {
        ingredient = candidate;
        break;
      }
    }
    if (ingredient == null) return const <RecipeTargetIngredientSelection>[];
    final options = substituteOptions(ingredient);
    final sessionKey = _searchSubstituteKey(parentName, ingredient);
    final selected = _manualSearchSubstituteKeys.contains(sessionKey)
        ? selectedSubstitute(parentName, ingredient)
        : _foldedIn(options, context.selectedIngredientName) ??
              selectedSubstitute(parentName, ingredient);
    final grade = modeController.selectedIngredientGrade(
      parentName: parentName,
      ingredientName: ingredient.name,
      selectedName: selected,
    );
    return <RecipeTargetIngredientSelection>[
      RecipeTargetIngredientSelection(
        ingredientName: ingredient.name,
        selectedIngredientName: selected,
        grade: grade,
      ),
    ];
  }

  String _substituteDocumentKey(String parentName, Ingredient ingredient) =>
      'recipe:$parentName:${ingredient.substituteGroup ?? ingredient.name}';

  String _searchSubstituteKey(String parentName, Ingredient ingredient) =>
      '${_fold(parentName)}\u0000${_fold(ingredient.substituteGroup ?? ingredient.name)}';

  void _clearManualSearchSelections() {
    _queryHits.clear();
    _availabilityCache.clear();
    _profitCache.clear();
    _selectionCache.clear();
    _alternativesCache.clear();
    _manualSearchSubstituteKeys.clear();
    _manualSearchVariantNames.clear();
  }

  // A term can be present in hundreds of recipes. Normalize the small
  // set of actual input names once, instead of once per input per keypress.
  List<String> _indexedNames(Ingredient ingredient) =>
      _searchInputs.putIfAbsent(
        ingredient,
        () => [
          if (ingredient.substituteGroup != null) ingredient.substituteGroup!,
          for (final candidate in <String>{
            ingredient.name,
            ...ingredient.options,
            ...ingredient.substituteRatios.keys,
          })
            if (!isTemporarilyArchivedItem(
              candidate,
              itemId: _foldedEntry(
                modeController.recipes,
                candidate,
              )?.value.marketId,
            ))
              candidate,
        ],
      );

  bool _matchesAlias(String name) {
    final aliases = _searchAliases.putIfAbsent(
      name,
      () => _processingSearchTerms(
        name,
      ).map(_fold).where((term) => term.isNotEmpty).toList(growable: false),
    );
    if (aliases.isEmpty) return false;
    return aliases.any((term) => term.contains(_query.folded)) ||
        (_query.tokens.isNotEmpty &&
            _query.tokens.every(
              (token) => aliases.any((term) => term.contains(token)),
            ));
  }

  _RecipeSearchEvaluation _evaluateSearch(String name, Recipe recipe) {
    if (search.isEmpty || name != recipe.name) {
      return _matchRecipe(name, recipe);
    }
    return _queryHits.putIfAbsent(recipe, () => _matchRecipe(name, recipe));
  }

  _RecipeSearchEvaluation _matchRecipe(String name, Recipe recipe) {
    final query = searchByIngredient ? _query.folded : _query.nameText;
    if (query.isEmpty) return const _RecipeSearchEvaluation(matches: true);
    // Match the recipe itself. Its inputs belong in Details, even when the
    // input has a craftable recipe of its own.
    if (!searchByIngredient && _query.matchesName(name)) {
      return const _RecipeSearchEvaluation(matches: true);
    }
    final direct = <String>[
      if (searchByIngredient) name,
      recipe.group ?? '',
      recipe.method ?? '',
      _typeLabel(recipe.type),
      if (!searchByIngredient)
        for (final variant in recipe.variants) ...[
          variant.method ?? '',
          variant.label,
          _typeLabel(variant.type),
        ],
    ];
    if (direct.any(
      (value) =>
          _fold(value).contains(query) ||
          itemDisplayName(value).toLowerCase().contains(query),
    )) {
      return const _RecipeSearchEvaluation(matches: true);
    }
    if (modeController.mode == CraftMode.processing &&
        (searchByIngredient
            ? _matchesAlias(name)
            : _processingSearchTerms(name).any(_query.matchesName))) {
      return const _RecipeSearchEvaluation(matches: true);
    }
    if (searchByIngredient) {
      var ingredientVisible = false;
      for (final ingredient in _allRecipeIngredients(recipe)) {
        final values = _indexedNames(ingredient);
        if (values.any((value) => _inputRank(value) != null) ||
            (modeController.mode == CraftMode.processing &&
                values.any(_matchesAlias))) {
          ingredientVisible = true;
          break;
        }
      }
      if (!ingredientVisible) {
        return _RecipeSearchEvaluation(
          matches: _gradeSearchEntry(name) != null,
        );
      }
      return _RecipeSearchEvaluation(
        matches: true,
        ingredientContext: _concreteIngredientSearchMatch(name, recipe),
      );
    }
    return const _RecipeSearchEvaluation(matches: false);
  }

  List<String> _marketRefreshNames() {
    final recipes = modeController.recipes;
    final pool = _poolNames(recipes);
    final processingGroups = _processingGroups(recipes);
    final favorites = _favoriteIdentities();
    final namesByFolded = <String, String>{};
    for (final name in pool) {
      final recipe = recipes[name]!;
      if (favoritesOnly && !favorites.contains(_listingIdentity(recipe))) {
        continue;
      }
      if ((usesProcessingPaging ||
              (_routeHost?.usesProcessingPaging ?? false)) &&
          _group != ProcessingRecipeGroup.all &&
          processingGroups[name] != _group) {
        continue;
      }
      if (!_evaluateSearch(name, recipe).matches) continue;
      for (final marketName in _profitabilityCalculator.directMarketItemNames(
        recipe: recipe,
        recipes: recipes,
        state: _pricingStateFor(name),
        rules: modeController.owner.plannerRules,
        selectedVariantId: selectedRecipeVariantId(name),
      )) {
        final item = _foldedEntry(recipes, marketName)?.value;
        if (_hasMarketId(marketName, item)) {
          namesByFolded.putIfAbsent(_fold(marketName), () => marketName);
        }
      }
    }
    final names = namesByFolded.values.toList(growable: false);
    names.sort(_compareExactNames);
    return List<String>.unmodifiable(names);
  }

  bool _knownOutOfStock(String name) {
    final stock = marketStockFor(name);
    return stock != null && stock <= 0;
  }

  int _compareSnapshotNames(
    String left,
    String right,
    Map<String, RecipeProfitabilityQuote> profitability,
  ) {
    if (_marketSort == RecipeBookMarketSort.none) {
      return _compareExactNames(left, right);
    }
    if (_marketSort.sortsAvailability) {
      final compared = availabilityFor(left).compareTo(availabilityFor(right));
      if (compared != 0) return compared;
      if (!_marketSort.sortsProfit) return _compareExactNames(left, right);
    }
    if (_marketSort.sortsProfit) {
      final leftQuote = profitability[left];
      final rightQuote = profitability[right];
      final leftProfit = leftQuote?.isAvailable == true
          ? leftQuote!.profitPerCraft!
          : null;
      final rightProfit = rightQuote?.isAvailable == true
          ? rightQuote!.profitPerCraft!
          : null;
      final compared = _compareOptionalNumber(
        leftProfit,
        rightProfit,
        ascending: _marketSort == RecipeBookMarketSort.profitLowToHigh,
      );
      if (compared != 0) return compared;
    } else {
      final compared = _compareOptionalNumber(
        marketStockFor(left),
        marketStockFor(right),
        ascending: _marketSort == RecipeBookMarketSort.stockLowToHigh,
      );
      if (compared != 0) return compared;
    }
    return _compareExactNames(left, right);
  }

  RecipeProfitabilityQuote _calculateProfitability(Recipe recipe) {
    _prepareAvailability();
    final key =
        '${recipe.name}:${selectedRecipeVariantId(recipe.name)}:$searchByIngredient:$search';
    return _profitCache.putIfAbsent(
      key,
      () => _profitabilityCalculator.calculate(
        recipe: recipe,
        recipes: modeController.recipes,
        state: modeController.state.value,
        rules: modeController.owner.plannerRules,
        marketTax: modeController.owner.marketTax.value,
        selectedVariantId: selectedRecipeVariantId(recipe.name),
        resolvedIngredients: [
          for (final row in availabilityFor(recipe.name).ingredients)
            RecipeProfitabilityInput(
              originalName: row.ingredient.name,
              selectedName: row.name,
              grade: row.grade,
              quantity: row.quantity,
            ),
        ],
        marketPriceFor: (name) =>
            _cardMarketPrice(name, dependent: recipe.name),
      ),
    );
  }

  bool _hasProfitabilityMarketIds(Recipe recipe, Map<String, Recipe> recipes) =>
      _cardIdentity(recipe.name).marketId != null &&
      availabilityFor(
        recipe.name,
      ).ingredients.every((row) => row.npc || row.marketable);

  bool _hasMarketId(String name, Recipe? recipe) {
    bool valid(String? value) {
      if (value == null) return false;
      final parsed = int.tryParse(value.trim());
      return parsed != null && parsed > 0;
    }

    if (valid(recipe?.marketId)) return true;
    final metadata = _foldedValue(
      modeController.state.value.ingredientMeta,
      name,
    );
    if (valid(metadata?.marketId)) return true;
    return valid(catalogRepository.bundledMarketId(name));
  }

  Map<String, List<String>> _processingConsumers(Map<String, Recipe> recipes) {
    final cached = _processingConsumerIndexes[recipes];
    if (cached != null) return cached;
    final index = <String, Set<String>>{};
    for (final entry in recipes.entries) {
      if (!entry.value.isCraftable ||
          isTemporarilyArchivedItem(entry.key, itemId: entry.value.marketId)) {
        continue;
      }
      for (final ingredient in _allRecipeIngredients(entry.value)) {
        final referenced = <String>{
          ingredient.name,
          ...ingredient.options,
          ...ingredient.substituteRatios.keys,
        };
        for (final value in referenced) {
          final folded = _fold(value);
          if (folded.isEmpty) continue;
          index.putIfAbsent(folded, () => <String>{}).add(entry.key);
        }
      }
    }
    final immutable = Map<String, List<String>>.unmodifiable({
      for (final entry in index.entries)
        entry.key: List<String>.unmodifiable(entry.value),
    });
    _processingConsumerIndexes[recipes] = immutable;
    return immutable;
  }

  Map<String, ProcessingRecipeGroup> _processingGroups(
    Map<String, Recipe> recipes,
  ) {
    final cached = _processingGroupIndexes[recipes];
    if (cached != null) return cached;
    final groups = Map<String, ProcessingRecipeGroup>.unmodifiable({
      for (final entry in recipes.entries)
        entry.key: processingGroupFor(entry.key, entry.value),
    });
    _processingGroupIndexes[recipes] = groups;
    return groups;
  }

  Iterable<String> _processingSearchTerms(
    String name, {
    CraftMode? mode,
  }) sync* {
    if (itemDisplayName(name) != name) yield itemDisplayName(name);
    final alias = _processingAlias(name);
    if (alias.isNotEmpty) yield alias;
    final metadataController =
        modeController.owner.modes[mode ?? modeController.mode]!;
    final metadata = _foldedValue(
      metadataController.state.value.ingredientMeta,
      name,
    );
    final keywords = metadata?.searchKeywords;
    if (keywords != null) {
      yield* keywords.split(RegExp(r'[,;\r\n]+')).map((value) => value.trim());
    }
  }

  String _processingAlias(String name) =>
      _foldedValue(catalogRepository.snapshot.processing.searchAliases, name) ??
      '';

  final _inputNames = <String, (String, String)>{};
  int? _inputRank(String value) {
    final text = _inputNames.putIfAbsent(
      value,
      () => (_searchText(_fold(value)), _searchText(itemDisplayName(value))),
    );
    return _query.ingredientRank(text.$1) ?? _query.ingredientRank(text.$2);
  }

  void _resetPageAndScroll({bool notify = true}) {
    _page = 0;
    _resetScroll(notify: notify);
  }

  void _resetScroll({bool notify = true}) {
    _scrollOffset = 0;
    _scrollResetRevision += 1;
    if (notify) notifyListeners();
  }

  void _clearUndo() {
    _lastDeletion = null;
  }

  void _documentStateChanged() {
    _queryHits.clear();
    _searchInputs.clear();
    _inputNames.clear();
    _searchAliases.clear();
    // Cross-mode identity edits also affect the shared card resolver.
    _identityCache.clear();
    _selectionCache.clear();
    _alternativesCache.clear();
    _availabilityCache.clear();
    _profitCache.clear();
    _marketDependents.clear();
    if (_usageIndex != null &&
        CraftMode.values.any(
          (mode) => !identical(
            _usageRecipeSources[mode],
            modeController.owner.modes[mode]!.recipes,
          ),
        )) {
      _usageIndex = null;
      _usageRecipeSources.clear();
    }
    if (_documentRefreshScheduled) return;
    _documentRefreshScheduled = true;
    // A ModeFeatureController notifies while its new state is committed but
    // before its derived plan is replaced. Defer the notification until that
    // commit has fully unwound. The next build owns projection work; eagerly
    // constructing [snapshot] here would calculate every reverse-use count
    // twice. [snapshot] already bounds its displayed page without mutating
    // this controller.
    scheduleMicrotask(() {
      _documentRefreshScheduled = false;
      if (_disposed) return;
      _synchronizeDocumentSettings();
      final exactPreview = _previewName == null
          ? null
          : previewController._poolExactName(_previewName!);
      if (_previewName != null && exactPreview == null) _previewName = null;
      notifyListeners();
    });
  }

  void _editorOptionsChanged() {
    _queryHits.clear();
    _usageIndex = null;
    _synchronizeDocumentSettings();
    notifyListeners();
  }

  void _marketTaxChanged() {
    _profitCache.clear();
    _documentStateChanged();
  }

  void _availabilityChanged() {
    notifyListeners();
    final host = _routeHost;
    if (host != null && host._searchesAllModes) host.notifyListeners();
  }

  Set<String> get _estimatedOutputNames {
    final cached = _estimatedOutputNamesCache;
    if (cached != null) return cached;
    final review =
        modeController.owner.catalog.supportingData['edaniaPartIiReview'];
    final inferred = review is Map<String, Object?>
        ? review['inferredProcessingOutputs']
        : null;
    final names = <String>{};
    final informationReview = modeController
        .owner
        .catalog
        .supportingData['verifiedItemInformationReview'];
    final estimated = informationReview is Map<String, Object?>
        ? informationReview['estimatedOutputs']
        : null;
    if (estimated is List<Object?>) {
      names.addAll(estimated.whereType<String>().map(_fold));
    }
    if (inferred is List<Object?>) {
      for (final record in inferred) {
        if (record is! Map<String, Object?>) continue;
        final name = record['name'];
        if (name is String && name.trim().isNotEmpty) names.add(_fold(name));
      }
    }
    return _estimatedOutputNamesCache = Set<String>.unmodifiable(names);
  }
}

Recipe? _withResolvedAcquisitionSource({
  required String name,
  required Recipe? recipe,
  required ResolvedSourceInfo source,
}) {
  final sourceNote = source.sourceNote ?? recipe?.sourceNote;
  final vendor = source.vendor ?? recipe?.vendor;
  final location = source.location ?? recipe?.location;
  final npcPrice = source.npcPrice > 0
      ? source.npcPrice
      : recipe?.npcPrice ?? 0;
  if (recipe == null &&
      sourceNote == null &&
      vendor == null &&
      location == null &&
      npcPrice <= 0) {
    return null;
  }
  if (recipe != null &&
      sourceNote == recipe.sourceNote &&
      vendor == recipe.vendor &&
      location == recipe.location &&
      npcPrice == recipe.npcPrice) {
    return recipe;
  }
  return Recipe(
    name: recipe?.name ?? name,
    type: recipe?.type ?? 'gathered',
    baseOutput: recipe?.baseOutput ?? 1,
    group: recipe?.group,
    method: recipe?.method,
    ingredients: recipe?.ingredients ?? const <Ingredient>[],
    marketId: recipe?.marketId,
    sourceNote: sourceNote,
    vendor: vendor,
    location: location,
    npcPrice: npcPrice,
    qualityBase: recipe?.qualityBase,
    qualityGrade: recipe?.qualityGrade,
    outputMinimum: recipe?.outputMinimum,
    outputMaximum: recipe?.outputMaximum,
    role: recipe?.role ?? RecipeRole.production,
    variants: recipe?.variants ?? const <RecipeVariant>[],
    defaultVariantId: recipe?.defaultVariantId,
  );
}

/// Default all-or-nothing Processing hide/delete orchestration.
///
/// Every selected name passes through the shared state transaction before the
/// assembled snapshot is committed. The source document is retained as the
/// session undo value.
final class TransactionalRecipeBookDeletion {
  const TransactionalRecipeBookDeletion({required this.modeController});

  final ModeFeatureController modeController;

  Future<RecipeBookDeletionOutcome> call(
    RecipeBookDeletionRequest request,
  ) async {
    if (modeController.mode != CraftMode.processing ||
        !modeController.owner.documentSnapshot.showDeleteTools) {
      throw const StateTransactionFailure(
        'delete-tools-disabled',
        'Processing delete tools are disabled.',
      );
    }
    if (request.exactNames.length != request.expectedCount ||
        request.expectedCount <= 0) {
      throw const StateTransactionFailure(
        'selection-count-changed',
        'The deletion selection changed before confirmation.',
      );
    }
    final selected = request.exactNames.map(_fold).toSet();
    if (selected.length != request.expectedCount) {
      throw const StateTransactionFailure(
        'duplicate-selection',
        'The deletion selection contains duplicate recipes.',
      );
    }
    final available = modeController.craftableNames;
    final fallback = available.where((name) => !selected.contains(_fold(name)));
    if (fallback.isEmpty) {
      throw const StateTransactionFailure(
        'no-repair-target',
        'At least one Processing recipe must remain as a repair target.',
      );
    }

    final owner = modeController.owner;
    final before = owner.documentSnapshot;
    var working = before;
    var pending = List<String>.of(request.exactNames);
    final transactions = const PlannerStateTransactions();
    StateTransactionFailure? lastFailure;
    while (pending.isNotEmpty) {
      var progressed = false;
      final deferred = <String>[];
      for (final name in pending) {
        try {
          final result = transactions.hideRecipeBookItem(
            state: working,
            mode: CraftMode.processing,
            itemName: name,
            fallbackTarget: fallback.first,
            additionallyHiddenRecipes: request.exactNames,
          );
          working = result.state;
          progressed = true;
        } on StateTransactionFailure catch (failure) {
          lastFailure = failure;
          deferred.add(name);
        }
      }
      if (!progressed) {
        throw lastFailure ??
            const StateTransactionFailure(
              'delete-conflict',
              'The selected recipes could not be hidden transactionally.',
            );
      }
      pending = deferred;
    }

    await owner.updateDocumentDurably((_) => working);
    final hidden = List<String>.unmodifiable(
      List<String>.of(request.exactNames)..sort(_compareExactNames),
    );
    return RecipeBookDeletionOutcome(
      hiddenNames: hidden,
      message:
          '${hidden.length} processing ${hidden.length == 1 ? 'recipe' : 'recipes'} hidden.',
      undo: () async {
        await owner.updateDocumentDurably((current) {
          final source = current.processing;
          final remainingHidden = Set<String>.of(source.hiddenItems)
            ..removeWhere((name) => _containsFolded(hidden, name));
          final committed = working.processing;
          final restored = source.copyWith(
            hiddenItems: remainingHidden,
            target: _sameName(source.target, committed.target)
                ? before.processing.target
                : source.target,
            bonusTarget: _sameName(source.bonusTarget, committed.bonusTarget)
                ? before.processing.bonusTarget
                : source.bonusTarget,
          );
          return _replaceMode(current, CraftMode.processing, restored);
        });
      },
    );
  }
}

PlannerState _replaceMode(
  PlannerState state,
  CraftMode mode,
  ModeState value,
) => switch (mode) {
  CraftMode.alchemy => state.copyWith(alchemy: value),
  CraftMode.cooking => state.copyWith(cooking: value),
  CraftMode.processing => state.copyWith(processing: value),
};

String _typeLabel(String type) => type
    .split('_')
    .where((part) => part.isNotEmpty)
    .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
    .join(' ');

String _fold(String value) => stableItemName(value).trim().toLowerCase();

bool _sameName(String left, String right) => _fold(left) == _fold(right);

int _compareExactNames(String left, String right) {
  final folded = _fold(left).compareTo(_fold(right));
  return folded != 0 ? folded : left.compareTo(right);
}

int _compareOptionalNumber(
  double? left,
  double? right, {
  required bool ascending,
}) {
  if (left == null && right == null) return 0;
  if (left == null) return 1;
  if (right == null) return -1;
  return ascending ? left.compareTo(right) : right.compareTo(left);
}

MapEntry<String, T>? _foldedEntry<T>(Map<String, T> values, String name) {
  final exact = values[name];
  if (exact != null) return MapEntry<String, T>(name, exact);
  final folded = _fold(name);
  for (final entry in values.entries) {
    if (_fold(entry.key) == folded) return entry;
  }
  return null;
}

T? _foldedValue<T>(Map<String, T> values, String name) =>
    _foldedEntry(values, name)?.value;

String? _foldedIn(Iterable<String> values, String name) {
  final folded = _fold(name);
  for (final value in values) {
    if (_fold(value) == folded) return value;
  }
  return null;
}

bool _containsFolded(Iterable<String> values, String name) =>
    _foldedIn(values, name) != null;

String _searchText(String s) =>
    s.toLowerCase().replaceAll("'", '').replaceAll('’', '');

final class _RecipeSearchFormula {
  const _RecipeSearchFormula({
    required this.variantId,
    required this.variantRouteId,
    required this.ingredients,
  });

  final String? variantId;
  final String? variantRouteId;
  final List<Ingredient> ingredients;
}

final class _RecipeBookQuery {
  _RecipeBookQuery(this.raw);

  final String raw;
  late final String folded = _fold(raw);
  late final List<String> tokens = folded
      .split(RegExp(r'[\s\-_/:;,\.\[\]\(\)\\]+'))
      .where((token) => token.length >= 2)
      .toList(growable: false);
  late final String nameText = folded
      .replaceFirst(RegExp(r'\*+$'), '')
      .trimRight()
      .replaceAll(RegExp(r'\s+'), ' ');
  late final List<String> _words = _searchText(nameText).split(' ');
  late final String _ingredient = _searchText(
    folded,
  ).replaceAll(RegExp(r'\s+'), ' ');
  late final List<String> _ingredientWords = _ingredient.split(' ');

  // The result filter and the variant selection must agree on one input.
  // Never combine a word from one ingredient with a word from another.
  int? ingredientRank(String candidate) {
    if (_ingredient.isEmpty) return null;
    if (candidate == _ingredient) return 0;
    if (candidate.startsWith(_ingredient)) return 1;
    if (candidate.contains(_ingredient)) return 2;
    if (_ingredientWords.length > 1 &&
        _ingredientWords.every(candidate.contains)) {
      return 3;
    }
    return null;
  }

  bool matchesName(String name) =>
      _words.first.isNotEmpty &&
      _words.every(_searchText(itemDisplayName(name)).contains);
}

final class _RecipeSearchEvaluation {
  const _RecipeSearchEvaluation({
    required this.matches,
    this.ingredientContext,
  });

  final bool matches;
  final _RecipeIngredientSearchMatch? ingredientContext;
}

final class _RecipeIngredientSearchMatch {
  const _RecipeIngredientSearchMatch({
    required this.variantId,
    required this.variantRouteId,
    required this.ingredientName,
    required this.selectedIngredientName,
    required this.rank,
    required this.formulaIndex,
    required this.ingredientIndex,
    required this.optionIndex,
  });

  final String? variantId;
  final String? variantRouteId;
  final String ingredientName;
  final String selectedIngredientName;
  final int rank;
  final int formulaIndex;
  final int ingredientIndex;
  final int optionIndex;

  String get selectionIdentity => <String>[
    _fold(variantRouteId ?? variantId ?? 'base'),
    _fold(ingredientName),
    _fold(selectedIngredientName),
  ].join('\u0000');

  bool precedes(_RecipeIngredientSearchMatch other) {
    if (rank != other.rank) return rank < other.rank;
    if (formulaIndex != other.formulaIndex) {
      return formulaIndex < other.formulaIndex;
    }
    if (ingredientIndex != other.ingredientIndex) {
      return ingredientIndex < other.ingredientIndex;
    }
    return optionIndex < other.optionIndex;
  }
}

Iterable<Ingredient> _allRecipeIngredients(Recipe recipe) sync* {
  yield* recipe.ingredients;
  for (final variant in recipe.variants) {
    yield* variant.ingredients;
  }
}

bool _sameNameSet(Iterable<String> left, Iterable<String> right) {
  final leftSet = left.map(_fold).toSet();
  final rightSet = right.map(_fold).toSet();
  return setEquals(leftSet, rightSet);
}
