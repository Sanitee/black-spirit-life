import 'dart:convert';
import 'dart:io';
import 'package:bdo_fishing_core/src/runtime/fish_calendar_bridge.dart';
import 'package:bdo_fishing_core/src/runtime/fish_calendar_store.dart';
import 'package:flutter_test/flutter_test.dart';

class _LocalStore implements FishCalendarStore {
  CalendarJson data = {};
  @override
  Future<CalendarJson> read() async => {...data};
  @override
  Future<void> write(CalendarJson value) async {
    data = {...value};
  }
}

void main() {
  late _LocalStore store;
  late FishCalendarBridge bridge;
  late List<CalendarJson> posts;
  late String? first;
  final today = DateTime.now().toIso8601String().substring(0, 10);
  Future<CalendarJson> run(String op, [CalendarJson values = const {}]) async {
    final result = await bridge.handle(
      fishCalendarPrefix +
          jsonEncode({'requestId': 1, 'action': op, ...values}),
    );
    return result!;
  }

  setUp(() {
    first = today;
    store = _LocalStore();
    posts = [];
    bridge = FishCalendarBridge(
      store,
      post: (path, body, token) async {
        posts.add(body);
        if (path.startsWith('auth/')) {
          expect(token, isNull);
          return {
            'access_token': 'token-test',
            'refresh_token': 'rotated-test',
            'expires_in': 3600,
          };
        }
        expect(token, 'token-test');
        expect(path, 'rest/v1/rpc/fish_calendar');
        return {'friends': [], 'pending': [], 'first': first};
      },
    );
  });
  test('opening a personal calendar never signs a player up', () async {
    expect((await run('status'))['local'], true);
    expect(
      (await run('sync', {
        'days': {today: 223},
      }))['local'],
      true,
    );
    expect(posts, isEmpty);
    expect(store.data, isEmpty);
  });
  test(
    'invalid requests and malformed codes never reach the network',
    () async {
      expect(await bridge.handle('bsl:other'), isNull);
      expect(await bridge.handle('${fishCalendarPrefix}bad'), isNull);
      expect((await run('join', {'code': '???'}))['error'], 'invalid');
      expect((await run('accept', {'id': 'abc'}))['error'], 'invalid');
      expect((await run('unknown'))['error'], 'invalid');
      expect(posts, isEmpty);
    },
  );
  test(
    'session credentials stay in native storage and rotations are serialized',
    () async {
      store.data = {'refresh': 'old-test'};
      final result = await Future.wait([run('status'), run('status')]);
      expect(
        posts.where((body) => body.containsKey('refresh_token')).length,
        1,
      );
      expect(store.data['refresh'], 'rotated-test');
      expect(jsonEncode(result), isNot(contains('token-test')));
      expect(jsonEncode(result), isNot(contains('rotated-test')));
    },
  );
  test(
    'first sale after restart is sent after fetching the consent boundary',
    () async {
      store.data = {'refresh': 'old-test'};
      await run('sync', {
        'days': {'2020-01-01': 123, today: 5555555555},
        'fish': 'private',
        'place': 'private',
      });
      expect(posts[1]['op'], 'status');
      expect(posts[2], {
        'op': 'sync',
        'arg': {
          'days': {today: 5555555555},
        },
      });
      await run('sync', {
        'days': {today: 5555555555},
      });
      expect(posts.last['op'], 'status');
      await run('sync', {'days': {}});
      expect(posts.last, {
        'op': 'sync',
        'arg': {'days': {}},
      });
    },
  );
  test('no connected friends means no sales upload', () async {
    first = null;
    store.data = {'refresh': 'old-test'};
    await run('sync', {
      'days': {today: 555},
    });
    expect(posts.last['op'], 'status');
    expect(jsonEncode(posts), isNot(contains('555')));
  });
  test('names and colours stay local, invalid days are never posted', () async {
    await run('prefs', {
      'prefs': {
        'you': {'colour': 1},
      },
    });
    expect(posts, isEmpty);
    await run('invite');
    final n = posts.length;
    for (final days in [
      {'2026-02-31': 1},
      {today: -1},
      {today: 1.5},
      {'spot': 1},
    ]) {
      expect((await run('sync', {'days': days}))['error'], 'invalid_days');
    }
    expect(posts.length, n);
    expect(jsonEncode(posts), isNot(contains('colour')));
  });
  test(
    'Windows calendar storage survives restart without plaintext tokens',
    () async {
      final dir = await Directory.systemTemp.createTemp('fish-enjoyers-test-');
      try {
        final disk = FishCalendarStore(dir);
        await disk.write({'refresh': 'fake-token'});
        await disk.write({'refresh': 'replacement-token'});
        expect(await FishCalendarStore(dir).read(), {
          'refresh': 'replacement-token',
        });
        final bytes = await (dir.listSync().single as File).readAsBytes();
        expect(latin1.decode(bytes), isNot(contains('replacement-token')));
      } finally {
        await dir.delete(recursive: true);
      }
    },
    skip: !Platform.isWindows,
  );
}
