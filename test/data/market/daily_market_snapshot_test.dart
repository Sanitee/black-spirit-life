import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bdo_craft_planner_flutter/data/market/daily_market_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 11, 30, 12);
  final stamp = now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch;
  final day = stamp ~/ Duration.millisecondsPerDay;
  final fixture = {
    'version': 1,
    'region': 'eu',
    'items': {
      '1': [
        stamp,
        75,
        [
          [50, 7, 0],
          [42, 0, 10],
        ],
      ],
      '2': [stamp, 100, []],
      '3': [
        stamp,
        70,
        [
          [50, 1, 0],
          [50, 0, 2],
        ],
      ],
      '4': [stamp - Duration.millisecondsPerDay * 2, 300, []],
      '5': [stamp + Duration.millisecondsPerDay, 300, []],
    },
    'totals': {
      '1': {
        '$day': 120,
        '${day - 1}': 110,
        '${day - 2}': 125,
        '${day - 4}': 96,
      },
      '6': {'$day': 7, '${day - 1}': 2},
    },
  };
  final bytes = Uint8List.fromList(
    gzip.encode(utf8.encode(jsonEncode(fixture))),
  );
  test(
    'availability reads regional publication metadata before any download',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final directory = await Directory.systemTemp.createTemp(
        'market-publication-',
      );
      final base = Uri.parse('http://127.0.0.1:${server.port}/');
      final feed = DailyMarketFeed(
        commitsEndpoint: base.resolve('commits'),
        endpoint: base.resolve('prices/'),
        cacheDirectory: directory,
      );
      final requests = <Uri>[];
      final expected = decodeDailyMarketSnapshot(bytes, 'eu', now);
      final revision = 'a' * 40;
      final published = DateTime.utc(2026, 12, 1, 13, 25);
      server.listen((request) async {
        requests.add(request.uri);
        if (request.uri.queryParameters['path'] == 'v1/eu.json.gz') {
          request.response.write(
            jsonEncode([
              {
                'sha': revision,
                'commit': {
                  'committer': {'date': published.toIso8601String()},
                },
              },
            ]),
          );
        } else if (request.uri.path == '/commits/$revision') {
          request.response.write(
            jsonEncode({
              'files': [
                {'filename': 'v1/eu.json.gz', 'sha': expected.blob},
              ],
            }),
          );
        } else {
          request.response.statusCode = HttpStatus.serviceUnavailable;
        }
        await request.response.close();
      });
      try {
        expect(await feed.lastDownload('EU'), isNull);
        final times = await Future.wait([
          feed.snapshotTime('EU'),
          feed.snapshotTime('eu'),
        ]);
        expect(
          times,
          everyElement((at: published, status: MarketFileStatus.available)),
        );
        expect(await feed.snapshotTime('eu'), times.first);
        expect(requests, hasLength(1));
        expect(requests.single.path, '/commits');
        expect(requests.single.queryParameters, {
          'sha': 'market-snapshots',
          'path': 'v1/eu.json.gz',
          'per_page': '1',
        });
        expect(await directory.list().isEmpty, isTrue);
        expect(await feed.snapshotTime('NA'), isNull);
        final saved = File('${directory.path}/na.json.gz');
        await saved.writeAsBytes(
          gzip.encode(utf8.encode(jsonEncode({...fixture, 'region': 'na'}))),
        );
        final localTime = (await saved.stat()).modified.toUtc();
        expect(await feed.snapshotTime('na'), (
          at: localTime,
          status: MarketFileStatus.downloaded,
        ));
        expect(await feed.snapshotTime('XX'), isNull);
        expect(requests.last.queryParameters['path'], 'v1/na.json.gz');
        expect(requests, hasLength(2));
        expect(
          (await feed.snapshotTime('eu', inUse: expected))?.status,
          MarketFileStatus.applied,
        );
        final olderBytes = Uint8List.fromList(
          gzip.encode(
            utf8.encode(jsonEncode({...fixture, 'checkedAt': stamp - 1})),
          ),
        );
        final older = decodeDailyMarketSnapshot(olderBytes, 'eu', now);
        expect(
          (await feed.snapshotTime('eu', inUse: older))?.status,
          MarketFileStatus.available,
        );
        expect(requests, hasLength(3));
      } finally {
        feed.close();
        await server.close(force: true);
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'manual GitHub refresh bypasses both caches and coalesces downloads',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final directory = await Directory.systemTemp.createTemp(
        'market-refresh-',
      );
      final feed = DailyMarketFeed(
        cacheDirectory: directory,
        endpoint: Uri.parse('http://127.0.0.1:${server.port}/'),
      );
      var requests = 0;
      var fail = false;
      server.listen((r) async {
        requests++;
        if (fail) r.response.statusCode = HttpStatus.serviceUnavailable;
        r.response.add(gzip.encode(utf8.encode(jsonEncode(fixture))));
        await r.response.close();
      });
      try {
        expect(await feed.lastDownload('EU'), isNull);
        await feed.read('eu', now);
        final downloaded = await feed.lastDownload('EU');
        expect(downloaded, isNotNull);
        expect(await feed.lastDownload('na'), isNull);
        await feed.read('eu', now);
        expect(requests, 1);
        expect(await feed.lastDownload('eu'), downloaded);
        await Future.wait([
          feed.read('eu', now, force: true),
          feed.read('EU', now, force: true),
        ]);
        expect(requests, 2);
        final lastSuccess = await feed.lastDownload('eu');
        await File('${directory.path}/eu.json.gz').setLastModified(now);
        fail = true;
        final fallback = await feed.read('eu', now, force: true);
        expect(fallback?.fromCache, isTrue);
        expect(requests, 3);
        expect(await feed.lastDownload('eu'), lastSuccess);
      } finally {
        feed.close();
        await server.close(force: true);
        await directory.delete(recursive: true);
      }
    },
  );
  test(
    'dated regional listings retain their original time, scope and exact depth',
    () {
      final data = decodeDailyMarketSnapshot(bytes, 'EU', now);
      expect(data.items.keys, unorderedEquals(['1', '2']));
      final row = data.items['1']!;
      expect(row.quoteFetchedAt!.millisecondsSinceEpoch, stamp);
      expect(row.asks!.single.price, 50);
      expect(row.stock, 7);
      expect(row.preorderCount, 10);
      expect(data.items['2']!.stock, 0);
      expect(data.sales('1', now), [null, null, null, null, null, null, 10]);
      expect(data.sales('6', now).last, 5);
      expect(
        () => decodeDailyMarketSnapshot(bytes, 'na', now),
        throwsFormatException,
      );
    },
  );
  test(
    'reopened sessions reuse a recent regional file with its original timestamp',
    () async {
      final dir = await Directory.systemTemp.createTemp('bsl-daily-regions-');
      final feed = DailyMarketFeed(
        cacheDirectory: dir,
        endpoint: Uri.parse('http://127.0.0.1:1/'),
      );
      try {
        final file = File('${dir.path}/eu.json.gz');
        await file.writeAsBytes(bytes);
        await file.setLastModified(now.subtract(const Duration(minutes: 30)));
        expect(
          await feed.lastDownload('EU'),
          (await file.stat()).modified.toUtc(),
        );
        expect(await feed.lastDownload('NA'), isNull);
        final data = await feed.read('eu', now);
        expect(data!.items['1']!.bookFetchedAt!.millisecondsSinceEpoch, stamp);
        expect(await feed.read('na', now), isNull);
      } finally {
        feed.close();
        await dir.delete(recursive: true);
      }
    },
  );
}
