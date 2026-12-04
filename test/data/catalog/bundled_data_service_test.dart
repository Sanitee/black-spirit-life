import 'dart:convert';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_data_service.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'byte asset pipeline preserves the complete catalog, including a nonzero byte-data offset',
    () async {
      final bytes = await File('assets/data/app-data.json').readAsBytes();
      final legacy = const BundledCatalogParser().parse(utf8.decode(bytes));
      final wrapped = Uint8List(bytes.length + 14)
        ..setRange(7, bytes.length + 7, bytes);
      final bundle = _BytesOnlyBundle(
        ByteData.view(wrapped.buffer, 7, bytes.length),
      );
      final actual = await BundledDataService(bundle: bundle).load();
      expect(bundle.loads, ['assets/data/app-data.json']);
      expect(_project(actual), _project(legacy));
      final corrupt = Uint8List.fromList(bytes)..[0] ^= 1;
      await expectLater(
        BundledDataService(
          bundle: _BytesOnlyBundle(ByteData.sublistView(corrupt)),
        ).load(),
        throwsA(isA<CatalogFormatException>()),
      );
      expect(
        () => const BundledCatalogParser().parseBytes(Uint8List(1)),
        throwsA(isA<CatalogFormatException>()),
      );
    },
  );
}

class _BytesOnlyBundle extends CachingAssetBundle {
  _BytesOnlyBundle(this.bytes);
  final ByteData bytes;
  final loads = <String>[];
  @override
  Future<ByteData> load(String key) async {
    loads.add(key);
    return bytes;
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) =>
      throw StateError(
        'The startup path must not decode the same asset in a separate worker.',
      );
}

Object _project(CatalogSnapshot catalog) => {
  'sha': catalog.sourceSha256,
  'bytes': catalog.sourceByteCount,
  'modes': [
    for (final mode in [catalog.alchemy, catalog.cooking, catalog.processing])
      {
        'mode': mode.mode.name,
        'icons': mode.iconDataUris,
        'defaults': mode.defaults,
        'metadata': mode.metadata,
        'aliases': mode.searchAliases,
        'items': {
          for (final entry in mode.items.entries)
            entry.key: {
              'name': entry.value.name,
              'type': entry.value.type,
              'baseOutput': entry.value.baseOutput,
              'group': entry.value.group,
              'method': entry.value.method,
              'ingredients': entry.value.ingredients.map(_ingredient).toList(),
              'marketId': entry.value.marketId,
              'sourceNote': entry.value.sourceNote,
              'vendor': entry.value.vendor,
              'location': entry.value.location,
              'npcPrice': entry.value.npcPrice,
              'qualityBase': entry.value.qualityBase,
              'qualityGrade': entry.value.qualityGrade,
              'min': entry.value.outputMinimum,
              'max': entry.value.outputMaximum,
              'role': entry.value.role.name,
              'defaultVariant': entry.value.defaultVariantId,
              'variants': [
                for (final v in entry.value.variants)
                  {
                    'id': v.id,
                    'label': v.label,
                    'routeId': v.routeId,
                    'batch': v.batchMultiplier,
                    'type': v.type,
                    'output': v.baseOutput,
                    'method': v.method,
                    'min': v.outputMinimum,
                    'max': v.outputMaximum,
                    'ingredients': v.ingredients.map(_ingredient).toList(),
                  },
              ],
            },
        },
      },
  ],
  'supporting': catalog.supportingData,
  'collisions': [
    for (final c in catalog.collisions)
      {'path': c.jsonPath, 'names': c.spellings, 'equal': c.valuesEqual},
  ],
};

Object _ingredient(Ingredient value) => {
  'name': value.name,
  'quantity': value.quantity,
  'options': value.options,
  'substituteGroup': value.substituteGroup,
  'ratios': value.substituteRatios,
};
