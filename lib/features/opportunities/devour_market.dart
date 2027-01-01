import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../app/state/planner_application_controller.dart';
import '../../data/market/shared_market_repository.dart';
import '../../domain/devour/devour_plan.dart';

/// The other six icons are already part of Processing's item catalog.
String? devourArtwork(String id) => switch (id) {
  '767102' || '760738' => 'assets/opportunities/items/$id.webp',
  _ => null,
};

/// An isolated subscription for the open Devour calculator. All network
/// limits, cache reuse and in-flight sharing belong to the app's broker.
/// Closing this panel must never stop an overlapping Market or Planner check.
final class DevourMarket extends ChangeNotifier {
  DevourMarket(this._broker, this._app) {
    _region = _activeRegion;
    _inventory = _app.active.state.value.inventory;
    _owned = _readOwned(_inventory);
    _signals = Listenable.merge([
      _app.activeMode,
      for (final mode in _app.modes.values) mode.state,
    ])..addListener(_onState);
    _receipts = _broker.receipts.listen((r) {
      if (!_closed &&
          !loading &&
          r.part == SharedMarketPart.orderBook &&
          _keys.contains(r.key)) {
        _publish();
      }
    });
  }

  final SharedMarketRepository _broker;
  final PlannerApplicationController _app;
  late final Listenable _signals;
  late final StreamSubscription<SharedMarketReceipt> _receipts;
  late Map<String, double> _inventory;
  late Map<String, int> _owned;
  late String _region;
  Set<SharedMarketKey> _keys = const {};
  Map<String, OpportunityMarketItem> _items = const {};
  Set<String> _missing = const {}, _stale = const {}, _failed = const {};
  final _pending = <SharedMarketKey, _BookRequest>{};
  Completer<void>? _operation;
  Timer? _delay, _expiry;
  bool _closed = false;
  int _start = 0, _target = 0;

  String get _activeRegion =>
      _app.active.state.value.market.region.toLowerCase();
  String get region => _region;
  DateTime get now => _broker.now;
  Duration get maxAge => sharedMarketFreshness;
  bool get loading => _operation != null;
  Map<String, int> get owned => _owned;

  /// Only complete, current books. An empty ask list is a confirmed zero.
  Map<String, OpportunityMarketItem> get items => _items;
  Set<String> get staleIds => _stale;
  Set<String> get missingIds => _missing;
  Set<String> get emptyIds => {
    for (final e in _items.entries)
      if (e.value.asks!.isEmpty) e.key,
  };
  bool get incomplete => _missing.isNotEmpty || _stale.isNotEmpty;

  /// Refresh may fail while an older, still usable book exists.
  Set<String> get failedIds => _failed;

  static Map<String, int> _readOwned(Map<String, double> inventory) {
    final names = {
      for (final e in devourItemNames.entries) e.value.toLowerCase(): e.key,
    };
    final amounts = {for (final id in devourItemNames.keys) id: 0};
    for (final e in inventory.entries) {
      final id = names[e.key.trim().toLowerCase()];
      if (id != null && e.value.isFinite && e.value > 0) {
        amounts[id] = e.value.floor();
      }
    }
    return Map.unmodifiable(amounts);
  }

  void _onState() {
    final inventory = _app.active.state.value.inventory;
    final previous = _owned;
    if (!identical(_inventory, inventory)) {
      _inventory = inventory;
      _owned = _readOwned(inventory);
    }
    if (_region != _activeRegion) {
      unawaited(load(_start, _target));
    } else if (!mapEquals(previous, _owned)) {
      notifyListeners();
    }
  }

  /// Stack edits that use the same tiers share the running operation. On a
  /// tier change, retain overlapping requests and release only unused books.
  Future<void> load(
    int start,
    int target, {
    bool forceRefresh = false,
    Duration debounce = Duration.zero,
  }) {
    if (_closed) return Future.value();
    _start = start;
    _target = target;
    final region = _activeRegion;
    final keys = {
      if (start >= 100 && target > start && target <= 350)
        for (final id in devourMarketIds(start, target))
          SharedMarketKey(region: region, itemId: id),
    };
    if (_region == region &&
        setEquals(_keys, keys) &&
        loading &&
        (!forceRefresh || _delay == null)) {
      return _operation!.future;
    }

    _delay?.cancel();
    _delay = null;
    _operation?.complete();
    if (_region != region) _failed = const {};
    _region = region;
    _keys = keys;
    for (final key in _pending.keys.toList()) {
      if (!keys.contains(key)) _pending.remove(key)!.cancel.cancel();
    }
    // Recalculating within a covered tier must not flash a loading state.
    final at = now;
    if (keys.isEmpty ||
        (!forceRefresh &&
            keys.every(
              (key) => _broker.cachedItem(key)?.bookIsFresh(at, maxAge) == true,
            ))) {
      _failed = Set.unmodifiable(
        _failed.where(
          (id) => keys.contains(SharedMarketKey(region: region, itemId: id)),
        ),
      );
      _operation = null;
      _publish();
      return Future.value();
    }

    _failed = const {};
    final current = _operation = Completer<void>();
    void run() async {
      _delay = null;
      final results = await Future.wait([
        for (final key in keys) _request(key, forceRefresh),
      ]);
      if (_closed || _operation != current) return;
      _failed = Set.unmodifiable(results.whereType<String>());
      _operation = null;
      current.complete();
      _publish();
    }

    if (debounce > Duration.zero && !forceRefresh) {
      _delay = Timer(debounce, run);
    } else {
      run();
    }
    _publish();
    return current.future;
  }

  Future<String?> _request(SharedMarketKey key, bool forceRefresh) {
    final existing = _pending[key];
    if (existing != null) return existing.result;
    final request = _pending[key] = _BookRequest();
    return request.result = _broker
        .fetch(
          bookKeys: [key],
          maxAge: maxAge,
          forceRefresh: forceRefresh,
          userInitiated: forceRefresh,
          cancellationToken: request.cancel.token,
        )
        .then<String?>(
          (batch) => batch.items.containsKey(key) ? null : key.itemId,
          onError: (Object _) => key.itemId,
        )
        .whenComplete(() {
          if (_pending[key] == request) _pending.remove(key);
        });
  }

  void _publish() {
    _expiry?.cancel();
    final at = now;
    final fresh = <String, OpportunityMarketItem>{};
    final missing = <String>{}, stale = <String>{};
    DateTime? next;
    for (final key in _keys) {
      final item = _broker.cachedItem(key);
      if (item == null ||
          item.asks == null ||
          item.bids == null ||
          item.bookFetchedAt == null) {
        missing.add(key.itemId);
      } else if (!item.bookIsFresh(at, maxAge)) {
        stale.add(key.itemId);
      } else {
        // Keep stock badges and the optimizer on the same book, even when
        // a separate summary quote has a newer stock total.
        fresh[key.itemId] = OpportunityMarketItem(
          itemId: key.itemId,
          asks: item.asks,
          bids: item.bids,
          bookFetchedAt: item.bookFetchedAt,
        );
        final expires = item.bookFetchedAt!.add(maxAge);
        if (next == null || expires.isBefore(next)) next = expires;
      }
    }
    _items = Map.unmodifiable(fresh);
    _missing = Set.unmodifiable(missing);
    _stale = Set.unmodifiable(stale);
    if (next != null) {
      _expiry = Timer(
        next.difference(at) + const Duration(milliseconds: 1),
        _publish,
      );
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _signals.removeListener(_onState);
    unawaited(_receipts.cancel());
    _delay?.cancel();
    _expiry?.cancel();
    _operation?.complete();
    _operation = null;
    for (final entry in _pending.values) {
      entry.cancel.cancel();
    }
    _pending.clear();
    super.dispose();
  }
}

final class _BookRequest {
  final cancel = MarketCancellationController();
  late final Future<String?> result;
}
