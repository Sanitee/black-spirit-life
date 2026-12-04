import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../domain/opportunities/opportunity_market_models.dart';

const dailySnapshotAge = Duration(hours: 48);
const _dayMs = Duration.millisecondsPerDay;

enum MarketRefreshSource { github, live }

enum MarketFileStatus { available, applied, downloaded }

typedef MarketSnapshotTime = ({DateTime at, MarketFileStatus status});
typedef _Publication = ({DateTime at, String? revision});

// Regional summaries are batched. Individual listing reads dominate long scans.
bool preferSharedListings(int individualListings) => individualListings > 16;

class DailyMarketSnapshot {
  DailyMarketSnapshot(
    this.items,
    this.totals, {
    required this.blob,
    required this.fromCache,
  });
  final String blob;
  final bool fromCache;
  final Map<String, OpportunityMarketItem> items;
  final Map<String, Map<int, int>> totals;

  late final DateTime? latestReading = items.values.fold<DateTime?>(null, (
    latest,
    item,
  ) {
    final at = item.bookFetchedAt;
    return at != null && (latest == null || at.isAfter(latest)) ? at : latest;
  });

  List<int?> sales(String id, DateTime end) {
    final days = totals[id];
    final first = end.toUtc().millisecondsSinceEpoch ~/ _dayMs - 6;
    return List.generate(7, (i) {
      final a = days?[first + i - 1], b = days?[first + i];
      return a != null && b != null && b >= a ? b - a : null;
    });
  }
}

DailyMarketSnapshot decodeDailyMarketSnapshot(
  Uint8List compressed,
  String region,
  DateTime now, {
  bool fromCache = false,
}) {
  if (compressed.length > 4 * 1024 * 1024) {
    throw const FormatException('Large market snapshot');
  }
  final sink = _LimitedBytes();
  final decoder = gzip.decoder.startChunkedConversion(sink);
  for (var offset = 0; offset < compressed.length; offset += 16384) {
    decoder.add(
      Uint8List.sublistView(
        compressed,
        offset,
        (offset + 16384).clamp(0, compressed.length),
      ),
    );
  }
  decoder.close();
  final json = jsonDecode(utf8.decode(sink.bytes.takeBytes()));
  if (json is! Map ||
      json['version'] != 1 ||
      json['region'] != region.toLowerCase() ||
      json['items'] is! Map ||
      json['totals'] is! Map) {
    throw const FormatException('Unrecognized market snapshot');
  }
  final clock = now.toUtc().millisecondsSinceEpoch;
  final floor = clock - dailySnapshotAge.inMilliseconds;
  final items = <String, OpportunityMarketItem>{};
  for (final e in (json['items'] as Map).entries) {
    final id = e.key;
    if (id is! String || (int.tryParse(id) ?? 0) <= 0) continue;
    if (e.value case [final int stamp, final int base, final List levels]
        when stamp >= floor &&
            stamp <= clock &&
            base > 0 &&
            levels.length <= 1000) {
      final asks = <OpportunityMarketLevel>[],
          bids = <OpportunityMarketLevel>[];
      final seen = <int>{};
      var valid = true, stock = 0;
      for (final level in levels) {
        if (level case [
          final int price,
          final int sell,
          final int buy,
        ] when price > 0 && sell >= 0 && buy >= 0 && seen.add(price)) {
          stock += sell;
          if (sell > 0) {
            asks.add(OpportunityMarketLevel(price: price, quantity: sell));
          }
          if (buy > 0) {
            bids.add(OpportunityMarketLevel(price: price, quantity: buy));
          }
        } else {
          valid = false;
          break;
        }
      }
      if (!valid) continue;
      final at = DateTime.fromMillisecondsSinceEpoch(stamp, isUtc: true);
      items[id] = OpportunityMarketItem(
        itemId: id,
        basePrice: base,
        stock: stock,
        asks: asks,
        bids: bids,
        quoteFetchedAt: at,
        bookFetchedAt: at,
      );
    }
  }
  final totals = <String, Map<int, int>>{};
  final today = clock ~/ _dayMs;
  for (final e in (json['totals'] as Map).entries) {
    if (e.value is! Map || (int.tryParse(e.key.toString()) ?? 0) <= 0) continue;
    final samples = <int, int>{};
    for (final sample in (e.value as Map).entries) {
      final day = int.tryParse(sample.key.toString()), total = sample.value;
      if (day != null &&
          day >= today - 10 &&
          day <= today &&
          total is int &&
          total >= 0) {
        samples[day] = total;
      }
    }
    totals[e.key as String] = samples;
  }
  // Compare exact regional file contents, even after reopening a saved copy.
  final blob = sha1.convert([
    ...utf8.encode('blob ${compressed.length}\u0000'),
    ...compressed,
  ]);
  return DailyMarketSnapshot(
    items,
    totals,
    blob: blob.toString(),
    fromCache: fromCache,
  );
}

class _LimitedBytes implements Sink<List<int>> {
  final bytes = BytesBuilder(copy: false);
  @override
  void add(List<int> chunk) {
    if (bytes.length + chunk.length > 32 * 1024 * 1024) {
      throw const FormatException('Large market snapshot');
    }
    bytes.add(chunk);
  }

  @override
  void close() {}
}

class DailyMarketFeed {
  DailyMarketFeed({this.endpoint, this.cacheDirectory, this.commitsEndpoint});
  final Directory? cacheDirectory;
  final Uri? endpoint;
  final Uri? commitsEndpoint;
  final _pending = <String, Future<DailyMarketSnapshot?>>{};
  final _until = <String, DateTime>{};
  final _downloads = <String, DateTime>{};
  final _publications =
      <String, ({DateTime expires, Future<_Publication?> lookup})>{};
  final _blobs = <String, ({String revision, Future<String?> lookup})>{};

  Future<MarketSnapshotTime?> snapshotTime(
    String region, {
    DailyMarketSnapshot? inUse,
  }) async {
    final key = region.toLowerCase();
    if (_closed || !const {'na', 'eu'}.contains(key)) return null;
    final published = await _publicationFor(key);
    if (published != null) {
      final revision = published.revision;
      if (inUse != null && revision != null) {
        var entry = _blobs[key];
        if (entry == null || entry.revision != revision) {
          entry = (revision: revision, lookup: _publishedBlob(key, revision));
          _blobs[key] = entry;
        }
        final blob = await entry.lookup;
        if (blob == inUse.blob) {
          return (at: published.at, status: MarketFileStatus.applied);
        }
        if (blob == null && identical(_blobs[key]?.lookup, entry.lookup)) {
          _blobs.remove(key);
        }
      }
      return (at: published.at, status: MarketFileStatus.available);
    }
    final downloaded = await lastDownload(key);
    return downloaded == null
        ? null
        : (at: downloaded, status: MarketFileStatus.downloaded);
  }

  Future<_Publication?> _publicationFor(String key) {
    final now = DateTime.now().toUtc();
    var entry = _publications[key];
    if (entry == null || !entry.expires.isAfter(now)) {
      entry = (
        expires: now.add(const Duration(minutes: 5)),
        lookup: _publishedAt(key),
      );
      _publications[key] = entry;
    }
    return entry.lookup;
  }

  Uri get _commits =>
      commitsEndpoint ??
      Uri.https('api.github.com', '/repos/Sanitee/black-spirit-life/commits');

  Future<_Publication?> _publishedAt(String region) async {
    final uri = _commits.replace(
      queryParameters: {
        'sha': 'market-snapshots',
        'path': 'v1/$region.json.gz',
        'per_page': '1',
      },
    );
    final result = await _metadata(uri);
    if (result case [final Map commit]) {
      if (commit case {'commit': {'committer': {'date': final String date}}}) {
        final at = DateTime.tryParse(date)?.toUtc();
        final revision = commit['sha'];
        if (at != null) {
          return (
            at: at,
            revision:
                revision is String &&
                    RegExp(r'^[0-9a-f]{40}$').hasMatch(revision)
                ? revision
                : null,
          );
        }
      }
    }
    return null;
  }

  Future<String?> _publishedBlob(String region, String revision) async {
    final result = await _metadata(
      _commits.replace(path: '${_commits.path}/$revision'),
    );
    if (result case {'files': final List files}) {
      for (final file in files) {
        if (file case {
          'filename': final String name,
          'sha': final String hash,
        } when name == 'v1/$region.json.gz') {
          return hash;
        }
      }
    }
    return null;
  }

  Future<Object?> _metadata(Uri uri) async {
    HttpClientRequest? request;
    try {
      return await (() async {
        request = await _client.getUrl(uri);
        request!.followRedirects = false;
        request!.headers.set(
          HttpHeaders.acceptHeader,
          'application/vnd.github+json',
        );
        request!.headers.set(HttpHeaders.userAgentHeader, 'BlackSpiritLife');
        final response = await request!.close();
        if (response.statusCode != HttpStatus.ok) {
          await response.drain<void>();
          return null;
        }
        final bytes = BytesBuilder(copy: false);
        await for (final part in response) {
          if (bytes.length + part.length > 65536) return null;
          bytes.add(part);
        }
        return jsonDecode(utf8.decode(bytes.takeBytes()));
      })().timeout(const Duration(seconds: 5));
    } on Exception {
      return null;
    } finally {
      request?.abort();
    }
  }

  Future<DateTime?> lastDownload(String region) async {
    final key = region.toLowerCase();
    if (!const {'na', 'eu'}.contains(key)) return null;
    final known = _downloads[key];
    final directory = cacheDirectory;
    if (known != null || directory == null) return known;
    // The regional file is replaced only after a successful, validated download.
    final stat = await File('${directory.path}/$key.json.gz').stat();
    if (stat.type != FileSystemEntityType.file ||
        stat.size <= 0 ||
        stat.size > 4 * 1024 * 1024) {
      return _downloads[key];
    }
    return _downloads.putIfAbsent(key, () => stat.modified.toUtc());
  }

  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  bool _closed = false;

  final _inFlight = <String, Future<DailyMarketSnapshot?>>{};

  Future<DailyMarketSnapshot?> read(
    String region,
    DateTime now, {
    bool force = false,
  }) {
    final key = region.toLowerCase();
    if (_closed || !const {'na', 'eu'}.contains(key)) return Future.value();
    final running = _inFlight[key];
    if (running != null) {
      // A manual read must bypass even a simultaneous ordinary cache lookup.
      if (force && !_networkReads.contains(key)) {
        return running.then((_) => read(key, now, force: true));
      }
      return running;
    }
    if (!force && _until[key]?.isAfter(now) == true && _pending[key] != null) {
      return _pending[key]!;
    }
    if (force) _networkReads.add(key);
    final task = _load(key, now, force: force)
        .then((value) {
          _until[key] = now.add(
            value == null
                ? const Duration(minutes: 5)
                : const Duration(hours: 1),
          );
          return value;
        })
        .whenComplete(() {
          _inFlight.remove(key);
          _networkReads.remove(key);
        });
    _inFlight[key] = task;
    return _pending[key] = task;
  }

  final _networkReads = <String>{};

  Future<DailyMarketSnapshot?> _load(
    String region,
    DateTime now, {
    required bool force,
  }) async {
    HttpClientRequest? request;
    final directory = cacheDirectory;
    final cache = directory == null
        ? null
        : File('${directory.path}/$region.json.gz');
    DailyMarketSnapshot? fallback;
    if (cache != null) {
      try {
        final stat = await cache.stat();
        final age = now.difference(stat.modified.toUtc());
        if (stat.type == FileSystemEntityType.file &&
            stat.size > 0 &&
            stat.size <= 4 * 1024 * 1024 &&
            !age.isNegative &&
            age <= dailySnapshotAge) {
          fallback = await _parse(
            await cache.readAsBytes(),
            region,
            now,
            fromCache: true,
          );
          if (!force &&
              fallback.items.isNotEmpty &&
              age < const Duration(hours: 1)) {
            return fallback;
          }
        }
      } on Exception {
        /* Fetch a replacement for an unreadable cache. */
      }
    }
    if (_closed) return null;
    _networkReads.add(region);
    try {
      final base =
          endpoint ??
          Uri.https(
            'raw.githubusercontent.com',
            '/Sanitee/black-spirit-life/market-snapshots/v1/',
          );
      var uri = base.resolve('$region.json.gz');
      if (force && endpoint == null) {
        final publication = await _publicationFor(region);
        if (publication?.revision case final revision?) {
          uri = Uri.https(
            'raw.githubusercontent.com',
            '/Sanitee/black-spirit-life/$revision/v1/$region.json.gz',
          );
        }
      }
      final bytes = await (() async {
        request = await _client.getUrl(uri);
        request!.followRedirects = false;
        final response = await request!.close();
        if (response.statusCode != 200) {
          await response.drain<void>();
          return null;
        }
        final buffer = BytesBuilder(copy: false);
        await for (final chunk in response) {
          if (buffer.length + chunk.length > 4 * 1024 * 1024) {
            throw const FormatException('Large market snapshot');
          }
          buffer.add(chunk);
        }
        return buffer.takeBytes();
      })().timeout(const Duration(seconds: 8));
      if (bytes == null || _closed) return fallback;
      final fresh = await _parse(bytes, region, now);
      if (fresh.items.isEmpty) return fallback;
      _downloads[region] = DateTime.now().toUtc();
      if (force) _publications.remove(region);
      if (cache != null && !_closed) {
        final tmp = File(
          '${cache.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
        );
        try {
          await cache.parent.create(recursive: true);
          await tmp.writeAsBytes(bytes, flush: true);
          await tmp.rename(cache.path);
        } on FileSystemException {
          // A read-only or busy cache does not prevent using this download.
        } finally {
          try {
            if (await tmp.exists()) await tmp.delete();
          } on FileSystemException {
            /* best effort */
          }
        }
      }
      return fresh;
    } on Exception {
      return fallback;
    } finally {
      request?.abort();
    }
  }

  static Future<DailyMarketSnapshot> _parse(
    Uint8List bytes,
    String region,
    DateTime now, {
    bool fromCache = false,
  }) => Isolate.run(
    () => decodeDailyMarketSnapshot(bytes, region, now, fromCache: fromCache),
  );
  void close() {
    _closed = true;
    _client.close(force: true);
  }
}
