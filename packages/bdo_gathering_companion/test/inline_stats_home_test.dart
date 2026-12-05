import 'dart:convert';
import 'dart:io';

import 'package:bdo_gathering_companion/src/domain/bairog_calculator.dart';
import 'package:bdo_gathering_companion/src/domain/gathering_preparation.dart';
import 'package:bdo_gathering_companion/src/domain/models.dart';
import 'package:bdo_gathering_companion/src/gathering_companion_home.dart';
import 'package:bdo_gathering_companion/src/services/host_services.dart';
import 'package:bdo_gathering_companion/src/services/session_store.dart';
import 'package:bdo_gathering_companion/src/ui/field_guide.dart';
import 'package:bdo_gathering_companion/src/ui/gathering_preparation_panel.dart';
import 'package:bdo_gathering_companion/src/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A JSON save boundary without touching live or temporary user files.
class _InlineMemoryStore extends SessionStore {
  _InlineMemoryStore() : super(directory: Directory.systemTemp);
  Map<String, dynamic>? saved;
  int writes = 0;

  @override
  Future<void> save() async {
    writes++;
    saved = objectMap(
      jsonDecode(
        jsonEncode({
          'preferences': preferences,
          'sessions': sessions.map((session) => session.toJson()).toList(),
        }),
      ),
    );
  }

  _InlineMemoryStore reload() {
    final restored = _InlineMemoryStore();
    restored.preferences = objectMap(saved!['preferences']);
    restored.sessions.addAll(
      objectList(saved!['sessions']).map(GatheringSession.fromJson),
    );
    return restored;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Catalog catalog;
  late Spot wolves;
  setUpAll(() async {
    catalog = await Catalog.load();
    wolves = catalog.spots.firstWhere((spot) => spot.id == 'imp-cave-wolves');
  });

  Finder field(String suffix) =>
      find.byKey(ValueKey('inline-stats-$suffix'), skipOffstage: false);
  String input(WidgetTester tester, String suffix) =>
      tester.widget<TextField>(field(suffix)).controller!.text;
  GatheringPreparationPanel panel(WidgetTester tester) =>
      tester.widget<GatheringPreparationPanel>(
        find.byType(GatheringPreparationPanel, skipOffstage: false),
      );
  FieldGuide guide(WidgetTester tester) =>
      tester.widget<FieldGuide>(find.byType(FieldGuide, skipOffstage: false));
  GatheringPreparation stored(_InlineMemoryStore store) =>
      GatheringPreparation.fromPreferences(store.preferences, catalog: catalog);
  Buff buff(String id) => catalog.buffs.firstWhere((buff) => buff.id == id);

  _InlineMemoryStore newStore({GatheringPreparation? profile}) =>
      _InlineMemoryStore()
        ..preferences = {
          'methodId': 'butcher',
          'spotId': wolves.id,
          if (profile != null)
            gatheringPreparationPreferenceKey: profile.toJson(),
        };

  Future<void> chooseManos(WidgetTester tester) async {
    final option = find.byKey(const ValueKey('gathering-tool-manos'));
    await tester.ensureVisible(option);
    await tester.tap(option);
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    _InlineMemoryStore store, {
    bool prepare = true,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1500, 1100);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: companionTheme(),
        builder: companionBackdropBuilder,
        home: GatheringHostServicesScope(
          services: GatheringHostServices(openExternal: (_) async => true),
          child: CompanionHome(
            catalog: catalog,
            store: store,
            glassOpacityPercent: 60,
            onGlassOpacityChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (prepare) {
      await tester.tap(find.byKey(const ValueKey('workflow-prepare')));
      await tester.pumpAndSettle();
    }
  }

  Future<void> enter(WidgetTester tester, String suffix, String value) async {
    await tester.ensureVisible(field(suffix));
    await tester.enterText(field(suffix), value);
    await tester.pumpAndSettle();
  }

  void expectActionsEnabled(
    WidgetTester tester,
    bool enabled, {
    String saveLabel = 'Save session',
  }) {
    expect(
      tester
              .widget<FilledButton>(
                find.byKey(
                  const ValueKey('start-gathering'),
                  skipOffstage: false,
                ),
              )
              .onPressed !=
          null,
      enabled,
    );
    expect(
      tester
              .widget<TextButton>(
                find.byKey(
                  const ValueKey('record-results'),
                  skipOffstage: false,
                ),
              )
              .onPressed !=
          null,
      enabled,
    );
    expect(
      tester
              .widget<FilledButton>(
                find.widgetWithText(
                  FilledButton,
                  saveLabel,
                  skipOffstage: false,
                ),
              )
              .onPressed !=
          null,
      enabled,
    );
  }

  testWidgets(
    'old Khan setup visibly requests review without changing values',
    (tester) async {
      final store = newStore(
        profile: GatheringPreparation(
          baseSettings: const BairogCalculatorSettings(
            mastery: 1800,
            gatheringDropRatePercent: 40,
          ),
          buffIds: {'buff-45514'},
          statsConfirmed: true,
        ),
      );
      (store.preferences[gatheringPreparationPreferenceKey]
              as Map)['schemaVersion'] =
          1;
      final before = jsonEncode(
        store.preferences[gatheringPreparationPreferenceKey],
      );
      await open(tester, store);
      expect(panel(tester).statsConfirmed, isFalse);
      expect(panel(tester).requiresStoneStatReview, isTrue);
      expect(
        find.byKey(const ValueKey('gathering-stone-stat-review')),
        findsOneWidget,
      );
      expect(panel(tester).baseSettings.mastery, 1800);
      expect(
        jsonEncode(store.preferences[gatheringPreparationPreferenceKey]),
        before,
      );
      await enter(tester, 'mastery', '1775');
      expect(panel(tester).statsConfirmed, isTrue);
      expect(panel(tester).requiresStoneStatReview, isFalse);
      expect(panel(tester).effectiveSettings.mastery, 1800);
      expect(
        find.byKey(const ValueKey('gathering-stone-stat-review')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'saved base values stay visible and updated values survive a JSON reload',
    (tester) async {
      final store = newStore(
        profile: GatheringPreparation(
          baseSettings: const BairogCalculatorSettings(
            mastery: 1723,
            gatheringDropRatePercent: 43.5,
            enabledExpenseItemIds: {},
          ),
          statsConfirmed: true,
        ),
      );
      await open(tester, store);
      expect(input(tester, 'mastery'), '1.723');
      expect(find.textContaining('Saved drop bonus 43,5%'), findsOneWidget);
      expect(
        store.writes,
        0,
        reason: 'Showing saved values must not confirm or rewrite them.',
      );
      await enter(tester, 'mastery', '1850');
      expect(stored(store).baseSettings.mastery, 1850);
      expect(stored(store).baseSettings.gatheringDropRatePercent, 43.5);
      final restored = store.reload();
      await tester.pumpWidget(const SizedBox.shrink());
      await open(tester, restored);
      expect(input(tester, 'mastery'), '1.850');
      expect(find.textContaining('Saved drop bonus 43,5%'), findsOneWidget);
      expect(panel(tester).statsConfirmed, isTrue);
      expect(restored.writes, 0);
    },
  );

  testWidgets('Mastery alone confirms a new Basic setup with zero extra gear', (
    tester,
  ) async {
    final store = newStore();
    await open(tester, store);
    expect(input(tester, 'mastery'), isEmpty);
    expect(field('drop-rate'), findsNothing);
    expect(panel(tester).statsConfirmed, isFalse);
    expect(store.writes, 0);
    expectActionsEnabled(tester, true);
    await enter(tester, 'mastery', '1650');
    expect(panel(tester).statsConfirmed, isTrue);
    expect(stored(store).baseSettings.mastery, 1650);
    expect(stored(store).baseSettings.tool, GatheringTool.basic);
    expect(stored(store).baseSettings.gatheringDropRatePercent, 0);
    expectActionsEnabled(tester, true);
    await chooseManos(tester);
    expect(panel(tester).statsConfirmed, isTrue);
    expect(stored(store).baseSettings.mastery, 1650);
    expect(stored(store).baseSettings.gatheringDropRatePercent, 30);
    expectActionsEnabled(tester, true);
  });

  testWidgets('A new player can select a tool before looking up mastery', (
    tester,
  ) async {
    final store = newStore();
    await open(tester, store);
    final manos = find.byKey(const ValueKey('gathering-tool-manos'));
    await tester.ensureVisible(manos);
    await tester.tap(manos);
    await tester.pumpAndSettle();
    expect(stored(store).baseSettings.tool, GatheringTool.manos);
    expect(stored(store).baseSettings.gatheringDropRatePercent, 30);
    expect(stored(store).statsConfirmed, isFalse);
    expect(input(tester, 'mastery'), isEmpty);
    expectActionsEnabled(tester, true);
    await enter(tester, 'mastery', '700');
    expect(stored(store).statsConfirmed, isTrue);
    expect(stored(store).baseSettings.gatheringDropRatePercent, 30);
  });

  testWidgets(
    'invalid and partial values block actions without coercion or losing raw text',
    (tester) async {
      final store = newStore(
        profile: GatheringPreparation(
          baseSettings: const BairogCalculatorSettings(
            mastery: 1234,
            gatheringDropRatePercent: 20,
            enabledExpenseItemIds: {},
          ),
          statsConfirmed: true,
        ),
      );
      await open(tester, store);
      await enter(tester, 'mastery', '');
      expectActionsEnabled(tester, false);
      expect(stored(store).baseSettings.mastery, 1234);
      await enter(tester, 'mastery', '3001');
      expectActionsEnabled(tester, false);
      panel(tester).onToggleBuff(buff('buff-890'));
      await tester.pumpAndSettle();
      expect(
        input(tester, 'mastery'),
        '3.001',
        reason: 'A buff rebuild must not overwrite the visible invalid draft.',
      );
      expect(stored(store).baseSettings.mastery, 1234);
      expect(stored(store).baseSettings.gatheringDropRatePercent, 20);
      await enter(tester, 'mastery', '1400');
      await enter(tester, 'mastery', '2..5');
      expectActionsEnabled(tester, false);
      expect(stored(store).baseSettings.gatheringDropRatePercent, 20);
      expect(input(tester, 'mastery'), '2..5');
      final reset = find.byKey(const ValueKey('inline-stats-reset'));
      expect(panel(tester).statsEnabled, isTrue);
      expect(tester.widget<IconButton>(reset).onPressed, isNotNull);
      await tester.ensureVisible(reset);
      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(input(tester, 'mastery'), '1.400');
      expect(find.textContaining('Saved drop bonus 20%'), findsOneWidget);
      expectActionsEnabled(tester, true);
    },
  );

  testWidgets(
    'valid inline edits update FieldGuide without losing search or ranking filters',
    (tester) async {
      final store = newStore(
        profile: GatheringPreparation(
          baseSettings: const BairogCalculatorSettings(
            mastery: 1000,
            gatheringDropRatePercent: 10,
            enabledExpenseItemIds: {},
          ),
          statsConfirmed: true,
        ),
      );
      await open(tester, store, prepare: false);
      await tester.enterText(find.byKey(const ValueKey('spot-search')), 'Wolf');
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('spot-filter-compact-control')),
      );
      await tester.pumpAndSettle();
      final rank = find.byKey(const ValueKey('spot-ranking-caphras'));
      await tester.ensureVisible(rank);
      await tester.tap(rank);
      await tester.pumpAndSettle();
      final guideState = tester.state(find.byType(FieldGuide));
      await tester.tap(find.byKey(const ValueKey('workflow-prepare')));
      await tester.pumpAndSettle();
      await enter(tester, 'mastery', '1800');
      await chooseManos(tester);
      expect(guide(tester).bairogSettings.mastery, 1800);
      expect(guide(tester).bairogSettings.gatheringDropRatePercent, 30);
      expect(
        tester.state(find.byType(FieldGuide, skipOffstage: false)),
        same(guideState),
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('spot-search'), skipOffstage: false),
            )
            .controller!
            .text,
        'Wolf',
      );
      expect(
        tester
            .widget<GlassControl>(
              find.byKey(
                const ValueKey('spot-ranking-caphras'),
                skipOffstage: false,
              ),
            )
            .selected,
        isTrue,
      );
    },
  );

  testWidgets('Manos tool and selected buffs are added once across reload', (
    tester,
  ) async {
    final store = newStore(
      profile: GatheringPreparation(
        baseSettings: const BairogCalculatorSettings(
          mastery: 1000,
          gatheringDropRatePercent: 47.5,
        ),
        buffIds: {'buff-890', 'buff-yawning-hedgehog'},
        statsConfirmed: true,
      ),
    );
    await open(tester, store);
    final manos = find.byKey(const ValueKey('gathering-tool-manos'));
    await tester.ensureVisible(manos);
    await tester.tap(manos);
    await tester.pumpAndSettle();
    expect(panel(tester).effectiveSettings.gatheringDropRatePercent, 40);
    expect(panel(tester).baseSettings.gatheringDropRatePercent, 30);
    await tester.pumpWidget(const SizedBox.shrink());
    await open(tester, store);
    expect(panel(tester).baseSettings.tool, GatheringTool.manos);
    expect(field('drop-rate'), findsNothing);
    expect(panel(tester).effectiveSettings.gatheringDropRatePercent, 40);
    expect(panel(tester).effectiveSettings.mastery, 1075);
  });

  testWidgets(
    'inline base edits and selected buffs add once before and after reload',
    (tester) async {
      final store = newStore(
        profile: GatheringPreparation(
          baseSettings: const BairogCalculatorSettings(
            mastery: 1000,
            gatheringDropRatePercent: 5,
            enabledExpenseItemIds: {},
          ),
          buffIds: {'buff-890', 'buff-yawning-hedgehog'},
          statsConfirmed: true,
        ),
      );
      await open(tester, store);
      expect(input(tester, 'mastery'), '1.000');
      expect(panel(tester).effectiveSettings.mastery, 1075);
      expect(panel(tester).effectiveSettings.gatheringDropRatePercent, 15);
      await enter(tester, 'mastery', '1200');
      expect(panel(tester).effectiveSettings.mastery, 1275);
      expect(panel(tester).effectiveSettings.gatheringDropRatePercent, 15);
      panel(tester).onToggleBuff(buff('buff-9691'));
      await tester.pumpAndSettle();
      expect(input(tester, 'mastery'), '1.200');
      expect(panel(tester).effectiveSettings.mastery, 1300);
      expect(stored(store).baseSettings.mastery, 1200);
      final restored = store.reload();
      await tester.pumpWidget(const SizedBox.shrink());
      await open(tester, restored);
      expect(input(tester, 'mastery'), '1.200');
      expect(panel(tester).effectiveSettings.mastery, 1300);
      expect(panel(tester).effectiveSettings.gatheringDropRatePercent, 15);
    },
  );

  testWidgets(
    'historical inline stats edits preserve recorded buffs pets and the global kit',
    (tester) async {
      final current = GatheringPreparation(
        baseSettings: const BairogCalculatorSettings(
          mastery: 2500,
          gatheringDropRatePercent: 90,
        ),
        statsConfirmed: true,
      );
      final historical = GatheringPreparation(
        baseSettings: const BairogCalculatorSettings(
          mastery: 1000,
          gatheringDropRatePercent: 20,
          enabledExpenseItemIds: {},
        ),
        buffIds: {'buff-890'},
        petIds: {'hedgehog'},
        statsConfirmed: true,
      );
      final original = GatheringSession(
        id: 'history',
        createdAt: DateTime.utc(2026, 9, 1),
        methodId: 'butcher',
        methodLabel: 'Butchering',
        methodIcon: '',
        spotId: wolves.id,
        spotName: wolves.name,
        durationSeconds: 1800,
        mastery: 1000,
        loot: [LootEntry(id: '7913', name: 'Wolf Meat', overrideTotal: 100)],
        buffs: [buff('buff-890').snapshot()],
        pets: const [
          {
            'id': 'hedgehog',
            'name': 'Historical pet',
            'icon': '',
            'summary': 'Recorded details',
          },
        ],
        buffTotals: {'lifeMastery': 17, 'gatheringItemDropPct': 4},
        catalogDate: 'historical',
        preparationSnapshot: {
          ...historical.snapshot(catalog, methodId: 'butcher'),
          'effectiveSettings': historical.baseSettings
              .copyWith(mastery: 1017, gatheringDropRatePercent: 24)
              .toJson(),
        },
      );
      final store = newStore(profile: current)..sessions.add(original);
      await open(tester, store);
      tester
          .widget<TextButton>(
            find.byKey(
              const ValueKey('edit-session-history'),
              skipOffstage: false,
            ),
          )
          .onPressed!();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('workflow-prepare')));
      await tester.pumpAndSettle();
      expect(input(tester, 'mastery'), '1.000');
      await enter(tester, 'mastery', '1300');
      await chooseManos(tester);
      expect(panel(tester).effectiveSettings.mastery, 1317);
      expect(panel(tester).effectiveSettings.gatheringDropRatePercent, 34);
      tester
          .widget<TextButton>(find.byKey(const ValueKey('record-results')))
          .onPressed!();
      await tester.pumpAndSettle();
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Save changes'),
          )
          .onPressed!();
      await tester.pumpAndSettle();
      final saved = store.sessions.single;
      expect(saved.mastery, 1300);
      expect(saved.buffTotals, original.buffTotals);
      expect(saved.buffs, original.buffs);
      expect(saved.pets, original.pets);
      expect(
        objectMap(saved.preparationSnapshot!['effectiveSettings'])['mastery'],
        1317,
      );
      expect(stored(store).hasSameValuesAs(current), isTrue);
      expect(input(tester, 'mastery'), '2.500');
    },
  );
}
