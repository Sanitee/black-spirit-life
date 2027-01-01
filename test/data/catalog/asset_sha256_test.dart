import 'dart:typed_data';

import 'package:bdo_fishing_core/asset_sha256.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'catalog and streamed file hashes match SHA-256 at chunk boundaries',
    () async {
      final bytes = Uint8List.fromList(
        List.generate(200000, (i) => (i * 197 + i ~/ 97) & 255),
      );
      for (final n in [0, 1, 55, 56, 64, 65535, 65536, 65537, 196619]) {
        final view = Uint8List.sublistView(bytes, 19, 19 + n);
        final expected = sha256.convert(view);
        expect(assetSha256(view), expected, reason: 'length $n');
        expect(
          await streamedAssetSha256((add) async {
            add(const []);
            add(Uint8List.sublistView(view, 0, n ~/ 3));
            await Future<void>.value();
            add(Uint8List.sublistView(view, n ~/ 3));
          }),
          expected,
          reason: 'stream length $n',
        );
      }
      final original = assetSha256(bytes);
      bytes[65536] ^= 1;
      expect(assetSha256(bytes), isNot(original));
    },
  );

  test('cancellation and file errors propagate without rereading', () async {
    final cancelled = StateError('cancelled');
    var attempts = 0;
    await expectLater(
      streamedAssetSha256((add) async {
        attempts++;
        add([1, 2]);
        throw cancelled;
      }),
      throwsA(same(cancelled)),
    );
    expect(attempts, 1);
    expect(
      await streamedAssetSha256((add) async => add([1, 2, 3])),
      sha256.convert([1, 2, 3]),
    );
  });
}
