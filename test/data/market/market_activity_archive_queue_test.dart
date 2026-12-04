import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/data/market/market_activity_archive.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final code in [429, 403]) {
    test(
      'history pause exposes a retry only for a temporary failure ($code)',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        var calls = 0;
        server.listen((request) async {
          calls++;
          request.response.statusCode = code;
          request.response.headers.set(HttpHeaders.retryAfterHeader, '45');
          await request.response.close();
        });
        final source = MarketActivityArchive(
          endpoint: Uri.http('127.0.0.1:${server.port}', '/history'),
        );
        final scan = MarketCancellationController();
        addTearDown(scan.cancel);
        final keys = {SharedMarketKey(region: 'eu', itemId: '7001')};
        final earliest = DateTime.now().add(const Duration(seconds: 45));
        expect(await source.fetch(keys, scan.token), isEmpty);
        expect(await source.fetch(keys, scan.token), isEmpty);
        expect(calls, 1);
        if (code == 429) {
          expect(source.retryAfter!.isBefore(earliest), isFalse);
        } else {
          expect(source.retryAfter, isNull);
        }
      },
    );
  }

  for (final size in [8, 24]) {
    test(
      '779 histories retain every item in batches of $size',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final seen = <int>{};
        var requests = 0;
        server.listen((request) async {
          final inputs =
              jsonDecode(request.uri.queryParameters['input']!) as Map;
          final batch = request.uri.queryParameters['batch'] == '1';
          final rows = batch ? inputs.values.cast<Map>().toList() : [inputs];
          expect(rows.length, inInclusiveRange(1, size));
          expect(request.uri.pathSegments.last.split(',').length, rows.length);
          requests++;
          final envelopes = [];
          for (final input in rows) {
            final id = input['itemId'] as int;
            expect(seen.add(id), isTrue);
            envelopes.add(_sample(id));
          }
          if (seen.contains(673) && !seen.contains(681)) {
            await Future<void>.delayed(const Duration(milliseconds: 30));
          }
          request.response.write(
            jsonEncode(batch ? envelopes : envelopes.single),
          );
          await request.response.close();
        });
        final source = MarketActivityArchive(
          endpoint: Uri.http('127.0.0.1:${server.port}', '/history'),
        );
        final scan = MarketCancellationController();
        addTearDown(scan.cancel);
        final all = {
          for (var id = 1; id <= 779; id++)
            SharedMarketKey(region: 'eu', itemId: '$id'),
        };
        final connection = MarketActivityConnection(
          scan.token,
          batchSize: size,
        );
        addTearDown(connection.close);
        final result = await source.fetch(
          all,
          scan.token,
          connection: connection,
        );
        expect(result.keys.toSet(), all);
        for (final entry in result.entries) {
          expect(entry.value.single.price.toString(), entry.key.itemId);
        }
        expect(requests, (779 / size).ceil());
        expect(seen.length, 779);
      },
      timeout: const Timeout(Duration(minutes: 1)),
    );
  }

  test(
    'one scan reuses its connection across groups and aborts on cancellation',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final started = Completer<void>();
      final ports = <int>{};
      server.listen((request) async {
        ports.add(request.connectionInfo!.remotePort);
        final input = jsonDecode(request.uri.queryParameters['input']!) as Map;
        final id = input['itemId'] as int;
        if (id == 3) {
          started.complete();
          return;
        }
        request.response.write(jsonEncode(_sample(id)));
        await request.response.close();
      });
      final source = MarketActivityArchive(
        endpoint: Uri.http('127.0.0.1:${server.port}', '/history'),
      );
      final scan = MarketCancellationController();
      final token = scan.token;
      final connection = MarketActivityConnection(token);
      addTearDown(connection.close);
      Future<Map<SharedMarketKey, List<MarketActivitySample>>> group(int id) =>
          source.fetch(
            {SharedMarketKey(region: 'eu', itemId: '$id')},
            token,
            connection: connection,
          );
      for (final id in [1, 2]) {
        expect((await group(id)).values.single.single.price, id);
      }
      final cancelled = expectLater(
        group(3),
        throwsA(isA<MarketFetchCancelledException>()),
      );
      await started.future;
      scan.cancel();
      await cancelled.timeout(const Duration(seconds: 2));
      expect(ports.length, 1);
      final next = MarketCancellationController();
      final key = SharedMarketKey(region: 'na', itemId: '4');
      expect((await source.fetch({key}, next.token))[key]!.single.price, 4);
      next.cancel();
    },
  );

  test('a rejected wide batch retries every item in smaller batches', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final sizes = <int>[];
    server.listen((request) async {
      final inputs = jsonDecode(request.uri.queryParameters['input']!) as Map;
      final rows = inputs.values.cast<Map>().toList();
      sizes.add(rows.length);
      if (rows.length > 8) {
        request.response.statusCode = 414;
      } else {
        request.response.write(
          jsonEncode([for (final r in rows) _sample(r['itemId'])]),
        );
      }
      await request.response.close();
    });
    final source = MarketActivityArchive(
      endpoint: Uri.http('127.0.0.1:${server.port}', '/history'),
    );
    final scan = MarketCancellationController();
    addTearDown(scan.cancel);
    final connection = MarketActivityConnection(scan.token, batchSize: 24);
    addTearDown(connection.close);
    final keys = {
      for (var i = 1; i <= 30; i++) SharedMarketKey(region: 'eu', itemId: '$i'),
    };
    final result = await source.fetch(keys, scan.token, connection: connection);
    expect(result.keys.toSet(), keys);
    expect(sizes, [24, 8, 8, 8, 6]);
  });

  test('an endpoint without batches falls back to single reads', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var rejected = 0;
    server.listen((request) async {
      if (request.uri.queryParameters.containsKey('batch')) {
        rejected++;
        request.response.statusCode = 400;
      } else {
        final input = jsonDecode(request.uri.queryParameters['input']!) as Map;
        request.response.write(jsonEncode(_sample(input['itemId'])));
      }
      await request.response.close();
    });
    final source = MarketActivityArchive(
      endpoint: Uri.http('127.0.0.1:${server.port}', '/history'),
    );
    final scan = MarketCancellationController();
    addTearDown(scan.cancel);
    final keys = {
      for (var id = 1; id < 12; id++)
        SharedMarketKey(region: 'eu', itemId: '$id'),
    };
    expect((await source.fetch(keys, scan.token)).keys.toSet(), keys);
    expect(rejected, 1);
  });

  test(
    'mixed batch keeps valid rows and respects a per-item rate limit',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var requests = 0;
      server.listen((request) async {
        requests++;
        request.response.statusCode = 207;
        request.response.write(
          jsonEncode([
            _sample(1),
            _sample(999),
            {
              'error': {
                'data': {'httpStatus': 429},
              },
            },
          ]),
        );
        await request.response.close();
      });
      final source = MarketActivityArchive(
        endpoint: Uri.http('127.0.0.1:${server.port}', '/history'),
      );
      final scan = MarketCancellationController();
      addTearDown(scan.cancel);
      final keys = {
        for (var id = 1; id <= 3; id++)
          SharedMarketKey(region: 'eu', itemId: '$id'),
      };
      expect((await source.fetch(keys, scan.token)).keys, [keys.first]);
      expect(await source.fetch(keys, scan.token), isEmpty);
      expect(requests, 1);
    },
  );

  test(
    'a provider pause stops dispatch and the following batch uses saved data',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var count = 0;
      server.listen((request) async {
        count++;
        request.response.statusCode = 429;
        request.response.headers.set(HttpHeaders.retryAfterHeader, '60');
        await request.response.close();
      });
      final source = MarketActivityArchive(
        endpoint: Uri.http('127.0.0.1:${server.port}', '/history'),
      );
      final scan = MarketCancellationController();
      addTearDown(scan.cancel);
      final batch = {
        for (var i = 1; i <= 8; i++)
          SharedMarketKey(region: 'eu', itemId: '$i'),
      };
      expect(await source.fetch(batch, scan.token), isEmpty);
      expect(count, inInclusiveRange(1, 2));
      final paused = count;
      expect(await source.fetch(batch, scan.token), isEmpty);
      expect(count, paused);
    },
  );
}

Map<String, Object> _sample(int id) => {
  'result': {
    'data': {
      'itemId': id,
      'enhancementLevels': [
        {
          'enhancementLevel': 0,
          'history': [
            {'time': '2026-11-28T00:00:00', 'price': id, 'inStock': 10},
          ],
        },
      ],
    },
  },
};
