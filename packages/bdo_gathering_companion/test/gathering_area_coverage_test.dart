import 'package:bdo_gathering_companion/domain/models.dart';
import 'package:bdo_gathering_companion/src/ui/field_guide.dart';
import 'package:bdo_gathering_companion/src/ui/theme.dart';
import 'package:bdo_gathering_companion/src/widgets/spot_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Catalog catalog;

  setUpAll(() async {
    catalog = await Catalog.load();
  });

  Spot guide(String id) => catalog.spots.singleWhere((s) => s.id == id);
  Set<String> loot(String id, String method) =>
      catalog.lootForSpot(guide(id), method).map((i) => i.id).toSet();

  test('mining, hunting and sniper hunting keep distinct crab guides', () {
    for (final (id, method) in const [
      ('stillcoral-rusalka-mining', 'mining'),
      ('edania-coral-crab-hunting', 'hunting'),
      ('edania-sensitive-coral-crab', 'sniper'),
    ]) {
      expect(guide(id).methodIds, [method]);
      expect(loot(id, method), contains('821255'));
    }
    expect(guide('edania-sensitive-coral-crab').mapped, isFalse);
    expect(
      loot('edania-sensitive-coral-crab', 'sniper'),
      containsAll([
        '821255',
        '25227',
        '6501',
        '4201',
        '767257',
        '5000',
        '4998',
        '721003',
        '6185',
        '9799',
      ]),
    );
  });

  test('tools and conditional rewards stay with their own sources', () {
    const elephant = 'valencia-female-elephant';
    expect(loot(elephant, 'tanning'), contains('6026'));
    expect(loot(elephant, 'tanning'), isNot(contains('44236')));
    expect(loot(elephant, 'hunting'), contains('44236'));
    expect(loot(elephant, 'hunting'), isNot(contains('6026')));
    expect(loot('edania-caphras-snake', 'fluid'), contains('6222'));
    expect(loot('edania-enslar-sheep', 'butcher'), contains('7902'));
    expect(loot('donghae-truffle-caves', 'hoe'), containsAll(['5420', '5406']));
    expect(loot('donghae-truffle-caves', 'mining'), contains('4203'));
    expect(loot('donghae-truffle-caves', 'mining'), isNot(contains('5420')));
    final khalk = guide('terminus-khalk-gargoyle');
    expect(
      khalk.materials
          .where((m) => m['conditionalNote'] == 'Despair-Consumed Khalk only.')
          .map((m) => m['itemId'])
          .toSet(),
      {821472, 3042, 9736, 9735},
    );
    expect(guide('ocean-blue-whale').mapped, isFalse);
    expect(guide('lakiaro-roots').mapped, isFalse);
  });

  test('guide landmarks use the named node, never an estimated spawn', () {
    for (final spot in catalog.spots.where(
      (s) => s.mapPrecision == 'landmark',
    )) {
      final node = catalog.mapNodes.singleWhere(
        (node) => node.name == spot.nodeName,
      );
      expect(spot.x, node.x);
      expect(spot.z, node.z);
      expect(spot.mapNote, isNotEmpty);
    }
  });

  test(
    'Navarn tanning links Ferrica evidence and a distinct Ferrina video',
    () {
      final spot = guide('navarn-steppe-ferrica');
      expect(spot.nodeName, 'Navarn Steppe');
      expect(spot.mapPrecision, 'landmark');
      expect(spot.methodIds, ['tanning']);
      expect(loot(spot.id, 'tanning'), containsAll(['6025', '6157', '40754']));
      expect(loot(spot.id, 'butcher'), isEmpty);
      expect(catalog.guidesForLoot('Soft Ferri Feather').single.spot, spot);
      expect(spot.media.single.author, 'bunnygirl');
      expect(spot.media.single.title, contains('Ferrina'));
      expect(spot.directions.join(' '), contains('two Ferrica sessions'));
      expect(spot.media.single.url, endsWith('MbaXRRuvan4'));
    },
  );

  test(
    'the Grána dairy guide points to the city and gives farm directions',
    () {
      final spot = guide('dairy-cow-1623');
      final city = catalog.mapNodes.singleWhere((node) => node.id == '1623');
      expect(spot.nodeName, city.name);
      expect(spot.mapPrecision, 'landmark');
      expect(spot.summary, contains('west of Grána'));
    },
  );

  for (final id in [
    'navarn-steppe-ferrica',
    'edania-basalt-magnetite-bunnygirl-guide',
    'edania-sensitive-coral-crab',
    'donghae-truffle-caves',
    'terminus-khalk-gargoyle',
  ]) {
    testWidgets('directions open for $id', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1160, 780);
      addTearDown(tester.view.reset);
      final spot = guide(id);
      await tester.pumpWidget(
        MaterialApp(
          theme: companionTheme(),
          home: Scaffold(
            body: TickerMode(
              enabled: false,
              child: FieldGuide(
                catalog: catalog,
                initialSpot: spot,
                onUse: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SpotMap), spot.mapped ? findsOneWidget : findsNothing);
      expect(find.text(spot.summary), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('guide-directions')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          spot.guideLinks.firstWhere(
                (link) => link['type'] != 'video' || spot.media.isEmpty,
              )['label']
              as String,
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
