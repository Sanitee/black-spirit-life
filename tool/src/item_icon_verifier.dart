import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bdo_craft_planner_flutter/app/planning/planner_assembly.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/exchange_catalog.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:crypto/crypto.dart';

/// Offline build check. Uses the same item resolver and generated choices as UI.
/// Never substitutes unrelated art or reads personal/custom item data.
class ItemIconVerifier {
  ItemIconVerifier(this.root);

  final String root;
  final issues = <String>[];
  final counts = <String, int>{};
  final _decoded = <String>{};
  final images = <String, ({Uint8List bytes, String context})>{};
  final _assets = <String>{};
  final _uris = <String>{};
  final _assetDeclarations = <String, List<String>>{};

  void _count(String key) => counts[key] = (counts[key] ?? 0) + 1;
  File _file(String relative) => File('$root/$relative');
  dynamic _json(String relative) =>
      jsonDecode(_file(relative).readAsStringSync());

  void verify({bool checkDecodeReceipt = true}) {
    final catalog = const BundledCatalogParser().parse(
      _file('assets/data/app-data.json').readAsStringSync(),
    );
    checkCatalog(catalog);
    final repository = CatalogRepository(catalog);

    final map =
        _json('packages/bdo_map_core/assets/data/resource_map.json') as Map;
    for (final item in (map['resources'] as List).cast<Map>()) {
      checkName(
        repository,
        CraftMode.processing,
        item['name'] as String,
        context: 'Resource Map',
      );
      _count('mapResources');
    }
    final vendors = <String>{
      for (final item in (map['vendorListings'] as List).cast<Map>())
        item['itemName'] as String,
    };
    for (final name in vendors) {
      checkName(repository, CraftMode.cooking, name, context: 'Map vendor');
      _count('mapVendorItems');
    }
    for (final item in exchangeItems.values) {
      checkAsset(item.iconAsset, context: 'Exchange ${item.name}');
      _count('exchangeItems');
    }
    for (final package in [
      '',
      'packages/bdo_gathering_companion/',
      'packages/bdo_map_core/',
      'packages/bdo_fishing_core/',
    ]) {
      for (final file in Directory(
        '$root/${package}lib',
      ).listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart')) continue;
        final source = file.readAsStringSync();
        for (final match in RegExp(
          r'''['"]((?:packages/[^/]+/)?assets/[^'"\r\n$]+\.(?:png|webp|jpe?g|gif|bmp|ico))['"]''',
        ).allMatches(source)) {
          final explicitPackage =
              RegExp(r'''^[^)]*?package:\s*['"]([^'"]+)['"]''')
                  .firstMatch(source.substring(match.end).split('\n\n').first)
                  ?.group(1);
          final asset = match.group(1)!;
          final owner = explicitPackage == null
              ? package
              : 'packages/$explicitPackage/';
          checkAsset(
            asset.startsWith('packages/') ? asset : '$owner$asset',
            context: 'UI artwork',
          );
          _count('uiAssetReferences');
        }
      }
    }

    const gathering = 'packages/bdo_gathering_companion';
    for (final file in Directory(
      '$root/$gathering/assets/data',
    ).listSync().whereType<File>()) {
      if (file.path.endsWith('.json')) {
        _checkAssetReferences(jsonDecode(file.readAsStringSync()), gathering);
      }
    }
    _checkAssetReferences(
      _json('$gathering/assets/icons/item_artwork/provenance.json'),
      gathering,
    );

    const fish = 'packages/bdo_fishing_core/assets/fish_companion';
    final fishData = _json('$fish/data/cache/fish.json') as Map;
    for (final record in (fishData['fish'] as List).cast<Map>()) {
      if (record['is_dried'] == true ||
          (record['catalog_kind'] != null &&
              record['catalog_kind'] != 'fish')) {
        continue;
      }
      checkFishIcon(record, fish);
      _count('fishItems');
    }

    const ocr = 'windows/storage_ocr/BlackSpiritStorageOcr/Assets/RecipeBook';
    final ocrData = _json('$ocr/recipes.json') as Map;
    for (final entry in (ocrData['items'] as Map).entries) {
      final item = entry.value as Map;
      if (item['icon'] == 'icons/item-fallback.svg') {
        // Frozen native recognizer exceptions, not Flutter display artwork.
        const legacy = {'14019', '14020', '14022', '16901', '16902', '56001'};
        final fallback = _file('$ocr/icons/item-fallback.svg');
        if (!legacy.contains(entry.key) ||
            !fallback.existsSync() ||
            sha256.convert(fallback.readAsBytesSync()).toString() !=
                '06a79faf03c9401cd133e619917eda80d2f033052737075a4f618d48baa69809') {
          issues.add(
            'Storage import: unexpected fallback icon for ${item['name']}',
          );
        }
        _count('storageImportLegacyPlaceholders');
      } else {
        checkAsset(
          '$ocr/${item['icon']}',
          context: 'Storage import ${item['name']}',
        );
      }
      _count('storageImportItems');
    }

    // Also decode bundled pictures that are reached via code, not JSON records.
    for (final directory in [
      'assets/app',
      'assets/opportunities/items',
      '$gathering/assets/icons',
      'packages/bdo_map_core/assets/images',
      '$fish/recognizer/reference-icons',
      '$fish/data/cache/icons-original',
      '$fish/data/cache/icons-4x',
      '$fish/static/node-icons',
      'windows/storage_ocr/BlackSpiritStorageOcr/Assets',
    ]) {
      for (final file in Directory(
        '$root/$directory',
      ).listSync(recursive: true).whereType<File>()) {
        if (_raster(file.path)) {
          checkAsset(
            file.path.substring(root.length + 1).replaceAll('\\', '/'),
          );
        }
      }
    }
    counts['uniqueDecodedImages'] = _decoded.length;
    counts['bundledRasterFiles'] = _assets.length;
    if (checkDecodeReceipt) verifyDecodeReceipt();
  }

  /// A receipt is written only by the test that decodes every image with
  /// Flutter's actual image codec. Pure-Dart WebP decoders differ from Flutter.
  /// Any changed/new bytes require that test again before a build can pass.
  String get imageFingerprint => sha256
      .convert(utf8.encode((images.keys.toList()..sort()).join('\n')))
      .toString();

  void verifyDecodeReceipt() {
    final file = _file('docs/item-icon-fingerprint.json');
    if (!file.existsSync()) {
      issues.add(
        'Missing image decode receipt. Run the item icon integrity test.',
      );
      return;
    }
    final receipt = jsonDecode(file.readAsStringSync()) as Map;
    if (receipt['sha256OfSortedImageHashes'] != imageFingerprint ||
        receipt['uniqueImages'] != images.length) {
      issues.add(
        'Item artwork changed. Decode all icons with the item icon integrity test before building.',
      );
    }
  }

  void checkCatalog(CatalogSnapshot catalog) {
    final repository = CatalogRepository(catalog);
    for (final mode in CraftMode.values) {
      final recipes = const PlannerAssembly().assembleRecipes(
        catalog: catalog.forMode(mode),
        state: ModeState(
          target: '',
          bonusTarget: '',
          market: MarketState(),
          appearance: AppearanceSettings.defaultsFor(mode),
        ),
        supportingData: catalog.supportingData,
        mode: mode,
        sharedMetadata: catalog.alchemy.metadata,
        processingRecipes: catalog.processing.items,
      );
      for (final recipe in recipes.values) {
        checkName(repository, mode, recipe.name, context: mode.key);
        _count('assembledItems');
      }
      for (final entry in catalog.forMode(mode).iconDataUris.entries) {
        checkDataUri(entry.value, '${mode.key}: ${entry.key}');
        _count('embeddedIconEntries');
      }
    }
    final artwork = catalog.supportingData['itemIconArtwork'] as Map? ?? {};
    for (final entry in artwork.entries) {
      checkDataUri(entry.value as String, 'Clean artwork: ${entry.key}');
      _count('cleanArtworkEntries');
    }
  }

  void checkName(
    CatalogRepository repository,
    CraftMode mode,
    String name, {
    required String context,
  }) {
    final uri = repository.iconDataUriAcrossModes(
      mode,
      name,
      preferCleanArtwork: true,
    );
    if (uri == null || uri.isEmpty || repository.isEmptyIconArtwork(name)) {
      issues.add('$context: missing item artwork for $name');
    } else {
      checkDataUri(uri, '$context: $name');
    }
  }

  void checkDataUri(String uri, String context) {
    if (!_uris.add(uri)) return;
    try {
      final data = UriData.parse(uri);
      if (!data.mimeType.startsWith('image/')) {
        throw const FormatException('Not an image');
      }
      _decode(data.contentAsBytes(), context);
    } catch (error) {
      issues.add('$context: invalid embedded image ($error)');
    }
  }

  void checkAsset(String relative, {String? context}) {
    final path = relative.replaceAll('\\', '/');
    if (!_assets.add(path)) return;
    if (path.startsWith('/') || path.contains('..') || path.contains(':')) {
      issues.add('Invalid bundled icon path: $path');
      return;
    }
    final file = _file(path);
    if (!file.existsSync()) {
      issues.add('${context ?? 'Asset'}: missing $path');
      return;
    }
    checkAssetDeclaration(path);
    _decode(file.readAsBytesSync(), '${context ?? 'Asset'}: $path');
  }

  void checkAssetDeclaration(String path) {
    String package = '';
    String asset = path;
    if (path.startsWith('packages/')) {
      final parts = path.split('/');
      package = '${parts[0]}/${parts[1]}/';
      asset = parts.skip(2).join('/');
    }
    if (!asset.startsWith('assets/')) return; // Native OCR resources.
    final declarations = _assetDeclarations.putIfAbsent(package, () {
      return RegExp(r'^\s+-\s+(assets/[^\s#]+)\s*$', multiLine: true)
          .allMatches(_file('${package}pubspec.yaml').readAsStringSync())
          .map((match) => match.group(1)!)
          .toList();
    });
    final parent = asset.substring(0, asset.lastIndexOf('/') + 1);
    if (!declarations.any((entry) => entry == asset || entry == parent)) {
      issues.add('Icon is not included in ${package}pubspec.yaml: $asset');
    }
  }

  void checkFishIcon(Map record, String fishRoot) {
    final id = record['item_id'].toString().padLeft(8, '0');
    final original = (record['icon_image'] as String? ?? '/$id.webp')
        .split('/')
        .last;
    // These are the actual offline branches in backend/data.py icon_bytes.
    final candidates = [
      '$fishRoot/data/cache/icons-4x/$id.webp',
      '$fishRoot/data/cache/icons-original/$original',
      '$fishRoot/recognizer/reference-icons/$id.webp',
    ];
    final existing = candidates
        .where((path) => _file(path).existsSync())
        .toList();
    if (existing.isEmpty) {
      issues.add(
        'Fishing: missing offline artwork for ${record['name']} ($id)',
      );
    }
    for (final path in existing) {
      checkAsset(path, context: 'Fishing ${record['name']}');
    }
  }

  void _checkAssetReferences(dynamic node, String package) {
    if (node is Map) {
      for (final child in node.values) {
        _checkAssetReferences(child, package);
      }
    } else if (node is List) {
      for (final child in node) {
        _checkAssetReferences(child, package);
      }
    } else if (node is String && node.startsWith('assets/') && _raster(node)) {
      checkAsset('$package/$node');
      _count('gatheringAssetReferences');
    }
  }

  static bool _raster(String path) => RegExp(
    r'\.(png|webp|jpe?g|gif|bmp|ico)$',
    caseSensitive: false,
  ).hasMatch(path);

  void _decode(Uint8List bytes, String context) {
    final hash = sha256.convert(bytes).toString();
    if (!_decoded.add(hash)) return;
    images[hash] = (bytes: bytes, context: context);
  }
}
