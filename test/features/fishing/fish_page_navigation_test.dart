import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/features/fishing/fish_map_workspace.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:bdo_fishing_core/bdo_fishing_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _PageSignal extends ValueNotifier<FishDestination?> {
  _PageSignal(super.value);
  bool get observed => hasListeners;
}

void main() {
  test(
    'each fixed page runs in the local document without copying the API token',
    () async {
      final expected = Uri.parse('http://127.0.0.1:8765/#apiToken=sample');
      final scripts = {
        for (final page in FishPage.values)
          page.name: fishNavigationScript(page, expected),
      };
      expect(
        scripts.keys,
        containsAll(['map', 'journal', 'calendar', 'stats', 'capture']),
      );
      for (final entry in scripts.entries) {
        expect(entry.value, contains('window.top !== window'));
        expect(
          entry.value,
          contains('location.origin !== "http://127.0.0.1:8765"'),
        );
        expect(entry.value, contains('location.pathname !== "/"'));
        expect(entry.value, contains('navigateFromAtelier("${entry.key}")'));
        expect(entry.value, isNot(contains('apiToken')));
        expect(entry.value, isNot(contains('sample')));
      }
      final audit = Platform.environment['FISH_GUIDE_AUDIT_DIR'];
      if (audit != null) {
        await File('$audit/fishing-links.json').writeAsString(
          jsonEncode({
            ...scripts,
            'appearance': fishAppearanceScript(
              fishAppearanceForTheme(RetainedThemeRegistry.sakuraNightGarden),
            ),
          }),
        );
      }
    },
  );

  test(
    'fish search is restricted to the active local document and catalog',
    () {
      final script = fishNavigationScript(
        const FishLookup(820999),
        Uri.parse('http://127.0.0.1:8765/map?query=private#apiToken=sample'),
      );
      final lookup = script.indexOf('state.fishById.get(820999)');
      expect(lookup, greaterThan(0));
      for (final guard in [
        'window.top !== window',
        'location.origin !== "http://127.0.0.1:8765"',
        'location.pathname !== "/map"',
      ]) {
        expect(script.indexOf(guard), inInclusiveRange(0, lookup - 1));
      }
      expect(script, isNot(contains('private')));
      expect(script, isNot(contains('sample')));
      expect(script, contains('!fish || fish.isFish === false'));
      expect(script, contains('!navigateFromAtelier("map")'));
      expect(script, contains('state.pendingMapLocation'));
      expect(script, contains('selectMapFishSuggestion(0)'));
    },
  );

  testWidgets(
    'a pending shortcut follows the retained surface across readiness and notifier changes',
    (tester) async {
      final runtime = FishCompanionRuntimeHost.withStarter(
        (_) => throw StateError('No real service in a widget test'),
      );
      final signal = _PageSignal(FishPage.calendar);
      final replacement = _PageSignal(FishPage.stats);
      final ready = Completer<FishCompanionPageStatus>();
      final statuses = <FishCompanionPageStatus>[];
      final workspace = FishMapWorkspace(
        runtimeHost: runtime,
        onPageStatusChanged: statuses.add,
        pageReadinessOverride: () => ready.future,
      );
      Widget host(ValueNotifier<FishDestination?> page) => MaterialApp(
        home: FishPageScope(page: page, child: workspace),
      );
      await tester.pumpWidget(host(signal));
      final view = find.byType(FishCompanionView);
      final state = tester.state(view);
      expect(tester.widget<FishCompanionView>(view).page, same(signal));
      signal.value = FishPage.journal;
      await tester.pump();
      expect(signal.value, FishPage.journal);
      await tester.pumpWidget(host(replacement));
      expect(tester.widget<FishCompanionView>(view).page, same(replacement));
      expect(signal.observed, isFalse);
      ready.complete(FishCompanionPageStatus.ready);
      await tester.pump();
      expect(statuses, [FishCompanionPageStatus.ready]);
      expect(tester.state(view), same(state));
      // An override has no native document to acknowledge the pending page.
      expect(replacement.value, FishPage.stats);
      const koi = FishLookup(820999);
      replacement.value = koi;
      await tester.pump();
      expect(tester.widget<FishCompanionView>(view).page?.value, same(koi));
      expect(tester.state(view), same(state));
      await tester.pumpWidget(const SizedBox());
      expect(replacement.observed, isFalse);
      signal.dispose();
      replacement.dispose();
    },
  );
}
