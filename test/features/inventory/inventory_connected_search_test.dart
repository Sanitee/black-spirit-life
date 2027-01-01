import 'package:bdo_craft_planner_flutter/domain/formatting/planner_formatters.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/inventory/inventory.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'inventory_test_fixture.dart';

void main() {
  testWidgets(
    'external search replaces pending text and reveals the exact item',
    (tester) async {
      final h = InventoryTestHarness(additionalHerbs: 20);
      final session = h.session.forMode(CraftMode.alchemy);
      session.showItem('Silver Azalea');
      await pumpInventory(
        tester,
        h,
        size: const Size(1000, 800),
        textScaler: TextScaler.linear(1.4),
      );
      expect(find.text('1 match'), findsOneWidget);
      expect(find.text('Silver Azalea Reserve 01'), findsNothing);
      await tester.tap(find.byKey(InventoryActionKeys.filter('owned')));
      await tester.enterText(find.byKey(InventoryActionKeys.i01), 'Herb');
      session.showItem('Salt');
      await tester.pumpAndSettle();
      expect(session.displayFilters, {InventoryDisplayFilter.all});
      expect(session.search, 'Salt');
      expect(
        find.byKey(InventoryActionKeys.row('I10', 'Salt')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(InventoryActionKeys.i01),
        'Heidel  herb SUNRISE',
      );
      await tester.pump(const Duration(milliseconds: 220));
      expect(
        find.byKey(InventoryActionKeys.row('I10', 'Sunrise Herb')),
        findsOneWidget,
      );
      expect(find.byKey(InventoryActionKeys.row('I10', 'Salt')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'overlapping plans show each shortage without pooling shared stock',
    (tester) async {
      final h = InventoryTestHarness();
      await pumpInventory(tester, h);
      for (final mode in [CraftMode.cooking, CraftMode.processing]) {
        h.controller.modes[mode]!.commitAmount('9');
        await tester.tap(
          find.byKey(InventoryActionKeys.filter('${mode.key}Plan')),
        );
        await tester.pumpAndSettle();
      }
      final wheat = find.byKey(InventoryActionKeys.row('I14', 'Wheat'));
      for (final mode in [CraftMode.cooking, CraftMode.processing]) {
        final missing = h.controller.modes[mode]!.plan.value.missing.single;
        expect(
          find.descendant(
            of: wheat,
            matching: find.text('Missing ${formatQuantity(missing.missing)}'),
          ),
          findsOneWidget,
        );
      }
      await tester.tap(find.byKey(InventoryActionKeys.filter('all')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Missing '), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
