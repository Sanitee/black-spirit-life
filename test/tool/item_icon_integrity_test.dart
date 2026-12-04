import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/src/item_icon_verifier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final catalog = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );

  test(
    'all item references and artwork decode with the actual Flutter codec',
    () async {
      final verifier = ItemIconVerifier(Directory.current.path);
      verifier.verify(checkDecodeReceipt: false);
      expect(verifier.issues, isEmpty);
      for (final item in verifier.images.values) {
        try {
          final codec = await ui.instantiateImageCodec(item.bytes);
          try {
            final frame = await codec.getNextFrame();
            expect(frame.image.width, greaterThan(1), reason: item.context);
            expect(frame.image.height, greaterThan(1), reason: item.context);
            frame.image.dispose();
          } finally {
            codec.dispose();
          }
        } catch (error) {
          fail('${item.context}: $error');
        }
      }
      const update = bool.fromEnvironment('UPDATE_ICON_DECODE_RECEIPT');
      if (update) {
        File('docs/item-icon-fingerprint.json').writeAsStringSync(
          '${const JsonEncoder.withIndent('  ').convert({'version': 1, 'decoder': 'Flutter image codec', 'uniqueImages': verifier.images.length, 'sha256OfSortedImageHashes': verifier.imageFingerprint})}\n',
        );
      }
      verifier.verifyDecodeReceipt();
      expect(verifier.issues, isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test('removing the generated Pepper icon link is rejected', () {
    ModeCatalog withoutPepper(ModeCatalog mode) => ModeCatalog(
      mode: mode.mode,
      items: mode.items,
      defaults: mode.defaults,
      metadata: mode.metadata,
      searchAliases: mode.searchAliases,
      iconDataUris: Map.of(mode.iconDataUris)
        ..removeWhere(
          (key, _) =>
              normalizeMarketName(key) ==
              normalizeMarketName('High-Quality Pepper'),
        ),
    );
    final modified = CatalogSnapshot(
      sourceSha256: catalog.sourceSha256,
      sourceByteCount: catalog.sourceByteCount,
      alchemy: withoutPepper(catalog.alchemy),
      cooking: withoutPepper(catalog.cooking),
      processing: withoutPepper(catalog.processing),
      supportingData: catalog.supportingData,
      collisions: catalog.collisions,
    );
    final verifier = ItemIconVerifier(Directory.current.path);
    verifier.checkCatalog(modified);
    expect(
      verifier.issues.any((issue) => issue.contains('High-Quality Pepper')),
      isTrue,
    );
  });

  test(
    'cross-mode names resolve but unknown names do not get invented art',
    () {
      final repository = CatalogRepository(catalog);
      final verifier = ItemIconVerifier(Directory.current.path);
      verifier.checkName(
        repository,
        CraftMode.alchemy,
        'Aloe Cookie',
        context: 'test',
      );
      expect(verifier.issues, isEmpty);
      verifier.checkName(
        repository,
        CraftMode.cooking,
        'Unlisted imaginary crop',
        context: 'test',
      );
      expect(verifier.issues.single, contains('Unlisted imaginary crop'));
    },
  );

  test(
    'missing asset, invalid data URI and changed bytes fail verification',
    () {
      final fixture = Directory.systemTemp.createTempSync('bsl-icon-fixture-');
      addTearDown(() => fixture.deleteSync(recursive: true));
      Directory('${fixture.path}/docs').createSync();
      File(
        '${fixture.path}/docs/item-icon-fingerprint.json',
      ).writeAsStringSync(
        jsonEncode({
          'uniqueImages': 0,
          'sha256OfSortedImageHashes': ItemIconVerifier(
            fixture.path,
          ).imageFingerprint,
        }),
      );
      final verifier = ItemIconVerifier(fixture.path);
      verifier.checkAsset('missing.webp', context: 'Ingredient');
      expect(verifier.issues.single, contains('missing.webp'));
      verifier.issues.clear();
      verifier.checkDataUri('data:image/png;base64,???', 'broken');
      expect(verifier.issues.single, contains('invalid embedded image'));
      verifier.issues.clear();
      File('${fixture.path}/damaged.webp').writeAsBytesSync([1, 2, 3]);
      verifier.checkAsset('damaged.webp');
      verifier.verifyDecodeReceipt();
      expect(verifier.issues.single, contains('artwork changed'));
    },
  );

  test(
    'Fishing requires an offline image and supports its actual alias cache',
    () {
      final fixture = Directory.systemTemp.createTempSync('bsl-fish-icon-');
      addTearDown(() => fixture.deleteSync(recursive: true));
      final record = {
        'item_id': 8477,
        'name': 'Blue Shark',
        'icon_image': '/images/items/00008307.webp',
      };
      final verifier = ItemIconVerifier(fixture.path);
      verifier.checkFishIcon(record, 'fish');
      expect(verifier.issues.single, contains('Blue Shark'));
      verifier.issues.clear();
      final file = File(
        '${fixture.path}/fish/data/cache/icons-original/00008307.webp',
      );
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(
        File(
          'packages/bdo_fishing_core/assets/fish_companion/data/cache/icons-original/00008307.webp',
        ).readAsBytesSync(),
      );
      verifier.checkFishIcon(record, 'fish');
      expect(verifier.issues, isEmpty);
      expect(verifier.images, hasLength(1));
    },
  );

  test('an existing image omitted from the app bundle is rejected', () {
    final fixture = Directory.systemTemp.createTempSync('bsl-icon-bundle-');
    addTearDown(() => fixture.deleteSync(recursive: true));
    File(
      '${fixture.path}/pubspec.yaml',
    ).writeAsStringSync('flutter:\n  assets:\n    - assets/items/\n');
    final verifier = ItemIconVerifier(fixture.path);
    verifier.checkAssetDeclaration('assets/items/pepper.webp');
    expect(verifier.issues, isEmpty);
    verifier.checkAssetDeclaration('assets/new-items/pepper.webp');
    expect(verifier.issues.single, contains('not included'));
  });

  test(
    'the command exits with an error when verification cannot finish',
    () async {
      final fixture = Directory.systemTemp.createTempSync('bsl-icon-command-');
      addTearDown(() => fixture.deleteSync(recursive: true));
      final flutterRoot = Platform.environment['FLUTTER_ROOT']!;
      final result = await Process.run(
        '$flutterRoot/bin/cache/dart-sdk/bin/dart${Platform.isWindows ? '.exe' : ''}',
        [
          '--packages=.dart_tool/package_config.json',
          'tool/verify_item_icons.dart',
          fixture.path,
        ],
      );
      expect(result.exitCode, 1);
      expect((jsonDecode(result.stdout as String) as Map)['passed'], isFalse);
    },
  );

  test('Windows and resumed release packaging both require the icon guard', () {
    final cmake = File('windows/CMakeLists.txt').readAsStringSync();
    expect(
      cmake,
      contains('add_dependencies(flutter_assemble BlackSpiritItemIcons)'),
    );
    expect(cmake, contains('/tool/verify_item_icons.dart'));
    final release = File(
      'tool/build_stable_release_candidate.ps1',
    ).readAsStringSync();
    expect(
      release,
      contains(
        "Assert-LastExitCode -Operation 'Bundled item icon verification'",
      ),
    );
    expect(
      release.indexOf("'Bundled item icon verification'"),
      lessThan(release.indexOf(r'$identity = Get-Content')),
    );
  });
}
