import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../domain/models/catalog_models.dart';
import 'bundled_catalog_parser.dart';

class BundledDataService {
  BundledDataService({AssetBundle? bundle}) : bundle = bundle ?? rootBundle;

  final AssetBundle bundle;

  Future<CatalogSnapshot> load() async {
    final source = await bundle.load('assets/data/app-data.json');
    return compute(
      _parseProductionCatalog,
      source.buffer.asUint8List(source.offsetInBytes, source.lengthInBytes),
    );
  }
}

CatalogSnapshot _parseProductionCatalog(Uint8List source) =>
    const BundledCatalogParser().parseBytes(source);
