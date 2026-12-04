import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:xml/xml.dart';

class FishGamePinException implements Exception {
  const FishGamePinException(this.code, this.message);
  final String code;
  final String message;
}

/// Explicit local bookmark access. The web page supplies IDs, never file paths.
class FishGamePins {
  FishGamePins({
    required this.documents,
    required this.loadCatalog,
    required this.gameIsRunning,
    this.preferenceFile,
  });

  final Future<Directory> Function() documents;
  final Future<String> Function() loadCatalog;
  final Future<bool> Function() gameIsRunning;
  final Future<File> Function()? preferenceFile;
  Map<String, dynamic>? _catalog;
  final _otherPinLists =
      <
        String,
        ({int size, DateTime modified, DateTime changed, bool usable})
      >{};
  bool _busy = false;

  static Future<Directory> windowsDocuments() async {
    final value = Platform.environment['BSL_DOCUMENTS_DIR'];
    if (value == null || value.trim().isEmpty) {
      throw const FishGamePinException(
        'documents',
        'Your Documents folder could not be found.',
      );
    }
    return Directory(value);
  }

  static Future<bool> windowsGameIsRunning() async {
    final system = Platform.environment['SystemRoot'];
    if (!Platform.isWindows || system == null) {
      throw const FishGamePinException(
        'process',
        'Could not check BDO. Try again.',
      );
    }
    final result = await Process.run('$system/System32/tasklist.exe', [
      '/FO',
      'CSV',
      '/NH',
    ]).timeout(const Duration(seconds: 8));
    if (result.exitCode != 0) {
      throw const FishGamePinException(
        'process',
        'Could not check BDO. Try again.',
      );
    }
    return const LineSplitter()
        .convert('${result.stdout}')
        .any(
          (line) => RegExp(
            r'^"BlackDesert[^"\\/]*\.(?:exe|pae)"',
            caseSensitive: false,
          ).hasMatch(line),
        );
  }

  Future<void> _checkGame(Map<String, dynamic> request) async {
    if (request['applyMode'] == 'character-selection') return;
    if (await gameIsRunning()) {
      throw const FishGamePinException(
        'game-open',
        'Go to character selection before saving here.',
      );
    }
  }

  Future<Map<String, dynamic>> handle(Map<String, dynamic> request) async {
    if (_busy) {
      throw const FishGamePinException('busy', 'Please wait a moment.');
    }
    _busy = true;
    try {
      final mode = request['applyMode'];
      if (mode != null &&
          mode != 'closed-game' &&
          mode != 'character-selection') {
        throw const FishGamePinException(
          'request',
          'This save mode is not available.',
        );
      }
      if (request['chooseAccount'] != null &&
          request['chooseAccount'] is! bool) {
        throw const FishGamePinException(
          'request',
          'This pin action is not available.',
        );
      }
      switch (request['action']) {
        case 'list':
          return await _list(request);
        case 'save':
          await _checkGame(request);
          return await _save(request);
        case 'restore':
          await _checkGame(request);
          return await _restore(request);
        default:
          throw const FishGamePinException(
            'request',
            'This pin action is not available.',
          );
      }
    } finally {
      _busy = false;
    }
  }

  Future<Directory> _root() async {
    final folder = await documents();
    final root = Directory('${folder.path}/Black Desert/UserCache');
    await _notLink(Directory('${folder.path}/Black Desert'));
    await _notLink(root);
    if (!await root.exists()) {
      throw const FishGamePinException(
        'not-found',
        'Save a favorite in BDO first, then try again.',
      );
    }
    return root;
  }

  Future<void> _notLink(FileSystemEntity entity) async {
    if (await FileSystemEntity.type(entity.path, followLinks: false) ==
        FileSystemEntityType.link) {
      throw const FishGamePinException(
        'link',
        'This game settings folder uses a link and cannot be edited here.',
      );
    }
  }

  Future<List<Directory>> _accounts(Directory root) async {
    final found = <Directory>[];
    await for (final entry in root.list(followLinks: false)) {
      final name = _base(entry.path);
      if (entry is Directory && RegExp(r'^\d{1,24}$').hasMatch(name)) {
        found.add(entry);
      }
    }
    found.sort((a, b) => _base(a.path).compareTo(_base(b.path)));
    return found;
  }

  Future<File> _settings(Directory root, String id) async {
    if (!RegExp(r'^\d{1,24}$').hasMatch(id)) {
      throw const FishGamePinException('account', 'Choose your BDO account.');
    }
    final account = Directory('${root.path}/$id');
    await _notLink(account);
    final matches = <File>[];
    if (await account.exists()) {
      await for (final entry in account.list(followLinks: false)) {
        if (entry is File &&
            const [
              'gamevariable.xml',
              'gamevariables.xml',
            ].contains(_base(entry.path).toLowerCase())) {
          matches.add(entry);
        }
      }
    }
    if (matches.length != 1) {
      throw FishGamePinException(
        matches.isEmpty ? 'settings-missing' : 'settings',
        'The saved BDO settings could not be found for this account.',
      );
    }
    await _notLink(matches.single);
    return matches.single;
  }

  Future<Map<String, dynamic>> _target(Map<String, dynamic> request) async {
    _catalog ??= jsonDecode(await loadCatalog()) as Map<String, dynamic>;
    if (_catalog!['schemaVersion'] != 1 ||
        request['maskRevision'] != _catalog!['maskRevision']) {
      throw const FishGamePinException(
        'map-changed',
        'A pin is not available for this map version.',
      );
    }
    final rgb = request['rgb'];
    final point = (_catalog!['points'] as Map<String, dynamic>)[rgb.toString()];
    if (point is! Map<String, dynamic> ||
        point['rgb'] != rgb ||
        point['clearancePixels'] is! num ||
        (point['clearancePixels'] as num) < 1) {
      throw const FishGamePinException(
        'point',
        'No safe pin is available for this fishing area.',
      );
    }
    for (final key in ['x', 'z']) {
      if (point[key] is! num || !(point[key] as num).isFinite) {
        throw const FishGamePinException(
          'point',
          'This fishing pin could not be checked.',
        );
      }
    }
    return point;
  }

  Future<String?> _preferredAccount() async {
    if (preferenceFile == null) return null;
    try {
      final file = await preferenceFile!();
      await _notLink(file);
      if (!await file.exists() || await file.length() > 1024) return null;
      final value = jsonDecode(await file.readAsString());
      if (value is Map<String, dynamic> &&
          value['version'] == 1 &&
          value['accountId'] is String &&
          RegExp(r'^\d{1,24}$').hasMatch(value['accountId'] as String)) {
        return value['accountId'] as String;
      }
    } on Object {
      // A lost preference must not prevent choosing the real saved pins.
    }
    return null;
  }

  Future<bool> _rememberAccount(String id) async {
    if (preferenceFile == null) return true;
    try {
      final file = await preferenceFile!();
      await _notLink(file.parent);
      await file.parent.create(recursive: true);
      await _atomic(
        file,
        utf8.encode(jsonEncode({'version': 1, 'accountId': id})),
      );
      return true;
    } on Object {
      return false;
    }
  }

  Map<String, dynamic> _listedPins(
    _PinSnapshot snapshot,
    Map<String, dynamic> target,
    String accountId,
    bool canChooseOther, {
    bool remembered = true,
  }) => {
    'accountId': accountId,
    'revision': snapshot.hash,
    'slots': [
      for (var i = 0; i < snapshot.books.length; i++)
        {'id': i, 'name': snapshot.books[i].name},
    ],
    'suggestedName': target['shortName'],
    'canChooseOther': canChooseOther,
    'remembered': remembered,
    'mapPoint': {'x': target['pixelX'], 'y': target['pixelY']},
  };

  Future<bool> _hasOtherPins(
    Directory root,
    List<Directory> accounts,
    String selected,
  ) async {
    for (final account in accounts) {
      final id = _base(account.path);
      if (id == selected) continue;
      try {
        final file = await _settings(root, id), stat = await file.stat();
        final cached = _otherPinLists[file.path];
        final bool usable;
        if (cached != null &&
            cached.size == stat.size &&
            cached.modified == stat.modified &&
            cached.changed == stat.changed) {
          usable = cached.usable;
        } else {
          usable = (await _read(file)).books.isNotEmpty;
          if (_otherPinLists.length >= 32) _otherPinLists.clear();
          _otherPinLists[file.path] = (
            size: stat.size,
            modified: stat.modified,
            changed: stat.changed,
            usable: usable,
          );
        }
        if (usable) return true;
      } on Object {
        // Empty, missing or unreadable settings are not another usable list.
      }
    }
    return false;
  }

  Future<Map<String, dynamic>> _list(Map<String, dynamic> request) async {
    final target = await _target(request),
        root = await _root(),
        accounts = await _accounts(root);
    if (accounts.isEmpty) {
      throw const FishGamePinException(
        'not-found',
        'Save a favorite in BDO first, then try again.',
      );
    }
    final explicit = request['accountId'];
    final preferred = request['chooseAccount'] == true
        ? null
        : await _preferredAccount();
    final selected = explicit ?? preferred;
    var needsChoice = request['chooseAccount'] == true;
    if (selected != null) {
      if (selected is! String ||
          !accounts.any((a) => _base(a.path) == selected)) {
        if (explicit != null) {
          throw const FishGamePinException(
            'account',
            'Choose your saved pins again.',
          );
        }
        needsChoice = true;
      } else {
        try {
          final snapshot = await _read(await _settings(root, selected));
          if (snapshot.books.isNotEmpty) {
            return {
              ..._listedPins(
                snapshot,
                target,
                selected,
                await _hasOtherPins(root, accounts, selected),
                remembered:
                    explicit == null || await _rememberAccount(selected),
              ),
              'canRestore': await _canRestore(snapshot),
            };
          }
        } on Object {
          if (explicit != null) {
            throw const FishGamePinException(
              'account',
              'Those saved pins could not be read. Choose again.',
            );
          }
        }
        if (explicit != null) {
          throw const FishGamePinException(
            'account',
            'That list has no saved pins. Choose again.',
          );
        }
        needsChoice = true;
      }
    }
    final rows = <Map<String, dynamic>>[];
    var unreadable = 0;
    for (final account in accounts) {
      try {
        final snapshot = await _read(
          await _settings(root, _base(account.path)),
        );
        if (snapshot.books.isEmpty) continue;
        rows.add({
          'id': _base(account.path),
          'names': snapshot.books.take(6).map((book) => book.name).toList(),
          'count': snapshot.books.length,
        });
      } on FishGamePinException catch (error) {
        if (error.code != 'settings-missing') unreadable++;
      } on Object {
        unreadable++;
      }
    }
    if (rows.isEmpty) {
      throw FishGamePinException(
        'no-pins',
        unreadable > 0
            ? 'Your saved pins could not be read. Try again.'
            : 'Save a favorite in BDO first, then try again.',
      );
    }
    if (rows.length == 1 && !needsChoice && unreadable == 0) {
      final id = rows.single['id'] as String;
      final snapshot = await _read(await _settings(root, id));
      return {
        ..._listedPins(
          snapshot,
          target,
          id,
          false,
          remembered: await _rememberAccount(id),
        ),
        'canRestore': await _canRestore(snapshot),
      };
    }
    return {'accounts': rows, 'unreadableCount': unreadable};
  }

  Future<_PinSnapshot> _chosen(Map<String, dynamic> request) async {
    final id = request['accountId'];
    if (id is! String) {
      throw const FishGamePinException('account', 'Choose your BDO account.');
    }
    final snapshot = await _read(await _settings(await _root(), id));
    if (request['revision'] != snapshot.hash) {
      throw const FishGamePinException(
        'stale',
        'Your saved pins changed. Open the pin list again.',
      );
    }
    return snapshot;
  }

  Future<Map<String, dynamic>> _save(Map<String, dynamic> request) async {
    final target = await _target(request), snapshot = await _chosen(request);
    final slot = request['slotId'], name = request['name'];
    if (slot is! int || slot < 0 || slot >= snapshot.books.length) {
      throw const FishGamePinException('slot', 'Choose a saved pin.');
    }
    if (name is! String ||
        name != name.trim() ||
        name.isEmpty ||
        name.length > 10 ||
        RegExp(r'[\x00-\x1F\x7F]').hasMatch(name)) {
      throw const FishGamePinException(
        'name',
        'Use a name with 1–10 characters.',
      );
    }
    if (snapshot.books.indexed.any(
      (entry) =>
          entry.$1 != slot && entry.$2.name.toLowerCase() == name.toLowerCase(),
    )) {
      throw const FishGamePinException(
        'duplicate',
        'Another pin already has that name.',
      );
    }
    final book = snapshot.books[slot];
    var token = snapshot.text.substring(book.start, book.end);
    for (final attribute in {
      'BookMarkName': name,
      'PosX': '${target['x']}',
      'PosY': '0',
      'PosZ': '${target['z']}',
    }.entries) {
      final pattern = RegExp('${attribute.key}\\s*=\\s*(["\'])([\\s\\S]*?)\\1');
      token = token.replaceFirstMapped(
        pattern,
        (match) =>
            '${attribute.key}=${match[1]}${_escape(attribute.value)}${match[1]}',
      );
    }
    final updated = snapshot.text.replaceRange(book.start, book.end, token),
        bytes = snapshot.encode(updated);
    final after = await _parsePinSnapshot(
      snapshot.file.path,
      Uint8List.fromList(bytes),
    );
    if (after.books.length != snapshot.books.length) {
      throw const FishGamePinException(
        'format',
        'This pin could not be saved.',
      );
    }
    final backupRoot = await _backupRoot(snapshot.file, create: true),
        lock = await File(
          '${backupRoot.path}/write.lock',
        ).open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.exclusive);
      await _checkGame(request);
      if ((await _read(snapshot.file)).hash != snapshot.hash) {
        throw const FishGamePinException(
          'stale',
          'Your saved pins changed. Open the pin list again.',
        );
      }
      final random = Random.secure(),
          nonce = List.generate(
            12,
            (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
          ).join();
      final backupName =
          '${DateTime.now().toUtc().millisecondsSinceEpoch}-$nonce.xml';
      await File(
        '${backupRoot.path}/$backupName',
      ).writeAsBytes(snapshot.bytes, flush: true);
      await _checkGame(request);
      if ((await _read(snapshot.file)).hash != snapshot.hash) {
        throw const FishGamePinException(
          'stale',
          'Your saved pins changed. Open the pin list again.',
        );
      }
      await _atomic(snapshot.file, bytes);
      if ((await _read(snapshot.file)).hash != after.hash) {
        throw const FishGamePinException(
          'verify',
          'Could not confirm the saved pin. Your backup was kept.',
        );
      }
      await _atomic(
        File('${backupRoot.path}/latest.json'),
        utf8.encode(
          jsonEncode({
            'version': 1,
            'backup': backupName,
            'before': snapshot.hash,
            'after': after.hash,
          }),
        ),
      );
      return {'name': name, 'revision': after.hash, 'canRestore': true};
    } finally {
      await lock.close();
    }
  }

  Future<Directory> _backupRoot(File settings, {bool create = false}) async {
    final folder = Directory('${settings.parent.path}/.bsl-pin-backups');
    await _notLink(folder);
    if (create) await folder.create();
    return folder;
  }

  Future<Map<String, dynamic>?> _receipt(_PinSnapshot snapshot) async {
    final folder = await _backupRoot(snapshot.file),
        file = File('${folder.path}/latest.json');
    await _notLink(file);
    if (!await file.exists() || await file.length() > 4096) return null;
    final value = jsonDecode(await file.readAsString());
    if (value is! Map<String, dynamic> ||
        value['version'] != 1 ||
        value['after'] != snapshot.hash ||
        value['backup'] is! String ||
        !RegExp(
          r'^\d+-[a-f0-9]{24}\.xml$',
        ).hasMatch(value['backup'] as String)) {
      return null;
    }
    return value;
  }

  Future<bool> _canRestore(_PinSnapshot snapshot) async {
    try {
      return await _receipt(snapshot) != null;
    } on Object {
      return false;
    }
  }

  Future<Map<String, dynamic>> _restore(Map<String, dynamic> request) async {
    final snapshot = await _chosen(request), receipt = await _receipt(snapshot);
    if (receipt == null) {
      throw const FishGamePinException(
        'restore',
        'The game settings changed. The backup was kept, but cannot be restored here.',
      );
    }
    final folder = await _backupRoot(snapshot.file),
        backup = File('${folder.path}/${receipt['backup']}');
    final original = await _read(backup);
    if (original.hash != receipt['before']) {
      throw const FishGamePinException(
        'restore',
        'This backup could not be checked.',
      );
    }
    final lock = await File(
      '${folder.path}/write.lock',
    ).open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.exclusive);
      await _checkGame(request);
      if ((await _read(snapshot.file)).hash != snapshot.hash) {
        throw const FishGamePinException(
          'stale',
          'Your saved pins changed. Open the pin list again.',
        );
      }
      await _atomic(snapshot.file, original.bytes);
      if ((await _read(snapshot.file)).hash != original.hash) {
        throw const FishGamePinException(
          'verify',
          'Could not confirm the restored pin.',
        );
      }
      return {'revision': original.hash, 'canRestore': false};
    } finally {
      await lock.close();
    }
  }

  Future<_PinSnapshot> _read(File file) async {
    await _notLink(file);
    if (await file.length() > 16 * 1024 * 1024) {
      throw const FishGamePinException(
        'format',
        'This game settings file is too large to edit here.',
      );
    }
    return _parsePinSnapshot(file.path, await file.readAsBytes());
  }

  Future<void> _atomic(File file, List<int> bytes) async {
    await _notLink(file);
    final temp = File(
      '${file.path}.bsl-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}.tmp',
    );
    try {
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }
}

String _base(String path) => path.replaceAll('\\', '/').split('/').last;
Future<_PinSnapshot> _parsePinSnapshot(String path, Uint8List bytes) =>
    Isolate.run(() => _PinSnapshot.parse(File(path), bytes));
String _escape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

class _PinBook {
  _PinBook(this.name, this.start, this.end);
  final String name;
  final int start, end;
}

class _PinSnapshot {
  _PinSnapshot(this.file, this.bytes, this.text, this.encoding, this.books)
    : hash = sha256.convert(bytes).toString();
  final File file;
  final Uint8List bytes;
  final String text, encoding;
  final List<_PinBook> books;
  final String hash;

  List<int> encode(String value) {
    if (encoding.startsWith('utf16')) {
      final little = encoding == 'utf16le',
          result = BytesBuilder()..add(little ? [255, 254] : [254, 255]);
      for (final unit in value.codeUnits) {
        result.add(little ? [unit & 255, unit >> 8] : [unit >> 8, unit & 255]);
      }
      return result.takeBytes();
    }
    return [
      if (encoding == 'utf8bom') ...[239, 187, 191],
      ...utf8.encode(value),
    ];
  }

  static _PinSnapshot parse(File file, Uint8List bytes) {
    try {
      String text, encoding;
      if (bytes.length >= 2 &&
          ((bytes[0] == 255 && bytes[1] == 254) ||
              (bytes[0] == 254 && bytes[1] == 255))) {
        if (bytes.length.isOdd) throw const FormatException();
        final little = bytes[0] == 255;
        encoding = little ? 'utf16le' : 'utf16be';
        final data = ByteData.sublistView(bytes);
        text = String.fromCharCodes([
          for (var i = 2; i < bytes.length; i += 2)
            data.getUint16(i, little ? Endian.little : Endian.big),
        ]);
      } else {
        final bom =
            bytes.length >= 3 &&
            bytes[0] == 239 &&
            bytes[1] == 187 &&
            bytes[2] == 191;
        encoding = bom ? 'utf8bom' : 'utf8';
        text = utf8.decode(bom ? bytes.sublist(3) : bytes);
      }
      if (RegExp(r'<!DOCTYPE|<!ENTITY', caseSensitive: false).hasMatch(text)) {
        throw const FormatException();
      }
      final tokens = RegExp(
        r'''<!--[\s\S]*?-->|<!\[CDATA\[[\s\S]*?\]\]>|<\?[\s\S]*?\?>|<(?:"[^"]*"|'[^']*'|[^'">])*>''',
      ).allMatches(text).toList();
      int? sectionStart, sectionEnd;
      var inside = false;
      // BDO writes sibling XML fragments, not one XML document. Validate only
      // the bookmark section; keep original full-file offsets for exact edits.
      for (final match in tokens) {
        final token = match[0]!;
        if (RegExp(r'^<WorldmapBookMark(?:\s|/?>)').hasMatch(token)) {
          if (sectionStart != null) throw const FormatException();
          sectionStart = match.start;
          inside = !token.endsWith('/>');
          if (!inside) sectionEnd = match.end;
        } else if (RegExp(r'^</WorldmapBookMark\s*>').hasMatch(token)) {
          if (!inside) throw const FormatException();
          sectionEnd = match.end;
          inside = false;
        }
      }
      if (sectionStart == null) {
        // Retain support for valid older settings with no favorites section.
        XmlDocument.parse(text);
        return _PinSnapshot(file, bytes, text, encoding, []);
      }
      if (inside || sectionEnd == null) throw const FormatException();
      final section = XmlDocument.parse(
        text.substring(sectionStart, sectionEnd),
      ).rootElement;
      final elements = section.childElements.toList();
      if (elements.any((e) => e.name.toString() != 'BookMark') ||
          elements.length > 1000) {
        throw const FormatException();
      }
      final books = <_PinBook>[];
      for (final match in tokens) {
        if (match.start < sectionStart || match.end > sectionEnd) continue;
        final token = match[0]!;
        if (token.startsWith('<!--') ||
            token.startsWith('<![') ||
            token.startsWith('<?')) {
          continue;
        }
        if (!RegExp(r'^<BookMark(?:\s|/?>)').hasMatch(token)) {
          continue;
        }
        if (!token.endsWith('/>') || books.length >= elements.length) {
          throw const FormatException();
        }
        final element = elements[books.length],
            name = element.getAttribute('BookMarkName');
        if (name == null ||
            ['BookMarkName', 'PosX', 'PosY', 'PosZ'].any(
              (key) =>
                  element.attributes
                      .where((a) => a.name.toString() == key)
                      .length !=
                  1,
            )) {
          throw const FormatException();
        }
        for (final key in ['PosX', 'PosY', 'PosZ']) {
          if (!(double.tryParse(element.getAttribute(key) ?? '')?.isFinite ??
              false)) {
            throw const FormatException();
          }
        }
        books.add(_PinBook(name, match.start, match.end));
      }
      if (books.length != elements.length) {
        throw const FormatException();
      }
      return _PinSnapshot(file, bytes, text, encoding, books);
    } on Object {
      throw const FishGamePinException(
        'format',
        'The saved pin format could not be read. No settings were changed.',
      );
    }
  }
}
