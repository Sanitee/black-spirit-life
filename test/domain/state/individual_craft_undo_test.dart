import 'dart:convert';

import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/planner_models.dart'
    show PlanStep, PlanStepIngredient;
import 'package:bdo_craft_planner_flutter/domain/state/craft_completion.dart';
import 'package:bdo_craft_planner_flutter/domain/state/inventory_storage.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:flutter_test/flutter_test.dart';

const mode = CraftMode.alchemy;

void main() {
  test('last recipe undo matches existing undo exactly', () {
    final done = craft(document({'Raw': 12}), 'A', {'Raw': 4}, 3);
    final review = CraftCompletionReview.forRecipe(done, mode, 'a')!;
    expect(review.blocked, isFalse);
    expect(review.remove, {'A': 3});
    expect(review.restore, {'Raw': 4});
    expect(
      undoRecipeCraftCompletion(done, mode, 'a')!.toJson(),
      undoCraftCompletion(done, mode)!.toJson(),
    );
  });

  test('earlier independent craft restores only its exact changes', () {
    final initial = document({'Raw': 12, 'Other': 20});
    final a = craft(initial, 'A', {'Raw': 4}, 3);
    final b = craft(a, 'B', {'Other': 7}, 5);
    final saved = jsonEncode(b.toJson());
    final undone = undoRecipeCraftCompletion(b, mode, 'A')!;
    expect(undone.alchemy.inventory, containsPair('Raw', 12));
    expect(undone.alchemy.inventory, containsPair('Other', 13));
    expect(undone.alchemy.inventory['A'] ?? 0, 0);
    expect(undone.alchemy.inventory['B'], 5);
    expect(undone.alchemy.completedSteps, {'B'});
    expect(craftCredits(undone.alchemy), {'B': 5});
    expect(jsonEncode(b.toJson()), saved, reason: 'Simulation is immutable');
    final allUndone = undoCraftCompletion(undone, mode)!;
    expect(allUndone.alchemy.inventory['Other'], 20);
    expect(allUndone.alchemy.inventory['B'] ?? 0, 0);
    expect(allUndone.alchemy.completedSteps, isEmpty);
    expect(craftCredits(allUndone.alchemy), isEmpty);
  });

  test('shared input consumption and fractional actual yields stay exact', () {
    final done = craft(
      craft(document({'Raw': 12}), 'A', {'Raw': 4}, 3.7),
      'B',
      {'Raw': 7},
      5.25,
    );
    final undone = undoRecipeCraftCompletion(done, mode, 'A')!;
    expect(undone.alchemy.inventory['Raw'], 5);
    expect(undone.alchemy.inventory['B'], 5.25);
    expect(undoCraftCompletion(undone, mode)!.alchemy.inventory['Raw'], 12);
  });

  test(
    'later recipes retain actual clamped consumption, never assumed inputs',
    () {
      final done = craft(
        craft(document({'Raw': 3}), 'A', {'Raw': 10}, 2),
        'B',
        {'Raw': 10},
        5,
      );
      final review = CraftCompletionReview.forRecipe(done, mode, 'A')!;
      expect(review.restore, {'Raw': 3});
      final undone = undoRecipeCraftCompletion(done, mode, 'A')!;
      expect(undone.alchemy.inventory['Raw'], 3);
      expect(undone.alchemy.inventory['B'], 5);
      expect(undoCraftCompletion(undone, mode)!.alchemy.inventory['Raw'], 3);
    },
  );

  test('consumed output blocks until dependent recipe is undone', () {
    final a = craft(document({'Raw': 10}), 'A', {'Raw': 4}, 3);
    final b = craft(a, 'B', {'A': 2}, 5);
    final snapshot = b.toJson();
    final review = CraftCompletionReview.forRecipe(b, mode, 'A')!;
    expect(review.blocked, isTrue);
    expect(review.blockingRecipe, 'B');
    expect(undoRecipeCraftCompletion(b, mode, 'A'), isNull);
    expect(b.toJson(), snapshot);
    final undoB = undoRecipeCraftCompletion(b, mode, 'B')!;
    final undoA = undoRecipeCraftCompletion(undoB, mode, 'A')!;
    expect(undoA.alchemy.inventory['Raw'], 10);
    expect(undoA.alchemy.inventory['A'] ?? 0, 0);
    expect(undoA.alchemy.inventory['B'] ?? 0, 0);
  });

  test(
    'already owned output can cover a later recipe without negative stock',
    () {
      final done = craft(
        craft(document({'Raw': 10, 'A': 8}), 'A', {'Raw': 4}, 3),
        'B',
        {'A': 5},
        2,
      );
      final undone = undoRecipeCraftCompletion(done, mode, 'A')!;
      expect(undone.alchemy.inventory['A'], 3);
      expect(undone.alchemy.inventory['B'], 2);
      expect(craftCredits(undone.alchemy), {'B': 2});
      expect(undoCraftCompletion(undone, mode)!.alchemy.inventory['A'], 8);
    },
  );

  test('manual edits to affected inventory block without overwriting', () {
    final done = craft(craft(document({'Raw': 12}), 'A', {'Raw': 4}, 3), 'B', {
      'Raw': 7,
    }, 5);
    final edited = setSharedInventoryAmounts(done, {'Raw': 500});
    expect(undoRecipeCraftCompletion(edited, mode, 'A'), isNull);
    expect(edited.alchemy.inventory['Raw'], 500);
  });

  test('unrelated inventory and settings survive', () {
    final done = craft(
      craft(document({'Raw': 12}), 'A', {'Raw': 4}, 3),
      'B',
      {},
      5,
    );
    final edited = setSharedInventoryAmounts(done, {'Unrelated': 123}).copyWith(
      showDeleteTools: true,
      extensions: {...done.extensions, 'custom': 'keep'},
    );
    final undone = undoRecipeCraftCompletion(edited, mode, 'A')!;
    expect(undone.alchemy.inventory['Unrelated'], 123);
    expect(undone.showDeleteTools, isTrue);
    expect(undone.extensions['custom'], 'keep');
  });

  test('later cross-mode craft and global undo remain valid', () {
    final done = craft(
      craft(document({'Raw': 12}), 'A', {'Raw': 4}, 3),
      'B',
      {'Raw': 7},
      5,
      craftMode: CraftMode.cooking,
    );
    final undone = undoRecipeCraftCompletion(done, mode, 'A')!;
    expect(undone.cooking.completedSteps, {'B'});
    for (final m in CraftMode.values) {
      expect(undone.forMode(m).inventory['Raw'], 5);
      expect(undone.forMode(m).inventory['B'], 5);
    }
    expect(
      undoCraftCompletion(undone, CraftMode.cooking)!.alchemy.inventory['Raw'],
      12,
    );
  });

  test('receipt review token changes when a later craft is added', () {
    final a = craft(document({'Raw': 12}), 'A', {'Raw': 4}, 3);
    final first = CraftCompletionReview.forRecipe(a, mode, 'A')!;
    final b = craft(a, 'B', {}, 5);
    expect(
      CraftCompletionReview.forRecipe(b, mode, 'A')!.token,
      isNot(first.token),
    );
  });

  test(
    'owned coverage without a receipt and changed targets have no row undo',
    () {
      final owned = document({'A': 50});
      expect(recipeCraftCompletion(owned, mode, 'A'), isNull);
      final done = craft(owned, 'B', {}, 5);
      final changed = done.copyWith(
        alchemy: done.alchemy.copyWith(target: 'Other goal'),
      );
      expect(recipeCraftCompletion(changed, mode, 'B'), isNull);
      expect(undoRecipeCraftCompletion(changed, mode, 'B'), isNull);
    },
  );

  test(
    'AFK last load undo reopens only that recipe and preserves other progress',
    () {
      AfkCraftProgress progress(String name, int completed) => AfkCraftProgress(
        stepKey: name,
        targetName: 'Goal',
        targetAmount: 100,
        recipeName: name,
        planSignature: name,
        totalAttempts: 2,
        attemptsPerRound: 1,
        completedAttempts: completed,
      );
      final first = craft(
        document({'Raw': 20}),
        'A',
        {'Raw': 4},
        3,
        progress: progress('A', 1),
        complete: false,
      );
      final last = craft(first, 'A', {'Raw': 4}, 3, progress: progress('A', 2));
      final other = craft(last, 'B', {'Raw': 2}, 5, progress: progress('B', 2));
      final undone = undoRecipeCraftCompletion(other, mode, 'A')!;
      expect(undone.alchemy.afkCraftProgress['A']!.completedAttempts, 1);
      expect(undone.alchemy.afkCraftProgress['B']!.completedAttempts, 2);
      expect(undone.alchemy.completedSteps, {'B'});
      expect(undone.alchemy.inventory['A'], 3);
      expect(undone.alchemy.inventory['Raw'], 14);
      expect(
        undoCraftCompletion(undone, mode)!.alchemy.afkCraftProgress['B'],
        isNull,
      );
    },
  );

  test(
    'history eviction never manufactures receipts for older completions',
    () {
      var done = document({});
      for (var i = 0; i < 101; i++) {
        done = craft(done, 'Item $i', {}, 1);
      }
      expect(recipeCraftCompletion(done, mode, 'Item 0'), isNull);
      final undone = undoRecipeCraftCompletion(done, mode, 'Item 1')!;
      expect(undone.alchemy.inventory['Item 0'], 1);
      expect(undone.alchemy.inventory['Item 1'] ?? 0, 0);
      expect(undone.alchemy.inventory['Item 100'], 1);
      expect((undone.extensions['craftCompletionUndo'] as List).length, 99);
    },
  );
}

PlannerState document(Map<String, double> inventory) {
  ModeState state(CraftMode m) => ModeState(
    target: 'Goal',
    want: 100,
    bonusTarget: '',
    market: MarketState(),
    inventory: inventory,
    appearance: AppearanceSettings.defaultsFor(m),
  );
  return PlannerState(
    applicationVersion: 'test',
    lastSuccessfulWriteUtc: DateTime.utc(2026),
    activeMode: mode,
    alchemy: state(mode),
    cooking: state(CraftMode.cooking),
    processing: state(CraftMode.processing),
    processingYields: {},
    marketTax: MarketTax(),
  );
}

PlannerState craft(
  PlannerState doc,
  String name,
  Map<String, double> inputs,
  double output, {
  CraftMode craftMode = mode,
  AfkCraftProgress? progress,
  bool complete = true,
}) => recordCraftCompletion(
  document: doc,
  mode: craftMode,
  target: 'Goal',
  want: 100,
  markComplete: complete,
  progress: progress,
  step: PlanStep(
    name: name,
    index: 0,
    count: 1,
    batchCount: 1,
    batchSize: 1,
    produced: output,
    demand: output,
    net: output,
    depth: 0,
    ingredients: [
      for (final entry in inputs.entries)
        PlanStepIngredient(
          key: entry.key,
          name: entry.key,
          original: entry.key,
          substituteGroup: '',
          baseName: entry.key,
          grade: 'normal',
          options: [],
          parentName: name,
          need: entry.value,
          have: 0,
          missing: entry.value,
          craftable: false,
        ),
    ],
  ),
);
