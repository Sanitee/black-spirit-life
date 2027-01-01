import 'package:bdo_gathering_companion/domain/bairog_calculator.dart';
import 'package:bdo_gathering_companion/domain/models.dart';
import 'package:bdo_gathering_companion/src/ui/field_guide.dart';
import 'package:bdo_gathering_companion/src/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Catalog catalog;

  setUpAll(() async {
    catalog = await Catalog.load();
    expect(catalog.bairogCalculatorData, isNotNull);
  });

  Finder by(String key) => find.byKey(ValueKey(key));

  Future<void> open(
    WidgetTester t, {
    String tool = 'all',
    double scale = 1,
    bool hasProjections = true,
    BairogCalculatorSettings settings = const BairogCalculatorSettings(),
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1024, 1000);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: companionTheme(),
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(
              size: const Size(1024, 1000),
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
            ),
            child: TickerMode(
              enabled: false,
              child: FieldGuide(
                catalog: catalog,
                bairogCalculatorData: hasProjections
                    ? catalog.bairogCalculatorData
                    : null,
                bairogSettings: settings,
                initialFiltersExpanded: false,
                initialMethodId: tool,
                onUse: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> search(WidgetTester t, String text) async {
    await t.enterText(by('spot-search'), text);
    await t.pumpAndSettle();
  }

  testWidgets('exact material ranks matching routes and keeps unrated sites', (
    t,
  ) async {
    await open(t);
    await search(t, '  sNaKe  MeaT  ');
    expect(find.text('≈ 16.073/h'), findsOneWidget);
    expect(find.text('≈ 10.864/h'), findsOneWidget);
    expect(
      t.getTopLeft(by('spot-card-gorgo-cobras')).dy,
      lessThan(t.getTopLeft(by('spot-card-tshira-snake-scorpion')).dy),
    );
    for (final id in ['edania-golden-leaf-hunting', 'edania-caphras-snake']) {
      expect(by('spot-card-$id'), findsOneWidget);
      expect(by('gather-match-$id'), findsNothing);
    }
    await search(t, 'snake');
    expect(by('gather-match-gorgo-cobras'), findsNothing);
    await search(t, 'Caphras Stone');
    expect(find.text('≈ 130/h'), findsOneWidget);
    await open(t, hasProjections: false);
    await search(t, 'Snake Meat');
    expect(by('gather-match-gorgo-cobras'), findsNothing);
    expect(by('spot-card-gorgo-cobras'), findsOneWidget);
  });

  testWidgets('open spot and search recalculate on Agris and Book changes', (
    t,
  ) async {
    await open(t);
    await search(t, 'Snake Meat');
    final rate = by('gather-match-gorgo-cobras');
    var previous = t.widget<Text>(rate).data!;
    for (final complete in [false, true]) {
      await t.tap(by('spot-card-gorgo-cobras'));
      await t.pumpAndSettle();
      expect(find.text(previous), findsOneWidget);
      await open(
        t,
        settings: BairogCalculatorSettings(
          agrisEnabled: true,
          bookOfMargahanCompleted: complete,
        ),
      );
      expect(find.text(previous), findsNothing);
      final current = t
          .widgetList<Text>(find.byType(Text))
          .map((w) => w.data)
          .toSet();
      await t.tap(find.text('Choose another spot'));
      await t.pumpAndSettle();
      final next = t.widget<Text>(rate).data!;
      expect(next, isNot(previous));
      expect(current, contains(next));
      previous = next;
    }
  });

  testWidgets('tool recovery keeps query and only appears for a real match', (
    t,
  ) async {
    await open(t, tool: 'mining', scale: 1.4);
    await search(t, 'No such item');
    expect(by('search-all-tools'), findsNothing);
    await search(t, 'Snake Meat');
    expect(find.text('All tools · 4 spots'), findsOneWidget);
    await t.tap(by('search-all-tools'));
    await t.pumpAndSettle();
    expect(
      t.widget<TextField>(by('spot-search')).controller!.text,
      'Snake Meat',
    );
    expect(by('search-all-tools'), findsNothing);
    expect(by('spot-card-gorgo-cobras'), findsOneWidget);
    expect(by('gather-match-gorgo-cobras'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
