import 'dart:convert';

import 'package:flutter/services.dart';

import '../model/resource_map_data.dart';
import 'bundled_json.dart';

class BdoResourceMapLoader {
  const BdoResourceMapLoader._();

  static const bundledAsset =
      'packages/bdo_map_core/assets/data/resource_map.json';

  static Future<BdoResourceMapDataset> loadBundled({AssetBundle? bundle}) =>
      loadBundledJson(bundledAsset, _fromJson, bundle: bundle);

  static BdoResourceMapDataset parse(String jsonText) =>
      _fromJson(jsonDecode(jsonText));

  static BdoResourceMapDataset _fromJson(Object? decoded) {
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('Resource-map root must be a JSON object.');
    }
    final dataset = BdoResourceMapDataset.fromJson(decoded);
    if (dataset.manifest.schemaVersion != 1) {
      throw FormatException(
        'Unsupported resource-map schema '
        '${dataset.manifest.schemaVersion}; expected 1.',
      );
    }
    return dataset;
  }
}
