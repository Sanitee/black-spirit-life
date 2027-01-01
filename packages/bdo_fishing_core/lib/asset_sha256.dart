import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';

/// Same SHA-256 for the Planner catalog and the packaged Fishing files.
/// The Windows provider owns the hash state. No input pointer escapes a call.
Digest assetSha256(List<int> bytes) {
  final hash = _WindowsHash.open();
  if (hash == null) return sha256.convert(bytes);
  try {
    hash.add(bytes);
    return hash.finish();
  } on _ProviderFailure {
    return sha256.convert(bytes);
  } finally {
    hash.dispose();
  }
}

/// [read] opens a new stream on each call and retains control of cancellation.
/// Retry with the portable provider only for a native hashing error, never on
/// a mismatched digest, file error or cancellation.
Future<Digest> streamedAssetSha256(
  Future<void> Function(void Function(List<int>) add) read,
) async {
  final hash = _WindowsHash.open();
  if (hash != null) {
    try {
      await read(hash.add);
      return hash.finish();
    } on _ProviderFailure {
      // Start again from byte zero with the portable implementation below.
    } finally {
      hash.dispose();
    }
  }

  final digestSink = _SingleDigestSink();
  final input = sha256.startChunkedConversion(digestSink);
  try {
    await read(input.add);
  } finally {
    input.close();
  }
  return digestSink.value;
}

final class _ProviderFailure implements Exception {}

typedef _Create =
    Int32 Function(
      Pointer<Void>,
      Pointer<Pointer<Void>>,
      Pointer<Uint8>,
      Uint32,
      Pointer<Uint8>,
      Uint32,
      Uint32,
    );
typedef _BufferCall =
    Int32 Function(Pointer<Void>, Pointer<Uint8>, Uint32, Uint32);
typedef _BufferFunction = int Function(Pointer<Void>, Pointer<Uint8>, int, int);

final class _Cng {
  _Cng(DynamicLibrary dll)
    : create = dll
          .lookupFunction<
            _Create,
            int Function(
              Pointer<Void>,
              Pointer<Pointer<Void>>,
              Pointer<Uint8>,
              int,
              Pointer<Uint8>,
              int,
              int,
            )
          >('BCryptCreateHash'),
      update = dll.lookupFunction<_BufferCall, _BufferFunction>(
        'BCryptHashData',
      ),
      finish = dll.lookupFunction<_BufferCall, _BufferFunction>(
        'BCryptFinishHash',
      ),
      destroy = dll
          .lookupFunction<
            Int32 Function(Pointer<Void>),
            int Function(Pointer<Void>)
          >('BCryptDestroyHash');

  final int Function(
    Pointer<Void>,
    Pointer<Pointer<Void>>,
    Pointer<Uint8>,
    int,
    Pointer<Uint8>,
    int,
    int,
  )
  create;
  final _BufferFunction update;
  final _BufferFunction finish;
  final int Function(Pointer<Void>) destroy;

  static final _Cng? instance = _load();
  static _Cng? _load() {
    if (!Platform.isWindows) return null;
    try {
      return _Cng(DynamicLibrary.open('bcrypt.dll'));
    } on ArgumentError {
      return null;
    }
  }
}

final class _WindowsHash {
  _WindowsHash._(this._api, this._handle, this._buffer);

  final _Cng _api;
  final Pointer<Void> _handle;
  final Pointer<Uint8> _buffer;
  bool _disposed = false;
  static const _chunk = 64 * 1024;
  late final Uint8List _bytes = _buffer.asTypedList(_chunk);

  static _WindowsHash? open() {
    final api = _Cng.instance;
    if (api == null) return null;
    // Windows 10+ bcrypt.h BCRYPT_SHA256_ALG_HANDLE is a predefined handle.
    final algorithm = Pointer<Void>.fromAddress(0x41);
    final slot = calloc<Pointer<Void>>();
    try {
      if (api.create(algorithm, slot, nullptr, 0, nullptr, 0, 0) != 0) {
        return null;
      }
      try {
        return _WindowsHash._(api, slot.value, malloc<Uint8>(_chunk));
      } catch (_) {
        api.destroy(slot.value);
        rethrow;
      }
    } finally {
      calloc.free(slot);
    }
  }

  void add(List<int> input) {
    if (_disposed) throw StateError('The hash is closed.');
    for (var start = 0; start < input.length; start += _chunk) {
      final length = min(_chunk, input.length - start);
      _bytes.setRange(0, length, input, start);
      if (_api.update(_handle, _buffer, length, 0) != 0) {
        throw _ProviderFailure();
      }
    }
  }

  Digest finish() {
    if (_api.finish(_handle, _buffer, 32, 0) != 0) throw _ProviderFailure();
    return Digest(_bytes.sublist(0, 32));
  }

  void dispose() {
    _disposed = true;
    _api.destroy(_handle);
    malloc.free(_buffer);
  }
}

final class _SingleDigestSink implements Sink<Digest> {
  Digest? _value;

  Digest get value {
    final result = _value;
    if (result == null) throw StateError('The file digest was not produced.');
    return result;
  }

  @override
  void add(Digest data) => _value = data;

  @override
  void close() {}
}
