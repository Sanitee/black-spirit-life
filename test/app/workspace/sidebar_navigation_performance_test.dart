import 'dart:convert';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/shell/shell.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';

void main() {
  setUpAll(() async {
    for (final entry in {
      'Segoe UI': 'C:/Windows/Fonts/segoeui.ttf',
      'Georgia': 'C:/Windows/Fonts/georgia.ttf',
      'MaterialIcons':
          'D:/Tools/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    }.entries) {
      final loader = FontLoader(entry.key);
      loader.addFont(
        File(entry.value).readAsBytes().then(ByteData.sublistView),
      );
      await loader.load();
    }
  });
  testWidgets('full catalog sidebar cold and retained navigation CPU timing', (
    tester,
  ) async {
    configureApplicationTestSurface(
      tester,
      const Size(1575, 987),
      disableAnimations: false,
    );
    final original = (await tester.runAsync(
      () => ApplicationTestHarness.create(
        backgroundId: SakuraNightGardenSpec.backgroundId,
        activeMode: CraftMode.processing,
      ),
    ))!;
    final harness = original.rebindControllerInCurrentZone();
    await tester.runAsync(original.disposeControllerOnly);
    final app = harness.bundle.controller;
    expect(app.active.selectTarget("Ah'krad Crystal"), isTrue);
    app.active.commitAmount('100');
    final plan = app.active.plan.value;
    final rows = <Map<String, Object?>>[];
    try {
      final initial = Stopwatch()..start();
      await tester.pumpWidget(
        MaterialApp(
          scrollBehavior: const AppScrollBehavior(),
          theme: SakuraNightGardenSpec.theme.materialTheme(),
          home: ThemeSpecScope(
            spec: SakuraNightGardenSpec.theme,
            child: ApplicationWorkspace(
              enableOpportunityAutoCheck: false,
              enableBetaUpdates: false,
              bundle: harness.bundle,
              marketGateway: const EmptyMarketGateway(),
              fishMapWorkspace: const SizedBox(),
              diagnosticDeferFishPrewarm: true,
            ),
          ),
        ),
      );
      for (var frame = 0; frame < 4; frame++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      debugPrint('SIDEBAR_INITIAL_US ${initial.elapsedMicroseconds}');
      for (var round = 0; round < 3; round++) {
        for (final destination in [
          ShellDestination.inventory,
          ShellDestination.appearance,
          ShellDestination.data,
          ShellDestination.planner,
        ]) {
          final point = tester.getCenter(
            find.byKey(destination.actionKey).first,
          );
          final watch = Stopwatch()..start();
          await tester.tapAt(point);
          final dispatch = watch.elapsedMicroseconds;
          watch.reset();
          await tester.pump();
          final first = watch.elapsedMicroseconds;
          final frames = <int>[];
          for (var frame = 0; frame < 18; frame++) {
            watch.reset();
            await tester.pump(const Duration(milliseconds: 16));
            frames.add(watch.elapsedMicroseconds);
          }
          frames.sort();
          expect(app.active.plan.value, same(plan));
          expect(tester.takeException(), isNull);
          rows.add({
            'round': round,
            'destination': destination.name,
            'firstUs': first,
            'dispatchUs': dispatch,
            'frameP50': frames[9],
            'frameMax': frames.last,
          });
          debugPrint('SIDEBAR_TIMING ${jsonEncode(rows.last)}');
        }
      }
      debugPrint('SIDEBAR_SUMMARY ${jsonEncode(rows)}');
    } finally {
      await tester.pumpWidget(const SizedBox());
      await harness.disposeControllerOnly();
      await tester.runAsync(
        () => harness.temporaryDirectory.delete(recursive: true),
      );
    }
  });
}
