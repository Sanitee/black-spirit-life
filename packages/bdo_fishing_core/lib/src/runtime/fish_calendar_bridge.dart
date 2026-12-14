import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';

import 'fish_calendar_store.dart';

const fishCalendarPrefix = 'bsl:fish-calendar:';
typedef CalendarJson = Map<String, dynamic>;

// The publishable key identifies the app. Each player signs their own requests
// with a separate Supabase session. No privileged credential is distributed.
const _host = 'xgjebxzaklglgejqjteh.supabase.co';
const _publicKey = 'sb_publishable_FThoZ3WJk9tr4sfaPADWJQ_v-SOo845';

class _Failure implements Exception {
  const _Failure(this.code);
  final String code;
}

Future<CalendarJson> _post(
  String route,
  CalendarJson data,
  String? token,
) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  try {
    Future<CalendarJson> send() async {
      final request = await client.postUrl(Uri.parse('https://$_host/$route'));
      request.followRedirects = false;
      request.headers
        ..contentType = ContentType.json
        ..set('apikey', _publicKey);
      if (token != null) request.headers.set('Authorization', 'Bearer $token');
      request.add(utf8.encode(jsonEncode(data)));
      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode == 429) throw const _Failure('rate');
      if (response.statusCode == 401 ||
          (route.startsWith('auth/v1/token') && response.statusCode == 400)) {
        throw const _Failure('session');
      }
      if (response.statusCode != 200) throw const _Failure('offline');
      return jsonDecode(body) as CalendarJson;
    }

    return await send().timeout(const Duration(seconds: 10));
  } finally {
    client.close(force: true);
  }
}

class FishCalendarBridge {
  FishCalendarBridge(
    this._store, {
    Future<CalendarJson> Function(String, CalendarJson, String?)? post,
  }) : _send = post ?? _post;
  final FishCalendarStore _store;
  final Future<CalendarJson> Function(String, CalendarJson, String?) _send;
  Future<void> _tail = Future.value();
  CalendarJson? _data;
  String? _token, _first, _lastSync;
  DateTime _expires = DateTime(1970);
  static final _id = RegExp(r'^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$');
  static final _code = RegExp(r'^[0-9A-F]{16}$');
  static String _day(DateTime date) => date.toIso8601String().substring(0, 10);

  // Only one token rotation or day replacement can be in flight.
  Future<CalendarJson?> handle(String message) async {
    if (!message.startsWith(fishCalendarPrefix) || message.length > 160000) {
      return null;
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(message.substring(fishCalendarPrefix.length));
    } on FormatException {
      return null;
    }
    if (decoded is! CalendarJson) return null;
    final request = decoded;
    final id = request['requestId'];
    if (id is! int || id < 1) return null;
    final result = Completer<CalendarJson>();
    _tail = _tail.then((_) async {
      try {
        result.complete({'requestId': id, ...await _run(request)});
      } on _Failure catch (e) {
        result.complete({'requestId': id, 'error': e.code});
      } on FileSystemException {
        result.complete({'requestId': id, 'error': 'storage'});
      } on Object {
        result.complete({'requestId': id, 'error': 'offline'});
      }
    });
    return result.future;
  }

  Future<void> _authorize(bool create) async {
    if (_token != null && DateTime.now().isBefore(_expires)) return;
    final refresh = _data!['refresh'];
    if (refresh == null && !create) return;
    final auth = refresh == null
        ? await _send('auth/v1/signup', {}, null)
        : await _send('auth/v1/token?grant_type=refresh_token', {
            'refresh_token': refresh,
          }, null);
    final access = auth['access_token'], next = auth['refresh_token'];
    if (access is! String || next is! String) throw const _Failure('session');
    _data!['refresh'] = next;
    await _store.write(_data!);
    _token = access;
    _expires = DateTime.now().add(
      Duration(seconds: (auth['expires_in'] as int) - 60),
    );
  }

  Future<CalendarJson> _run(CalendarJson request) async {
    final op = request['action'];
    final today = _day(DateTime.now());
    final args = <String, dynamic>{};
    switch (op) {
      case 'join':
        final code = request['code'];
        if (code is! String || !_code.hasMatch(code)) {
          throw const _Failure('invalid');
        }
        args.addAll({'code': code, 'day': today});
      case 'accept':
      case 'remove':
        final id = request['id'];
        if (id is! String || !_id.hasMatch(id)) throw const _Failure('invalid');
        args['id'] = id;
        if (op == 'accept') args['day'] = today;
      case 'sync':
      case 'status':
      case 'invite':
      case 'prefs':
        break;
      default:
        throw const _Failure('invalid');
    }
    final data = _data ??= await _store.read();
    if (op == 'prefs') {
      final prefs = request['prefs'];
      if (prefs is! CalendarJson ||
          prefs.length > 6 ||
          jsonEncode(prefs).length > 3000 ||
          !prefs.keys.every((key) => key == 'you' || _id.hasMatch(key))) {
        throw const _Failure('invalid');
      }
      data['prefs'] = prefs;
      await _store.write(data);
      return {};
    }
    await _authorize(op == 'invite' || op == 'join');
    if (_token == null) {
      return {
        'local': true,
        'friends': [],
        'pending': [],
        'prefs': data['prefs'],
      };
    }
    if (op == 'sync' && _first == null) {
      // A sale may arrive before the first calendar visit after a restart.
      final status = await _run({'action': 'status'});
      if (_first == null) return status;
    }
    var action = op;
    String? syncHash;
    if (op == 'sync') {
      final days = request['days'];
      if (days is! CalendarJson) throw const _Failure('invalid_days');
      final filtered = <String, int>{};
      for (final entry in days.entries) {
        final key = entry.key,
            amount = entry.value,
            date = DateTime.tryParse(key);
        if (date == null ||
            key.length != 10 ||
            _day(date) != key ||
            amount is! int ||
            amount < 0 ||
            amount > 9007199254740991) {
          throw const _Failure('invalid_days');
        }
        if (_first != null &&
            key.compareTo(_first!) >= 0 &&
            key.compareTo(today) <= 0) {
          filtered[key] = amount;
        }
      }
      syncHash = sha256.convert(utf8.encode(jsonEncode(filtered))).toString();
      if (syncHash == _lastSync) {
        action = 'status';
      } else {
        args['days'] = filtered;
      }
    }
    final CalendarJson reply;
    try {
      reply = await _send('rest/v1/rpc/fish_calendar', {
        'op': action,
        'arg': args,
      }, _token);
    } on _Failure catch (e) {
      if (e.code == 'session') _token = null;
      rethrow;
    }
    if (reply['error'] != null) return {'error': reply['error']};
    if (action == 'sync') _lastSync = syncHash;
    if (_first != reply['first']) _lastSync = null;
    _first = reply['first'] as String?;
    final pending = (reply['pending'] as List).cast<CalendarJson>();
    final invite = pending
        .where((entry) => entry['type'] == 'code')
        .firstOrNull;
    if (invite != null && reply['code'] != null) {
      data['invite'] = {'id': invite['id'], 'code': reply['code']};
      await _store.write(data);
    } else if (data['invite'] != null &&
        (invite == null ||
            (data['invite'] as CalendarJson)['id'] != invite['id'])) {
      data.remove('invite');
      await _store.write(data);
    }
    return {
      'friends': reply['friends'],
      'pending': pending,
      'code': (data['invite'] as CalendarJson?)?['code'],
      'prefs': data['prefs'],
      'needsSync': _first != null && _lastSync == null,
    };
  }
}
