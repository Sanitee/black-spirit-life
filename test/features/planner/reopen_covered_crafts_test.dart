import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/state/planner_application_controller.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/planner_models.dart'
    as planning;
import 'package:bdo_craft_planner_flutter/domain/state/craft_completion.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state_json_codec.dart';
import 'package:bdo_craft_planner_flutter/domain/state/reopened_crafts.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_completed_projection.dart';
import 'package:flutter_test/flutter_test.dart';

import 'planner_review_projection_test.dart' as fixture;

void main() {
  final catalog = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );
  PlannerApplicationController create() =>
      fixture.controller(catalog, CraftMode.alchemy, 'Harmony Draught', 100);
  planning.PlanStep covered(ModeFeatureController mode, String name) {
    final projection = PlannerCompletedProjection();
    expect(projection.namesFor(mode), contains(name));
    return projection.fullSteps.firstWhere((step) => step.name == name);
  }

  bool reopen(ModeFeatureController mode, String name) => mode
      .reopenCoveredStep(covered(mode, name), expectedPlan: mode.plan.value);
  const reagent = 'Clear Liquid Reagent';

  test(
    'covered ingredient returns to queue without changing any owned stock',
    () async {
      final app = create();
      addTearDown(app.dispose);
      final mode = app.active;
      mode.commitInventory(reagent, '100000');
      final before = app.documentSnapshot;
      final need = covered(mode, reagent).demand;
      expect(reopen(mode, reagent), isTrue);
      final step = mode.plan.value.steps.firstWhere((s) => s.name == reagent);
      expect(step.net, need);
      expect(step.ingredients, isNotEmpty);
      for (final m in CraftMode.values) {
        expect(
          app.documentSnapshot.forMode(m).inventory,
          before.forMode(m).inventory,
        );
      }
      expect(app.documentSnapshot.extensions, before.extensions);
      expect(mode.hasRecipeCompletion(reagent), isFalse);
      expect(
        PlannerCompletedProjection().namesFor(mode),
        isNot(contains(reagent)),
      );
      expect(
        mode.owner.assembly.plannerState(mode.state.value).reopenedCrafts,
        isEmpty,
        reason:
            'Recipe Book/other read-only estimates must keep real inventory',
      );
    },
  );

  test(
    'covered upstream craft returns even when its parent is already owned',
    () async {
      final app = create();
      addTearDown(app.dispose);
      final mode = app.active;
      mode.selectTarget('Oil of Storms');
      mode.setFullTargetAmount(false);
      mode.commitInventory('Oil of Storms', '100000');
      final parentStock = mode.state.value.inventory['Oil of Storms'];
      final step = covered(mode, "Tyrant's Blood");
      expect(
        mode.reopenCoveredStep(step, expectedPlan: mode.plan.value),
        isTrue,
      );
      expect(
        mode.plan.value.steps.map((s) => s.name),
        contains("Tyrant's Blood"),
      );
      expect(mode.state.value.inventory['Oil of Storms'], parentStock);
      expect(
        mode.plan.value.steps
            .firstWhere((s) => s.name == "Tyrant's Blood")
            .demand,
        step.demand,
      );
    },
  );

  test('reopen survives reload and unrelated search preferences', () async {
    final app = create();
    final mode = app.active;
    mode.commitInventory(reagent, '100000');
    expect(reopen(mode, reagent), isTrue);
    mode.rememberRecipeChoice('main', 'Harmony Draught');
    final expected = mode.plan.value.toJson();
    const codec = PlannerStateJsonCodec();
    final saved = codec.decode(codec.encode(app.documentSnapshot));
    await app.dispose();
    final reopened = PlannerApplicationController(
      catalog: catalog,
      initialState: saved,
      saveState: (s) async => s,
    );
    addTearDown(reopened.dispose);
    expect(reopened.active.plan.value.toJson(), expected);
  });

  test(
    'changing amount or target clears the plan override without touching stock',
    () async {
      final app = create();
      addTearDown(app.dispose);
      final mode = app.active;
      mode.commitInventory(reagent, '100000');
      expect(reopen(mode, reagent), isTrue);
      mode.commitAmount('200');
      expect(reopenedCrafts(mode.state.value), isEmpty);
      mode.commitAmount('100');
      expect(reopenedCrafts(mode.state.value), isEmpty);
      expect(reopen(mode, reagent), isTrue);
      mode.selectTarget('Elixir of Wings');
      mode.selectTarget('Harmony Draught');
      expect(reopenedCrafts(mode.state.value), isEmpty);
      expect(mode.state.value.inventory[reagent], 100000);
    },
  );

  test('restart queue returns to using owned items', () async {
    final app = create();
    addTearDown(app.dispose);
    final mode = app.active;
    mode.commitInventory(reagent, '100000');
    expect(reopen(mode, reagent), isTrue);
    mode.resetCompleted();
    expect(reopenedCrafts(mode.state.value), isEmpty);
    expect(mode.plan.value.steps.map((s) => s.name), isNot(contains(reagent)));
    expect(mode.state.value.inventory[reagent], 100000);
  });

  test(
    'completing reopened craft adds new output and normal undo reopens it',
    () async {
      final app = create();
      addTearDown(app.dispose);
      final mode = app.active;
      mode.commitInventory(reagent, '100000');
      expect(reopen(mode, reagent), isTrue);
      final step = mode.plan.value.steps.firstWhere((s) => s.name == reagent);
      expect(mode.completeStep(step), isTrue);
      expect(mode.state.value.inventory[reagent], 100000 + step.produced);
      expect(
        mode.plan.value.steps.map((s) => s.name),
        isNot(contains(reagent)),
      );
      final review = mode.recipeCompletionReview(reagent)!;
      expect(
        mode.undoRecipeCompletion(reagent, expectedReceipt: review.token),
        isTrue,
      );
      expect(mode.state.value.inventory[reagent], 100000);
      expect(
        mode.plan.value.steps.firstWhere((s) => s.name == reagent).net,
        step.net,
      );
    },
  );

  test(
    'new partial output counts but existing credited stock does not',
    () async {
      final app = create();
      addTearDown(app.dispose);
      final mode = app.active;
      final initial = mode.plan.value.steps.firstWhere(
        (s) => s.name == reagent,
      );
      mode.completeStep(initial);
      mode.commitAmount('101');
      mode.commitAmount('100');
      // The old recipe receipt still matches again, so use an owned-only fixture
      // with existing credits but no recorded craft to reverse.
      app.updateDocument(
        (s) => s.copyWith(extensions: const {}),
        immediate: true,
      );
      expect(reopen(mode, reagent), isTrue);
      final step = mode.plan.value.steps.firstWhere((s) => s.name == reagent);
      final partial = scaleCraftStep(step, 1);
      app.updateDocument(
        (s) => recordCraftCompletion(
          document: s,
          mode: mode.mode,
          step: partial,
          target: mode.state.value.target,
          want: mode.state.value.want,
          markComplete: false,
        ),
        immediate: true,
      );
      expect(
        mode.plan.value.steps.firstWhere((s) => s.name == reagent).net,
        closeTo(step.net - partial.produced, .0001),
      );
    },
  );

  test(
    'stale, frozen and active-row reopen requests do not change saved state',
    () async {
      final app = create();
      addTearDown(app.dispose);
      final mode = app.active;
      mode.commitInventory(reagent, '100000');
      final step = covered(mode, reagent);
      final plan = mode.plan.value;
      app.freezeMutationsForRestart();
      expect(mode.reopenCoveredStep(step, expectedPlan: plan), isFalse);
      app.resumeMutationsAfterRestartFailure();
      mode.commitAmount('101');
      final before = app.documentSnapshot;
      expect(mode.reopenCoveredStep(step, expectedPlan: plan), isFalse);
      expect(app.documentSnapshot, same(before));
      expect(reopen(mode, reagent), isTrue);
      final active = mode.plan.value.steps.firstWhere((s) => s.name == reagent);
      final current = app.documentSnapshot;
      expect(
        mode.reopenCoveredStep(active, expectedPlan: mode.plan.value),
        isFalse,
      );
      expect(app.documentSnapshot, same(current));
    },
  );

  test('owned final target can be planned again', () async {
    final app = create();
    addTearDown(app.dispose);
    final mode = app.active;
    mode.setFullTargetAmount(false);
    mode.commitInventory('Harmony Draught', '100');
    expect(reopen(mode, 'Harmony Draught'), isTrue);
    expect(
      mode.plan.value.steps.firstWhere((s) => s.name == 'Harmony Draught').net,
      100,
    );
    expect(mode.state.value.inventory['Harmony Draught'], 100);
  });

  test('shared intermediate demand is a floor, never added twice', () async {
    const reagent = 'Pure Powder Reagent';
    final app = create();
    addTearDown(app.dispose);
    final mode = app.active;
    mode.selectTarget('Oil of Storms');
    mode.setFullTargetAmount(false);
    mode.commitInventory('Oil of Storms', '100000');
    mode.commitInventory(reagent, '100000');
    final full = covered(mode, reagent).demand;
    expect(reopen(mode, "Tyrant's Blood"), isTrue);
    expect(reopen(mode, reagent), isTrue);
    expect(
      mode.plan.value.steps.firstWhere((s) => s.name == reagent).demand,
      full,
    );
    expect(mode.state.value.inventory[reagent], 100000);
  });

  test('malformed or foreign-plan overrides are ignored', () async {
    final app = create();
    addTearDown(app.dispose);
    final mode = app.active;
    final source = mode.state.value;
    for (final raw in [
      null,
      [],
      {
        'target': source.target,
        'want': source.want,
        'items': {
          'x': {'demand': double.nan, 'priorCredits': 0},
        },
      },
      {
        'target': 'other',
        'want': source.want,
        'items': {
          'x': {'demand': 5, 'priorCredits': 0},
        },
      },
    ]) {
      expect(
        reopenedCrafts(source.copyWith(extensions: {reopenedCraftsKey: raw})),
        isEmpty,
      );
    }
  });
}
