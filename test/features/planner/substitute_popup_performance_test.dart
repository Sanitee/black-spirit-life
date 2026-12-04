import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_choice_market.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_review_panels.dart';
import 'package:bdo_craft_planner_flutter/visual/components/sculpted_panel.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/choice_market_transport.dart';
import 'planner_review_projection_test.dart' as fixture;

void main() {
  final catalog = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );
  for (final sample in [
    (CraftMode.processing, 'Magical Shard', 'Sealed Black Magic Crystal'),
    (CraftMode.cooking, 'Fish Fillet Chips', 'Dried'),
  ]) {
    test('substitute projection timing ${sample.$2}', () async {
      final app = fixture.controller(catalog, sample.$1, sample.$2, 2000);
      addTearDown(app.dispose);
      final mode = app.active;
      final ingredient = mode.recipes[sample.$2]!.ingredients.firstWhere(
        (entry) => entry.options.length > 10,
      );
      final stateBefore = app.documentSnapshot.toJson();
      final planBefore = mode.plan.value;
      final timings = <int>[];
      for (var pass = 0; pass < 4; pass++) {
        final watch = Stopwatch()..start();
        final values = [
          for (final option in ingredient.options)
            mode.previewSubstituteAmounts(
              parentName: sample.$2,
              ingredient: ingredient,
              selection: option,
            ),
        ];
        timings.add(watch.elapsedMicroseconds);
        expect(values.length, ingredient.options.length);
        expect(values.every((value) => value.name.isNotEmpty), isTrue);
      }
      expect(app.documentSnapshot.toJson(), stateBefore);
      expect(mode.plan.value, same(planBefore));
      debugPrint(
        'SUBSTITUTE_TIMING ${jsonEncode({'target': sample.$2, 'options': ingredient.options.length, 'micros': timings})}',
      );
    });
  }

  testWidgets('crystal chooser paints and selects while the market is held', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = fixture.controller(
      catalog,
      CraftMode.processing,
      'Magical Shard',
      2000,
    );
    final mode = app.active;
    final ingredient = mode.recipes['Magical Shard']!.ingredients.firstWhere(
      (entry) => entry.options.length > 10,
    );
    final transport = ChoiceMarketTransport()..hold = Completer<void>();
    final broker = SharedMarketRepository(
      transport: transport,
      requestSpacing: Duration.zero,
    );
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: ThemeSpecScope(
            spec: SakuraNightGardenSpec.theme,
            child: PlannerChoiceMarketScope(
              repository: broker,
              child: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: PlannerOwnedChoices(
                    controller: mode,
                    parentName: 'Magical Shard',
                    ingredient: ingredient,
                    options: ingredient.options,
                    selected: ingredient.name,
                    anchorBuilder: (context, toggle, open) => TextButton(
                      onPressed: toggle,
                      child: const Text('Substitutes'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final watch = Stopwatch()..start();
      await tester.tap(find.text('Substitutes'));
      await tester.pump();
      final firstFrame = watch.elapsedMicroseconds;
      expect(
        find.byKey(const ValueKey('planner-owned-choices-panel')),
        findsOneWidget,
      );
      expect(
        find.byKey(
          ValueKey('planner-owned-option:${ingredient.options.first}'),
        ),
        findsOneWidget,
      );
      expect(transport.hold!.isCompleted, isFalse);
      debugPrint(
        'SUBSTITUTE_FIRST_FRAME ${jsonEncode({'options': ingredient.options.length, 'micros': firstFrame, 'marketHeld': true})}',
      );
      tester
          .widget<SculptedPanel>(
            find.byKey(const ValueKey('planner-owned-choices-panel')),
          )
          .onClose();
      await tester.pump();
      watch.reset();
      await tester.tap(find.text('Substitutes'));
      await tester.pump();
      debugPrint(
        'SUBSTITUTE_REOPEN ${jsonEncode({'options': ingredient.options.length, 'micros': watch.elapsedMicroseconds, 'marketHeld': true})}',
      );
      expect(
        find.byKey(const ValueKey('planner-owned-choices-panel')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(
          ValueKey('planner-owned-option:${ingredient.options.first}'),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('planner-owned-choices-panel')),
        findsNothing,
      );
      expect(
        mode.state.value.substituteChoices.values,
        contains(ingredient.options.first),
      );
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      transport.hold!.complete();
      await tester.pump(const Duration(milliseconds: 200));
      await broker.close();
      await app.dispose();
    }
  });
}
