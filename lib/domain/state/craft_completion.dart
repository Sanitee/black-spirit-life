import 'dart:convert';

import '../models/craft_mode.dart';
import '../planner/planner_models.dart' as planning;
import 'actual_batch_output.dart';
import 'inventory_storage.dart';
import 'planner_state.dart';
import 'state_copy.dart';

const craftCreditsKey = 'craftCompletionCredits';
const _historyKey = 'craftCompletionUndo';
const inventoryBatchVersionKey = 'inventoryBatchVersion';

/// Newly crafted stock still counts toward the active queue when the user is
/// ignoring stock owned before starting it. Never count the same output twice.
Map<String, double> craftCredits(ModeState state, {String? target, int? want}) {
  final saved = _contexts(
    state,
  )[_contextKey(target ?? state.target, want ?? state.want)];
  return {
    for (final entry in _amounts(saved).entries)
      entry.key: entry.value.clamp(0, _amount(state.inventory, entry.key)),
  };
}

String _contextKey(String target, int want) => jsonEncode([target, want]);
Map<String, Object?> _contexts(ModeState state) {
  final raw = state.extensions[craftCreditsKey];
  return raw is Map ? Map<String, Object?>.from(raw) : {};
}

/// An inventory correction/import can remove crafted stock. Persist the cap so
/// a later unrelated restock cannot resurrect those old completion credits.
ModeState capCraftCreditsToInventory(ModeState state) {
  final contexts = _contexts(state);
  var changed = false;
  for (final context in contexts.keys.toList()) {
    final credits = _amounts(contexts[context]);
    for (final item in credits.keys.toList()) {
      final amount = _amount(state.inventory, item);
      if (credits[item]! > amount) {
        changed = true;
        credits[item] = amount;
      }
    }
    contexts[context] = credits;
  }
  return changed
      ? state.copyWith(
          extensions: {...state.extensions, craftCreditsKey: contexts},
        )
      : state;
}

planning.PlanStep scaleCraftStep(planning.PlanStep step, double attempts) {
  final factor = attempts / step.count;
  return planning.PlanStep(
    name: step.name,
    index: step.index,
    count: attempts,
    batchCount: (attempts / step.batchSize).ceilToDouble(),
    batchSize: step.batchSize,
    produced: step.produced * factor,
    demand: step.demand,
    net: step.net,
    depth: step.depth,
    ingredients: [
      for (final item in step.ingredients)
        planning.PlanStepIngredient(
          key: item.key,
          name: item.name,
          original: item.original,
          substituteGroup: item.substituteGroup,
          baseName: item.baseName,
          grade: item.grade,
          options: item.options,
          parentName: item.parentName,
          need: item.need * factor,
          have: item.have,
          missing: (item.need * factor - item.have).clamp(0, double.infinity),
          craftable: item.craftable,
        ),
    ],
  );
}

/// One atomic persisted change: inventory, queue credit/mark, AFK progress and
/// the receipt needed to undo it. Receipts store actual clamped stock changes.
PlannerState recordCraftCompletion({
  required PlannerState document,
  required CraftMode mode,
  required planning.PlanStep step,
  required String target,
  required int want,
  required bool markComplete,
  bool roundIngredients = false,
  AfkCraftProgress? progress,
  int? actualOutput,
}) {
  if (actualOutput != null &&
      (actualOutput < 0 || actualOutput > maxActualBatchOutput)) {
    throw ArgumentError.value(actualOutput, 'actualOutput');
  }
  final before = document.forMode(mode);
  final deltas = <String, double>{};
  void add(String name, double quantity) {
    final key = _key(deltas, name);
    deltas[key] = (deltas[key] ?? 0) + quantity;
  }

  for (final item in step.ingredients) {
    add(item.name, -item.need);
  }
  if (roundIngredients) {
    for (final name in deltas.keys.toList()) {
      deltas[name] = -(-deltas[name]!).ceilToDouble();
    }
  }
  add(
    step.name,
    actualOutput != null && actualOutput > 0
        ? actualOutput.toDouble()
        : step.produced,
  );
  var adjusted = applySharedInventoryDeltas(document, deltas);
  final activeContext = _contextKey(target, want);
  for (final craftMode in CraftMode.values) {
    final source = document.forMode(craftMode);
    final contexts = _contexts(source);
    if (craftMode == mode) {
      contexts.putIfAbsent(activeContext, () => <String, double>{});
    }
    for (final context in contexts.keys.toList()) {
      final credits = _amounts(contexts[context]);
      for (final delta in deltas.entries) {
        if (delta.value > 0 &&
            (craftMode != mode || context != activeContext)) {
          continue;
        }
        final key = _key(credits, delta.key);
        final existing = (credits[key] ?? 0).clamp(
          0.0,
          _amount(source.inventory, key),
        );
        final next = (existing + delta.value).clamp(0.0, double.infinity);
        if (next > 0) {
          credits[key] = next;
        } else {
          credits.remove(key);
        }
      }
      contexts[context] = credits;
    }
    while (contexts.length > 32) {
      contexts.remove(contexts.keys.firstWhere((key) => key != activeContext));
    }
    if (contexts.isNotEmpty) {
      final current = adjusted.forMode(craftMode);
      adjusted = _withMode(
        adjusted,
        craftMode,
        current.copyWith(
          extensions: {...current.extensions, craftCreditsKey: contexts},
        ),
      );
    }
  }
  final after = adjusted.forMode(mode);
  final completed = Set<String>.of(after.completedSteps);
  if (markComplete) completed.add(step.name);
  final progressMap = Map<String, AfkCraftProgress>.of(after.afkCraftProgress);
  if (progress != null) {
    progressMap.remove(progress.stepKey);
    progressMap[progress.stepKey] = progress;
    while (progressMap.length > AfkCraftProgress.maximumStoredStepsPerMode) {
      progressMap.remove(progressMap.keys.first);
    }
  }
  final nextMode = after.copyWith(
    completedSteps: completed,
    afkCraftProgress: progressMap,
  );
  final receipt = <String, Object?>{
    'mode': mode.key,
    'recipe': step.name,
    'target': before.target,
    'want': before.want,
    'inventoryBefore': {
      for (final name in deltas.keys) name: _amount(before.inventory, name),
    },
    'inventoryAfter': {
      for (final name in deltas.keys) name: _amount(after.inventory, name),
    },
    'markedBefore': _marked(before, step.name),
    'markedAfter': _marked(nextMode, step.name),
    'creditsBefore': {
      for (final value in CraftMode.values)
        value.key: document.forMode(value).extensions[craftCreditsKey],
    },
    'creditsAfter': {
      for (final value in CraftMode.values)
        value.key: adjusted.forMode(value).extensions[craftCreditsKey],
    },
    if (progress != null) ...{
      'progressKey': progress.stepKey,
      'progressBefore': before.afkCraftProgress[progress.stepKey]?.toJson(),
      'progressAfter': progress.toJson(),
    },
  };
  final history = [..._history(document), receipt];
  return _withMode(adjusted, mode, nextMode).copyWith(
    extensions: {
      ...document.extensions,
      _historyKey: history.skip((history.length - 100).clamp(0, 100)).toList(),
    },
  );
}

Map? latestCraftCompletion(PlannerState document, CraftMode mode) {
  final history = _history(document);
  if (history.isEmpty || history.last['mode'] != mode.key) return null;
  return history.last;
}

Map? recipeCraftCompletion(PlannerState document, CraftMode mode, String name) {
  final history = _history(document);
  final index = _recipeReceiptIndex(document, mode, name, history);
  return index < 0 ? null : history[index];
}

int _recipeReceiptIndex(
  PlannerState document,
  CraftMode mode,
  String name,
  List<Map> history,
) {
  final state = document.forMode(mode);
  return history.lastIndexWhere(
    (receipt) =>
        receipt['mode'] == mode.key &&
        receipt['recipe'] is String &&
        _fold(receipt['recipe'] as String) == _fold(name) &&
        receipt['target'] == state.target &&
        receipt['want'] == state.want,
  );
}

/// Read-only review of the exact persisted transaction, not today's recipe.
final class CraftCompletionReview {
  CraftCompletionReview._(
    this.token,
    this.recipe,
    this.remove,
    this.restore, {
    this.blocked = false,
    this.blockingRecipe,
  });
  final String token;
  final String recipe;
  final Map<String, double> remove;
  final Map<String, double> restore;
  final bool blocked;
  final String? blockingRecipe;

  static CraftCompletionReview? from(PlannerState document, CraftMode mode) {
    final receipt = latestCraftCompletion(document, mode);
    return _fromReceipt(receipt);
  }

  static CraftCompletionReview? forRecipe(
    PlannerState document,
    CraftMode mode,
    String name,
  ) {
    final history = _history(document);
    final index = _recipeReceiptIndex(document, mode, name, history);
    if (index < 0) return null;
    final review = _fromReceipt(history[index]);
    if (review == null) return null;
    final result = _undoRecipe(document, mode, name);
    return CraftCompletionReview._(
      jsonEncode(history.sublist(index)),
      review.recipe,
      review.remove,
      review.restore,
      blocked: result.state == null,
      blockingRecipe: result.blockingRecipe,
    );
  }

  static CraftCompletionReview? _fromReceipt(Map? receipt) {
    if (receipt == null || receipt['recipe'] is! String) return null;
    final before = _amounts(receipt['inventoryBefore']);
    final after = _amounts(receipt['inventoryAfter']);
    if (before.isEmpty ||
        before.length != after.length ||
        !before.keys.every(after.containsKey)) {
      return null;
    }
    final remove = <String, double>{};
    final restore = <String, double>{};
    for (final name in before.keys) {
      final delta = after[name]! - before[name]!;
      if (delta > .000001) remove[name] = delta;
      if (delta < -.000001) restore[name] = -delta;
    }
    return CraftCompletionReview._(
      jsonEncode(receipt),
      receipt['recipe'] as String,
      Map.unmodifiable(remove),
      Map.unmodifiable(restore),
    );
  }
}

/// Undo one recorded transaction without discarding later, unrelated crafts.
/// First validate/rewind the receipt chain on an immutable copy. Then replay
/// only the later recorded stock deltas, rebasing their undo receipts. Today's
/// recipe formulas are never used, and a consumed output may not go negative.
PlannerState? undoRecipeCraftCompletion(
  PlannerState document,
  CraftMode mode,
  String name,
) => _undoRecipe(document, mode, name).state;

({PlannerState? state, String? blockingRecipe}) _undoRecipe(
  PlannerState document,
  CraftMode mode,
  String name,
) {
  final history = _history(document);
  final index = _recipeReceiptIndex(document, mode, name, history);
  if (index < 0) return (state: null, blockingRecipe: null);
  var next = document;
  for (var i = history.length - 1; i >= index; i--) {
    final receiptMode = _receiptMode(history[i]);
    if (receiptMode == null) return (state: null, blockingRecipe: null);
    final restored = undoCraftCompletion(next, receiptMode);
    if (restored == null) return (state: null, blockingRecipe: null);
    next = restored;
  }
  for (final receipt in history.skip(index + 1)) {
    final receiptMode = _receiptMode(receipt)!;
    final recipe = receipt['recipe'] as String;
    final before = _amounts(receipt['inventoryBefore']);
    final after = _amounts(receipt['inventoryAfter']);
    final deltas = {
      for (final name in before.keys) name: after[name]! - before[name]!,
    };
    final state = next.forMode(receiptMode);
    if (_marked(state, recipe) != receipt['markedBefore']) {
      return (state: null, blockingRecipe: recipe);
    }
    for (final delta in deltas.entries) {
      if (_amount(state.inventory, delta.key) + delta.value < -.000001) {
        return (state: null, blockingRecipe: recipe);
      }
      if (delta.value > 0 && _fold(delta.key) != _fold(recipe)) {
        return (state: null, blockingRecipe: null);
      }
    }
    final progressKey = receipt['progressKey'];
    if (progressKey is String &&
        !_same(
          state.afkCraftProgress[progressKey]?.toJson(),
          receipt['progressBefore'],
        )) {
      return (state: null, blockingRecipe: recipe);
    }
    next = recordCraftCompletion(
      document: next,
      mode: receiptMode,
      target: state.target,
      want: state.want,
      markComplete: receipt['markedAfter'] == true,
      progress: progressKey is String
          ? _progress(receipt['progressAfter'])
          : null,
      step: planning.PlanStep(
        name: recipe,
        index: 0,
        count: 1,
        batchCount: 1,
        batchSize: 1,
        produced: (_amount(deltas, recipe)).clamp(0, double.infinity),
        demand: 0,
        net: 0,
        depth: 0,
        ingredients: [
          for (final delta in deltas.entries.where((entry) => entry.value < 0))
            planning.PlanStepIngredient(
              key: delta.key,
              name: delta.key,
              original: delta.key,
              substituteGroup: '',
              baseName: delta.key,
              grade: 'normal',
              options: const [],
              parentName: recipe,
              need: -delta.value,
              have: 0,
              missing: 0,
              craftable: false,
            ),
        ],
      ),
    );
  }
  return (state: next, blockingRecipe: null);
}

CraftMode? _receiptMode(Map receipt) {
  for (final mode in CraftMode.values) {
    if (mode.key == receipt['mode']) return mode;
  }
  return null;
}

/// Refuse an undo that would overwrite a later manual edit. Unrelated settings,
/// inventory items and other modes are never restored from an old snapshot.
PlannerState? undoCraftCompletion(PlannerState document, CraftMode mode) {
  final receipt = latestCraftCompletion(document, mode);
  if (receipt == null) return null;
  final current = document.forMode(mode);
  final recipe = receipt['recipe'];
  if (recipe is! String ||
      current.target != receipt['target'] ||
      current.want != receipt['want'] ||
      _marked(current, recipe) != receipt['markedAfter']) {
    return null;
  }
  final oldCredits = receipt['creditsBefore'];
  final newCredits = receipt['creditsAfter'];
  if (oldCredits is! Map || newCredits is! Map) return null;
  for (final value in CraftMode.values) {
    if (!_same(
      document.forMode(value).extensions[craftCreditsKey],
      newCredits[value.key],
    )) {
      return null;
    }
  }
  final before = _amounts(receipt['inventoryBefore']);
  final after = _amounts(receipt['inventoryAfter']);
  if (before.isEmpty || before.length != after.length) return null;
  for (final entry in after.entries) {
    if (!before.containsKey(entry.key) ||
        (_amount(current.inventory, entry.key) - entry.value).abs() >
            0.000001) {
      return null;
    }
  }
  final progressKey = receipt['progressKey'];
  final progress = Map<String, AfkCraftProgress>.of(current.afkCraftProgress);
  if (progressKey is String) {
    if (!_same(progress[progressKey]?.toJson(), receipt['progressAfter'])) {
      return null;
    }
    final saved = receipt['progressBefore'];
    if (saved == null) {
      progress.remove(progressKey);
    } else {
      final restored = _progress(saved);
      if (restored == null) return null;
      progress[progressKey] = restored;
    }
  }
  var restored = setSharedInventoryAmounts(document, before);
  for (final value in CraftMode.values) {
    final state = restored.forMode(value);
    final extensions = Map<String, Object?>.of(state.extensions);
    if (oldCredits[value.key] == null) {
      extensions.remove(craftCreditsKey);
    } else {
      extensions[craftCreditsKey] = oldCredits[value.key];
    }
    restored = _withMode(
      restored,
      value,
      state.copyWith(extensions: extensions),
    );
  }
  final completed = Set<String>.of(current.completedSteps)
    ..removeWhere((name) => _fold(name) == _fold(recipe));
  if (receipt['markedBefore'] == true) completed.add(recipe);
  final history = _history(document)..removeLast();
  return _withMode(
    restored,
    mode,
    restored
        .forMode(mode)
        .copyWith(completedSteps: completed, afkCraftProgress: progress),
  ).copyWith(extensions: {...document.extensions, _historyKey: history});
}

List<Map> _history(PlannerState document) {
  final raw = document.extensions[_historyKey];
  return raw is List ? raw.whereType<Map>().toList() : [];
}

AfkCraftProgress? _progress(Object? raw) {
  if (raw is! Map) return null;
  try {
    return AfkCraftProgress(
      stepKey: raw['stepKey'] as String,
      targetName: raw['targetName'] as String,
      targetAmount: raw['targetAmount'] as int,
      recipeName: raw['recipeName'] as String,
      planSignature: raw['planSignature'] as String,
      totalAttempts: raw['totalAttempts'] as int,
      attemptsPerRound: raw['attemptsPerRound'] as int,
      completedAttempts: raw['completedAttempts'] as int,
      extensions: Map<String, Object?>.from(raw['extensions'] as Map? ?? {}),
    );
  } on TypeError {
    return null;
  }
}

Map<String, double> _amounts(Object? raw) => raw is Map
    ? {
        for (final entry in raw.entries)
          if (entry.key is String &&
              entry.value is num &&
              (entry.value as num).isFinite &&
              (entry.value as num) >= 0)
            entry.key as String: (entry.value as num).toDouble(),
      }
    : {};

bool _same(Object? left, Object? right) =>
    jsonEncode(left) == jsonEncode(right);
String _fold(String name) => name.trim().toLowerCase();
String _key(Map<String, double> values, String name) => values.keys.firstWhere(
  (key) => _fold(key) == _fold(name),
  orElse: () => name.trim(),
);
double _amount(Map<String, double> values, String name) =>
    values[_key(values, name)] ?? 0;
bool _marked(ModeState state, String name) =>
    state.completedSteps.any((entry) => _fold(entry) == _fold(name));
PlannerState _withMode(PlannerState state, CraftMode mode, ModeState value) =>
    switch (mode) {
      CraftMode.alchemy => state.copyWith(alchemy: value),
      CraftMode.cooking => state.copyWith(cooking: value),
      CraftMode.processing => state.copyWith(processing: value),
    };
