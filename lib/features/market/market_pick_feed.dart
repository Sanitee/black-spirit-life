part of 'market_workspace.dart';

/// One complete regional file per calculation. A missing item in a valid
/// file stays missing, even if the packaged example happened to price it.
class _PickFeed {
  String? region;
  Map? books;
  String? label;
  DailyMarketSnapshot? _snapshot;
  DateTime? _oldest;
  int _revision = 0;
  bool _loading = false;

  void cancel() => _revision++;

  Future<bool> read(_MarketWorkspaceState market, {bool force = false}) async {
    final key = market.region;
    if (region != key) {
      region = key;
      _snapshot = null;
      books = null;
      label = null;
    } else if (_loading) {
      return false;
    }
    final request = ++_revision;
    bool current() =>
        request == _revision && market.mounted && market.region == key;
    _loading = true;
    try {
      return await _load(market, key, force, current);
    } finally {
      if (request == _revision) _loading = false;
    }
  }

  Future<bool> _load(
    _MarketWorkspaceState market,
    String key,
    bool force,
    bool Function() current,
  ) async {
    try {
      // Re-entry uses DailyMarketFeed's existing one-hour cache and shares
      // outstanding requests with the rest of Market. No additional timer.
      final now = market.today;
      final file = await market.dailyFeed.read(key, now, force: force);
      if (!current()) return false;
      if (file != null && file.items.isNotEmpty) {
        if (identical(file, _snapshot) &&
            now.difference(_oldest!) <= dailySnapshotAge) {
          return false;
        }
        final quote = await compute(_pickOrderBooks, (file, now));
        if (!current()) return false;
        if (quote != null) {
          _snapshot = file;
          _oldest = quote.at;
          books = quote.books;
          final at = quote.at.toLocal();
          String two(int n) => n.toString().padLeft(2, '0');
          final source = file.fromCache ? 'Saved' : 'GitHub';
          label =
              '$source ${key.toUpperCase()} prices  ·  '
              '${two(at.day)}.${two(at.month)}.${at.year}  ${two(at.hour)}:${two(at.minute)}';
          return true;
        }
      }
    } on Exception {
      // A failed download can still use the explicitly dated EU example.
    }
    if (!current()) return false;
    final fallback = key == 'eu' ? await _loadTrialBooks() : null;
    if (!current()) return false;
    _snapshot = null;
    books = fallback;
    label = null;
    return true;
  }

  Widget status(
    _Desk ui,
    _MarketWorkspaceState market,
    VoidCallback retry,
    VoidCallback inventory,
  ) {
    final code = market.region.toUpperCase();
    return Center(
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          ui.caption(
            _loading ? 'Reading $code prices…' : '$code prices unavailable',
          ),
          if (!_loading)
            ui.action(Icons.refresh_rounded, 'Refresh picks', retry),
          ui.action(Icons.refresh_rounded, 'Live inventory', inventory),
          market.regionSwitch,
        ],
      ),
    );
  }
}

// Sort by executable price, never by the order in which the source listed
// the levels. Use the oldest included reading for the conservative timestamp.
({Map<String, List> books, DateTime at})? _pickOrderBooks(
  (DailyMarketSnapshot, DateTime) input,
) {
  final (file, now) = input;
  final books = <String, List>{};
  DateTime? oldest;
  final yesterday = now.subtract(const Duration(days: 1));
  List<List<int>> levels(List<OpportunityMarketLevel> rows, int direction) => [
    for (final row in rows) [row.price, row.quantity],
  ]..sort((a, b) => direction * a[0].compareTo(b[0]));
  for (final entry in file.items.entries) {
    final item = entry.value;
    if (!item.bookIsFresh(now, dailySnapshotAge)) continue;
    final at = item.bookFetchedAt!;
    if (oldest == null || at.isBefore(oldest)) oldest = at;
    final sales = file.sales(entry.key, yesterday);
    books[entry.key] = [
      levels(item.asks!, 1),
      levels(item.bids!, -1),
      if (sales.contains(null))
        null
      else
        sales.cast<int>().reduce((a, b) => a + b),
    ];
  }
  return oldest == null ? null : (books: books, at: oldest);
}
