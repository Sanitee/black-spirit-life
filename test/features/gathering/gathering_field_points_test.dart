import 'dart:async';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/features/gathering/gathering_field_points.dart';
import 'package:bdo_craft_planner_flutter/features/gathering/gathering_workspace.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:bdo_gathering_companion/domain/models.dart';
import 'package:bdo_gathering_companion/src/gathering_companion_home.dart';
import 'package:bdo_gathering_companion/src/recipe_checklist.dart';
import 'package:bdo_gathering_companion/src/services/session_store.dart';
import 'package:bdo_gathering_companion/src/ui/theme.dart';
import 'package:bdo_gathering_companion/src/widgets/spot_map.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/native_preview_fonts.dart';

class _ReadOnly extends SessionStore {
  _ReadOnly() : super(directory: Directory.systemTemp);
  int writes = 0;
  @override
  Future<void> save() async => writes++;
}

const _lab = bool.fromEnvironment('BSL_GUKBAP_LAB');
Finder _key(String key) => find.byKey(ValueKey(key));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Catalog catalog;
  late BdoResourceMapDataset map;
  setUpAll(() async {
    if (Platform.isWindows) await loadNativePreviewFonts();
    catalog = await Catalog.shared();
    map = await BdoResourceMapLoader.loadBundled();
  });
  Spot spot(String id) => catalog.spots.singleWhere((s) => s.id == id);
  Future<BdoResourceMapDataset> load() async => map;
  test(
    'coordinates retain the original point IDs and X/Z through each guide',
    () async {
      final records = {for (final p in map.gatheringPoints) p.id: p};
      final counts = <String, int>{};
      for (final s in catalog.spots) {
        final points = await gatheringFieldPoints(s, load);
        if (points.isEmpty) continue;
        counts[s.id] = points.length;
        expect(points.map((p) => p.id).toSet().length, points.length);
        for (final p in points) {
          final src = records[p.id]!;
          expect(p.x, src.location.mapPoint.x);
          expect(-p.z, src.location.mapPoint.y);
          expect(p.label, contains(src.target));
          expect(
            p.label,
            contains(
              src.verification == BdoGatheringVerification.stale
                  ? 'Historical'
                  : 'Community',
            ),
          );
        }
      }
      expect(counts, {
        if (_lab) ...{
          'goosefoot-myeonggyun': 12,
          'goosefoot-shimnidae': 1,
          'bracken-yeowoo': 2,
          'byeot-cabbage': 32,
          'byeot-radish': 55,
          'godu-rice': 21,
        },
        'imp-cave-wolves': 77,
        'forest-seclusion-foxes': 20,
        'sheep-mountain': 369,
        'behr-deer': 125,
        'stonetail-bisons': 159,
        'northwestern-lizards': 307,
        'gorgo-cobras': 101,
        'tshira-snake-scorpion': 40,
        'valencia-female-elephant': 15,
        'morning-light-truffles': 26,
        'orc-camp-maple': 13,
        'loopy-tree-sap': 28,
        'snowfield-cedar': 7,
        'edania-caphras-trees': 37,
        'stillcoral-rusalka-mining': 24,
      });
    },
  );
  test(
    'ordinary animal locations never become hunting or sniper coordinates',
    () async {
      for (final id in [
        'edania-sensitive-coral-crab',
        'edania-coral-crab-hunting',
        'edania-rock-elephant-hunting',
        'kamasylvia-wild-feather-wolves',
      ]) {
        expect(await gatheringFieldPoints(spot(id), load), isEmpty);
        expect(spot(id).media, isNotEmpty);
      }
      expect(spot('edania-sensitive-coral-crab').mapped, isFalse);
      expect(
        spot('edania-rock-elephant-hunting').media.map((m) => m.url),
        contains('https://www.youtube.com/watch?v=ZUNbWYWs9iw&t=1525s'),
      );
      expect(spot('edania-rock-elephant-gathering').media, isEmpty);
      expect(
        spot(
          'valencia-female-elephant',
        ).media.where((v) => v.matchesMethod('hunting')),
        isEmpty,
      );
    },
  );
  if (_lab) {
    test(
      'Gukbap guides lead to the relevant crop and include credited video links',
      () async {
        for (final name in [
          'Goosefoot Leaf',
          'Napa Cabbage',
          'Radish',
          'Rice',
          'Bracken',
        ]) {
          final guides = catalog.guidesForLoot(name);
          expect(guides.length, name == 'Goosefoot Leaf' ? 2 : 1, reason: name);
          for (final guide in guides) {
            expect(guide.methodId, 'hoe');
            expect(guide.item.name, name);
            expect(guide.spot.media, isNotEmpty);
            expect(
              guide.spot.sourceUrls.first,
              startsWith('https://bdocodex.com/us/gatherable/'),
            );
            for (final media in guide.spot.media) {
              expect(media.author, isNotEmpty);
              expect(media.publishedDate, isNotNull);
              expect(
                media.sourceUrl,
                startsWith('https://www.youtube.com/watch?v='),
              );
              expect(media.matchesMethod('hoe'), isTrue);
            }
          }
        }
      },
    );
    for (final scale in [1.0, 1.35]) {
      testWidgets(
        'field stops switch, reject late results and return to the guide at $scale×',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(scale > 1 ? 1150 : 1500, 830);
          addTearDown(tester.view.reset);
          const channel = MethodChannel('bdo_gathering/native');
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(channel, (_) async => null);
          addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
          final controller = GatheringRecipeChecklistController()
            ..openMaterial('Goosefoot Leaf', fromResourceMap: true);
          final store = _ReadOnly();
          final theme = RetainedThemeRegistry.sakuraNightGarden;
          var returns = 0;
          final delayed = Completer<BdoResourceMapDataset>();
          var called = 0;
          await tester.pumpWidget(
            ThemeSpecScope(
              spec: theme,
              child: GatheringWorkspace.presentation(
                theme: theme,
                loadGuideMap: () => ++called == 1 ? delayed.future : load(),
                guideArtwork: (name, size) => SizedBox.square(
                  dimension: size,
                  child: Text(name, maxLines: 1),
                ),
                child: MaterialApp(
                  theme: companionTheme(
                    visualPalette: gatheringPaletteForTheme(theme),
                  ),
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      disableAnimations: scale > 1,
                      textScaler: TextScaler.linear(scale),
                    ),
                    child: child!,
                  ),
                  home: CompanionHome(
                    catalog: catalog,
                    store: store,
                    glassOpacityPercent: 70,
                    onGlassOpacityChanged: (_) {},
                    onReturnToResourceMap: () => returns++,
                    recipeChecklistController: controller,
                    recipeChecklistBuilder:
                        (_, hasSpot, showSpot, close, locations) =>
                            const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          SpotMap current() => tester.widget<SpotMap>(_key('spot-guide-map'));
          expect(current().selected?.id, 'goosefoot-myeonggyun');
          await tester.tap(_key('guide-material-next'));
          await tester.pumpAndSettle();
          delayed.complete(map);
          await tester.pumpAndSettle();
          expect(current().selected?.id, 'goosefoot-shimnidae');
          expect(_key('guide-field-goosefoot-shimnidae-0'), findsOneWidget);
          expect(_key('guide-field-goosefoot-myeonggyun-0'), findsNothing);
          await tester.tap(_key('guide-material-previous'));
          await tester.pumpAndSettle();
          expect(_key('guide-field-goosefoot-myeonggyun-0'), findsOneWidget);
          for (final name in [
            'Napa Cabbage',
            'Radish',
            'Rice',
            'Bracken',
            'Wolf Blood',
            'Milk',
          ]) {
            controller.openMaterial(
              name,
              returnTo: (label: 'Assistant', action: () => returns++),
            );
            await tester.pumpAndSettle();
            expect(current().selected, catalog.guidesForLoot(name).first.spot);
            if (name != 'Milk') {
              expect(
                _key('guide-field-${current().selected!.id}-0'),
                findsOneWidget,
                reason: name,
              );
            }
          }
          expect(store.writes, 0);
          expect(returns, 0);
          await tester.tap(_key('guide-change-spot'));
          await tester.pumpAndSettle();
          expect(returns, 1);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        },
      );
    }
  }
}
