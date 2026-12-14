import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/state/planner_application_controller.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/afk_weight_calculator.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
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
