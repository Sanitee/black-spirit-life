import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/state/planner_application_controller.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/afk_weight_calculator.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late CatalogSnapshot catalog;
  setUpAll(() {
    catalog = const BundledCatalogParser().parse(
      File('assets/data/app-data.json').readAsStringSync(),
    );
  });
  ModeFeatureController setup({
    String target = 'Fruit Juice',
    AfkWeightProfile? profile,
    Map<String, double> owned = const {},
    bool chooseApple = true,
  }) {
    ModeState state(CraftMode mode) => ModeState(
      target: target,
      bonusTarget: '',
      inventory: owned,
      ignoreTargetInventory: false,
      ignoreIngredientInventory: false,
      substituteChoices: chooseApple
          ? const {'recipe:Fruit Juice:BDO group 3': 'Apple'}
          : const {},
      market: MarketState(),
      appearance: AppearanceSettings.defaultsFor(mode),
    );
    final controller = PlannerApplicationController(
      catalog: catalog,
      initialState: PlannerState(
        applicationVersion: 'test',
        lastSuccessfulWriteUtc: DateTime.utc(2026),
        activeMode: CraftMode.cooking,
        alchemy: state(CraftMode.alchemy),
        cooking: state(CraftMode.cooking),
        processing: state(CraftMode.processing),
        afkWeightProfile: profile,
        marketTax: MarketTax(),
        processingYields: const {},
      ),
      saveState: (value) async => value,
      saveDebounce: Duration.zero,
    );
    addTearDown(controller.dispose);
    return controller.active;
  }

  String? resize(
    ModeFeatureController mode,
    String step,
    String item,
    int units,
  ) => mode.resizeFromIngredient(
    target: mode.plan.value.target,
    ingredient: mode.plan.value.steps
        .singleWhere((s) => s.name == step)
        .ingredients
        .singleWhere((i) => i.name == item),
    units: units,
  );

  test(
    'an ingredient edit drives the target, accounts for owned output and never changes stock',
    () {
      final mode = setup(owned: const {'Fruit Juice': 20, 'Apple': 100});
      expect(resize(mode, 'Fruit Juice', 'Apple', 14003), isNull);
      final step = mode.plan.value.steps.single;
      expect(step.count, 3500);
      expect(mode.state.value.want, step.produced.floor() + 20);
      expect(mode.state.value.market.amount, mode.state.value.want);
      expect(
        {for (final i in step.ingredients) i.name: i.need},
        {'Apple': 14000, 'Sugar': 10500, 'Mineral Water': 17500, 'Salt': 3500},
      );
      expect(
        mode.plan.value.missing.singleWhere((i) => i.name == 'Apple').missing,
        13900,
      );
      expect(mode.state.value.inventory['Apple'], 100);
      final want = mode.state.value.want;
      expect(resize(mode, 'Fruit Juice', 'Apple', 3), contains('4 Apple'));
      expect(mode.state.value.want, want);
    },
  );

  test('a bonus stack snaps down, leaving the main plan and stock alone', () {
    const target = 'Grilled Bird Meat';
    final mode = setup(owned: const {'Chicken Meat': 3003});
    mode.updateState(
      (s) => s.copyWith(
        bonusTarget: target,
        bonusWant: 5000,
        cookingMastery: 1894,
        completedSteps: const {'Fruit Juice'},
        substituteChoices: {
          ...s.substituteChoices,
          'recipe:Grilled Bird Meat:Bird Meat': 'Chicken Meat',
          'recipe:Grilled Bird Meat:Cooking Oil': 'Deep Frying Oil',
        },
      ),
    );
    final before = mode.state.value;
    final regular = mode.plan.value;
    final chicken = mode.bonusPlan.steps.single.ingredients.singleWhere(
      (i) => i.name == 'Chicken Meat',
    );
    String? change(int units) => mode.resizeFromIngredient(
      target: target,
      ingredient: chicken,
      units: units,
      bonus: true,
    );
    expect(change(1), contains('2 Chicken Meat'));
    expect(mode.state.value, same(before));
    expect(change(3003), isNull);
    final step = mode.bonusPlan.steps.single;
    expect(step.count, 1501);
    expect(mode.state.value.bonusWant, step.produced.floor());
    expect(
      {for (final i in step.ingredients) i.name: i.need},
      {
        'Chicken Meat': 3002,
        'Deep Frying Oil': 9006,
        'Cooking Wine': 3002,
        'Salt': 1501,
      },
    );
    expect(mode.plan.value, same(regular));
    expect(mode.state.value.market.amount, before.market.amount);
    expect(mode.state.value.completedSteps, before.completedSteps);
    expect(mode.state.value.inventory, before.inventory);
    expect(change(200), contains('changed'));
  });

  test('resizing keeps the clicked grain when Auto would switch to Wheat', () {
    const target = 'Beer';
    final mode = setup(
      target: target,
      owned: const {'Corn': 250, 'Wheat': 50},
      profile: AfkWeightProfile(maximumWeightLt: 4574),
    );
    mode.updateState(
      (s) => s.copyWith(
        bonusTarget: target,
        want: 5000,
        market: MarketState(
          stock: const {'Corn': 0, 'Wheat': 100000},
          prices: const {'Corn': 1000, 'Wheat': 500},
        ),
      ),
    );
    final before = mode.state.value;
    final regular = mode.plan.value;
    expect(regular.steps.single.ingredients.first.name, 'Wheat');
    final corn = mode.bonusPlan.steps.single.ingredients.first;
    expect(corn.name, 'Corn');
    expect(
      mode.resizeFromIngredient(
        target: target,
        ingredient: corn,
        units: 1002,
        bonus: true,
      ),
      isNull,
    );
    final batch = mode.bonusPlan.steps.single;
    expect(batch.ingredients.first.name, 'Corn');
    expect(batch.ingredients.first.need, 1000);
    expect(batch.count, 200);
    expect(mode.plan.value, same(regular));
    expect(mode.state.value.substituteChoices, before.substituteChoices);
    expect(mode.state.value.ingredientGrades, before.ingredientGrades);

    // Saving must consume the grain that AFK Weight displayed even when
    // rebuilding the original preferences would have chosen a different one.
    final progress = mode.inventoryBatchProgress(
      step: batch,
      target: target,
      want: mode.state.value.bonusWant,
      progressKey: AfkCraftProgress.sessionKeyFor(
        targetName: target,
        recipeName: batch.name,
        bonus: true,
      ),
      attemptsPerRound: batch.count.toInt(),
    );
    bool save() => mode.completeInventoryBatch(
      step: batch,
      progress: progress,
      completedBefore: 0,
      completedAfter: batch.count.toInt(),
      bonus: true,
    );
    expect(save(), isTrue);
    expect(save(), isFalse);
    expect(mode.state.value.inventory['Corn'] ?? 0, 0);
    expect(mode.state.value.inventory['Wheat'], 50);
    expect(mode.state.value.inventory[target], batch.produced);
    expect(mode.state.value.completedSteps, before.completedSteps);
    expect(
      mode.state.value.afkCraftProgress[progress.stepKey]?.completedAttempts,
      200,
    );
    expect(mode.undoCompletion(progressKey: progress.stepKey), isTrue);
    expect(mode.state.value.inventory['Corn'], 250);
    expect(mode.state.value.inventory['Wheat'], 50);
    expect(mode.state.value.inventory[target] ?? 0, 0);
    expect(mode.state.value.afkCraftProgress[progress.stepKey], isNull);
    expect(mode.bonusPlan.steps.single.ingredients.first.name, 'Corn');

    mode.commitAmount('5000', bonus: true);
    expect(mode.bonusPlan.steps.single.ingredients.first.name, 'Wheat');
  });

  test(
    'a stale bonus AFK load cannot spend stock after an amount or target change',
    () {
      const target = 'Beer';
      final mode = setup(owned: const {'Corn': 1000});
      mode.updateState((s) => s.copyWith(bonusTarget: target, bonusWant: 100));
      final step = mode.bonusPlan.steps.single;
      final progress = mode.inventoryBatchProgress(
        step: step,
        target: target,
        want: 100,
        progressKey: AfkCraftProgress.sessionKeyFor(
          targetName: target,
          recipeName: step.name,
          bonus: true,
        ),
        attemptsPerRound: step.count.toInt(),
      );
      void expectRejected() {
        final before = mode.state.value;
        expect(
          mode.completeInventoryBatch(
            step: step,
            progress: progress,
            completedBefore: 0,
            completedAfter: step.count.toInt(),
            bonus: true,
          ),
          isFalse,
        );
        expect(mode.state.value, same(before));
        expect(mode.canUndoCompletion(), isFalse);
      }

      mode.commitAmount('200', bonus: true);
      expectRejected();
      mode.updateState(
        (s) => s.copyWith(bonusTarget: 'Grilled Bird Meat', bonusWant: 100),
      );
      expectRejected();
    },
  );

  test('a bonus stack observes the AFK limit even on the default target', () {
    final profile = AfkWeightProfile(
      maximumWeightLt: 100,
      currentCarriedWeightLt: 45,
      safetyBufferLt: 10,
      featheryStepsLevel: 5,
    );
    final mode = setup(profile: profile);
    const target = 'Beer';
    final step = mode.bonusPlan.steps.single;
    final max = const AfkWeightCalculator()
        .calculate(
          mode: mode.mode,
          step: step,
          recipe: mode.selectedRecipe(target)!,
          rules: mode.owner.plannerRules,
          profile: profile,
          expectedOutputPerAttempt: step.produced / step.count,
        )
        .safeAttempts;
    expect(max, inInclusiveRange(1, 2999));
    expect(
      mode.resizeFromIngredient(
        target: target,
        ingredient: step.ingredients.singleWhere((i) => i.name == 'Sugar'),
        units: 3000,
        bonus: true,
      ),
      isNull,
    );
    expect(mode.bonusPlan.steps.single.count, max);
  });

  test('editing bonus Vinegar counts sugar used in Pickled Vegetables too', () {
    final mode = setup(owned: const {'Vinegar': 50});
    const target = 'Pickled Vegetables';
    mode.updateState((s) => s.copyWith(bonusTarget: target, bonusWant: 5000));
    double used() => mode.bonusPlan.steps
        .expand((step) => step.ingredients)
        .where((i) => i.name == 'Sugar')
        .fold(0.0, (n, i) => n + i.need);
    final vinegar = mode.bonusPlan.steps.first;
    expect(vinegar.name, 'Vinegar');
    expect(
      mode.resizeFromIngredient(
        target: target,
        ingredient: vinegar.ingredients.singleWhere((i) => i.name == 'Sugar'),
        units: 1234,
        bonus: true,
      ),
      isNull,
    );
    expect(used(), lessThanOrEqualTo(1234));
    mode.commitAmount('${mode.state.value.bonusWant + 1}', bonus: true);
    expect(used(), greaterThan(1234));
  });

  test('a batch obeys the same AFK weight cap as the popup', () {
    final profile = AfkWeightProfile(
      maximumWeightLt: 100,
      currentCarriedWeightLt: 45,
      safetyBufferLt: 10,
      featheryStepsLevel: 5,
    );
    final mode = setup(profile: profile);
    final step = mode.plan.value.steps.single;
    final max = const AfkWeightCalculator()
        .calculate(
          mode: mode.mode,
          step: step,
          recipe: mode.selectedRecipe(step.name)!,
          rules: mode.owner.plannerRules,
          profile: profile,
          expectedOutputPerAttempt: step.produced / step.count,
        )
        .safeAttempts;
    expect(max, inInclusiveRange(1, 3499));
    expect(resize(mode, 'Fruit Juice', 'Apple', 14000), isNull);
    expect(mode.plan.value.steps.single.count, max);
  });

  test('a full weight profile never commits an impossible batch', () {
    final mode = setup(
      profile: AfkWeightProfile(maximumWeightLt: 20, safetyBufferLt: 20),
    );
    final before = mode.state.value;
    expect(resize(mode, 'Fruit Juice', 'Apple', 14000), contains('weight'));
    expect(mode.state.value, same(before));
  });

  test('an edit inside a chain budgets the ingredient across both recipes', () {
    final mode = setup(
      target: 'Pickled Vegetables',
      owned: const {'Vinegar': 50},
    );
    double sugar() => mode.plan.value.steps
        .expand((s) => s.ingredients)
        .where((i) => i.name == 'Sugar')
        .fold(0.0, (n, i) => n + i.need);
    expect(resize(mode, 'Vinegar', 'Sugar', 1234), isNull);
    expect(sugar(), lessThanOrEqualTo(1234));
    expect(mode.plan.value.steps.any((s) => s.name == 'Vinegar'), isTrue);
    mode.commitAmount('${mode.state.value.want + 1}');
    expect(sugar(), greaterThan(1234));
  });

  test('editing an automatic substitute still sizes the named item', () {
    final mode = setup(chooseApple: false, owned: const {'Apple': 150});
    expect(resize(mode, 'Fruit Juice', 'Apple', 14000), isNull);
    expect(mode.plan.value.steps.single.ingredients.first.name, 'Apple');
    expect(mode.plan.value.steps.single.ingredients.first.need, 14000);
    expect(mode.state.value.inventory['Apple'], 150);
  });

  testWidgets(
    'a number edits in place, cancels with Escape and updates the whole queue on Enter or blur',
    (tester) async {
      tester.view.physicalSize = const Size(1500, 940);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final mode = setup();
      final spec = SakuraNightGardenSpec.theme;
      await tester.pumpWidget(
        AppOverlayCoordinatorHost(
          child: MaterialApp(
            theme: spec.materialTheme(),
            home: ThemeSpecScope(
              spec: spec,
              child: Scaffold(
                body: PlannerView(
                  controller: mode,
                  externalActions: PlannerExternalActions(
                    openRecipeBook: (_) {},
                    copyName: (_) async {},
                    checkPrices: (_) async =>
                        throw StateError('unexpected network request'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final apple = find.byKey(
        const ValueKey(
          'planner-ingredient-batch-quantity:Fruit Juice:Strawberry',
        ),
      );
      final salt = find.byKey(
        const ValueKey('planner-ingredient-batch-quantity:Fruit Juice:Salt'),
      );
      Finder activeEditor() => find.byWidgetPredicate(
        (w) => w is TextField && w.focusNode?.hasFocus == true,
      );
      Future<void> edit(String text) async {
        await tester.tap(apple);
        await tester.pumpAndSettle();
        expect(activeEditor(), findsOneWidget);
        await tester.enterText(activeEditor(), text);
      }

      final restingNumber = tester.getRect(apple);
      await tester.tap(apple);
      await tester.pumpAndSettle();
      final initial = tester.getRect(activeEditor());
      expect(initial.width, closeTo(restingNumber.width, 5));
      expect(initial.right, closeTo(restingNumber.right, 1));
      Future<double> underlineWidth(String value) async {
        await tester.enterText(activeEditor(), value);
        await tester.pump();
        final bounds = tester.getRect(activeEditor());
        expect(bounds.right, closeTo(initial.right, 1));
        return bounds.width;
      }

      final single = await underlineWidth('1');
      final grouped = await underlineWidth('14.000');
      expect(single, lessThan(initial.width));
      expect(grouped, greaterThan(initial.width));
      final long = await underlineWidth(
        '1234567890123456789012345678901234567890',
      );
      expect(long, greaterThan(grouped));
      expect(await underlineWidth(''), lessThan(single));
      expect(tester.takeException(), isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(mode.state.value.want, 100);
      await edit('1.5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(mode.state.value.want, 100);
      expect(find.text('Enter a whole number of items.'), findsOneWidget);
      await edit('14.003');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(apple).data, '14.000');
      expect(tester.widget<Text>(salt).data, '3.500');
      final top = find.descendant(
        of: find.byKey(PlannerActionKeys.p02),
        matching: find.byType(TextField),
      );
      expect(
        tester.widget<TextField>(top).controller!.text.replaceAll('.', ''),
        mode.state.value.want.toString(),
      );
      await edit('22');
      await tester.tap(salt);
      await tester.pumpAndSettle();
      expect(mode.plan.value.steps.single.count, 5);
      expect(tester.widget<Text>(apple).data, '20');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
