import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

// DPAPI binds the refresh token to the current Windows user. It never goes to
// the web page, its browser profile, the journal, or a command line.
final class _Blob extends Struct {
  @Uint32()
  external int size;
  external Pointer<Uint8> data;
}

typedef _CryptNative =
    Int32 Function(
      Pointer<_Blob>,
      Pointer<Void>,
      Pointer<Void>,
      Pointer<Void>,
      Pointer<Void>,
      Uint32,
      Pointer<_Blob>,
    );
typedef _Crypt =
    int Function(
      Pointer<_Blob>,
      Pointer<Void>,
      Pointer<Void>,
      Pointer<Void>,
      Pointer<Void>,
      int,
      Pointer<_Blob>,
    );

Uint8List _crypt(Uint8List bytes, {required bool protect}) {
  final library = DynamicLibrary.open('crypt32.dll');
  final function = library.lookupFunction<_CryptNative, _Crypt>(
    protect ? 'CryptProtectData' : 'CryptUnprotectData',
  );
  final release = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>)
      >('LocalFree');
  return using((arena) {
    final input = arena<_Blob>();
    input.ref.size = bytes.length;
    input.ref.data = arena<Uint8>(bytes.length);
    final raw = input.ref.data.asTypedList(bytes.length)..setAll(0, bytes);
    final output = arena<_Blob>();
    try {
      if (function(input, nullptr, nullptr, nullptr, nullptr, 1, output) == 0) {
        throw const FileSystemException('Cannot open calendar storage');
      }
      final data = output.ref.data.asTypedList(output.ref.size);
      try {
        return Uint8List.fromList(data);
      } finally {
        data.fillRange(0, data.length, 0);
        release(output.ref.data.cast());
      }
    } finally {
      raw.fillRange(0, raw.length, 0);
    }
  });
}

class FishCalendarStore {
  FishCalendarStore(Directory directory)
    : _file = File('${directory.path}/fish-enjoyers.dat');
  final File _file;

  Future<Map<String, dynamic>> read() async {
    if (!await _file.exists()) return {};
    final plain = _crypt(await _file.readAsBytes(), protect: false);
    return jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
  }

  Future<void> write(Map<String, dynamic> value) async {
    final encrypted = _crypt(utf8.encode(jsonEncode(value)), protect: true);
    await _file.parent.create(recursive: true);
    final pending = File('${_file.path}.tmp');
    await pending.writeAsBytes(encrypted, flush: true);
    await pending.rename(_file.path);
  }
}
