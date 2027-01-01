import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_inventory_input.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_light_controls.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_shared.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book_item_info_view.dart';
import 'package:bdo_craft_planner_flutter/features/shared/market_region_selector.dart';
import 'package:bdo_craft_planner_flutter/features/shared/mode_item_icon.dart';
import 'package:bdo_craft_planner_flutter/features/shared/npc_source_marker.dart';
import 'package:bdo_craft_planner_flutter/features/shared/profile_game_icon.dart';
import 'package:bdo_craft_planner_flutter/features/shared/recipe_variant_selector.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/components/app_button.dart';
import 'package:bdo_craft_planner_flutter/visual/components/app_substitute_button.dart';
import 'package:bdo_craft_planner_flutter/visual/components/app_surface.dart';
import 'package:bdo_craft_planner_flutter/visual/components/app_tooltip.dart';
import 'package:bdo_craft_planner_flutter/visual/components/app_vector_glyph.dart';
import 'package:bdo_craft_planner_flutter/visual/components/section_header.dart';
import 'package:bdo_craft_planner_flutter/visual/foundations/theme_spec.dart';
import 'package:bdo_craft_planner_flutter/visual/illuminated_ledger/ledger_ornament_painters.dart';
import 'package:bdo_craft_planner_flutter/visual/illuminated_ledger/ledger_spec.dart';
import 'package:bdo_craft_planner_flutter/visual/sakura_night_garden/sakura_botanical_assets.dart';
import 'package:bdo_craft_planner_flutter/visual/sakura_night_garden/sakura_spec.dart';
import 'package:bdo_craft_planner_flutter/visual/standard/standard_spec.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/action_hint_finder.dart';
import '../../support/availability_badge_finders.dart';
import '../shared/custom_icon_test_support.dart';
import 'planner_test_fixture.dart';

void main() {
  testWidgets('AFK Weight defaults to Needed and offers Max', (tester) async {
    await setPlannerTestSize(tester, const Size(1500, 940));
    final harness = PlannerTestHarness(
      supportingDataOverrides: const <String, Object?>{
        'itemWeightIds': <String, String>{
          'Intermediate Reagent': '1001',
          'Sunrise Herb': '1002',
        },
        'itemWeightsLtById': <String, double>{'1001': 2, '1002': 1},
      },
    );

    await tester.pumpWidget(harness.plannerHost());
    await tester.pump(const Duration(milliseconds: 200));

    final anchor = find.byKey(
      const ValueKey<String>('planner-afk-load:alchemy:Intermediate Reagent'),
    );
    expect(anchor, findsOneWidget);
    await tester.tap(anchor);
    await tester.pumpAndSettle();
    expect(find.text('Set carry weight'), findsOneWidget);
    await tester.tap(find.text('Set carry weight'));
    await tester.pumpAndSettle();
    expect(harness.afkWeightSettingsOpenCount, 1);

    harness.controller.updateDocument(
      (document) => document.copyWith(
        afkWeightProfile: document.afkWeightProfile.copyWith(
          maximumWeightLt: 100,
          currentCarriedWeightLt: 10,
          safetyBufferLt: 10,
        ),
      ),
      immediate: true,
    );
    await tester.pumpAndSettle();

    await tester.tap(anchor);
    await tester.pumpAndSettle();
    final popover = find.byWidgetPredicate(
      (widget) =>
          widget is AppSurface &&
          widget.semanticLabel == 'AFK Weight plan for Intermediate Reagent',
    );
    expect(tester.getSize(popover).width, closeTo(540, .01));
    expect(
      find.descendant(
        of: popover,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is PlannerItemIcon &&
              widget.name == 'Intermediate Reagent' &&
              widget.size == 50,
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: popover,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is PlannerItemIcon &&
              widget.name == 'Sunrise Herb' &&
              widget.size == 40,
        ),
      ),
      findsOneWidget,
    );
    final headerTitle = find.descendant(
      of: find.byKey(const ValueKey('planner-afk-drag-region')),
      matching: find.text('Intermediate Reagent'),
    );
    expect(tester.widget<Text>(headerTitle).style?.fontSize, 20);
    final ingredientName = find.descendant(
      of: popover,
      matching: find.text('Sunrise Herb'),
    );
    expect(tester.widget<Text>(ingredientName).style?.fontSize, 15);
    for (final key in const <ValueKey<String>>[
      ValueKey<String>('planner-afk-edit-profile'),
      ValueKey<String>('planner-afk-close'),
    ]) {
      final action = find.byKey(key);
      expect(tester.getSize(action).width, greaterThanOrEqualTo(46));
      expect(tester.getSize(action).height, greaterThanOrEqualTo(38));
    }
    for (final label in const <String>[
      'Needed',
      'ITEM',
      'EACH',
      'BATCH TOTAL',
      'Done',
    ]) {
      expect(
        find.descendant(of: popover, matching: find.text(label)),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(of: popover, matching: find.text('Max weight')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: popover, matching: find.text('Done with this load')),
      findsNothing,
    );
    expect(
      tester
          .widget<AppButton>(
            find.byKey(const ValueKey<String>('planner-afk-mode-needed')),
          )
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('planner-afk-needed-attempts')),
          )
          .data,
      '×10',
    );
    expect(
      find.byKey(const ValueKey<String>('planner-afk-goal-label')),
      findsNothing,
    );
    expect(find.text('Sunrise Herb'), findsWidgets);
    final neededTotal = find.byKey(
      const ValueKey<String>('planner-afk-total:Sunrise Herb'),
    );
    expect(tester.widget<Text>(neededTotal).data, '20');
    expect(
      tester
          .widget<Text>(
            find.byKey(
              const ValueKey<String>('planner-afk-per-craft:Sunrise Herb'),
            ),
          )
          .data,
      '2',
    );
    expect(
      find.bySemanticsLabel('Sunrise Herb, 2 per craft, 20 for this batch'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('planner-afk-total-weight')),
      findsNothing,
    );
    final afkDragRegion = find.byKey(
      const ValueKey<String>('planner-afk-drag-region'),
    );
    expect(afkDragRegion, findsOneWidget);
    expect(
      find.descendant(
        of: afkDragRegion,
        matching: find.byKey(
          const ValueKey<String>('planner-afk-edit-profile'),
        ),
      ),
      findsNothing,
    );
    final bodyScroll = find.byKey(
      const ValueKey<String>('planner-afk-item-list:needed:1'),
    );
    expect(bodyScroll, findsOneWidget);
    expect(
      find.descendant(of: bodyScroll, matching: afkDragRegion),
      findsNothing,
    );
    expect(
      find.descendant(
        of: bodyScroll,
        matching: find.byKey(const ValueKey<String>('planner-afk-mode-needed')),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: bodyScroll,
        matching: find.byKey(
          const ValueKey<String>('planner-afk-complete-round'),
        ),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: popover,
        matching: find.byKey(
          const ValueKey<String>('planner-afk-complete-round'),
        ),
      ),
      findsOneWidget,
    );
    final dashboard = find.byKey(
      const ValueKey<String>('planner-afk-dashboard'),
    );
    final itemsPane = find.byKey(
      const ValueKey<String>('planner-afk-items-pane'),
    );
    final popoverRect = tester.getRect(popover);
    final dashboardRect = tester.getRect(dashboard);
    final itemsRect = tester.getRect(itemsPane);
    expect(itemsRect.left, closeTo(dashboardRect.left, 1));
    expect(itemsRect.top, greaterThan(dashboardRect.bottom));
    expect(popoverRect.inflate(1).contains(itemsRect.bottomRight), isTrue);
    expect(
      find.byKey(const ValueKey<String>('planner-afk-copy-load')),
      findsNothing,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('planner-afk-mode-maximum')),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AppButton>(
            find.byKey(const ValueKey<String>('planner-afk-mode-maximum')),
          )
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('planner-afk-safe-attempts')),
          )
          .data,
      '×40',
    );
    final maximumTotal = find.byKey(
      const ValueKey<String>('planner-afk-total:Sunrise Herb'),
    );
    expect(tester.widget<Text>(maximumTotal).data, '80');
    expect(find.text('BATCH TOTAL'), findsOneWidget);
    expect(popover, findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(popover, findsNothing);
    await harness.controller.dispose();
  });

  testWidgets(
    'AFK Weight persists numbered loads and uses a final partial load',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1500, 940));
      final harness = PlannerTestHarness(
        supportingDataOverrides: const <String, Object?>{
          'itemWeightIds': <String, String>{
            'Intermediate Reagent': '1001',
            'Sunrise Herb': '1002',
          },
          'itemWeightsLtById': <String, double>{'1001': 2, '1002': 1},
        },
      );
      harness.controller.updateDocument(
        (document) => document.copyWith(
          afkWeightProfile: document.afkWeightProfile.copyWith(
            maximumWeightLt: 100,
            currentCarriedWeightLt: 10,
            safetyBufferLt: 10,
          ),
          alchemy: document.alchemy.copyWith(want: 90),
        ),
        immediate: true,
      );

      await tester.pumpWidget(harness.plannerHost());
      await tester.pumpAndSettle();

      const anchorKey = ValueKey<String>(
        'planner-afk-load:alchemy:Intermediate Reagent',
      );
      final anchor = find.byKey(anchorKey);
      await tester.tap(anchor);
      await tester.pumpAndSettle();

      void expectRound(
        String label,
        String attempts,
        String ingredientCount,
        String action,
      ) {
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('planner-afk-round-label')),
              )
              .data,
          label,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(
                  const ValueKey<String>('planner-afk-needed-attempts'),
                ),
              )
              .data,
          '×$attempts',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(
                  const ValueKey<String>('planner-afk-total:Sunrise Herb'),
                ),
              )
              .data,
          ingredientCount,
        );
        expect(find.text(action), findsOneWidget);
      }

      expectRound('Batch 1 / 3', '40', '80', 'Next');
      await tester.tap(
        find.byKey(const ValueKey<String>('planner-afk-complete-round')),
      );
      await tester.pumpAndSettle();
      expectRound('Batch 2 / 3', '40', '80', 'Next');
      expect(
        harness.controller.active.state.value.inventory['Intermediate Reagent'],
        40,
      );
      expect(harness.controller.active.plan.value.steps.first.count, 50);
      await tester.tap(
        find.byKey(const ValueKey<String>('planner-afk-undo-round')),
      );
      await tester.pumpAndSettle();
      expectRound('Batch 1 / 3', '40', '80', 'Next');
      expect(
        harness
                .controller
                .active
                .state
                .value
                .inventory['Intermediate Reagent'] ??
            0,
        0,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('planner-afk-complete-round')),
      );
      await tester.pumpAndSettle();
      expectRound('Batch 2 / 3', '40', '80', 'Next');

      final progressKey = AfkCraftProgress.sessionKeyFor(
        targetName: 'Clear Liquid Reagent',
        recipeName: 'Intermediate Reagent',
      );
      expect(
        harness.controller.active.state.value
            .afkCraftProgressFor(
              'Intermediate Reagent',
              progressKey: progressKey,
            )
            ?.completedAttempts,
        40,
      );

      await tester.tap(
        find.bySemanticsLabel('Close AFK Weight for Intermediate Reagent'),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('planner-afk-round-label')),
        findsNothing,
      );
      await tester.tap(anchor);
      await tester.pumpAndSettle();
      expectRound('Batch 2 / 3', '40', '80', 'Next');

      await tester.tap(
        find.byKey(const ValueKey<String>('planner-afk-complete-round')),
      );
      await tester.pumpAndSettle();
      expectRound('Batch 3 / 3', '10', '20', 'Done');

      await tester.tap(
        find.byKey(const ValueKey<String>('planner-afk-complete-round')),
      );
      await tester.pumpAndSettle();
      // The completed card/popover leaves the queue; Undo remains in its header.
      expect(anchor, findsNothing);
      expect(
        harness.controller.active.state.value.inventory['Intermediate Reagent'],
        90,
      );
      expect(
        harness.controller.active.state.value
            .afkCraftProgressFor(
              'Intermediate Reagent',
              progressKey: progressKey,
            )
            ?.completedAttempts,
        90,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('planner-undo-completion')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('planner-undo-confirm')));
      await tester.pumpAndSettle();
      await tester.tap(anchor);
      await tester.pumpAndSettle();
      expectRound('Batch 3 / 3', '10', '20', 'Done');

      await tester.tap(
        find.byKey(const ValueKey<String>('planner-afk-complete-round')),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await tester.tap(
          find.byKey(const ValueKey<String>('planner-undo-completion')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('planner-undo-confirm')));
        await tester.pumpAndSettle();
      }
      expect(
        harness
                .controller
                .active
                .state
                .value
                .inventory['Intermediate Reagent'] ??
            0,
        0,
      );
      await tester.tap(anchor);
      await tester.pumpAndSettle();
      expectRound('Batch 1 / 3', '40', '80', 'Next');
      expect(
        harness.controller.active.state.value
                .afkCraftProgressFor(
                  'Intermediate Reagent',
                  progressKey: progressKey,
                )
                ?.completedAttempts ??
            0,
        0,
      );
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets('AFK Weight grows from three to five visible ingredient rows', (
    tester,
  ) async {
    await setPlannerTestSize(tester, const Size(1500, 940));
    final materialNames = <String>[
      'Material One',
      'Material Two',
      'Material Three',
      'Material Four',
      'Material Five',
      for (var i = 6; i <= 14; i++) 'Material $i',
    ];
    final harness = PlannerTestHarness(
      supportingDataOverrides: <String, Object?>{
        'itemWeightIds': <String, String>{
          'Intermediate Reagent': '1001',
          'Material One': '1101',
          'Material Two': '1102',
          'Material Three': '1103',
          'Material Four': '1104',
          'Material Five': '1105',
          for (var i = 6; i <= 14; i++) 'Material $i': '${1100 + i}',
        },
        'itemWeightsLtById': <String, double>{
          '1001': 1,
          '1101': 0.1,
          '1102': 0.1,
          '1103': 0.1,
          '1104': 0.1,
          '1105': 0.1,
          for (var i = 6; i <= 14; i++) '${1100 + i}': 0.1,
        },
      },
    );

    void useIngredientCount(int count) {
      harness.controller.updateDocument(
        (document) => document.copyWith(
          afkWeightProfile: document.afkWeightProfile.copyWith(
            maximumWeightLt: 1000,
            currentCarriedWeightLt: 0,
            safetyBufferLt: 10,
          ),
          alchemy: document.alchemy.copyWith(
            recipeEdits: <String, RecipeState?>{
              ...document.alchemy.recipeEdits,
              'Intermediate Reagent': RecipeState(
                type: 'alchemy',
                ingredients: <IngredientState>[
                  for (final name in materialNames.take(count))
                    IngredientState(name: name, quantity: 1),
                ],
              ),
              for (final name in materialNames) name: RecipeState(),
            },
          ),
        ),
        immediate: true,
      );
    }

    useIngredientCount(3);
    await tester.pumpWidget(harness.plannerHost());
    await tester.pumpAndSettle();
    const anchorKey = ValueKey<String>(
      'planner-afk-load:alchemy:Intermediate Reagent',
    );
    await tester.tap(find.byKey(anchorKey));
    await tester.pumpAndSettle();
    final split = find.byKey(const ValueKey<String>('planner-afk-split'));
    final neededList = find.byKey(
      const ValueKey<String>('planner-afk-item-list:needed:1'),
    );
    final threeRowHeight = tester.getSize(split).height;
    expect(threeRowHeight, lessThan(680));
    expect(
      find.descendant(
        of: neededList,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is PlannerItemIcon && materialNames.contains(widget.name),
        ),
      ),
      findsNWidgets(3),
    );

    await tester.tap(find.byKey(const ValueKey<String>('planner-afk-close')));
    await tester.pumpAndSettle();
    useIngredientCount(5);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(anchorKey));
    await tester.pumpAndSettle();
    final fiveRowHeight = tester.getSize(split).height;
    expect(fiveRowHeight, lessThanOrEqualTo(680));
    expect(fiveRowHeight - threeRowHeight, inInclusiveRange(90, 140));
    expect(
      find.descendant(
        of: neededList,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is PlannerItemIcon && materialNames.contains(widget.name),
        ),
      ),
      findsNWidgets(5),
    );
    final done = find.byKey(
      const ValueKey<String>('planner-afk-complete-round'),
    );
    expect(
      tester.getRect(done).bottom,
      lessThanOrEqualTo(tester.getRect(split).bottom),
    );
    await tester.tap(find.byKey(const ValueKey('planner-afk-close')));
    await tester.pumpAndSettle();
    useIngredientCount(14);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(anchorKey));
    await tester.pumpAndSettle();
    final longPanel = tester.getRect(split);
    final close = find.byKey(const ValueKey('planner-afk-close'));
    final closeBounds = tester.getRect(close);
    expect(longPanel.height, lessThanOrEqualTo(680));
    final last = find.byKey(
      const ValueKey('planner-afk-ingredient-band:Material 14'),
    );
    for (final finder in [last, done]) {
      final element = tester.element(finder);
      await Scrollable.of(
        element,
      ).position.ensureVisible(element.findRenderObject()!);
      await tester.pumpAndSettle();
      expect(longPanel.contains(tester.getCenter(finder)), isTrue);
    }
    expect(tester.getRect(close), closeBounds);
    expect(tester.takeException(), isNull);
    await harness.controller.dispose();
  });

  testWidgets(
    'quality batch and AFK totals use whole ingredients for every attempt',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1500, 940));
      final harness = PlannerTestHarness(
        supportingDataOverrides: const <String, Object?>{
          'itemWeightIds': <String, String>{
            'Intermediate Reagent': '1001',
            'Special Sunrise Herb': '1002',
          },
          'itemWeightsLtById': <String, double>{'1001': 2, '1002': 1},
        },
      );
      harness.controller.active.selectIngredientGrade(
        parentName: 'Intermediate Reagent',
        ingredientName: 'Sunrise Herb',
        grade: 'special',
      );
      harness.controller.updateDocument(
        (document) => document.copyWith(
          afkWeightProfile: document.afkWeightProfile.copyWith(
            maximumWeightLt: 100,
            currentCarriedWeightLt: 10,
            safetyBufferLt: 10,
          ),
        ),
        immediate: true,
      );

      await tester.pumpWidget(harness.plannerHost());
      await tester.pumpAndSettle();

      final step = harness.controller.active.plan.value.steps.firstWhere(
        (candidate) => candidate.name == 'Intermediate Reagent',
      );
      expect(step.count, 10);
      expect(step.ingredients.single.need, 10);
      final queuePerAttempt = find.byKey(
        const ValueKey<String>(
          'planner-ingredient-batch-quantity:'
          'Intermediate Reagent:Sunrise Herb',
        ),
      );
      expect(tester.widget<Text>(queuePerAttempt).data, '10');
      expect(
        tester
            .widget<Text>(
              find.byKey(
                const ValueKey<String>(
                  'planner-ingredient-per-craft-quantity:'
                  'Intermediate Reagent:Sunrise Herb',
                ),
              ),
            )
            .data,
        'x1',
      );
      expect(find.text('0,4 each'), findsNothing);

      await tester.tap(
        find.byKey(
          const ValueKey<String>(
            'planner-afk-load:alchemy:Intermediate Reagent',
          ),
        ),
      );
      await tester.pumpAndSettle();

      final afkTotal = find.byKey(
        const ValueKey<String>('planner-afk-total:Special Sunrise Herb'),
      );
      expect(tester.widget<Text>(afkTotal).data, '10');
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets('AFK one-attempt labels aggregate duplicate resolved stacks', (
    tester,
  ) async {
    await setPlannerTestSize(tester, const Size(1500, 940));
    final harness = PlannerTestHarness(
      supportingDataOverrides: const <String, Object?>{
        'itemWeightIds': <String, String>{
          'Intermediate Reagent': '1001',
          'Shared Blend': '1002',
        },
        'itemWeightsLtById': <String, double>{'1001': 2, '1002': 1},
      },
    );
    harness.controller.updateDocument(
      (document) => document.copyWith(
        afkWeightProfile: document.afkWeightProfile.copyWith(
          maximumWeightLt: 100,
          currentCarriedWeightLt: 10,
          safetyBufferLt: 10,
        ),
        alchemy: document.alchemy.copyWith(
          recipeEdits: <String, RecipeState?>{
            ...document.alchemy.recipeEdits,
            'Intermediate Reagent': RecipeState(
              type: 'alchemy',
              ingredients: <IngredientState>[
                IngredientState(
                  name: 'Sunrise Herb',
                  quantity: 1,
                  options: const <String>['Sunrise Herb', 'Shared Blend'],
                  substituteGroup: 'First blend',
                  substituteRatios: const <String, double>{'Shared Blend': 1},
                ),
                IngredientState(
                  name: 'Silver Azalea',
                  quantity: 2,
                  options: const <String>['Silver Azalea', 'Shared Blend'],
                  substituteGroup: 'Second blend',
                  substituteRatios: const <String, double>{'Shared Blend': 1},
                ),
              ],
            ),
            'Shared Blend': RecipeState(),
          },
          substituteChoices: const <String, String>{
            'recipe:Intermediate Reagent:First blend': 'Shared Blend',
            'recipe:Intermediate Reagent:Second blend': 'Shared Blend',
          },
        ),
      ),
      immediate: true,
    );

    await tester.pumpWidget(harness.plannerHost());
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        const ValueKey<String>('planner-afk-load:alchemy:Intermediate Reagent'),
      ),
    );
    await tester.pumpAndSettle();

    final total = find.byKey(
      const ValueKey<String>('planner-afk-total:Shared Blend'),
    );
    expect(total, findsOneWidget);
    expect(tester.widget<Text>(total).data, '12');
    expect(tester.takeException(), isNull);
    await harness.controller.dispose();
  });

  testWidgets('AFK Weight remains usable at 140 percent text scaling', (
    tester,
  ) async {
    await setPlannerTestSize(tester, const Size(1200, 752));
    final harness = PlannerTestHarness(
      supportingDataOverrides: const <String, Object?>{
        'itemWeightIds': <String, String>{
          'Intermediate Reagent': '1001',
          'Sunrise Herb': '1002',
        },
        'itemWeightsLtById': <String, double>{'1001': 2, '1002': 1},
      },
    );
    harness.controller.updateDocument(
      (document) => document.copyWith(
        afkWeightProfile: document.afkWeightProfile.copyWith(
          maximumWeightLt: 100,
          currentCarriedWeightLt: 10,
          safetyBufferLt: 10,
        ),
        alchemy: document.alchemy.copyWith(want: 90),
      ),
      immediate: true,
    );

    await tester.pumpWidget(
      harness.plannerHost(
        textScaler: const TextScaler.linear(1.4),
        spec: SakuraNightGardenSpec.theme,
      ),
    );
    await tester.pumpAndSettle();
    final compactAnchor = find.byKey(
      const ValueKey<String>('planner-afk-load:alchemy:Intermediate Reagent'),
    );
    expect(
      find.descendant(of: compactAnchor, matching: find.text('AFK Weight')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: compactAnchor,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is ProfileIcon &&
              widget.artwork == ProfileArtwork.weight &&
              widget.size >= 16,
        ),
      ),
      findsOneWidget,
    );
    await tester.tap(compactAnchor);
    await tester.pumpAndSettle();

    final popover = find.byWidgetPredicate(
      (widget) =>
          widget is AppSurface &&
          widget.semanticLabel == 'AFK Weight plan for Intermediate Reagent',
    );
    final popoverRect = tester.getRect(popover);
    expect(popoverRect.left, greaterThanOrEqualTo(22));
    expect(popoverRect.top, greaterThanOrEqualTo(22));
    expect(popoverRect.right, lessThanOrEqualTo(1178));
    expect(popoverRect.bottom, lessThanOrEqualTo(730));
    expect(
      find.byKey(const ValueKey<String>('planner-afk-mode-needed')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('planner-afk-complete-round')),
      findsOneWidget,
    );
    expect(find.text('Next'), findsOneWidget);
    final bodyScroll = find.descendant(
      of: popover,
      matching: find.byType(SingleChildScrollView),
    );
    final nextButton = find.byKey(
      const ValueKey<String>('planner-afk-complete-round'),
    );
    expect(
      find.descendant(of: bodyScroll, matching: nextButton),
      findsOneWidget,
    );
    final element = tester.element(nextButton);
    await Scrollable.of(
      element,
    ).position.ensureVisible(element.findRenderObject()!);
    await tester.pumpAndSettle();
    final nextRect = tester.getRect(nextButton);
    expect(nextRect.top, greaterThanOrEqualTo(popoverRect.top));
    expect(nextRect.bottom, lessThanOrEqualTo(popoverRect.bottom));
    await tester.tap(nextButton);
    await tester.pumpAndSettle();
    expect(find.text('Batch 2 / 3'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await harness.controller.dispose();
  });

  for (final size in const <Size>[Size(1200, 752), Size(1500, 940)]) {
    testWidgets('queue recipe squares switch the whole formula at '
        '${size.width.toInt()}x${size.height.toInt()}', (tester) async {
      await setPlannerTestSize(tester, size);
      final harness = PlannerTestHarness(includeRecipeVariants: true);

      await tester.pumpWidget(
        harness.plannerHost(spec: SakuraNightGardenSpec.theme),
      );
      await tester.pumpAndSettle();

      final first = find.byKey(
        RecipeVariantSelector.choiceKey(
          'Clear Liquid Reagent',
          'reagent-route',
        ),
      );
      final second = find.byKey(
        RecipeVariantSelector.choiceKey('Clear Liquid Reagent', 'herb-route'),
      );
      expect(first, findsOneWidget);
      expect(second, findsOneWidget);
      expect(
        find.byKey(
          RecipeVariantSelector.batchChoiceKey('Clear Liquid Reagent', 1),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(
          RecipeVariantSelector.batchChoiceKey('Clear Liquid Reagent', 10),
        ),
        findsOneWidget,
      );
      final card = find.byWidgetPredicate(
        (widget) =>
            widget is AppSurface &&
            widget.semanticLabel == 'Clear Liquid Reagent craft step',
      );
      final nameRect = tester.getRect(
        find.byKey(PlannerActionKeys.row('P10', 'Clear Liquid Reagent')),
      );
      final methodRect = tester.getRect(
        find.descendant(of: card, matching: find.text('Residence Alchemy')),
      );
      final selectorRect = tester.getRect(
        find.descendant(of: card, matching: find.byType(RecipeVariantSelector)),
      );
      final summaryRect = tester.getRect(
        find.byKey(
          const ValueKey<String>('planner-step-summary:Clear Liquid Reagent'),
        ),
      );
      expect(methodRect.top, greaterThanOrEqualTo(nameRect.bottom));
      expect(selectorRect.top, greaterThanOrEqualTo(nameRect.bottom));
      expect(summaryRect.inflate(1).contains(methodRect.center), isTrue);
      expect(
        harness.controller.active.selectedRecipeVariantId(
          'Clear Liquid Reagent',
        ),
        'reagent-route',
      );

      await tester.tap(second);
      await tester.pumpAndSettle();

      expect(harness.controller.active.state.value.recipeVariantChoices, {
        'Clear Liquid Reagent': 'herb-route',
      });
      expect(
        harness.controller.active
            .selectedRecipe('Clear Liquid Reagent')
            ?.ingredients
            .single
            .name,
        'Silver Azalea',
      );
      expect(
        harness.controller.active.plan.value.missing
            .where((row) => row.name == 'Silver Azalea')
            .single
            .need,
        40,
      );
      await tester.tap(
        find.byKey(
          RecipeVariantSelector.batchChoiceKey('Clear Liquid Reagent', 10),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        harness.controller.active.selectedRecipeVariantId(
          'Clear Liquid Reagent',
        ),
        'herb-route-10x',
      );
      final selectedBatchQuantity = find.byKey(
        const ValueKey<String>(
          'planner-ingredient-batch-quantity:'
          'Clear Liquid Reagent:Silver Azalea',
        ),
      );
      expect(selectedBatchQuantity, findsOneWidget);
      expect(tester.widget<Text>(selectedBatchQuantity).data, '40');
      await tester.pumpWidget(
        harness.plannerHost(
          textScaler: const TextScaler.linear(1.3),
          spec: SakuraNightGardenSpec.theme,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(
          RecipeVariantSelector.batchChoiceKey('Clear Liquid Reagent', 10),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    });
  }

  testWidgets(
    'planner commits amount from keyboard and exposes command semantics',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1200, 752));
      final harness = PlannerTestHarness();
      final semantics = tester.ensureSemantics();

      await tester.pumpWidget(harness.plannerHost());
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(PlannerActionKeys.p01), findsOneWidget);
      expect(find.byKey(PlannerActionKeys.p02), findsOneWidget);
      expect(find.bySemanticsLabel('Alchemy Planner'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Build or recalculate plan'),
        findsOneWidget,
      );

      final amount = find.descendant(
        of: find.byKey(PlannerActionKeys.p02),
        matching: find.byType(TextField),
      );
      await tester.enterText(amount, '-2.8');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 200));
      expect(harness.controller.active.state.value.want, 1);

      await tester.tap(find.byKey(PlannerActionKeys.p05));
      await tester.tap(find.byKey(PlannerActionKeys.p03));
      await tester.pump();
      expect(
        harness.controller.active.state.value.ignoreTargetInventory,
        isFalse,
      );
      expect(harness.recipeRequests.single.context.name, 'planner');
      expect(tester.takeException(), isNull);
      semantics.dispose();
      await harness.controller.dispose();
    },
  );

  testWidgets(
    'owned amount survives a Windows edit-event row rebuild and Add',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1500, 940));
      final harness = PlannerTestHarness();
      harness.controller.active.setIgnoreOwnedIngredients(false);
      await tester.pumpWidget(harness.plannerHost());
      await tester.pump(const Duration(milliseconds: 200));

      const name = 'Sunrise Herb';
      Finder ownedField() => find.descendant(
        of: find.byKey(PlannerActionKeys.row('P18', name)),
        matching: find.byType(TextField),
      );

      await tester.ensureVisible(ownedField());
      await tester.pump();
      final editingController = tester
          .widget<TextField>(ownedField())
          .controller!;

      // Model the vulnerable part of a Windows platform edit: EditableText's
      // controller has the new value, then its lazy list row is rebuilt before
      // a mirrored onChanged draft can become authoritative.
      editingController.value = const TextEditingValue(
        text: '1',
        selection: TextSelection.collapsed(offset: 1),
      );
      expect(
        harness.controller.active.commitInventory(name, '1000000'),
        isTrue,
      );
      await tester.pump();
      expect(ownedField(), findsNothing);

      expect(harness.controller.active.commitInventory(name, '0'), isTrue);
      await tester.pump(const Duration(milliseconds: 200));

      expect(ownedField(), findsOneWidget);
      final rebuiltController = tester
          .widget<TextField>(ownedField())
          .controller!;
      expect(rebuiltController, same(editingController));
      expect(rebuiltController.text, '1');

      await tester.tap(find.byKey(PlannerActionKeys.row('P19', name)));
      await tester.pump(const Duration(milliseconds: 200));

      expect(harness.controller.active.state.value.inventory[name], 1);
      expect(rebuiltController.text, '0');
      expect(find.text('Enter a nonnegative amount'), findsNothing);
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets(
    'Imperfect Lightstone Need First supports Enter and Add without a double add',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1500, 940));
      final harness = PlannerTestHarness(includeLightstoneNeed: true);
      const name = 'Imperfect Lightstone of Flora';

      await tester.pumpWidget(harness.plannerHost());
      await tester.pump(const Duration(milliseconds: 200));

      Finder ownedActions() => find.byKey(PlannerActionKeys.row('P18', name));
      Finder ownedField() =>
          find.descendant(of: ownedActions(), matching: find.byType(TextField));

      expect(
        harness.controller.active.state.value.ignoreIngredientInventory,
        isTrue,
      );
      _expectNeedValues(
        tester,
        harness.controller.active.plan.value.missing.single.key,
        need: '40',
        have: '0',
        missing: '40',
      );
      await tester.ensureVisible(ownedField());
      final id = harness.controller.active.plan.value.missing.single.key;
      final fill = find.byKey(ValueKey('fill-draft:$id'));
      await tester.tap(fill);
      await tester.pump();
      expect(tester.widget<TextField>(ownedField()).controller!.text, '40');
      expect(harness.controller.active.state.value.inventory[name], isNull);
      await tester.enterText(ownedField(), '12');
      await tester.tap(fill);
      await tester.pump();
      expect(tester.widget<TextField>(ownedField()).controller!.text, '12');
      await tester.tap(ownedField());
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 200));

      expect(harness.controller.active.state.value.inventory[name], 12);
      expect(
        harness.controller.active.state.value.ignoreIngredientInventory,
        isFalse,
      );
      _expectNeedValues(
        tester,
        harness.controller.active.plan.value.missing.single.key,
        need: '40',
        have: '12',
        missing: '28',
      );
      expect(tester.widget<TextField>(ownedField()).controller!.text, '0');

      await tester.enterText(ownedField(), '10000');
      expect(tester.widget<TextField>(ownedField()).controller!.text, '10.000');
      await tester.tap(find.byKey(PlannerActionKeys.row('P19', name)));
      await tester.pump(const Duration(milliseconds: 200));

      expect(harness.controller.active.state.value.inventory[name], 10012);
      expect(ownedActions(), findsNothing);
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets(
    'Need First keeps invalid, zero, and paused Add drafts without mutation',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1500, 940));
      final harness = PlannerTestHarness(includeLightstoneNeed: true);
      const name = 'Imperfect Lightstone of Flora';

      await tester.pumpWidget(harness.plannerHost());
      await tester.pump(const Duration(milliseconds: 200));

      final ownedActions = find.byKey(PlannerActionKeys.row('P18', name));
      final ownedField = find.descendant(
        of: ownedActions,
        matching: find.byType(TextField),
      );
      await tester.ensureVisible(ownedField);

      await tester.enterText(ownedField, 'not a number');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(find.text('Enter a nonnegative amount'), findsOneWidget);
      expect(harness.controller.active.state.value.inventory, isEmpty);
      expect(
        harness.controller.active.state.value.ignoreIngredientInventory,
        isTrue,
      );

      await tester.enterText(ownedField, '0');
      await tester.tap(find.byKey(PlannerActionKeys.row('P19', name)));
      await tester.pump();
      expect(
        find.text('Enter an amount greater than zero to add'),
        findsOneWidget,
      );
      expect(tester.widget<TextField>(ownedField).controller!.text, '0');
      expect(harness.controller.active.state.value.inventory, isEmpty);

      await tester.enterText(ownedField, '7');
      harness.controller.freezeMutationsForRestart();
      await tester.tap(find.byKey(PlannerActionKeys.row('P19', name)));
      await tester.pump();
      expect(find.text("Couldn't add right now"), findsOneWidget);
      expect(tester.widget<TextField>(ownedField).controller!.text, '7');
      expect(harness.controller.active.state.value.inventory, isEmpty);
      expect(
        harness.controller.active.state.value.ignoreIngredientInventory,
        isTrue,
      );
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets(
    'target options keep icons while the selected field stays icon-free',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1500, 940));
      final harness = PlannerTestHarness();
      await tester.pumpWidget(harness.plannerHost());
      await tester.pump(const Duration(milliseconds: 200));

      Finder targetField() => find.descendant(
        of: find.byKey(PlannerActionKeys.p01),
        matching: find.byType(TextField),
      );
      void expectIconFreeSelectedField() {
        final field = tester.widget<TextField>(targetField());
        expect(field.decoration?.prefixIcon, isNull);
        expect(
          find.descendant(
            of: find.byKey(PlannerActionKeys.p01),
            matching: find.byType(PlannerItemIcon),
          ),
          findsNothing,
        );
      }

      expectIconFreeSelectedField();
      await tester.tap(targetField());
      await tester.enterText(targetField(), 'Pure Powder');
      await tester.pump();

      final choices = find.bySemanticsLabel('Choose recipe choices');
      expect(choices, findsOneWidget);
      expect(tester.getSize(choices).width, 460);
      expect(tester.getSize(choices).height, lessThanOrEqualTo(420));
      expect(tester.getSize(choices).height, greaterThanOrEqualTo(82));
      final option = find.byWidgetPredicate(
        (widget) =>
            widget is AppButton &&
            widget.semanticLabel == 'Select Pure Powder Reagent',
      );
      expect(option, findsOneWidget);
      final optionIcon = tester.widget<PlannerItemIcon>(
        find.descendant(of: option, matching: find.byType(PlannerItemIcon)),
      );
      expect(optionIcon.name, 'Pure Powder Reagent');
      expect(optionIcon.size, 42);
      expect(tester.getSize(option).height, greaterThanOrEqualTo(60));
      final optionLabel = tester.widget<Text>(
        find.descendant(of: option, matching: find.text('Pure Powder Reagent')),
      );
      expect(optionLabel.style?.fontSize, 16);
      expect(tester.widget<TextField>(targetField()).style?.fontSize, 16);

      final mouse = await tester.startGesture(
        tester.getCenter(option),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(option, findsOneWidget);
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        harness.controller.active.state.value.target,
        'Pure Powder Reagent',
      );
      expect(
        tester.widget<TextField>(targetField()).controller?.text,
        'Pure Powder Reagent',
      );
      expect(choices, findsNothing);
      expectIconFreeSelectedField();
      await tester.tap(targetField());
      await tester.pump();
      expect(find.bySemanticsLabel('Choose recipe choices'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is PlannerItemIcon &&
              widget.name == 'Pure Powder Reagent' &&
              widget.size == plannerStandardCommandControlHeight,
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets(
    'target chooser supports arrow selection without an extra Tab stop',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1500, 940));
      final harness = PlannerTestHarness();
      await tester.pumpWidget(harness.plannerHost());
      await tester.pump(const Duration(milliseconds: 200));

      final targetHost = find.byKey(PlannerActionKeys.p01);
      final targetField = find.descendant(
        of: targetHost,
        matching: find.byType(TextField),
      );
      final keyObserver = tester.widget<Focus>(
        find.descendant(
          of: targetHost,
          matching: find.byWidgetPredicate(
            (widget) => widget is Focus && widget.onKeyEvent != null,
          ),
        ),
      );
      expect(keyObserver.skipTraversal, isTrue);
      expect(keyObserver.canRequestFocus, isFalse);

      await tester.tap(targetField);
      await tester.enterText(targetField, '');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 200));

      expect(harness.controller.active.state.value.target, "Clown's Blood");
      expect(
        tester.widget<TextField>(targetField).controller!.text,
        "Clown's Blood",
      );
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets(
    'larger target choices stay inside a compact enlarged-text host',
    (tester) async {
      await setPlannerTestSize(tester, const Size(900, 700));
      final harness = PlannerTestHarness();
      await tester.pumpWidget(
        harness.plannerHost(textScaler: const TextScaler.linear(1.3)),
      );
      await tester.pump(const Duration(milliseconds: 200));

      final targetField = find.descendant(
        of: find.byKey(PlannerActionKeys.p01),
        matching: find.byType(TextField),
      );
      await tester.tap(targetField);
      await tester.enterText(targetField, '');
      await tester.pump();

      final choices = find.bySemanticsLabel('Choose recipe choices');
      final rect = tester.getRect(choices);
      expect(rect.width, 460);
      expect(rect.height, lessThanOrEqualTo(420));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(900));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(700));
      expect(tester.takeException(), isNull);

      await harness.controller.dispose();
    },
  );

  testWidgets(
    'Sakura keeps one external target icon and real icons in target options',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1500, 940));
      final harness = PlannerTestHarness();
      await tester.pumpWidget(
        harness.plannerHost(spec: SakuraNightGardenSpec.theme),
      );
      await tester.pump(const Duration(milliseconds: 200));

      final targetHost = find.byKey(PlannerActionKeys.p01);
      final targetField = find.descendant(
        of: targetHost,
        matching: find.byType(TextField),
      );
      expect(targetField, findsOneWidget);
      expect(tester.widget<TextField>(targetField).style?.fontSize, 15);
      expect(
        tester.widget<TextField>(targetField).decoration?.prefixIcon,
        isNull,
      );
      expect(
        find.descendant(of: targetHost, matching: find.byType(PlannerItemIcon)),
        findsNothing,
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is PlannerItemIcon &&
              widget.name == 'Clear Liquid Reagent' &&
              widget.size == 54,
        ),
        findsOneWidget,
      );

      await tester.tap(targetField);
      await tester.enterText(targetField, 'Pure Powder');
      await tester.pump();
      final option = find.byWidgetPredicate(
        (widget) =>
            widget is AppButton &&
            widget.semanticLabel == 'Select Pure Powder Reagent',
      );
      expect(option, findsOneWidget);
      final optionIcon = tester.widget<PlannerItemIcon>(
        find.descendant(of: option, matching: find.byType(PlannerItemIcon)),
      );
      expect(optionIcon.name, 'Pure Powder Reagent');
      expect(optionIcon.size, 42);

      await tester.tap(option);
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester.widget<TextField>(targetField).decoration?.prefixIcon,
        isNull,
      );
      expect(
        find.descendant(of: targetHost, matching: find.byType(PlannerItemIcon)),
        findsNothing,
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is PlannerItemIcon &&
              widget.name == 'Pure Powder Reagent' &&
              widget.size == 54,
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets(
    'queue title changes only its own incoming substitute, never an ancestor choice',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1500, 940));
      final harness = PlannerTestHarness(includeQueueTitleSubstitutes: true);

      await tester.pumpWidget(harness.plannerHost());
      await tester.pump(const Duration(milliseconds: 200));

      final targetStep = harness.controller.active.plan.value.steps.firstWhere(
        (step) => step.name == 'Clear Liquid Reagent',
      );
      expect(
        targetStep.ingredients
            .where((ingredient) => ingredient.options.length > 1)
            .length,
        1,
      );

      final queueTitleChoice = find.byKey(
        PlannerActionKeys.row('P12', 'queue-title:Intermediate Reagent'),
      );
      expect(
        find.byKey(
          PlannerActionKeys.row('P12', 'queue-title:Intermediate Powder'),
        ),
        findsNothing,
      );
      _expectSwapAction(tester, queueTitleChoice, 'Intermediate Reagent');
      expect(
        find.byKey(PlannerActionKeys.row('P10', 'Intermediate Powder')),
        findsOneWidget,
      );

      await tester.tap(queueTitleChoice);
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.bySemanticsLabel('Substitute choices for Intermediate Reagent'),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(PlannerActionKeys.row('P13', 'Alternate Reagent')),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        harness
            .controller
            .active
            .state
            .value
            .substituteChoices['recipe:Clear Liquid Reagent:Reagent Base'],
        'Alternate Reagent',
      );
      expect(
        find.byKey(PlannerActionKeys.row('P10', 'Intermediate Powder')),
        findsNothing,
      );
      expect(
        find.byKey(PlannerActionKeys.row('P10', 'Alternate Reagent')),
        findsOneWidget,
      );
      expect(find.text('Ash Sap'), findsWidgets);
      expect(find.text('Sunrise Herb'), findsNothing);
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets(
    'converging choices stay on the actual substitute item, not its ingredients',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1500, 940));
      final harness = PlannerTestHarness(
        includeQueueTitleSubstitutes: true,
        includeConvergingQueueTitleSubstitutes: true,
      );

      await tester.pumpWidget(harness.plannerHost());
      await tester.pump(const Duration(milliseconds: 200));

      final targetStep = harness.controller.active.plan.value.steps.firstWhere(
        (step) => step.name == 'Clear Liquid Reagent',
      );
      expect(
        targetStep.ingredients
            .where((ingredient) => ingredient.options.length > 1)
            .length,
        2,
      );

      final queueTitleChoice = find.byKey(
        PlannerActionKeys.row('P12', 'queue-title:Intermediate Reagent'),
      );
      expect(
        find.byKey(
          PlannerActionKeys.row('P12', 'queue-title:Intermediate Powder'),
        ),
        findsNothing,
      );
      expect(queueTitleChoice, findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Choose recipe substitutions affecting Intermediate Reagent; '
          '2 choices; closed',
        ),
        findsOneWidget,
      );
      await tester.tap(queueTitleChoice);
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.bySemanticsLabel('Recipe choices affecting Intermediate Reagent'),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(
          PlannerActionKeys.row(
            'P13',
            'Clear Liquid Reagent:Reagent Base:Alternate Reagent',
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        harness
            .controller
            .active
            .state
            .value
            .substituteChoices['recipe:Clear Liquid Reagent:Reagent Base'],
        'Alternate Reagent',
      );
      expect(
        find.byKey(
          PlannerActionKeys.row('P12', 'queue-title:Intermediate Powder'),
        ),
        findsNothing,
      );
      expect(
        find.byKey(PlannerActionKeys.row('P10', 'Alternate Reagent')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets(
    'queue expansion, substitute, quality, market and owned actions mutate real state',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1500, 940));
      final harness = PlannerTestHarness();

      await tester.pumpWidget(harness.plannerHost());
      await tester.pump(const Duration(milliseconds: 200));

      final firstExpansion = find.byKey(
        PlannerActionKeys.row('P09', 'Intermediate Reagent'),
      );
      expect(firstExpansion, findsOneWidget);
      expect(
        find.descendant(of: firstExpansion, matching: find.text('Ingredients')),
        findsOneWidget,
      );
      final perAttempt = find.byKey(
        const ValueKey<String>(
          'planner-ingredient-batch-quantity:'
          'Intermediate Reagent:Sunrise Herb',
        ),
      );
      expect(perAttempt, findsOneWidget);
      expect(tester.widget<Text>(perAttempt).data, '20');
      expect(
        tester
            .widget<Text>(
              find.byKey(
                const ValueKey<String>(
                  'planner-ingredient-per-craft-quantity:'
                  'Intermediate Reagent:Sunrise Herb',
                ),
              ),
            )
            .data,
        'x2',
      );
      expect(
        tester.widget<Text>(perAttempt).style?.color,
        StandardSpec.theme.palette.text,
      );
      await tester.tap(
        find.byKey(PlannerActionKeys.row('P10', 'Intermediate Reagent')),
      );
      await tester.pump();
      expect(harness.copied, contains('Intermediate Reagent'));
      await tester.tap(firstExpansion);
      await tester.pump();
      expect(find.text('Ingredients'), findsNWidgets(2));
      await tester.tap(firstExpansion);
      await tester.pump();
      await tester.pumpAndSettle();
      final substituteName = find.byKey(
        PlannerActionKeys.row('P12', 'step:Intermediate Reagent:Wild Herbs'),
      );
      expect(
        find.byKey(
          PlannerActionKeys.row('P11', 'Intermediate Reagent:Sunrise Herb'),
        ),
        findsOneWidget,
      );
      await tester.tap(substituteName);
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.bySemanticsLabel('Substitute choices for Sunrise Herb'),
        findsOneWidget,
      );
      expect(harness.copied, isNot(contains('Sunrise Herb')));
      expect(find.textContaining('Ratio '), findsNothing);
      expect(find.textContaining('Owned '), findsNothing);
      await tester.tap(
        find.byKey(PlannerActionKeys.row('P13', 'Silver Azalea')),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        harness.controller.active.state.value.substituteChoices.values,
        contains('Silver Azalea'),
      );

      final quality = find.byKey(
        PlannerActionKeys.row('P14', 'Intermediate Reagent:Sunrise Herb'),
      );
      expect(quality, findsOneWidget);
      final swatches = find.descendant(
        of: quality,
        matching: find.byType(InkWell),
      );
      expect(swatches, findsNWidgets(3));
      await tester.tap(swatches.last);
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        harness.controller.active.state.value.ingredientGrades.values,
        contains('special'),
      );

      // Editing a hidden price row uses the cache. Only Check Prices should
      // open the full price table and request its alternatives.
      await tester.pumpAndSettle();
      expect(harness.marketRequest, isNull);
      expect(find.byKey(PlannerActionKeys.p16), findsNothing);
      expect(find.text('Estimated Cost'), findsNothing);
      final check = find.byKey(PlannerActionKeys.p15);
      expect(check.hitTestable(), findsOneWidget);
      await tester.tap(check);
      await tester.pump(const Duration(milliseconds: 200));
      expect(harness.marketRequest, isNotNull);
      final request = harness.marketRequest!;
      expect(request.includeAlternatives, isTrue);
      expect(request.materials, isNotEmpty);
      expect(find.byKey(PlannerActionKeys.p16), findsOneWidget);
      expect(check, findsNothing);
      expect(
        request.namesForRefresh,
        containsAll(<String>['Sunrise Herb', 'Silver Azalea']),
        reason: 'P15 refreshes alternative candidates, not only the selection.',
      );
      expect(
        harness.controller.active.state.value.market.prices['Sunrise Herb'],
        1200,
      );
      expect(find.textContaining('2 prices refreshed'), findsNothing);
      expect(find.text('Estimated Cost'), findsOneWidget);
      await tester.tap(find.byKey(PlannerActionKeys.p16));
      await tester.pump();
      expect(harness.marketRequest, same(request));
      expect(find.text('Estimated Cost'), findsNothing);
      expect(
        harness.controller.active.state.value.market.prices['Sunrise Herb'],
        1200,
      );
      expect(find.byKey(PlannerActionKeys.p15), findsOneWidget);

      final owned = find.bySemanticsLabel(
        'Amount of Special Silver Azalea to add to owned inventory',
      );
      await tester.ensureVisible(owned);
      await tester.enterText(owned, '3,5');
      expect(
        harness.controller.active.state.value.inventory,
        isNot(contains('Special Silver Azalea')),
      );
      await tester.tap(
        find.byKey(PlannerActionKeys.row('P19', 'Special Silver Azalea')),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        harness
            .controller
            .active
            .state
            .value
            .inventory['Special Silver Azalea'],
        3.5,
      );

      await tester.tap(
        find.byKey(PlannerActionKeys.row('P20', 'Special Silver Azalea')),
      );
      await tester.pump();
      expect(harness.copied, contains('Special Silver Azalea'));
      expect(
        find.bySemanticsLabel('Substitute choices for Sunrise Herb'),
        findsNothing,
      );
      await tester.tap(
        find.byKey(
          PlannerActionKeys.row(
            'P12',
            'missing:Special Silver Azalea:Wild Herbs',
          ),
        ),
      );
      await tester.pump();
      expect(
        find.bySemanticsLabel('Substitute choices for Sunrise Herb'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets(
    'quality controls use boxless squares without visible grade letters',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1500, 940));
      final semantics = tester.ensureSemantics();

      for (final spec in <ThemeSpec>[
        StandardSpec.theme,
        IlluminatedLedgerSpec.theme,
      ]) {
        final harness = PlannerTestHarness();
        await tester.pumpWidget(
          MaterialApp(
            theme: spec.materialTheme(),
            home: ThemeSpecScope(
              spec: spec,
              child: Scaffold(
                body: PlannerView(
                  controller: harness.controller.active,
                  externalActions: harness.actions,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        final quality = find.byKey(
          PlannerActionKeys.row('P14', 'Intermediate Reagent:Sunrise Herb'),
        );
        final normal = find.descendant(
          of: quality,
          matching: find.bySemanticsLabel('Normal quality'),
        );
        final special = find.descendant(
          of: quality,
          matching: find.bySemanticsLabel('Special Grade quality'),
        );
        expect(normal, findsOneWidget);
        expect(special, findsOneWidget);
        expect(
          find.descendant(of: quality, matching: findActionHint('Normal')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: quality, matching: findActionHint('High Grade')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: quality,
            matching: findActionHint('Special Grade'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: quality, matching: find.byType(Text)),
          findsOneWidget,
        );

        final ledger = spec.family == RetainedVisualFamily.illuminatedLedger;
        expect(tester.getSize(normal), Size.square(ledger ? 26 : 24));
        final normalContainers = find.descendant(
          of: normal,
          matching: find.byType(Container),
        );
        expect(normalContainers, findsNWidgets(2));
        expect(tester.getSize(normalContainers.last), const Size.square(16));
        final normalOuter =
            tester.widget<Container>(normalContainers.first).decoration
                as BoxDecoration;
        final normalInner =
            tester.widget<Container>(normalContainers.last).decoration
                as BoxDecoration;
        expect(normalOuter.gradient, isNull);
        expect(normalOuter.color, isNull);
        expect(
          (normalOuter.border as Border?)?.top.color,
          ledger ? const Color(0xFF7C5B24) : spec.palette.text,
        );
        expect(normalInner.color, const Color(0xAA909090));
        expect(
          (normalInner.border! as Border).top,
          const BorderSide(color: Color(0xB9CBCBCB)),
        );

        final specialContainers = find.descendant(
          of: special,
          matching: find.byType(Container),
        );
        final specialOuter =
            tester.widget<Container>(specialContainers.first).decoration
                as BoxDecoration;
        final specialInner =
            tester.widget<Container>(specialContainers.last).decoration
                as BoxDecoration;
        expect(specialOuter.gradient, isNull);
        expect(specialOuter.color, isNull);
        expect(specialOuter.border, isNull);
        expect(specialInner.color, const Color(0xAA558FD5));
        expect(
          (specialInner.border! as Border).top.color,
          const Color(0xB9A8C8FF),
        );

        await tester.tap(special);
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          harness.controller.active.state.value.ingredientGrades.values,
          contains('special'),
        );
        final selectedSpecialContainers = find.descendant(
          of: special,
          matching: find.byType(Container),
        );
        final selectedSpecialOuter =
            tester.widget<Container>(selectedSpecialContainers.first).decoration
                as BoxDecoration;
        final selectedSpecialInner =
            tester.widget<Container>(selectedSpecialContainers.last).decoration
                as BoxDecoration;
        expect(
          (selectedSpecialOuter.border as Border?)?.top.color,
          ledger ? const Color(0xFF7C5B24) : spec.palette.text,
        );
        expect(
          (selectedSpecialInner.border! as Border).top,
          const BorderSide(color: Color(0xB9A8C8FF)),
        );
        expect(tester.takeException(), isNull);

        await harness.controller.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
      }

      semantics.dispose();
    },
  );

  testWidgets('blue quality square changes the calculated missing material', (
    tester,
  ) async {
    await setPlannerTestSize(tester, const Size(1500, 940));
    final harness = PlannerTestHarness(
      supportingDataOverrides: const <String, Object?>{
        'blueElixirMap': <String, String>{'Sunrise Herb': 'Blue Sunrise Herb'},
      },
    );
    await tester.pumpWidget(harness.plannerHost());
    await tester.pump(const Duration(milliseconds: 200));

    final quality = find.byKey(
      PlannerActionKeys.row('P14', 'Intermediate Reagent:Sunrise Herb'),
    );
    expect(
      find.descendant(of: quality, matching: find.byType(InkWell)),
      findsNWidgets(2),
    );
    expect(
      find.descendant(
        of: quality,
        matching: find.bySemanticsLabel('Normal quality'),
      ),
      findsOneWidget,
    );
    final blue = find.descendant(
      of: quality,
      matching: find.bySemanticsLabel('Blue Grade quality'),
    );
    expect(blue, findsOneWidget);
    expect(
      find.byKey(PlannerActionKeys.row('P20', 'Sunrise Herb')),
      findsOneWidget,
    );

    await tester.tap(blue);
    await tester.pump(const Duration(milliseconds: 200));

    expect(
      harness.controller.active.state.value.ingredientGrades.values,
      contains('blue'),
    );
    expect(
      find.byKey(PlannerActionKeys.row('P20', 'Sunrise Herb')),
      findsNothing,
    );
    expect(
      find.byKey(PlannerActionKeys.row('P20', 'Blue Sunrise Herb')),
      findsOneWidget,
    );
    _expectNeedValues(
      tester,
      harness.controller.active.plan.value.missing.single.key,
      need: '10',
      have: '0',
      missing: '10',
    );
    expect(tester.takeException(), isNull);
    await harness.controller.dispose();
  });

  testWidgets('processing recipes suppress ingredient quality squares', (
    tester,
  ) async {
    await setPlannerTestSize(tester, const Size(1500, 940));
    final harness = PlannerTestHarness(
      activeMode: CraftMode.processing,
      supportingDataOverrides: const <String, Object?>{
        'qualityIngredients': <String>['Wheat'],
        'qualityConversions': <String, Object?>{
          'Wheat': <String, Object?>{
            'high': <String, Object?>{'name': 'High-Quality Wheat', 'ratio': 3},
            'special': <String, Object?>{'name': 'Special Wheat', 'ratio': 5},
          },
        },
      },
    );
    await tester.pumpWidget(harness.plannerHost());
    await tester.pump(const Duration(milliseconds: 200));

    final fixedIngredientName = find.byKey(
      PlannerActionKeys.row('P11', 'Wheat Flour:Wheat'),
    );
    expect(fixedIngredientName, findsOneWidget);
    await tester.tap(fixedIngredientName);
    await tester.pump();
    expect(harness.copied, contains('Wheat'));
    expect(
      find.byKey(PlannerActionKeys.row('P14', 'Wheat Flour:Wheat')),
      findsNothing,
    );
    expect(find.bySemanticsLabel('Normal quality'), findsNothing);
    expect(find.bySemanticsLabel('High Grade quality'), findsNothing);
    expect(find.bySemanticsLabel('Special Grade quality'), findsNothing);
    expect(tester.takeException(), isNull);
    await harness.controller.dispose();
  });

  testWidgets('market refresh displays row diagnostics and fetched status', (
    tester,
  ) async {
    await setPlannerTestSize(tester, const Size(1200, 752));
    final harness = PlannerTestHarness();
    await tester.pumpWidget(harness.plannerHost());
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.byKey(PlannerActionKeys.p15));
    await tester.pump(const Duration(milliseconds: 200));

    expect(
      find.text('Market ID was normalized before lookup.'),
      findsOneWidget,
    );
    expect(harness.controller.active.state.value.market.region, 'eu');
    await tester.scrollUntilVisible(
      find.text('Estimated Cost'),
      160,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey<String>('planner-need-first')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('08:00'), findsOneWidget);
    await harness.controller.dispose();
  });

  testWidgets('confirmed unlisted market rows hide only Central Market pills', (
    tester,
  ) async {
    await setPlannerTestSize(tester, const Size(1200, 752));
    final harness = PlannerTestHarness(
      sunriseNpcPrice: 0,
      marketRefresh: const PlannerMarketRefresh(
        prices: <String, double>{},
        stock: <String, double>{},
        unlistedItemNames: <String>{'sunrise herb'},
        fetchedAt: 1784534400000,
        summary: 'No requested materials have market listings.',
        rowDiagnostics: <String, List<PlannerMarketRowDiagnostic>>{
          'sunrise herb': <PlannerMarketRowDiagnostic>[
            PlannerMarketRowDiagnostic(
              message: "Can't be registered on the Central Market.",
              severity: PlannerMarketDiagnosticSeverity.info,
              isMarketUnlisted: true,
            ),
          ],
        },
      ),
    );
    await tester.pumpWidget(harness.plannerHost());
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.byKey(PlannerActionKeys.p15));
    await tester.pump(const Duration(milliseconds: 200));

    expect(
      find.text("Can't be registered on the Central Market."),
      findsNothing,
    );
    expect(stockBadgeText('—'), findsNothing);
    expect(find.text('No price'), findsNothing);
    expect(find.text('Total -'), findsNothing);
    expect(
      harness.controller.active.state.value.market.isItemUnlisted(
        'Sunrise Herb',
      ),
      isTrue,
    );
    expect(tester.takeException(), isNull);
    await harness.controller.dispose();
  });

  testWidgets(
    'confirmed unlisted vendor rows retain useful vendor price pills',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1200, 752));
      final harness = PlannerTestHarness(
        marketRefresh: const PlannerMarketRefresh(
          prices: <String, double>{},
          stock: <String, double>{},
          unlistedItemNames: <String>{'sunrise herb'},
          fetchedAt: 1784534400000,
          summary: 'No requested materials have market listings.',
          rowDiagnostics: <String, List<PlannerMarketRowDiagnostic>>{
            'sunrise herb': <PlannerMarketRowDiagnostic>[
              PlannerMarketRowDiagnostic(
                message: "Can't be registered on the Central Market.",
                severity: PlannerMarketDiagnosticSeverity.info,
                isMarketUnlisted: true,
              ),
            ],
          },
        ),
      );
      await tester.pumpWidget(harness.plannerHost());
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.byKey(PlannerActionKeys.p15));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('NPC'), findsOneWidget);
      expect(find.text('500'), findsOneWidget);
      expect(find.text('each'), findsOneWidget);
      expect(find.text('Total'), findsOneWidget);
      expect(find.text('Total -'), findsNothing);
      expect(stockBadgeText('—'), findsNothing);
      expect(
        find.text("Can't be registered on the Central Market."),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets(
    'persisted unlisted status survives loading, transient failure, and hide/show',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1200, 752));
      final refresh = Completer<PlannerMarketRefresh>();
      final harness = PlannerTestHarness(
        sunriseNpcPrice: 0,
        alchemyMarket: MarketState(
          unlistedItemNames: const <String>{'  SUNRISE HERB  '},
        ),
        checkPrices: (_) => refresh.future,
      );
      await tester.pumpWidget(harness.plannerHost());
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.text("Can't be registered on the Central Market."),
        findsNothing,
      );
      await tester.tap(find.byKey(PlannerActionKeys.p15));
      await tester.pump();

      expect(find.byKey(PlannerActionKeys.p16), findsOneWidget);
      expect(find.byKey(PlannerActionKeys.p15), findsNothing);
      expect(
        find.text("Can't be registered on the Central Market."),
        findsNothing,
      );
      expect(stockBadgeText('—'), findsNothing);

      refresh.complete(
        const PlannerMarketRefresh(
          prices: <String, double>{},
          stock: <String, double>{},
          unlistedItemNames: <String>{'sunrise herb'},
          fetchedAt: 0,
          summary: 'The market check returned no usable updates.',
          rowDiagnostics: <String, List<PlannerMarketRowDiagnostic>>{
            'sunrise herb': <PlannerMarketRowDiagnostic>[
              PlannerMarketRowDiagnostic(
                message: 'The market request failed temporarily.',
                severity: PlannerMarketDiagnosticSeverity.error,
              ),
            ],
          },
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(
        find.text("Can't be registered on the Central Market."),
        findsNothing,
      );
      expect(find.text('The market request failed temporarily.'), findsNothing);
      expect(
        harness.controller.active.state.value.market.isItemUnlisted(
          'Sunrise Herb',
        ),
        isTrue,
      );

      await tester.tap(find.byKey(PlannerActionKeys.p16));
      await tester.pump();
      expect(
        find.text("Can't be registered on the Central Market."),
        findsNothing,
      );
      await tester.tap(find.byKey(PlannerActionKeys.p15));
      await tester.pump();
      expect(
        find.text("Can't be registered on the Central Market."),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets('planner remains dense and overflow-free at both references', (
    tester,
  ) async {
    for (final size in <Size>[const Size(1200, 752), const Size(1500, 940)]) {
      await setPlannerTestSize(tester, size);
      final harness = PlannerTestHarness();
      await tester.pumpWidget(harness.plannerHost());
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Craft Queue'), findsOneWidget);
      expect(find.text('Need First'), findsOneWidget);
      expect(find.text('Residence Alchemy'), findsWidgets);
      expect(find.text('alchemy'), findsNothing);
      expect(find.byKey(PlannerActionKeys.p21), findsOneWidget);
      expect(tester.takeException(), isNull);

      await harness.controller.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('Ledger queue and Need First scroll without visible scrollbars', (
    tester,
  ) async {
    await setPlannerTestSize(tester, const Size(1200, 752));
    final harness = PlannerTestHarness();
    final mode = harness.controller.active;
    final stepNames = List<String>.generate(
      10,
      (index) => 'Scrollable Step ${index + 1}',
    );
    mode.updateState(
      (state) => state.copyWith(
        recipeEdits: <String, RecipeState?>{
          ...state.recipeEdits,
          'Clear Liquid Reagent': RecipeState(
            type: 'alchemy',
            baseOutput: 1,
            ingredients: <IngredientState>[
              for (final name in stepNames)
                IngredientState(
                  name: name,
                  quantity: 1,
                  options: <String>[name],
                ),
            ],
          ),
          for (final name in stepNames)
            name: RecipeState(
              type: 'alchemy',
              baseOutput: 1,
              ingredients: <IngredientState>[
                IngredientState(
                  name: '$name Material',
                  quantity: 1,
                  options: <String>['$name Material'],
                ),
              ],
            ),
        },
      ),
      immediate: true,
    );

    await tester.pumpWidget(
      harness.plannerHost(spec: IlluminatedLedgerSpec.theme),
    );
    await tester.pump(const Duration(milliseconds: 200));

    final visibleScrollbar = find.byWidgetPredicate(
      (widget) => widget is RawScrollbar,
    );
    expect(visibleScrollbar, findsNothing);

    for (final key in const <PageStorageKey<String>>[
      PageStorageKey<String>('planner-craft-queue'),
      PageStorageKey<String>('planner-need-first'),
    ]) {
      final list = find.byKey(key);
      final scrollable = find.descendant(
        of: list,
        matching: find.byType(Scrollable),
      );
      expect(list, findsOneWidget);
      expect(scrollable, findsWidgets);
      final position = tester.state<ScrollableState>(scrollable.first).position;
      expect(position.maxScrollExtent, greaterThan(0));
      final before = position.pixels;

      await tester.drag(list, const Offset(0, -180));
      await tester.pumpAndSettle();

      expect(position.pixels, greaterThan(before));
      expect(visibleScrollbar, findsNothing);
    }

    expect(tester.takeException(), isNull);
    await harness.controller.dispose();
  });

  testWidgets(
    'Ledger Planner preserves the Avalonia seam and full ingredient label',
    (tester) async {
      final harness = PlannerTestHarness();
      const spec = IlluminatedLedgerSpec.theme;
      for (final metrics in <({Size window, Size content})>[
        (window: Size(1500, 940), content: Size(1216, 862)),
        (window: Size(1200, 752), content: Size(916, 674)),
      ]) {
        await setPlannerTestSize(tester, metrics.window);
        await tester.pumpWidget(
          MaterialApp(
            theme: spec.materialTheme(),
            home: ThemeSpecScope(
              spec: spec,
              child: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox.fromSize(
                    size: metrics.content,
                    child: PlannerView(
                      controller: harness.controller.active,
                      externalActions: harness.actions,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        final layoutFrames = find.byWidgetPredicate(
          (widget) =>
              widget is AppSurface &&
              widget.role == AppSurfaceRole.layout &&
              (widget.semanticLabel == 'Craft Queue' ||
                  widget.semanticLabel == 'Need First'),
        );
        expect(layoutFrames, findsNWidgets(2));
        final rects = <Rect>[
          tester.getRect(layoutFrames.at(0)),
          tester.getRect(layoutFrames.at(1)),
        ]..sort((left, right) => left.left.compareTo(right.left));
        expect(
          rects.last.left - rects.first.right,
          44,
          reason: '12 px queue margin + 12 px grid spacing + 20 px Need margin',
        );
        final queueFrame = layoutFrames.at(0);
        final needFrame = layoutFrames.at(1);
        final queueHeader = find.descendant(
          of: queueFrame,
          matching: find.byType(SectionHeader),
        );
        final needHeader = find.descendant(
          of: needFrame,
          matching: find.byType(SectionHeader),
        );
        expect(queueHeader, findsOneWidget);
        expect(needHeader, findsOneWidget);
        final queueCore = find.descendant(
          of: queueHeader,
          matching: find.byKey(SectionHeader.coreKey),
        );
        final needCore = find.descendant(
          of: needHeader,
          matching: find.byKey(SectionHeader.coreKey),
        );
        expect(tester.getSize(queueCore).height, 40);
        expect(tester.getSize(needCore).height, 40);
        _expectLedgerHeader(tester, queueHeader, queueCore, 'Craft Queue');
        _expectLedgerHeader(tester, needHeader, needCore, 'Need First');
        final needHeaderWidget = tester.widget<SectionHeader>(needHeader);
        expect(needHeaderWidget.meta, isNull);
        final regionSelector = find.descendant(
          of: needHeader,
          matching: find.byType(MarketRegionSelector),
        );
        final checkPrices = find.byKey(PlannerActionKeys.p15);
        expect(find.textContaining(' missing'), findsNothing);
        expect(regionSelector, findsOneWidget);
        expect(find.byKey(PlannerActionKeys.p07).hitTestable(), findsOneWidget);
        expect(checkPrices.hitTestable(), findsOneWidget);
        expect(
          tester.getRect(checkPrices).left -
              tester.getRect(regionSelector).right,
          10,
        );
        final commandHost = find.byWidgetPredicate(
          (widget) =>
              widget is AppSurface &&
              widget.semanticLabel == 'Planner commands',
        );
        // The block test font needs a second row at 916 px. Check the
        // controls and the actual insets, including the taller light buttons.
        final band = tester.getRect(commandHost);
        final recipe = tester.getRect(find.byKey(PlannerActionKeys.p01));
        final amount = tester.getRect(find.byKey(PlannerActionKeys.p02));
        final lights = tester.getRect(find.byType(PlannerLightControls));
        expect(lights.right, band.right - 12);
        expect(lights.bottom, band.bottom - 12);
        expect(lights.height, lessThanOrEqualTo(76));
        expect(amount.right, lessThan(lights.left));
        if (lights.top >= recipe.bottom) {
          expect(metrics.content.width, 916);
          expect(recipe.bottom - band.top, 76);
          expect(lights.top - recipe.bottom, 8);
          final amountGroup = tester
              .getRect(find.text('AMOUNT'))
              .expandToInclude(amount);
          expect(amountGroup.center.dy, lights.center.dy);
        } else {
          expect(recipe.top - band.top, 30);
          expect(lights.top, recipe.top);
          expect(amount.left, greaterThan(recipe.right));
        }
        expect(tester.takeException(), isNull);
        expect(
          tester.widget<AppSurface>(commandHost).role,
          AppSurfaceRole.layout,
        );
        final commandMaterial = tester.widget<Container>(
          find.descendant(
            of: commandHost,
            matching: find.byKey(AppSurface.materialKey),
          ),
        );
        expect(commandMaterial.color, Colors.transparent);
        expect(commandMaterial.decoration, isNull);
        expect(
          find.descendant(
            of: commandHost,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is CustomPaint &&
                  widget.foregroundPainter is LedgerSurfaceToolingPainter,
            ),
          ),
          findsNothing,
        );

        final action = find.byKey(
          PlannerActionKeys.row('P09', 'Intermediate Reagent'),
        );
        final fullLabel = find.descendant(
          of: action,
          matching: find.text('Ingredients'),
        );
        expect(fullLabel, findsOneWidget);
        expect(
          tester.getRect(action).contains(tester.getCenter(fullLabel)),
          isTrue,
        );
        expect(
          tester.renderObject<RenderParagraph>(fullLabel).didExceedMaxLines,
          isFalse,
        );
        expect(tester.takeException(), isNull);
      }
      await harness.controller.dispose();
    },
  );

  testWidgets(
    'Sakura reuses Ledger planner geometry with fixed card botanicals',
    (tester) async {
      final harness = PlannerTestHarness();
      await setPlannerTestSize(tester, const Size(1500, 940));

      Future<Map<String, Rect>> capture(ThemeSpec spec) async {
        await tester.pumpWidget(harness.plannerHost(spec: spec));
        await tester.pump(const Duration(milliseconds: 200));
        final result = <String, Rect>{};
        for (final entry in <(String, Key)>[
          ('P01', PlannerActionKeys.p01),
          ('P02', PlannerActionKeys.p02),
          ('P03', PlannerActionKeys.p03),
          ('P04', PlannerActionKeys.p04),
          ('P05', PlannerActionKeys.p05),
          ('P06', PlannerActionKeys.p06),
        ]) {
          result[entry.$1] = tester.getRect(find.byKey(entry.$2));
        }
        final commandHost = find.byWidgetPredicate(
          (widget) =>
              widget is AppSurface &&
              widget.semanticLabel == 'Planner commands',
        );
        result['command'] = tester.getRect(commandHost);
        final frames = find.byWidgetPredicate(
          (widget) =>
              widget is AppSurface &&
              widget.role == AppSurfaceRole.layout &&
              (widget.semanticLabel == 'Craft Queue' ||
                  widget.semanticLabel == 'Need First'),
        );
        final frameRects = <Rect>[
          tester.getRect(frames.at(0)),
          tester.getRect(frames.at(1)),
        ]..sort((left, right) => left.left.compareTo(right.left));
        result['queue'] = frameRects.first;
        result['need'] = frameRects.last;
        final externalTargetIcon = find.byWidgetPredicate(
          (widget) =>
              widget is PlannerItemIcon &&
              widget.name == 'Clear Liquid Reagent' &&
              widget.size == 54,
        );
        result['target-icon'] = tester.getRect(externalTargetIcon);
        return result;
      }

      final ledgerGeometry = await capture(IlluminatedLedgerSpec.theme);
      final sakuraGeometry = await capture(SakuraNightGardenSpec.theme);
      expect(sakuraGeometry.keys, ledgerGeometry.keys);
      for (final key in <String>[
        'P01',
        'P02',
        'P03',
        'P04',
        'command',
        'queue',
        'need',
        'target-icon',
      ]) {
        expect(
          sakuraGeometry[key],
          ledgerGeometry[key],
          reason: '$key should retain the corrected Ledger-format fit',
        );
      }
      for (final key in <String>['P05', 'P06']) {
        expect(sakuraGeometry[key]!.right, ledgerGeometry[key]!.right);
        expect(sakuraGeometry[key]!.top, ledgerGeometry[key]!.top);
        expect(sakuraGeometry[key]!.height, greaterThanOrEqualTo(52));
      }
      expect(sakuraGeometry['need']!.left - sakuraGeometry['queue']!.right, 44);
      expect(sakuraGeometry['command']!.height, greaterThanOrEqualTo(96));
      expect(
        sakuraGeometry['queue']!.top - sakuraGeometry['command']!.bottom,
        44,
      );

      final seededCards = find.byWidgetPredicate(
        (widget) =>
            widget is AppSurface &&
            widget.role == AppSurfaceRole.card &&
            widget.ornamentIndex != null,
      );
      expect(seededCards, findsAtLeastNWidgets(2));
      final visibleSeeds = <int>{
        for (final element in seededCards.evaluate())
          (element.widget as AppSurface).ornamentIndex!,
      };
      expect(visibleSeeds, containsAll(<int>{0, 1}));
      final firstCard = seededCards.at(0);
      final firstCardSurface = tester.widget<AppSurface>(firstCard);
      final firstCardAsset = find.descendant(
        of: firstCard,
        matching: find.byType(SakuraQueueCornerAsset),
      );
      expect(firstCardAsset, findsOneWidget);
      expect(
        tester.widget<SakuraQueueCornerAsset>(firstCardAsset).variant,
        SakuraQueueCornerAsset.variantForIndex(firstCardSurface.ornamentIndex!),
      );
      expect(
        tester.getSize(firstCardAsset),
        SakuraQueueCornerAsset.authoredSize,
      );

      final intermediateCard = find.byWidgetPredicate(
        (widget) =>
            widget is AppSurface &&
            widget.semanticLabel?.startsWith(
                  'Intermediate Reagent craft step',
                ) ==
                true,
      );
      expect(intermediateCard, findsOneWidget);
      final expandedRect = tester.getRect(intermediateCard);
      final protectedQuantity = find.byKey(
        const ValueKey<String>(
          'planner-ingredient-batch-quantity:'
          'Intermediate Reagent:Sunrise Herb',
        ),
      );
      expect(protectedQuantity, findsOneWidget);
      expect(
        tester.getRect(protectedQuantity).right,
        lessThanOrEqualTo(
          expandedRect.right - SakuraQueueCornerAsset.authoredSize.width - 2,
        ),
        reason: 'Queue amounts must stay clear of the Sakura corner blossom',
      );
      final expandedAsset = find.descendant(
        of: intermediateCard,
        matching: find.byType(SakuraQueueCornerAsset),
      );
      final expandedAssetRect = tester.getRect(expandedAsset);
      expect(expandedAssetRect.size, SakuraQueueCornerAsset.authoredSize);
      expect(expandedAssetRect.right, closeTo(expandedRect.right - 1, .01));
      expect(expandedAssetRect.bottom, closeTo(expandedRect.bottom - 1, .01));
      final expandedHeight = tester.getSize(intermediateCard).height;
      final toggle = find.byKey(
        PlannerActionKeys.row('P09', 'Intermediate Reagent'),
      );
      await tester.tap(toggle);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(tester.getSize(intermediateCard).height, lessThan(expandedHeight));
      final collapsedSurface = tester.widget<AppSurface>(intermediateCard);
      expect(collapsedSurface.ornamentIndex, isNotNull);
      final collapsedRect = tester.getRect(intermediateCard);
      final collapsedAsset = find.descendant(
        of: intermediateCard,
        matching: find.byType(SakuraQueueCornerAsset),
      );
      expect(collapsedAsset, findsOneWidget);
      final collapsedAssetRect = tester.getRect(collapsedAsset);
      expect(collapsedAssetRect.size, SakuraQueueCornerAsset.authoredSize);
      expect(collapsedAssetRect.right, closeTo(collapsedRect.right - 1, .01));
      expect(collapsedAssetRect.bottom, closeTo(collapsedRect.bottom - 1, .01));
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets('Ledger Planner fields center text at normal and 200% scale', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'Centered text');
    addTearDown(controller.dispose);

    for (final scale in <double>[1, 2]) {
      final fieldHeight = scale == 1 ? 38.0 : 48.0;
      await tester.pumpWidget(
        MaterialApp(
          theme: IlluminatedLedgerSpec.theme.materialTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: ThemeSpecScope(
            spec: IlluminatedLedgerSpec.theme,
            child: StandardVisualScope(
              settings: const StandardVisualSettings(accentHue: 158),
              child: Material(
                child: Center(
                  child: SizedBox(
                    key: const ValueKey<String>('centered-planner-field'),
                    width: 260,
                    height: fieldHeight,
                    child: PlannerTextField(
                      controller: controller,
                      semanticLabel: 'Centered Planner field',
                      prefix: const Icon(Icons.search, size: 16),
                      suffix: const Icon(Icons.expand_more, size: 16),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.textAlignVertical, TextAlignVertical.center);
      expect(field.decoration!.isDense, isFalse);
      final hostRect = tester.getRect(
        find.byKey(const ValueKey<String>('centered-planner-field')),
      );
      final editable = tester.allRenderObjects
          .whereType<RenderEditable>()
          .single;
      final caret = editable.getLocalRectForCaret(
        const TextPosition(offset: 1),
      );
      final caretCenter = editable.localToGlobal(caret.center).dy;
      expect(
        (caretCenter - hostRect.center.dy).abs(),
        lessThanOrEqualTo(1.5),
        reason: 'Planner text center at ${scale}x text scale',
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Standard Planner command band tightly contains its controls', (
    tester,
  ) async {
    await setPlannerTestSize(tester, const Size(1500, 940));
    final harness = PlannerTestHarness();
    await tester.pumpWidget(harness.plannerHost());
    await tester.pump(const Duration(milliseconds: 200));

    final commandHost = find.byWidgetPredicate(
      (widget) =>
          widget is AppSurface && widget.semanticLabel == 'Planner commands',
    );
    expect(
      tester.widget<AppSurface>(commandHost).role,
      AppSurfaceRole.commandBand,
    );
    final commandMaterial = tester.widget<Container>(
      find.descendant(
        of: commandHost,
        matching: find.byKey(AppSurface.materialKey),
      ),
    );
    final decoration = commandMaterial.decoration! as BoxDecoration;
    expect(decoration.gradient, isNotNull);
    final light = tester.getRect(find.byKey(PlannerActionKeys.p05));
    expect(tester.getSize(commandHost).height, light.height + 33);
    expect(tester.getRect(commandHost).contains(light.bottomRight), isTrue);

    final target = tester.getRect(find.byKey(PlannerActionKeys.p01));
    final recipes = tester.getRect(find.byKey(PlannerActionKeys.p03));
    final amount = tester.getRect(find.byKey(PlannerActionKeys.p02));
    final rebuild = tester.getRect(find.byKey(PlannerActionKeys.p04));
    expect(target.height, plannerStandardCommandControlHeight);
    expect(recipes.height, plannerStandardCommandControlHeight);
    expect(amount.height, plannerStandardCommandControlHeight);
    expect(rebuild.height, plannerStandardCommandControlHeight);
    expect(target.top, recipes.top);
    expect(target.bottom, recipes.bottom);
    expect(amount.top, target.top);
    expect(amount.bottom, target.bottom);
    expect(rebuild.top, target.top);
    expect(rebuild.bottom, target.bottom);

    final targetInput = tester.getRect(
      find.descendant(
        of: find.byKey(PlannerActionKeys.p01),
        matching: find.byType(TextField),
      ),
    );
    final targetGlass = tester.getRect(
      find
          .descendant(
            of: find.byKey(PlannerActionKeys.p01),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is DecoratedBox &&
                  widget.decoration is BoxDecoration &&
                  (widget.decoration as BoxDecoration).gradient != null,
            ),
          )
          .first,
    );
    final recipesMaterial = tester.getRect(
      find.descendant(
        of: find.byKey(PlannerActionKeys.p03),
        matching: find.byKey(AppButton.materialKey),
      ),
    );
    expect(targetInput, target);
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(PlannerActionKeys.p01),
              matching: find.byType(TextField),
            ),
          )
          .style!
          .fontSize,
      plannerStandardTargetFontSize,
    );
    expect(targetGlass, target);
    expect(
      _inputContainerRect(tester, find.byKey(PlannerActionKeys.p01)),
      target,
    );
    expect(
      _inputContainerRect(tester, find.byKey(PlannerActionKeys.p02)),
      amount,
    );
    expect(recipesMaterial, recipes);
    expect(
      tester.getRect(
        find.descendant(
          of: find.byKey(PlannerActionKeys.p04),
          matching: find.byKey(AppButton.materialKey),
        ),
      ),
      rebuild,
    );
    final commandRect = tester.getRect(commandHost);
    expect(commandRect.bottom - light.bottom, 6);

    expect(tester.takeException(), isNull);
    await harness.controller.dispose();
  });

  testWidgets(
    'Standard target and Recipes retain equal height in the responsive command layout',
    (tester) async {
      await setPlannerTestSize(tester, const Size(900, 700));
      final harness = PlannerTestHarness();
      await tester.pumpWidget(harness.plannerHost());
      await tester.pump(const Duration(milliseconds: 200));

      final target = tester.getRect(find.byKey(PlannerActionKeys.p01));
      final recipes = tester.getRect(find.byKey(PlannerActionKeys.p03));
      expect(target.height, plannerStandardCommandControlHeight);
      expect(recipes.height, plannerStandardCommandControlHeight);
      expect(
        tester.getRect(
          find.descendant(
            of: find.byKey(PlannerActionKeys.p01),
            matching: find.byType(TextField),
          ),
        ),
        target,
      );
      expect(
        _inputContainerRect(tester, find.byKey(PlannerActionKeys.p01)),
        target,
      );
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byKey(PlannerActionKeys.p01),
                matching: find.byType(TextField),
              ),
            )
            .style!
            .fontSize,
        plannerStandardTargetFontSize,
      );
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets(
    'Standard Planner paints one aligned compact command row at 1200x752',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1200, 752));
      final harness = PlannerTestHarness();
      await tester.pumpWidget(harness.plannerHost());
      await tester.pump(const Duration(milliseconds: 200));

      final target = tester.getRect(find.byKey(PlannerActionKeys.p01));
      final recipes = tester.getRect(find.byKey(PlannerActionKeys.p03));
      final amount = tester.getRect(find.byKey(PlannerActionKeys.p02));
      final rebuild = tester.getRect(find.byKey(PlannerActionKeys.p04));
      for (final rect in <Rect>[target, recipes, amount, rebuild]) {
        expect(rect.height, plannerStandardCommandControlHeight);
        expect(rect.top, target.top);
        expect(rect.bottom, target.bottom);
      }
      expect(
        _inputContainerRect(tester, find.byKey(PlannerActionKeys.p01)),
        target,
      );
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byKey(PlannerActionKeys.p01),
                matching: find.byType(TextField),
              ),
            )
            .style!
            .fontSize,
        plannerStandardTargetFontSize,
      );
      expect(
        _inputContainerRect(tester, find.byKey(PlannerActionKeys.p02)),
        amount,
      );
      for (final action in <Key>[
        PlannerActionKeys.p03,
        PlannerActionKeys.p04,
      ]) {
        expect(
          tester.getRect(
            find.descendant(
              of: find.byKey(action),
              matching: find.byKey(AppButton.materialKey),
            ),
          ),
          tester.getRect(find.byKey(action)),
        );
      }
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets('wide Standard rows preserve geometry with quantity badges', (
    tester,
  ) async {
    await setPlannerTestSize(tester, const Size(1500, 940));
    final harness = PlannerTestHarness();
    await tester.pumpWidget(harness.plannerHost());
    await tester.pump(const Duration(milliseconds: 200));

    final targetField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(PlannerActionKeys.p01),
        matching: find.byType(TextField),
      ),
    );
    expect(targetField.textAlignVertical, TextAlignVertical.center);
    expect(
      targetField.decoration!.contentPadding,
      const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
    );
    expect(targetField.decoration!.prefixIcon, isNull);
    expect(targetField.style!.fontSize, plannerStandardTargetFontSize);
    expect(targetField.style!.fontWeight, FontWeight.w700);
    expect(
      find.descendant(
        of: find.byKey(PlannerActionKeys.p01),
        matching: find.byType(PlannerItemIcon),
      ),
      findsNothing,
    );

    final queueIcon = tester.getRect(
      find
          .byWidgetPredicate(
            (widget) =>
                widget is PlannerItemIcon &&
                widget.name == 'Intermediate Reagent',
          )
          .first,
    );
    final queueName = tester.getRect(
      find.byKey(PlannerActionKeys.row('P10', 'Intermediate Reagent')),
    );
    final expandedQueueCard = find
        .ancestor(
          of: find.byKey(PlannerActionKeys.row('P10', 'Intermediate Reagent')),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is AppSurface && widget.role == AppSurfaceRole.card,
          ),
        )
        .first;
    final collapsedQueueCard = find
        .ancestor(
          of: find.byKey(PlannerActionKeys.row('P10', 'Clear Liquid Reagent')),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is AppSurface && widget.role == AppSurfaceRole.card,
          ),
        )
        .first;
    final completion = tester.getRect(
      find.byKey(PlannerActionKeys.row('P08', 'Intermediate Reagent')),
    );
    expect(queueIcon.size, const Size.square(54));
    expect(queueName.left - queueIcon.right, 14);
    expect(completion.size, const Size.square(48));
    final details = tester.getRect(
      find.byKey(const ValueKey('planner-queue-details:Intermediate Reagent')),
    );
    final iconAndOwned = tester.getRect(
      find.ancestor(
        of: find
            .byWidgetPredicate(
              (w) => w is PlannerItemIcon && w.name == 'Intermediate Reagent',
            )
            .first,
        matching: find.byType(PlannerInventoryInput),
      ),
    );
    expect(iconAndOwned.center.dy, closeTo(details.center.dy, .01));
    expect(completion.top, closeTo(iconAndOwned.top, .01));
    expect(queueName.top, closeTo(details.top, .01));
    expect(
      tester.getSize(expandedQueueCard).height,
      greaterThan(tester.getSize(collapsedQueueCard).height),
    );
    expect(tester.getSize(collapsedQueueCard).height, lessThanOrEqualTo(260));

    final queueIngredientName = tester.getRect(
      find.byKey(
        PlannerActionKeys.row('P11', 'Intermediate Reagent:Sunrise Herb'),
      ),
    );
    final queueSubstitute = tester.getRect(
      find.byKey(
        PlannerActionKeys.row('P12', 'step:Intermediate Reagent:Wild Herbs'),
      ),
    );
    final queueQuality = tester.getRect(
      find.byKey(
        PlannerActionKeys.row('P14', 'Intermediate Reagent:Sunrise Herb'),
      ),
    );
    expect(queueSubstitute.left - queueIngredientName.right, 6);
    expect(queueSubstitute.width, 30);
    final queuePerCraft = tester.getRect(
      find.byKey(
        const ValueKey<String>(
          'planner-ingredient-per-craft-quantity:'
          'Intermediate Reagent:Sunrise Herb',
        ),
      ),
    );
    // Open quantity labels have 2 px breathing room instead of a 6 px badge.
    expect(queuePerCraft.left - queueSubstitute.right, 8);
    expect(queueQuality.left - queuePerCraft.right, 8);
    expect(
      queueSubstitute.center.dy,
      closeTo(queueIngredientName.center.dy, .01),
    );
    expect(queueQuality.center.dy, closeTo(queueIngredientName.center.dy, .01));

    const missingName = 'Sunrise Herb';
    final ownedActions = find.byKey(PlannerActionKeys.row('P18', missingName));
    await tester.ensureVisible(ownedActions);
    await tester.pump();
    final ownedField = tester.getRect(
      find.descendant(of: ownedActions, matching: find.byType(TextField)),
    );
    final add = tester.getRect(
      find.byKey(PlannerActionKeys.row('P19', missingName)),
    );
    final needNameFinder = find.byKey(
      PlannerActionKeys.row('P20', missingName),
    );
    final needSurface = find
        .ancestor(
          of: needNameFinder,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is AppSurface && widget.role == AppSurfaceRole.row,
          ),
        )
        .first;
    final needIcon = tester.getRect(
      find
          .descendant(
            of: needSurface,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is PlannerItemIcon && widget.name == missingName,
            ),
          )
          .first,
    );
    final needName = tester.getRect(needNameFinder);
    final needSubstitute = tester.getRect(
      find.byKey(
        PlannerActionKeys.row('P12', 'missing:Sunrise Herb:Wild Herbs'),
      ),
    );
    expect(find.byKey(PlannerActionKeys.row('P17', missingName)), findsNothing);
    expect(ownedField.size, const Size(82, 38));
    expect(add.left - ownedField.right, 15);
    expect(needIcon.size, const Size.square(48));
    expect(needName.left - needIcon.right, 12);
    final npc = tester.getRect(
      find.descendant(of: needSurface, matching: find.byType(NpcSourceMarker)),
    );
    expect(npc.left - needName.right, 12);
    expect(npc.center.dy, closeTo(needName.center.dy, .01));
    expect(needSubstitute.left - npc.right, 6);
    expect(needSubstitute.width, 30);
    expect(needSubstitute.center.dy, closeTo(needName.center.dy, .01));
    expect(tester.takeException(), isNull);
    await harness.controller.dispose();
  });

  testWidgets('wide command toggles are clickable through their lower edge', (
    tester,
  ) async {
    await setPlannerTestSize(tester, const Size(1500, 940));
    final harness = PlannerTestHarness();
    await tester.pumpWidget(harness.plannerHost());
    await tester.pump(const Duration(milliseconds: 200));

    final action = find.byKey(PlannerActionKeys.p06);
    final before =
        harness.controller.active.state.value.ignoreIngredientInventory;
    await tester.tap(action);
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      harness.controller.active.state.value.ignoreIngredientInventory,
      isNot(before),
    );
    final rect = tester.getRect(action);
    final point = Offset(rect.center.dx, rect.bottom - 2);
    await tester.tapAt(point);
    await tester.pump(const Duration(milliseconds: 200));

    expect(
      harness.controller.active.state.value.ignoreIngredientInventory,
      before,
    );
    expect(tester.takeException(), isNull);
    await harness.controller.dispose();
  });

  testWidgets('Standard command lights share compact square geometry', (
    tester,
  ) async {
    await setPlannerTestSize(tester, const Size(1500, 940));
    final harness = PlannerTestHarness();
    await tester.pumpWidget(harness.plannerHost());
    await tester.pump(const Duration(milliseconds: 200));
    final full = tester.getRect(find.byKey(PlannerActionKeys.p05));
    final inventory = tester.getRect(find.byKey(PlannerActionKeys.p06));
    expect(full.width, full.height);
    expect(full.width, greaterThanOrEqualTo(52));
    expect(inventory.size, full.size);
    expect(inventory.left - full.right, 8);
    expect(inventory.top, full.top);
    expect(find.text('Full\nAmount'), findsOneWidget);
    expect(find.text('FULL TARGET AMOUNT'), findsNothing);
    expect(tester.takeException(), isNull);
    await harness.controller.dispose();
  });

  testWidgets(
    'P22 queue and Need First acquisition is click-only and dismisses without mutation',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1200, 752));
      final harness = PlannerTestHarness();
      final semantics = tester.ensureSemantics();

      await tester.pumpWidget(harness.plannerHost());
      await tester.pump(const Duration(milliseconds: 200));
      final before = harness.controller.active.state.value.toJson();
      final action = find.byKey(
        PlannerActionKeys.row('P22', 'Intermediate Reagent:Sunrise Herb'),
      );
      final card = find.bySemanticsLabel('How to obtain Sunrise Herb');
      expect(action, findsOneWidget);
      expect(card, findsNothing);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(action));
      await tester.pump(const Duration(milliseconds: 500));
      expect(card, findsNothing);

      final substitute = find.byKey(
        PlannerActionKeys.row('P12', 'step:Intermediate Reagent:Wild Herbs'),
      );
      await tester.tap(substitute);
      await tester.pump();
      expect(
        find.bySemanticsLabel('Substitute choices for Sunrise Herb'),
        findsOneWidget,
      );

      await tester.tap(action);
      await tester.pump();
      expect(
        find.bySemanticsLabel('Substitute choices for Sunrise Herb'),
        findsNothing,
      );
      expect(card, findsOneWidget);
      final reference = tester.widget<ItemReferenceCard>(
        find.descendant(of: card, matching: find.byType(ItemReferenceCard)),
      );
      final referenceSession = reference.controller;
      expect(referenceSession.checkPrices, isNull);
      expect(
        reference.info.acquisitionNotes,
        referenceSession.itemInfoFor('Sunrise Herb')!.acquisitionNotes,
      );
      expect(
        reference.info.effects,
        referenceSession.itemInfoFor('Sunrise Herb')!.effects,
      );
      final acquisitionDrag = find.byKey(
        const ValueKey<String>(
          'planner-acquisition-drag-region:'
          'Intermediate Reagent:Sunrise Herb',
        ),
      );
      expect(acquisitionDrag, findsOneWidget);
      expect(
        find.descendant(
          of: acquisitionDrag,
          matching: find.bySemanticsLabel('Close Sunrise Herb information'),
        ),
        findsNothing,
      );
      _expectInsideViewport(tester.getRect(card), const Size(1200, 752));
      expect(find.text('How to Obtain'), findsOneWidget);
      expect(find.text('Gathered near Heidel roads.'), findsOneWidget);
      expect(find.text('Gathering.'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(card, findsNothing);
      expect(
        () => ChangeNotifier.debugAssertNotDisposed(referenceSession),
        throwsFlutterError,
        reason: 'The reference controller must not outlive its popup.',
      );

      await tester.tap(action);
      await tester.pump();
      expect(card, findsOneWidget);
      expect(
        tester
            .widget<ItemReferenceCard>(find.byType(ItemReferenceCard))
            .controller,
        isNot(same(referenceSession)),
      );
      await tester.tap(find.bySemanticsLabel('Close Sunrise Herb information'));
      await tester.pump();
      expect(card, findsNothing);

      await tester.tap(action);
      await tester.pump();
      expect(card, findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pump();
      expect(card, findsNothing);

      final needSubstitute = find.byKey(
        PlannerActionKeys.row('P12', 'missing:Sunrise Herb:Wild Herbs'),
      );
      final needAction = find.byKey(
        PlannerActionKeys.row('P22', 'need:Sunrise Herb'),
      );
      expect(needAction, findsOneWidget);
      await tester.tap(needSubstitute);
      await tester.pump();
      expect(
        find.bySemanticsLabel('Substitute choices for Sunrise Herb'),
        findsOneWidget,
      );

      // A content-sized substitute popup can cover the centered icon.
      await tester.tapAt(const Offset(20, 20));
      await tester.pump();
      await tester.tap(needAction);
      await tester.pump();
      expect(
        find.bySemanticsLabel('Substitute choices for Sunrise Herb'),
        findsNothing,
      );
      expect(card, findsOneWidget);
      _expectInsideViewport(tester.getRect(card), const Size(1200, 752));
      expect(find.text('Gathered near Heidel roads.'), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pump();
      expect(card, findsNothing);
      expect(harness.controller.active.state.value.toJson(), before);
      expect(tester.takeException(), isNull);
      await mouse.removePointer();
      semantics.dispose();
      await harness.controller.dispose();
    },
  );

  for (final spec in [StandardSpec.theme, IlluminatedLedgerSpec.theme]) {
    testWidgets(
      'NPC source marker replaces extra question button in ${spec.id}',
      (tester) async {
        await setPlannerTestSize(tester, const Size(1500, 940));
        final harness = PlannerTestHarness();
        final before = harness.controller.active.state.value.toJson();
        await tester.pumpWidget(
          AppOverlayCoordinatorHost(
            child: MaterialApp(
              theme: spec.materialTheme(),
              home: ThemeSpecScope(
                spec: spec,
                child: Scaffold(
                  body: PlannerView(
                    controller: harness.controller.active,
                    externalActions: harness.actions,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(PlannerActionKeys.row('P17', 'Sunrise Herb')),
          findsNothing,
        );
        final marker = find.byType(NpcSourceMarker).first;
        expect(
          tester.widget<NpcSourceMarker>(marker).vendorHint,
          contains('Material Vendor'),
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(marker));
        await tester.pump(const Duration(milliseconds: 1200));
        await tester.pumpAndSettle();
        expect(find.text('Material Vendor · Heidel'), findsOneWidget);
        await mouse.removePointer();
        await tester.pumpAndSettle();
        expect(find.text('Material Vendor · Heidel'), findsNothing);
        expect(harness.controller.active.state.value.toJson(), before);
        expect(tester.takeException(), isNull);
        await harness.controller.dispose();
      },
    );
  }

  testWidgets(
    'Ledger Need First choices use the approved scrollable owned table',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1500, 940));
      final harness = PlannerTestHarness();
      const spec = IlluminatedLedgerSpec.theme;
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        AppOverlayCoordinatorHost(
          child: MaterialApp(
            theme: spec.materialTheme(),
            home: ThemeSpecScope(
              spec: spec,
              child: Scaffold(
                body: PlannerView(
                  controller: harness.controller.active,
                  externalActions: harness.actions,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      final toggle = find.byKey(
        PlannerActionKeys.row('P12', 'missing:Sunrise Herb:Wild Herbs'),
      );
      _expectSwapAction(tester, toggle, 'Sunrise Herb');
      final queueName = find.byKey(
        PlannerActionKeys.row('P10', 'Intermediate Reagent'),
      );
      final queueTopBefore = tester.getTopLeft(queueName).dy;
      final needName = find.byKey(PlannerActionKeys.row('P20', 'Sunrise Herb'));
      final needSurface = find
          .ancestor(
            of: needName,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is AppSurface && widget.role == AppSurfaceRole.row,
            ),
          )
          .first;

      await tester.tap(toggle);
      await tester.pump();
      await tester.pump();
      final chooser = find.bySemanticsLabel(
        'Substitute choices for Sunrise Herb',
      );
      expect(chooser, findsOneWidget);
      expect(tester.getTopLeft(queueName).dy, queueTopBefore);
      final chooserRect = tester.getRect(chooser);
      expect(needSurface, findsOneWidget);
      _expectInsideViewport(chooserRect, const Size(1500, 940));
      expect(chooserRect.width, inInclusiveRange(300, 900));

      final first = find.byKey(PlannerActionKeys.row('P13', 'Sunrise Herb'));
      final second = find.byKey(PlannerActionKeys.row('P13', 'Silver Azalea'));
      expect(tester.getSize(first).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(second).height, greaterThanOrEqualTo(48));
      final firstRect = tester.getRect(first);
      final secondRect = tester.getRect(second);
      expect(secondRect.left, firstRect.left);
      expect(secondRect.top, firstRect.bottom);
      expect(
        tester
            .widget<PlannerItemIcon>(
              find
                  .descendant(of: first, matching: find.byType(PlannerItemIcon))
                  .first,
            )
            .size,
        42,
      );
      expect(find.text('Choose Substitute'), findsNothing);
      expect(find.textContaining('Ratio '), findsNothing);
      expect(find.textContaining('Owned '), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(chooser, findsNothing);
      await tester.tap(toggle);
      await tester.pump();
      expect(chooser, findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pump();
      expect(chooser, findsNothing);
      await tester.tap(toggle);
      await tester.pump();
      await tester.tap(second);
      await tester.pump(const Duration(milliseconds: 200));
      expect(chooser, findsNothing);
      expect(
        harness.controller.active.state.value.substituteChoices.values,
        contains('Silver Azalea'),
      );
      expect(tester.takeException(), isNull);
      semantics.dispose();
      await harness.controller.dispose();
    },
  );

  testWidgets('P08 uses Ledger wax and records the crafted output', (
    tester,
  ) async {
    await setPlannerTestSize(tester, const Size(1500, 940));
    final harness = PlannerTestHarness();
    const spec = IlluminatedLedgerSpec.theme;
    await tester.pumpWidget(
      MaterialApp(
        theme: spec.materialTheme(),
        home: ThemeSpecScope(
          spec: spec,
          child: Scaffold(
            body: PlannerView(
              controller: harness.controller.active,
              externalActions: harness.actions,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(
      tester.widget<AppButton>(find.byKey(PlannerActionKeys.p03)).role,
      AppButtonRole.primary,
    );
    expect(
      tester.widget<AppButton>(find.byKey(PlannerActionKeys.p04)).role,
      AppButtonRole.primary,
    );
    expect(
      tester
          .widget<PlannerLightButton>(find.byKey(PlannerActionKeys.p05))
          .value,
      harness.controller.active.state.value.ignoreTargetInventory,
    );
    expect(
      tester.widget<AppButton>(find.byKey(PlannerActionKeys.p07)).role,
      AppButtonRole.primary,
    );

    final action = find.byKey(
      PlannerActionKeys.row('P08', 'Intermediate Reagent'),
    );
    final step = harness.controller.active.plan.value.steps.firstWhere(
      (candidate) => candidate.name == 'Intermediate Reagent',
    );
    expect(action, findsOneWidget);
    expect(
      find.descendant(
        of: action,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is CustomPaint && widget.painter is LedgerWaxSealPainter,
        ),
      ),
      findsOneWidget,
    );

    await tester.tap(action);
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      harness.controller.active.state.value.completedSteps,
      contains('Intermediate Reagent'),
    );
    for (final mode in CraftMode.values) {
      expect(
        harness
            .controller
            .modes[mode]!
            .state
            .value
            .inventory['Intermediate Reagent'],
        step.produced,
      );
    }
    await harness.controller.dispose();
  });

  testWidgets(
    'completing the target auto-hides the covered chain and active queue rows',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1500, 940));
      final harness = PlannerTestHarness();

      await tester.pumpWidget(harness.plannerHost());
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.byKey(PlannerActionKeys.row('P08', 'Clear Liquid Reagent')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(PlannerActionKeys.row('P08', 'Clear Liquid Reagent')),
      );
      // Mount the immediate, non-interactive success presentation first.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        harness.controller.active.state.value.completedSteps,
        contains('Clear Liquid Reagent'),
      );
      expect(find.text('0 left'), findsNothing);
      expect(find.text('0 missing'), findsNothing);
      expect(
        find.byKey(PlannerActionKeys.row('P08', 'Clear Liquid Reagent')),
        findsNothing,
      );
      expect(
        find.byKey(PlannerActionKeys.row('P08', 'Intermediate Reagent')),
        findsNothing,
      );
      expect(find.text('Completed 2'), findsOneWidget);
      expect(
        find.byKey(
          const ValueKey('planner-completed-step:Clear Liquid Reagent'),
        ),
        findsNothing,
      );
      expect(
        find.byKey(
          const ValueKey('planner-completed-step:Intermediate Reagent'),
        ),
        findsNothing,
      );
      expect(
        find.text(
          'No craft steps are needed for the current target and inventory.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('You have the materials, or they’re in your craft queue.'),
        findsOneWidget,
      );

      // The final output also covers its upstream craft. Expanding this
      // summary must not manufacture a checkmark for that upstream item.
      await tester.tap(
        find.byKey(const ValueKey('planner-completed-disclosure')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(
          const ValueKey('planner-completed-step:Clear Liquid Reagent'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const ValueKey('planner-completed-step:Intermediate Reagent'),
        ),
        findsOneWidget,
      );
      expect(
        harness.controller.active.state.value.completedSteps,
        orderedEquals(['Clear Liquid Reagent']),
      );
      expect(
        find.text(
          'No craft steps are needed for the current target and inventory.',
        ),
        findsNothing,
      );
      expect(
        find.text('You have the materials, or they’re in your craft queue.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await harness.controller.dispose();
    },
  );

  testWidgets('Reset restores the queue after target completion', (
    tester,
  ) async {
    await setPlannerTestSize(tester, const Size(1500, 940));
    final harness = PlannerTestHarness();

    await tester.pumpWidget(harness.plannerHost());
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(
      find.byKey(PlannerActionKeys.row('P08', 'Clear Liquid Reagent')),
    );
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.byKey(PlannerActionKeys.p07));
    await tester.pump(const Duration(milliseconds: 200));

    expect(harness.controller.active.state.value.completedSteps, isEmpty);
    expect(find.text('2 left'), findsNothing);
    expect(find.text('1 missing'), findsNothing);
    expect(
      find.byKey(PlannerActionKeys.row('P08', 'Clear Liquid Reagent')),
      findsOneWidget,
    );
    expect(
      find.byKey(PlannerActionKeys.row('P08', 'Intermediate Reagent')),
      findsOneWidget,
    );
    expect(
      find.text(
        'No craft steps are needed for the current target and inventory.',
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
    await harness.controller.dispose();
  });

  testWidgets(
    'saved custom icons and aliases reach planner, recipe, and Need First rows',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1500, 940));
      final stored = (await tester.runAsync(StoredIconTestFixture.create))!;
      addTearDown(() => tester.runAsync(stored.dispose));
      final harness = PlannerTestHarness(
        alchemyIconDataUris: const <String, String>{
          'Silver Azalea': customIconTestDataUri,
        },
      );
      harness.controller.active.updateState(
        (state) => state.copyWith(
          customIcons: <String, CustomIconReference>{
            'Clear Liquid Reagent': stored.reference,
            'Intermediate Reagent': stored.reference,
          },
          iconAliases: const <String, String>{'Sunrise Herb': 'Silver Azalea'},
        ),
        immediate: true,
      );

      await tester.pumpWidget(harness.plannerHost(iconStore: stored.store));
      await tester.pump(const Duration(milliseconds: 220));

      final targetImage = find.byKey(
        ModeItemIconKeys.image('Clear Liquid Reagent'),
      );
      await pumpUntilIconState(tester, targetImage);
      expect(targetImage, findsWidgets);
      final target = tester.widget<Image>(targetImage.first);
      expect(target.image, isA<MemoryImage>());
      expect((target.image as MemoryImage).bytes, orderedEquals(stored.bytes));

      final recipeCard = find
          .ancestor(
            of: find.byKey(
              PlannerActionKeys.row('P10', 'Intermediate Reagent'),
            ),
            matching: find.byType(AppSurface),
          )
          .first;
      expect(
        find.descendant(
          of: recipeCard,
          matching: find.byKey(ModeItemIconKeys.image('Intermediate Reagent')),
        ),
        findsOneWidget,
      );

      final needFirstRow = find
          .ancestor(
            of: find.byKey(PlannerActionKeys.row('P20', 'Sunrise Herb')),
            matching: find.byType(AppSurface),
          )
          .first;
      expect(
        find.descendant(
          of: needFirstRow,
          matching: find.byKey(ModeItemIconKeys.image('Sunrise Herb')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: needFirstRow,
          matching: find.byKey(ModeItemIconKeys.failure('Sunrise Herb')),
        ),
        findsNothing,
      );

      await tester.runAsync(() => stored.store.remove(stored.reference));
      harness.controller.active.updateState(
        (state) => state.copyWith(want: state.want + 1),
        immediate: true,
      );
      await tester.pump(const Duration(milliseconds: 220));
      final missing = find.descendant(
        of: recipeCard,
        matching: find.byKey(ModeItemIconKeys.failure('Intermediate Reagent')),
      );
      await pumpUntilIconState(tester, missing);
      expect(missing, findsOneWidget);
      final failureHint = tester.widget<AppTooltip>(
        find.descendant(of: missing, matching: find.byType(AppTooltip)),
      );
      expect(failureHint.message, contains('invalid or missing'));

      await harness.controller.dispose();
    },
  );
}

void _expectSwapAction(WidgetTester tester, Finder button, String name) {
  expect(button.hitTestable(), findsOneWidget);
  expect(tester.getSize(button), const Size(30, 28));
  final control = tester.widget<AppSubstituteButton>(button);
  expect(control.semanticLabel, contains(name));
  expect(control.selected, isFalse);
  final glyph = find.descendant(
    of: button,
    matching: find.byWidgetPredicate(
      (widget) => widget is AppVectorGlyph && widget.name == 'swap',
    ),
  );
  expect(glyph, findsOneWidget);
  expect(tester.getSize(glyph), const Size.square(16));
  expect(tester.getCenter(glyph), tester.getCenter(button));
  expect(
    find.descendant(of: glyph, matching: find.byType(FocusableActionDetector)),
    findsNothing,
  );
}

void _expectLedgerHeader(
  WidgetTester tester,
  Finder header,
  Finder core,
  String title,
) {
  final label = find.descendant(
    of: header,
    matching: find.byKey(SectionHeader.titleKey),
  );
  final paragraph = tester.renderObject<RenderParagraph>(label);
  expect(paragraph.text.toPlainText(), title);
  expect(paragraph.didExceedMaxLines, isFalse);
  final fullWidth = paragraph.getMaxIntrinsicWidth(double.infinity);
  expect(paragraph.size.width, greaterThanOrEqualTo(fullWidth));
  final bounds = tester.getRect(header);
  final heading = tester.getRect(core);
  final actions = tester.getRect(
    find.descendant(
      of: header,
      matching: find.byKey(SectionHeader.trailingKey),
    ),
  );
  expect(heading.left, bounds.left);
  expect(actions.right, bounds.right);
  expect(heading.overlaps(actions), isFalse);
  // The shared header preserves the whole title and gives the actions their
  // own row only when the label and the 10 px gap cannot fit.
  if (fullWidth.ceil() + 1 + 10 + actions.width <= bounds.width) {
    expect(actions.left - heading.right, 10);
    expect(actions.center.dy, heading.center.dy);
  } else {
    expect(heading.right, bounds.right);
    expect(actions.top - heading.bottom, 6);
  }
}

void _expectInsideViewport(Rect rect, Size viewport) {
  expect(rect.left, greaterThanOrEqualTo(12));
  expect(rect.top, greaterThanOrEqualTo(12));
  expect(rect.right, lessThanOrEqualTo(viewport.width - 12));
  expect(rect.bottom, lessThanOrEqualTo(viewport.height - 12));
}

void _expectNeedValues(
  WidgetTester tester,
  String stableId, {
  required String need,
  required String have,
  required String missing,
}) {
  final text = find.byKey(ValueKey('planner-need-quantity:$stableId:Missing'));
  expect(tester.widget<Text>(text).data, 'Missing $missing');
  final hint = tester.widget<AppTooltip>(
    find.ancestor(of: text, matching: find.byType(AppTooltip)).first,
  );
  expect(
    hint.message,
    'Needed $need · In inventory $have · Missing $missing · Fill amount',
  );
}

Rect _inputContainerRect(WidgetTester tester, Finder fieldAncestor) {
  final editable = find.descendant(
    of: fieldAncestor,
    matching: find.byType(EditableText),
  );
  final container = InputDecorator.containerOf(tester.element(editable))!;
  return container.localToGlobal(Offset.zero) & container.size;
}
