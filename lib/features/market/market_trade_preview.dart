part of 'market_workspace.dart';

// Quantities for the single-price fallback only. A complete order book
// takes priority and uses every ask in increasing price order.
const _onShelf = {9065: 4648, 9064: 7699, 4918: 46, 5960: 40, 766107: 6};
typedef _Trade = ({ExchangeCurrency coin, ExchangeRoute route});
Map<int, List<_Trade>> _directTrades() {
  final byId = <int, List<_Trade>>{};
  for (final c in exchangeCatalog) {
    for (final r in c.routes) {
      if (r.directVendorSale ||
          r.rewardContainer != null ||
          r.rewards.length != 1 ||
          !r.limit.isRepeatable ||
          r.inputCount <= 0) {
        continue;
      }
      final item = r.rewards.single.item;
      if (item != null && r.rewards.single.quantity > 0) {
        (byId[item.id] ??= []).add((coin: c, route: r));
      }
    }
  }
  return byId;
}

extension _MarketTradeLink on _MarketWorkspaceState {
  Widget _tradeLink(String name) {
    final id = _wallet.currentState?.sources.entries
        .where((e) => e.value.first.route.rewards.single.name == name)
        .firstOrNull
        ?.key;
    if (id == null) return const SizedBox.shrink();
    return _Desk(spec, _itemArtwork).action(
      Icons.swap_horiz_rounded,
      'Compare exchanges',
      () {
        _wallet.currentState!.showItem(
          id,
          count: craftOrSell
              ? (usesExample
                    ? _MarketWorkspaceState._exampleQuantity
                    : ownedFor(inputName).floor())
              : null,
        );
        change(() => section = _MarketSection.currencies);
      },
    );
  }
}

extension _TradeView on _WalletPreviewState {
  int _firstReward() {
    final items = active.routes
        .map((e) => e.rewards.firstOrNull?.item?.id)
        .whereType<int>()
        .where(sources.containsKey)
        .toList();
    items.sort((a, b) => sources[b]!.length.compareTo(sources[a]!.length));
    return items.firstOrNull ?? sources.keys.first;
  }

  Widget _rewardBrowser() {
    final words = search.text.toLowerCase().trim().split(RegExp(r'\s+'));
    final items = <ExchangeItem>[];
    final rank = <int, int>{};
    for (final entry in sources.entries) {
      final item = entry.value.first.route.rewards.single.item!;
      if (!words.every(item.name.toLowerCase().contains)) continue;
      final has = entry.value.any((s) => owned(s.coin) >= s.route.inputCount);
      rank[item.id] =
          (entry.value.any((s) => s.coin == active) ? 0 : 4) +
          (has ? 0 : 2) +
          (_onShelf.containsKey(item.id) ? 0 : 1);
      items.add(item);
    }
    items.sort((a, b) {
      final diff = rank[a.id]!.compareTo(rank[b.id]!);
      return diff == 0 ? a.name.compareTo(b.name) : diff;
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OpenItemSearch(
          controller: search,
          focusNode: focus,
          hint: 'Find an item',
          fontSize: 16,
          fontWeight: FontWeight.w500,
          showIdleUnderline: true,
          onChanged: (_) => refreshTrade(),
          onClear: search.text.isEmpty
              ? null
              : () {
                  search.clear();
                  refreshTrade();
                },
          submit: () {
            if (items.isNotEmpty) showItem(items.first.id);
          },
        ),
        const SizedBox(height: 14),
        Expanded(
          child: items.isEmpty
              ? ui.caption('No matches')
              : ListView.builder(
                  key: ValueKey(('wanted', search.text, active.id)),
                  primary: false,
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final item = items[i], chosen = item.id == wanted;
                    return Material(
                      color: chosen
                          ? ui.p.primary.withAlpha(49)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(5),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: ValueKey('want-${item.id}'),
                        onTap: () => showItem(item.id),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 10,
                            horizontal: 9,
                          ),
                          child: Row(
                            children: [
                              art(item.iconAsset, 37),
                              const SizedBox(width: 13),
                              Expanded(
                                child: Text(
                                  item.name,
                                  style: ui.txt(
                                    16,
                                    weight: chosen
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (chosen)
                                Icon(
                                  Icons.chevron_right,
                                  size: 19,
                                  color: ui.p.primaryBright,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _compareItem(bool tight) {
    final all = [...sources[wanted]!]
      ..sort((a, b) {
        int rank(_Trade s) => s.coin == active
            ? 0
            : owned(s.coin) > 0
            ? 1
            : 2;
        return rank(a).compareTo(rank(b));
      });
    final target = all.first.route.rewards.single;
    final n = int.tryParse(amount.text) ?? 0;
    final quote = books[wanted.toString()] as List?;
    final levels = quote == null
        ? [
            if (_listAt[wanted] case final unit?) [unit, _onShelf[wanted] ?? 0],
          ]
        : [for (final List row in quote[0] as List) row.cast<int>()];
    levels.sort((a, b) => a.first.compareTo(b.first));
    final unit = levels.firstOrNull?.first;
    final stock = _available(levels);
    final canBuy = n > 0 && unit != null && stock >= n;
    final buyTotal = canBuy ? _depth(levels, n) : 0;
    final priceLabel = unit == null
        ? ''
        : canBuy && buyTotal != n * unit
        ? 'From ${_num(unit)} each'
        : '${_num(unit)} each';
    int batches(_Trade s) =>
        (n + s.route.rewards.single.quantity - 1) ~/
        s.route.rewards.single.quantity;
    int spend(_Trade s) => batches(s) * s.route.inputCount;
    int full(_Trade s) => batches(s) * s.route.rewards.single.quantity;
    final routes = <Widget>[];
    for (final s in all) {
      if (!canBuy ||
          spend(s) > owned(s.coin) ||
          full(s) != n ||
          s.route.requirements.isNotEmpty) {
        continue;
      }
      final others =
          s.coin.routes
              .where(
                (r) =>
                    r.requirements.isEmpty &&
                    r.limit.isRepeatable &&
                    r.rewardContainer == null &&
                    r.rewards.length == 1 &&
                    r.rewards.first.item?.id != wanted &&
                    r.inputCount > 0 &&
                    spend(s) % r.inputCount == 0,
              )
              .map((r) => _Redemption(r, spend(s), false, widget.rate, books))
              .where((e) => !e.wait && e.net != null && e.net! > buyTotal)
              .toList()
            ..sort((a, b) => b.net!.compareTo(a.net!));
      if (others.isNotEmpty) {
        routes.add(
          _viaMarket(
            others.first,
            s,
            spend(s),
            target,
            n,
            buyTotal,
            priceLabel,
            tight,
          ),
        );
      }
    }
    Widget source(_Trade s, int i) {
      final need = spend(s), bal = owned(s.coin);
      return Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: ui.clickable(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                art(s.coin.item.iconAsset, 43),
                const SizedBox(width: 13),
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        short(s.coin),
                        style: ui.txt(17, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      ui.caption(
                        '${_num(s.route.inputCount)} for ${_num(s.route.rewards.single.quantity)} ${target.name}',
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _num(need),
                        style: ui.txt(
                          18,
                          color: need <= bal ? ui.p.text : ui.bad,
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (need > bal)
                        MissingCountBadge(missing: (need - bal).toDouble())
                      else
                        InventoryCountBadge(owned: bal.toDouble()),
                    ],
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(_num(full(s)), style: ui.txt(18)),
                      if (full(s) > n) ui.caption('${_num(full(s) - n)} extra'),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Icon(Icons.chevron_right, color: ui.p.textMuted, size: 18),
              ],
            ),
          ),
          () {
            widget.seal.value = s.coin.item.id;
            showItem(null);
          },
          index: i,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 18,
          runSpacing: 12,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 13,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                widget.market.itemSources(
                  target.name,
                  'exchange-item',
                  art(target.iconAsset, 58),
                  quantity: n > 0 ? n : null,
                ),
                Text(target.name, style: ui.txt(24, weight: FontWeight.w800)),
                Text('×', style: ui.muted(20)),
                SizedBox(
                  width: 100,
                  child: TextField(
                    key: const ValueKey('wanted-count'),
                    controller: amount,
                    onChanged: (_) => refreshTrade(),
                    textAlign: TextAlign.center,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(8),
                    ],
                    style: ui.txt(21, color: ui.p.primaryBright),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: false,
                      contentPadding: const EdgeInsets.only(bottom: 5),
                      enabledBorder: UnderlineInputBorder(
                        borderSide: BorderSide(color: ui.p.trimBright),
                      ),
                      focusedBorder: UnderlineInputBorder(
                        borderSide: BorderSide(color: ui.p.primaryBright),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (unit != null)
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (canBuy)
                    ui.money(buyTotal, size: 22)
                  else
                    ui.caption('Market'),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      MarketCountBadges(stock: stock, preorders: null),
                      SilverAmountContent(child: ui.caption(priceLabel)),
                    ],
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 27),
        if (n > 0) ...[
          ...routes,
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text('Direct exchanges', style: ui.txt(23).smallCapsHeading),
              if (studioTrial &&
                  !widget.market.widget.rewards &&
                  widget.market.ids.containsKey(target.name))
                ui.action(
                  Icons.show_chart_rounded,
                  'Price history',
                  () => widget.market._openMarketPage(
                    _MarketSection.browse,
                    item: target.name,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 42, 8),
            child: Row(
              children: [
                const SizedBox(width: 64),
                Expanded(flex: 5, child: ui.caption('Currency')),
                Expanded(
                  flex: 3,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: ui.caption('You spend'),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: ui.caption('You get'),
                  ),
                ),
              ],
            ),
          ),
          for (final (i, s) in all.indexed) source(s, i),
        ] else
          ui.caption('Enter an amount'),
      ],
    );
  }

  Widget _viaMarket(
    _Redemption sell,
    _Trade s,
    int seals,
    ExchangeReward target,
    int n,
    int buyTotal,
    String priceLabel,
    bool tight,
  ) {
    final gain = sell.net! - buyTotal;
    Widget line(String? path, String label, String note, Widget value) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            art(path, 42),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: ui.txt(17, weight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  ui.caption(note),
                ],
              ),
            ),
            const SizedBox(width: 10),
            value,
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: ui.surface(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 16,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.auto_awesome_outlined, size: 20, color: ui.gold),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        'Silver left after buying ${target.name}',
                        style: ui.txt(
                          20,
                          color: ui.gold,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                SilverAmountContent(
                  child: Text(
                    _num(gain),
                    style: ui.txt(25, color: ui.good, weight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 13),
            ui.rule(),
            const SizedBox(height: 5),
            line(
              s.coin.item.iconAsset,
              'Exchange ${_num(seals)} ${short(s.coin)}${short(s.coin).endsWith("Seal") ? "s" : ""}',
              '${_num(sell.trades)} trades',
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  art(sell.art, 32),
                  const SizedBox(width: 8),
                  Text('×${_num(sell.count)}', style: ui.txt(18)),
                ],
              ),
            ),
            line(
              sell.art,
              'Sell ${_num(sell.count)} ${sell.title == "Egg" && sell.count > 1 ? "Eggs" : sell.title}',
              '${_num(_available(sell.levels))} buy orders  ·  ${_num(sell.levels.first.first)}${sell.count > sell.levels.first.last ? " top bid" : " each"}',
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  ui.money(sell.net!, color: ui.good, size: 19),
                  ui.caption('After tax'),
                ],
              ),
            ),
            line(
              target.iconAsset,
              'Buy ${_num(n)} ${target.name}',
              priceLabel,
              ui.money(-buyTotal, size: 19),
            ),
          ],
        ),
        tinted: true,
        padding: EdgeInsets.symmetric(
          vertical: 17,
          horizontal: tight ? 14 : 23,
        ),
      ),
    );
  }
}
