import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Decode the bytes and construct the indexes in the same isolate. This also
/// avoids retaining a second, decoded JSON string alongside the dataset.
Future<T> loadBundledJson<T>(
  String asset,
  T Function(Object?) build, {
  AssetBundle? bundle,
}) async {
  if (bundle != null) {
    // An injected bundle may implement its own loadString.
    return build(jsonDecode(await bundle.loadString(asset)));
  }
  // These packaged reference tables are read-only. Share the parsed result
  // across consumers, including concurrent opens. The bundle evicts errors
  // and a normal asset eviction discards the indexes along with the bytes.
  return rootBundle.loadStructuredBinaryData<T>(
    asset,
    (bytes) => compute(_parse<T>, (
      Uint8List.sublistView(bytes),
      build,
    ), debugLabel: asset),
  );
}

T _parse<T>((Uint8List, T Function(Object?)) input) =>
    input.$2(utf8.decoder.fuse(json.decoder).convert(input.$1));
