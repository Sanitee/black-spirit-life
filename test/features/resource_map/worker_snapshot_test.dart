import 'dart:io';
import 'dart:typed_data';

import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Worker previews can read but cannot change the Resource Map cache',
    () async {
      final root = await Directory.systemTemp.createTemp('site-preview-');
      addTearDown(() => root.delete(recursive: true));
      final owner = BdoMapDiskCache(
        rootDirectory: root,
        sourceNamespace: 'map',
      );
      final preview = BdoMapDiskCache(
        rootDirectory: root,
        sourceNamespace: 'map',
        readOnly: true,
        maximumBytes: 1,
      );
      const tile = BdoTileCoordinate(zoom: 6, x: -21, y: -25);
      const missing = BdoTileCoordinate(zoom: 6, x: -21, y: -26);
      expect(await preview.byteSize(), 0);
      expect(await owner.directory.exists(), isFalse);
      final bytes = Uint8List.fromList([1, 2, 3]);
      await owner.write(tile, bytes, extension: 'webp');
      expect(await preview.read(tile, extension: 'webp'), bytes);
      expect(await preview.byteSize(), bytes.length);
      await preview.write(missing, Uint8List.fromList([1]), extension: 'webp');
      await preview.prune();
      await preview.remove(tile, extension: 'webp');
      expect(await preview.clear(), 0);
      expect(await owner.read(tile, extension: 'webp'), bytes);
      expect(await owner.read(missing, extension: 'webp'), isNull);
    },
  );
}
