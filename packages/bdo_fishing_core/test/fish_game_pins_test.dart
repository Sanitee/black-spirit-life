import 'dart:convert';
import 'dart:io';

import 'package:bdo_fishing_core/src/runtime/fish_game_pin_bridge.dart';
import 'package:bdo_fishing_core/src/runtime/fish_game_pins.dart';
import 'package:flutter_test/flutter_test.dart';

const original = '''<?xml version="1.0" encoding="UTF-8"?>
<Settings>
  <!-- <WorldmapBookMark><BookMark BookMarkName="decoy"/></WorldmapBookMark> -->
  <OtherSetting value="keep &amp; exactly" />
  <WorldmapBookMark>
    <BookMark BookMarkName="Old town" PosX="1" PosY="2" PosZ="3" Other="keep" />
    <BookMark PosZ='6' BookMarkName='Old coast' PosY='5' PosX='4' />
  </WorldmapBookMark>
  <Unrelated>keep whitespace</Unrelated>
</Settings>
''';
const catalog =
    '{"schemaVersion":1,"maskRevision":"test","points":{"123":{"rgb":123,"shortName":"Arsha D3","pixelX":100.5,"pixelY":200.5,"x":1200.25,"z":3400.5,"clearancePixels":6}}}';

void main() {
  test(
    'bundled pin names fit, stay distinct and retain every depth suffix',
    () async {
      final data =
          jsonDecode(
                await File(
                  'assets/fish_companion/static/game-pin-points.json',
                ).readAsString(),
              )
              as Map;
      final points = (data['points'] as Map).values.cast<Map>();
      expect(points, hasLength(208));
      expect(
        points.map((p) => (p['shortName'] as String).toLowerCase()).toSet(),
        hasLength(208),
      );
      for (final p in points) {
        final name = p['shortName'] as String;
        expect(
          name.length,
          inInclusiveRange(1, 10),
          reason: p['name'] as String,
        );
        final depth = RegExp(r'Depth (\d+)$').firstMatch(p['name'] as String);
        if (depth != null) expect(name, endsWith('D${depth[1]}'));
      }
      expect(
        points.firstWhere((p) => p['name'] == 'Margoria Central')['shortName'],
        'Margoria C',
      );
    },
  );
  late Directory temp;
  late File settings;
  late FishGamePins pins;
  late File preference;
  bool running = false;
  Future<Map<String, dynamic>> list([String? account]) => pins.handle({
    'action': 'list',
    'rgb': 123,
    'maskRevision': 'test',
    'accountId': ?account,
  });
  Map<String, dynamic> saveRequest(
    Map<String, dynamic> listed, {
    String name = 'Arsha D3',
  }) => {
    'action': 'save',
    'rgb': 123,
    'maskRevision': 'test',
    'accountId': listed['accountId'],
    'revision': listed['revision'],
    'slotId': 1,
    'name': name,
  };
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('bsl-game-pin-test-');
    settings = File(
      '${temp.path}/Black Desert/UserCache/12345/gamevariable.xml',
    );
    await settings.parent.create(recursive: true);
    await settings.writeAsString(original);
    running = false;
    preference = File('${temp.path}/app/game-pin-account.json');
    pins = FishGamePins(
      documents: () async => temp,
      loadCatalog: () async => catalog,
      gameIsRunning: () async => running,
      preferenceFile: () async => preference,
    );
  });
  tearDown(() async => temp.delete(recursive: true));

  test(
    'only the chosen bookmark changes; other settings and pins stay byte-identical',
    () async {
      final listed = await list();
      expect(listed['slots'], [
        {'id': 0, 'name': 'Old town'},
        {'id': 1, 'name': 'Old coast'},
      ]);
      final result = await pins.handle(saveRequest(listed));
      expect(result['canRestore'], true);
      final updated = await settings.readAsString();
      expect(
        updated,
        original.replaceFirst(
          "<BookMark PosZ='6' BookMarkName='Old coast' PosY='5' PosX='4' />",
          "<BookMark PosZ='3400.5' BookMarkName='Arsha D3' PosY='0' PosX='1200.25' />",
        ),
      );
      final backups = await Directory(
        '${settings.parent.path}/.bsl-pin-backups',
      ).list().where((f) => f.path.endsWith('.xml')).toList();
      expect(backups, hasLength(1));
      expect(await File(backups.single.path).readAsString(), original);
      expect((await list())['canRestore'], true);
      final restored = await pins.handle({
        'action': 'restore',
        'accountId': '12345',
        'revision': result['revision'],
      });
      expect(restored['canRestore'], false);
      expect(await settings.readAsString(), original);
    },
  );
  test(
    'open game allows reading; writes still need the selected apply mode',
    () async {
      running = true;
      expect((await list())['slots'], hasLength(2));
      expect(await settings.readAsString(), original);
      running = false;
      final listed = await list();
      running = true;
      await expectLater(
        pins.handle(saveRequest(listed)),
        throwsA(isA<FishGamePinException>()),
      );
      expect(await settings.readAsString(), original);
      expect(
        await Directory('${settings.parent.path}/.bsl-pin-backups').exists(),
        false,
      );
    },
  );
  test(
    'explicit character-selection mode saves and restores while BDO is open',
    () async {
      running = true;
      final listed = await list();
      final result = await pins.handle({
        ...saveRequest(listed),
        'applyMode': 'character-selection',
      });
      expect(result['canRestore'], true);
      expect(
        await settings.readAsString(),
        contains("BookMarkName='Arsha D3'"),
      );
      expect(
        await settings.readAsString(),
        contains('<OtherSetting value="keep &amp; exactly" />'),
      );
      await expectLater(
        pins.handle({
          'action': 'restore',
          'accountId': '12345',
          'revision': result['revision'],
        }),
        throwsA(
          isA<FishGamePinException>().having(
            (e) => e.code,
            'code',
            'game-open',
          ),
        ),
      );
      await pins.handle({
        'action': 'restore',
        'accountId': '12345',
        'revision': result['revision'],
        'applyMode': 'character-selection',
      });
      expect(await settings.readAsString(), original);
    },
  );
  test(
    'running-game apply mode retains stale-file checks and rejects unknown modes',
    () async {
      running = true;
      final listed = await list();
      for (final mode in [true, 1, '', 'game-open', 'anything']) {
        await expectLater(
          pins.handle({...saveRequest(listed), 'applyMode': mode}),
          throwsA(
            isA<FishGamePinException>().having(
              (e) => e.code,
              'code',
              'request',
            ),
          ),
        );
      }
      await settings.writeAsString(
        original.replaceFirst('keep whitespace', 'game changed it'),
      );
      await expectLater(
        pins.handle({
          ...saveRequest(listed),
          'applyMode': 'character-selection',
        }),
        throwsA(
          isA<FishGamePinException>().having((e) => e.code, 'code', 'stale'),
        ),
      );
      expect(await settings.readAsString(), contains('game changed it'));
      expect(
        await Directory('${settings.parent.path}/.bsl-pin-backups').exists(),
        false,
      );
    },
  );
  test(
    'stale settings and changed post-save settings are never overwritten',
    () async {
      final listed = await list();
      await settings.writeAsString(
        original.replaceFirst('keep whitespace', 'external change'),
      );
      await expectLater(
        pins.handle(saveRequest(listed)),
        throwsA(
          isA<FishGamePinException>().having((e) => e.code, 'code', 'stale'),
        ),
      );
      final current = await list(),
          saved = await pins.handle(saveRequest(current));
      await settings.writeAsString(
        (await settings.readAsString()).replaceFirst(
          'external change',
          'later change',
        ),
      );
      await expectLater(
        pins.handle({
          'action': 'restore',
          'accountId': '12345',
          'revision': saved['revision'],
        }),
        throwsA(isA<FishGamePinException>()),
      );
      expect(await settings.readAsString(), contains('later change'));
      expect((await list())['canRestore'], false);
    },
  );
  test(
    'invalid names, duplicate names, slot/path injection and changed map are rejected',
    () async {
      final listed = await list();
      for (final name in [
        '',
        '12345678901',
        '  name',
        'Old town',
        'line\nbreak',
      ]) {
        await expectLater(
          pins.handle(saveRequest(listed, name: name)),
          throwsA(isA<FishGamePinException>()),
        );
      }
      for (final replacement in [
        {'slotId': -1},
        {'slotId': 2},
        {'accountId': '../other'},
        {'rgb': 999},
        {'maskRevision': 'changed'},
      ]) {
        await expectLater(
          pins.handle({...saveRequest(listed), ...replacement}),
          throwsA(isA<FishGamePinException>()),
        );
      }
      expect(await settings.readAsString(), original);
    },
  );
  test(
    'empty and unrelated account folders are skipped when one saved pin list exists',
    () async {
      final other = File(
        '${temp.path}/Black Desert/UserCache/67890/GameVariables.xml',
      );
      await other.parent.create();
      await other.writeAsString('<Settings><WorldmapBookMark/></Settings>');
      final accounts = await list();
      expect(accounts['accountId'], '12345');
      await expectLater(list('67890'), throwsA(isA<FishGamePinException>()));
      expect((await list('12345'))['slots'], hasLength(2));
      await other.writeAsString('<Settings><UIOnly value="keep"/></Settings>');
      await Directory('${other.parent.parent.path}/44444').create();
      expect((await list())['accountId'], '12345');
    },
  );
  test(
    'Other pins appears only for another usable list, including after restart and edits',
    () async {
      await Directory('${temp.path}/Black Desert/UserCache/67890').create();
      expect((await list())['canChooseOther'], false);
      expect((await list())['canChooseOther'], false);
      final other = File(
        '${temp.path}/Black Desert/UserCache/67890/gamevariable.xml',
      );
      await other.writeAsString('<Settings><WorldmapBookMark/></Settings>');
      expect((await list())['canChooseOther'], false);
      await other.writeAsString(original);
      expect((await list())['canChooseOther'], true);
      expect((await list())['canChooseOther'], true);
      await other.writeAsString('<Settings><WorldmapBookMark/></Settings>');
      expect((await list())['canChooseOther'], false);
      await other.writeAsString('<bad>');
      expect((await list())['canChooseOther'], false);
      pins = FishGamePins(
        documents: () async => temp,
        loadCatalog: () async => catalog,
        gameIsRunning: () async => running,
        preferenceFile: () async => preference,
      );
      expect((await list())['canChooseOther'], false);
      await other.writeAsString(original.replaceAll('Old town', 'Velia'));
      expect((await list())['canChooseOther'], true);
      expect(await settings.readAsString(), original);
    },
  );
  test(
    'multiple usable lists show real names and remember the chosen list across restart',
    () async {
      final other = File(
        '${temp.path}/Black Desert/UserCache/67890/GameVariables.xml',
      );
      await other.parent.create();
      await other.writeAsString(
        original
            .replaceAll('Old town', 'Velia')
            .replaceAll('Old coast', 'Bukpo'),
      );
      final found = await list();
      expect(found['accountId'], null);
      final rows = (found['accounts'] as List).cast<Map<String, dynamic>>();
      expect(rows.map((row) => row['names']), [
        ['Old town', 'Old coast'],
        ['Velia', 'Bukpo'],
      ]);
      expect(jsonEncode(found), isNot(contains('Account ')));
      expect((await list('67890'))['accountId'], '67890');
      expect(await settings.readAsString(), original);
      pins = FishGamePins(
        documents: () async => temp,
        loadCatalog: () async => catalog,
        gameIsRunning: () async => running,
        preferenceFile: () async => preference,
      );
      expect((await list())['accountId'], '67890');
      final choices = await pins.handle({
        'action': 'list',
        'rgb': 123,
        'maskRevision': 'test',
        'chooseAccount': true,
      });
      expect(choices['accounts'], hasLength(2));
      expect((await list('12345'))['accountId'], '12345');
      expect((await list())['accountId'], '12345');
    },
  );
  test(
    'lost or corrupt preference never selects an unknown replacement automatically',
    () async {
      await preference.parent.create();
      await preference.writeAsString('{broken');
      expect((await list())['accountId'], '12345');
      await preference.writeAsString('{"version":1,"accountId":"99999"}');
      final lost = await list();
      expect(lost['accountId'], null);
      expect(lost['accounts'], hasLength(1));
      await preference.delete();
      final bad = File(
        '${temp.path}/Black Desert/UserCache/67890/GameVariables.xml',
      );
      await bad.parent.create();
      await bad.writeAsString('<bad>');
      final unknown = await list();
      expect(unknown['accountId'], null);
      expect(unknown['unreadableCount'], 1);
      await expectLater(
        pins.handle({
          'action': 'list',
          'rgb': 123,
          'maskRevision': 'test',
          'chooseAccount': 'yes',
        }),
        throwsA(isA<FishGamePinException>()),
      );
    },
  );
  test(
    'XML escaping and original UTF-8 BOM/UTF-16 encoding are preserved',
    () async {
      await settings.writeAsBytes([239, 187, 191, ...utf8.encode(original)]);
      final listed = await list();
      await pins.handle(saveRequest(listed, name: 'A&<>"'));
      final bytes = await settings.readAsBytes();
      expect(bytes.take(3), [239, 187, 191]);
      expect(utf8.decode(bytes.sublist(3)), contains('A&amp;&lt;&gt;&quot;'));
      final utf16 = original.replaceFirst('UTF-8', 'UTF-16'),
          encoded = <int>[255, 254];
      for (final unit in utf16.codeUnits) {
        encoded.addAll([unit & 255, unit >> 8]);
      }
      await settings.writeAsBytes(encoded);
      final second = await list();
      final saved = await pins.handle(saveRequest(second, name: 'Étoile 🐟'));
      final savedSlot = ((await list())['slots'] as List)[1] as Map;
      expect(savedSlot['name'], 'Étoile 🐟');
      final after = await settings.readAsBytes();
      expect(after.take(2), [255, 254]);
      await pins.handle({
        'action': 'restore',
        'accountId': '12345',
        'revision': saved['revision'],
      });
      expect(await settings.readAsBytes(), encoded);
    },
  );
  test(
    'BDO sibling fragments list, save and undo without rewriting other sections',
    () async {
      final fragments = '''<Character value="keep &amp; exactly" />
<!-- <WorldmapBookMark><BookMark BookMarkName="decoy"/></WorldmapBookMark> -->
<Other><![CDATA[<WorldmapBookMark><BookMark/></WorldmapBookMark>]]></Other>
<?ignored <WorldmapBookMark/> ?>
<WorldmapBookMark>
<BookMark BookMarkName="Coast" PosX="1" PosY="2" PosZ="3" />
<BookMark BookMarkName="Island" PosX="4" PosY="5" PosZ="6" />
</WorldmapBookMark>
<Unrelated>keep whitespace</Unrelated>
''';
      await settings.writeAsString(fragments);
      final listed = await list();
      expect(listed['slots'], [
        {'id': 0, 'name': 'Coast'},
        {'id': 1, 'name': 'Island'},
      ]);
      final saved = await pins.handle(saveRequest(listed));
      expect(
        await settings.readAsString(),
        fragments.replaceFirst(
          '<BookMark BookMarkName="Island" PosX="4" PosY="5" PosZ="6" />',
          '<BookMark BookMarkName="Arsha D3" PosX="1200.25" PosY="0" PosZ="3400.5" />',
        ),
      );
      await pins.handle({
        'action': 'restore',
        'accountId': listed['accountId'],
        'revision': saved['revision'],
      });
      expect(await settings.readAsBytes(), utf8.encode(fragments));
    },
  );
  test(
    'malformed XML, duplicate sections and DTDs fail without changing settings',
    () async {
      for (final xml in [
        '<bad>',
        '<Other/><WorldmapBookMark><BookMark/></WorldmapBookMark><Other/>',
        '<Other/><WorldmapBookMark><WorldmapBookMark/></WorldmapBookMark>',
        '<Other/><WorldmapBookMark/><WorldmapBookMark/>',
        '<Other/><WorldmapBookMark>',
        '<Other/></WorldmapBookMark>',
        '<Other/><WorldmapBookMark><BookMark BookMarkName="X" PosX="NaN" PosY="0" PosZ="0"/></WorldmapBookMark>',
        original.replaceFirst(
          '<OtherSetting',
          '<WorldmapBookMark/><OtherSetting',
        ),
        '<!DOCTYPE Settings [<!ENTITY a SYSTEM "file:///secret">]><Settings><WorldmapBookMark/></Settings>',
      ]) {
        await settings.writeAsString(xml);
        await expectLater(list(), throwsA(isA<FishGamePinException>()));
        expect(await settings.readAsString(), xml);
      }
    },
  );
  test(
    'bridge accepts only narrow pin operations and never returns filesystem paths',
    () async {
      final bridge = FishGamePinBridge(pins);
      expect(await bridge.handle('other'), null);
      expect(await bridge.handle('${fishGamePinMessagePrefix}bad'), null);
      final rejected = await bridge.handle(
        '$fishGamePinMessagePrefix${jsonEncode({'requestId': 'test-1', 'action': 'list', 'path': settings.path})}',
      );
      expect(rejected!['ok'], false);
      final response = await bridge.handle(
        '$fishGamePinMessagePrefix${jsonEncode({'requestId': 'test-2', 'action': 'list', 'rgb': 123, 'maskRevision': 'test'})}',
      );
      expect(response!['ok'], true);
      expect(jsonEncode(response), isNot(contains(temp.path)));
      running = true;
      final listed = await list();
      final applied = await bridge.handle(
        '$fishGamePinMessagePrefix${jsonEncode({...saveRequest(listed), 'requestId': 'test-3', 'applyMode': 'character-selection'})}',
      );
      expect(applied!['ok'], true);
      expect(
        await settings.readAsString(),
        contains("BookMarkName='Arsha D3'"),
      );
    },
  );
}
