import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import '../../domain/market/market_cancellation.dart';
import '../../domain/market/shared_market_models.dart';

typedef MarketActivitySample = ({
  DateTime at,
  int? stock,
  int? total,
  int? price,
});

/// Reuses the provider connection while one cancellable scan checks several groups.
class MarketActivityConnection {
  MarketActivityConnection(this.token, {int batchSize = 8})
    : _batchSize = batchSize.clamp(1, 24) {
    unawaited(token.whenCancelled.then((_) => close()));
  }
  final MarketCancellationToken token;
  int _batchSize;
  HttpClient? _client;

  HttpClient get _http {
    token.throwIfCancelled();
    return _client ??= HttpClient()
      ..connectionTimeout = const Duration(seconds: 6);
  }

  void close() {
    _client?.close(force: true);
    _client = null;
  }
}

/// BDOLytics' six-month view supplies daily readings for all three graph ranges.
class MarketActivityArchive {
  MarketActivityArchive({Uri? endpoint})
    : _endpoint =
          endpoint ??
          Uri.https('bdolytics.com', '/api/trpc/market.getMarketItem');
  final Uri _endpoint;
  DateTime? _resumeAt;
  bool _retryable = false;

  DateTime? get retryAfter => _retryable ? _resumeAt : null;

  bool _supportsBatch = true;

  Future<Map<SharedMarketKey, List<MarketActivitySample>>> fetch(
    Set<SharedMarketKey> keys,
    MarketCancellationToken token, {
    MarketActivityConnection? connection,
  }) async {
    final result = <SharedMarketKey, List<MarketActivitySample>>{};
    bool paused() => _resumeAt?.isAfter(DateTime.now()) ?? false;
    if (keys.isEmpty || paused()) return result;
    final transport = connection ?? MarketActivityConnection(token);
    final client = transport._http;
    const timeout = Duration(seconds: 8);
    void pause(
      String? retryAfter,
      int defaultSeconds, {
      bool retryable = true,
    }) {
      var until = DateTime.now().add(
        Duration(seconds: int.tryParse(retryAfter ?? '') ?? defaultSeconds),
      );
      if (retryAfter != null && int.tryParse(retryAfter) == null) {
        try {
          until = HttpDate.parse(retryAfter);
        } on FormatException {
          // Keep the default wait.
        }
      }
      final alreadyPaused = paused();
      _retryable = retryable && (!alreadyPaused || _retryable);
      if (_resumeAt == null || until.isAfter(_resumeAt!)) _resumeAt = until;
    }

    void reduceBatch(int rejected) {
      if (rejected > 8) {
        transport._batchSize = 8;
      } else {
        _supportsBatch = false;
      }
    }

    Future<bool> read(List<SharedMarketKey> group) async {
      token.throwIfCancelled();
      final batch = group.length > 1;
      final inputs = [
        for (final key in group)
          {
            'language': 'en',
            'region': key.region.toUpperCase(),
            'itemId': int.parse(key.itemId),
            'timespan': 180,
          },
      ];
      final method = _endpoint.pathSegments.last;
      final uri = _endpoint.replace(
        pathSegments: [
          ..._endpoint.pathSegments.take(_endpoint.pathSegments.length - 1),
          List.filled(group.length, method).join(','),
        ],
        queryParameters: {
          if (batch) 'batch': '1',
          'input': jsonEncode(
            batch
                ? {for (var i = 0; i < inputs.length; i++) '$i': inputs[i]}
                : inputs.single,
          ),
        },
      );
      final request = await client.getUrl(uri).timeout(timeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(timeout);
      final code = response.statusCode;
      if (code == 429 || code == 503) {
        pause(response.headers.value(HttpHeaders.retryAfterHeader), 60);
        transport.close();
        return true;
      }
      if (batch && {400, 404, 405, 413, 414}.contains(code)) {
        await response.drain<void>().timeout(timeout);
        reduceBatch(group.length);
        return false;
      }
      if (code != 200 && code != 207) {
        await response.drain<void>().timeout(timeout);
        if (code != 400 && code != 404) pause(null, 30, retryable: code >= 500);
        return true;
      }
      final body = await utf8.decoder.bind(response).join().timeout(timeout);
      token.throwIfCancelled();
      final decoded = await _readActivityResponse(body, group);
      token.throwIfCancelled();
      if (batch && !decoded.supported) {
        reduceBatch(group.length);
        return false;
      }
      if (decoded.backoff) {
        pause(response.headers.value(HttpHeaders.retryAfterHeader), 60);
      }
      result.addAll(decoded.rows);
      return true;
    }

    final pending = keys.toList();
    try {
      for (var offset = 0; offset < pending.length && !paused();) {
        final count = _supportsBatch
            ? (pending.length - offset).clamp(1, transport._batchSize)
            : 1;
        if (await read(pending.sublist(offset, offset + count))) {
          offset += count;
        }
      }
    } on IOException {
      transport.close();
      token.throwIfCancelled();
      pause(null, 30);
    } on TimeoutException {
      transport.close();
      token.throwIfCancelled();
      pause(null, 30);
    } on FormatException {
      pause(null, 30, retryable: false);
    } finally {
      if (connection == null) transport.close();
    }
    return result;
  }
}

typedef _ArchiveReply = ({
  Map<SharedMarketKey, List<MarketActivitySample>> rows,
  bool supported,
  bool backoff,
});

Future<_ArchiveReply> _readActivityResponse(
  String body,
  List<SharedMarketKey> group,
) async {
  if (body.length >= 96000) {
    return Isolate.run(() => _decodeActivityResponse(body, group));
  }
  return _decodeActivityResponse(body, group);
}

_ArchiveReply _decodeActivityResponse(
  String body,
  List<SharedMarketKey> group,
) {
  final raw = jsonDecode(body);
  final batches = group.length == 1 ? [raw] : raw;
  if (batches is! List || batches.length != group.length) {
    return (rows: {}, supported: false, backoff: false);
  }
  final result = <SharedMarketKey, List<MarketActivitySample>>{};
  var backoff = false;
  for (var i = 0; i < group.length; i++) {
    final entry = batches[i];
    if (entry case {'error': {'data': {'httpStatus': final int status}}}) {
      if (status == 429 || status >= 500) backoff = true;
      continue;
    }
    final samples = _activitySamples(entry, group[i]);
    if (samples.isNotEmpty) result[group[i]] = samples;
  }
  return (rows: result, supported: true, backoff: backoff);
}

List<MarketActivitySample> decodeMarketActivity(
  String body,
  SharedMarketKey key,
) {
  return _activitySamples(jsonDecode(body), key);
}

List<MarketActivitySample> _activitySamples(
  Object? envelope,
  SharedMarketKey key,
) {
  if (envelope case {
    'result': {
      'data': {'itemId': final int id, 'enhancementLevels': final List levels},
    },
  } when id.toString() == key.itemId) {
    for (final level in levels) {
      if (level case {
        'enhancementLevel': final int subId,
        'history': final List rows,
      } when subId == key.subId) {
        final samples = <MarketActivitySample>[];
        for (final row in rows) {
          if (row is! Map || row['time'] is! String) continue;
          final time = row['time'] as String;
          // The provider returns UTC sample times without a zone.
          final utc = _zone.hasMatch(time) ? time : '${time}Z';
          final at = DateTime.tryParse(utc)?.toUtc();
          final stock = row['inStock'], total = row['totalTrades'];
          final available = stock is int && stock >= 0 ? stock : null;
          final traded = total is int && total >= 0 ? total : null;
          final rawPrice = row['price'];
          final price = rawPrice is int && rawPrice > 0 ? rawPrice : null;
          if (at != null &&
              (available != null || traded != null || price != null)) {
            samples.add((
              at: at,
              stock: available,
              total: traded,
              price: price,
            ));
          }
        }
        return samples;
      }
    }
  }
  return [];
}

final _zone = RegExp(r'(?:Z|[+-]\d{2}:?\d{2})$', caseSensitive: false);
