part of 'market_workspace.dart';

extension _RewardsNavigation on _MarketWorkspaceState {
  Widget _treasureHeading() {
    final ui = _Desk(spec, _itemArtwork);
    final db = treasure.catalog!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Treasure crafts',
          titleFontSize: studioTrial ? 33 : null,
          prioritizeTitle: true,
          trailing: ui.choice(
            'Bowl recipe',
            false,
            () => _showBowlGuide(db.bowl),
            icon: _treasureArt(db.bowl['name'], 30, openInfo: false),
          ),
        ),
        const SizedBox(height: 17),
        Wrap(
          spacing: 24,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final skill in ['Cooking', 'Alchemy'])
                  ui.choice(
                    skill,
                    treasure.skills.contains(skill),
                    () => _treasureFilter(() {
                      if (!treasure.skills.remove(skill)) {
                        treasure.skills.add(skill);
                      }
                    }),
                    icon: AppVectorGlyph(
                      skill == 'Cooking' ? 'pot' : 'flask',
                      size: 20,
                    ),
                  ),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final inv in [true, false])
                  ui.choice(
                    inv ? 'Inventory' : 'Market',
                    inv ? treasure.inventory : treasure.market,
                    () => _treasureFilter(() {
                      if (inv) {
                        treasure.inventory = !treasure.inventory;
                      } else {
                        treasure.market = !treasure.market;
                      }
                    }),
                    icon: Icon(
                      (inv ? treasure.inventory : treasure.market)
                          ? Icons.check_box
                          : Icons.check_box_outline_blank,
                      size: 18,
                      color: (inv ? treasure.inventory : treasure.market)
                          ? spec.palette.primaryBright
                          : spec.palette.textMuted,
                    ),
                  ),
              ],
            ),
            if (treasure.market) ...[regionSwitch, _priceRefreshMenu()],
          ],
        ),
        const SizedBox(height: 14),
      ],
    );
  }

  Widget _treasurePreviewRow(_CraftCapacity p, VoidCallback onTap) {
    final ui = _Desk(spec, _itemArtwork), name = p.recipe.name;
    final level = p.recipe.level;
    final previews = studioTrial && !treasure.market;
    return itemSources(
      name,
      'treasure',
      ui.clickable(
        Padding(
          padding: previews
              ? const EdgeInsets.symmetric(horizontal: 11, vertical: 8)
              : const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
          child: Row(
            children: [
              _treasureArt(name, 48),
              SizedBox(width: previews ? 11 : 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: ui.txt(17, weight: FontWeight.w700)),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: previews ? 8 : 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('$level+', style: ui.muted(14)),
                        if (treasure.market)
                          ..._craftMoneyTags(p)
                        else if (previews)
                          // Keep the ingredients together when the level needs
                          // its own line at larger text sizes.
                          Wrap(
                            spacing: 4,
                            runSpacing: 5,
                            children: [
                              for (final item in p.inputs.keys)
                                _treasureArt(item, 32, openInfo: false),
                            ],
                          )
                        else
                          for (final item in p.inputs.keys)
                            _treasureArt(item, 24, openInfo: false),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(width: previews ? 8 : 10),
              if (treasure.active)
                Text(
                  p.available.isInfinite ? 'NPC' : _capacityText(p),
                  style: ui.txt(
                    19,
                    color: p.available > 0 ? ui.gold : ui.p.textMuted,
                  ),
                ),
              SizedBox(width: previews ? 6 : 9),
              Icon(
                treasure.open == name ? Icons.expand_less : Icons.expand_more,
                size: 19,
                color: ui.p.textMuted,
              ),
            ],
          ),
        ),
        onTap,
        active: treasure.open == name,
        key: ValueKey('skill-recipe-$name'),
      ),
      recipeMode: p.recipe.skill == 'Cooking'
          ? CraftMode.cooking
          : CraftMode.alchemy,
      openRecipeCalculator: () => _openRecipeCalculator(p.recipe),
    );
  }

  Widget rewardNavigation() {
    final entries = widget.rewards
        ? [
            (_MarketSection.currencies, 'Exchanges', Icons.swap_horiz_rounded),
            (_MarketSection.imperial, 'Imperial', Icons.inventory_2_outlined),
            (_MarketSection.treasure, 'Treasure', Icons.diamond_outlined),
          ]
        : [
            (_MarketSection.picks, 'Market picks', Icons.auto_awesome_outlined),
            if (_trial)
              (_MarketSection.assistant, 'Assistant', Icons.auto_awesome),
            (_MarketSection.browse, 'Browse', Icons.search),
            if (!_trial)
              (_MarketSection.craft, 'Craft or sell', Icons.balance_rounded),
            if (previewMarketExchange) ...[
              (_MarketSection.imperial, 'Imperial', Icons.inventory_2_outlined),
              (
                _MarketSection.currencies,
                'Exchanges',
                Icons.swap_horiz_rounded,
              ),
            ],
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (target, title, icon) in entries)
          Padding(
            padding: EdgeInsets.only(
              bottom: 8,
              top: previewMarketExchange && target == _MarketSection.imperial
                  ? 14
                  : 0,
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (!studioTrial &&
                    spec.isSakuraNightGarden &&
                    section == target)
                  const Positioned(
                    top: 0,
                    bottom: 0,
                    right: -16,
                    width: 28,
                    child: IgnorePointer(
                      child: CustomPaint(painter: SakuraNavigationTabPainter()),
                    ),
                  ),
                AppButton(
                  key: ValueKey('page-${target.name}'),
                  role: AppButtonRole.sidebarNavigation,
                  selected: section == target,
                  minimumSize: const Size(0, 51),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  onPressed: () {
                    if (section == target) return;
                    if (studioTrial) {
                      _openMarketPage(target);
                      return;
                    }
                    change(() {
                      _clearItem();
                      if (target == _MarketSection.craft) {
                        _searchDelay?.cancel();
                        browseSearchController.clear();
                        browseFocus.unfocus();
                        selected = null;
                        browseQuery = '';
                      }
                      section = target;
                    });
                  },
                  child: Row(
                    children: [
                      if (target == _MarketSection.assistant)
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: spec.palette.primaryBright.withAlpha(170),
                            ),
                            gradient: RadialGradient(
                              colors: [
                                spec.palette.primaryBright.withAlpha(210),
                                spec.palette.primary.withAlpha(60),
                              ],
                            ),
                          ),
                          child: Image.asset(
                            BetaUpdateIndicator.still,
                            excludeFromSemantics: true,
                          ),
                        )
                      else
                        Icon(
                          icon,
                          size: 20,
                          color: section == target
                              ? spec.palette.text
                              : spec.palette.textMuted,
                        ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: studioTrial ? 3 : 1,
                          overflow: studioTrial
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                          softWrap: studioTrial,
                          style: const TextStyle().smallCapsHeading.copyWith(
                            fontSize: 16.5,
                            color: spec.palette.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// The preview only quotes rewards observed in the EU snapshot.
const _sellTo = {
  9064: [
    [17300, 10000],
  ],
  9065: [
    [24900, 1000],
    [23400, 1000],
    [23300, 12726],
    [21800, 1000],
    [21700, 2000],
    [21600, 15043],
  ],
  5861: [
    [250000, 4526],
    [249000, 10],
    [248000, 5],
    [244000, 5],
    [233000, 5],
    [227000, 20],
  ],
  5960: [
    [204000, 11710],
    [203000, 5840],
    [202000, 10000],
    [201000, 15000],
    [200000, 20000],
    [199000, 45211],
    [198000, 95430],
  ],
};
const _listAt = {
  9064: 20000,
  9065: 25000,
  4918: 4200000,
  5960: 225000,
  766107: 4860000,
};

class _Redemption {
  _Redemption(this.route, this.balance, this.listing, this.rate, this.books);
  final int rate;
  final Map books;
  List? get quote => books[id.toString()] as List?;
  final ExchangeRoute route;
  final int balance;
  final bool listing;
  ExchangeLimit get limit => route.limit;
  int get cost => route.inputCount;
  // An unconfirmed exchange with an additional condition (e.g. conflicting
  // published seal costs) cannot promise a total in this read-only preview.
  bool get requiresCheck =>
      limit.kind == ExchangeLimitKind.limited && route.requirements.isNotEmpty;
  int get trades =>
      math.min(balance ~/ cost, limit.maximum ?? (balance ~/ cost));
  ExchangeReward get gift => route.rewards.first;
  String get title =>
      route.rewardContainer?.name ??
      route.rewards.map((e) => e.name).join(' + ');
  String? get art => route.rewardContainer?.iconAsset ?? gift.iconAsset;
  int get count => trades * (route.rewardContainer == null ? gift.quantity : 1);
  int? get id => route.rewards.length == 1 ? gift.item?.id : null;
  late final List<List<int>> levels = quote == null
      ? (_sellTo[id] ?? const [])
      : [for (final List level in quote![1] as List) level.cast<int>()];
  int? get ask => quote == null
      ? _listAt[id]
      : ((quote![0] as List).firstOrNull as List?)?[0];
  bool get wait => ask != null && (listing || levels.isEmpty);
  int? get net {
    if (count == 0 || !limit.isRepeatable || route.rewardContainer != null) {
      return null;
    }
    if (wait) return marketNetSilver(ask! * count, rate);
    if (levels.isNotEmpty && count <= _available(levels)) {
      return marketNetSilver(_depth(levels, count), rate);
    }
    return null;
  }
}

class _WalletPreview extends StatefulWidget {
  const _WalletPreview({
    super.key,
    required this.controller,
    required this.art,
    required this.seal,
    required this.rate,
    required this.market,
  });
  final OpportunitiesController? controller;
  final _MarketWorkspaceState market;
  final int rate;
  final _Art art;
  final ValueNotifier<int> seal;
  @override
  State<_WalletPreview> createState() => _WalletPreviewState();
}

class _WalletPreviewState extends State<_WalletPreview> {
  late _Desk ui;
  final search = TextEditingController(), focus = FocusNode();
  final coins = TextEditingController();
  final scroll = ScrollController();
  final amount = TextEditingController();
  int? wanted;
  void refreshTrade() => setState(() {});
  final sources = _directTrades();
  Map books = const {};
  ({int id, int count})? comparison;

  // What the delivery could earn is a calculation, not an owned balance.
  // Only edits in the regular wallet go through the shared save controller.
  void compareSeals(int id, int count) {
    if (widget.controller == null) {
      balances[id] = count;
    } else {
      comparison = (id: id, count: count);
    }
    if (widget.seal.value == id) onSelection();
  }

  void clearComparison() {
    if (comparison == null) return;
    setState(() {
      comparison = null;
      coins.text = owned(active).toString();
    });
  }

  void editBalance(String text) {
    final value = int.tryParse(text) ?? 0;
    final selected = active;
    final controller = widget.controller;
    if (comparison != null) {
      setState(() => comparison = (id: selected.item.id, count: value));
    } else if (controller == null) {
      setState(() => balances[selected.item.id] = value);
    } else if (controller.preferencesLoaded && !controller.loading) {
      controller.change((p) => p.owned[selected.id] = value);
    }
  }

  void showItem(int? id, {int? count}) {
    setState(() {
      wanted = id;
      search.clear();
      findOpen = false;
      if (id != null) {
        final choices = sources[id]!;
        final source =
            choices.where((s) => s.coin == active).firstOrNull ?? choices.first;
        final held = _Redemption(
          source.route,
          owned(source.coin),
          false,
          widget.rate,
          books,
        );
        amount.text =
            (count ?? (held.count > 0 ? held.count : held.gift.quantity))
                .toString();
      }
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  // Disposable balances for the isolated preview, never written to the user's wallet.
  final balances = _trial
      ? <int, int>{}
      : {
          890061: 300,
          890062: 300,
          890063: 63,
          9780: 860,
          9781: 125,
          66771: 1250,
        };
  bool ownedOnly = false, listing = false, findOpen = false;
  String? expanded;
  int owned(ExchangeCurrency c) =>
      widget.controller?.balanceFor(c) ?? balances[c.item.id] ?? 0;
  ExchangeCurrency get active => exchangeCatalog.firstWhere(
    (e) => e.item.id == widget.seal.value,
    orElse: () => exchangeCatalog.first,
  );

  Map<String, int>? _lastBalances;
  String? _lastError;
  void _syncWallet() {
    final controller = widget.controller;
    if (controller == null || controller.loading) return;
    // Market quotes change frequently and should never interrupt typing.
    final values = {for (final c in exchangeCatalog) c.id: owned(c)};
    if (mapEquals(_lastBalances, values) &&
        _lastError == controller.saveError) {
      return;
    }
    _lastBalances = values;
    _lastError = controller.saveError;
    final value = owned(active);
    if (comparison == null && (int.tryParse(coins.text) ?? 0) != value) {
      coins.text = value.toString();
    }
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    coins.text = owned(active).toString();
    widget.seal.addListener(onSelection);
    widget.controller?.addListener(_syncWallet);
    if (_trial) {
      _loadTrialBooks().then((data) {
        if (mounted) setState(() => books = data);
      });
    }
  }

  @override
  void didUpdateWidget(_WalletPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    oldWidget.controller?.removeListener(_syncWallet);
    widget.controller?.addListener(_syncWallet);
    _lastBalances = null;
    comparison = null;
    coins.text = owned(active).toString();
  }

  void onSelection() {
    setState(() {
      if (comparison?.id != active.item.id) comparison = null;
      coins.text = (comparison?.count ?? owned(active)).toString();
      expanded = null;
      listing = false;
      search.clear();
      ownedOnly = false;
      findOpen = false;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_syncWallet);
    widget.seal.removeListener(onSelection);
    amount.dispose();
    search.dispose();
    focus.dispose();
    coins.dispose();
    scroll.dispose();
    super.dispose();
  }

  String short(ExchangeCurrency c) =>
      c.item.name.startsWith('Imperial Reward Seal - [')
      ? '${c.item.name.split('[').last.replaceAll(']', '')} Seal'
      : c.item.name;
  Widget art(String? path, double size) => path == null
      ? Icon(Icons.redeem, size: size * .8, color: ui.gold)
      : Image.asset(
          path,
          width: size,
          height: size,
          filterQuality: FilterQuality.high,
          fit: BoxFit.contain,
        );

  @override
  Widget build(BuildContext context) {
    ui = _Desk(context.visualTheme, widget.art);
    final list = findExchangeCurrencies(
      search.text,
      owned: owned,
    ).where((c) => !ownedOnly || owned(c) > 0).toList();
    list.sort((a, b) {
      int rank(ExchangeCurrency c) => owned(c) == 0
          ? 2
          : (c.item.id >= 890061 && c.item.id <= 890066 ? 0 : 1);
      return rank(a) != rank(b)
          ? rank(a).compareTo(rank(b))
          : a.item.name.compareTo(b.item.name);
    });
    final selected = active;
    final value = comparison?.count ?? owned(selected);
    final controller = widget.controller;
    final loading = controller?.loading ?? false;
    final unavailable = controller != null && !controller.preferencesLoaded;
    final rewards = [
      for (final r in selected.routes)
        _Redemption(r, value, listing, widget.rate, books),
    ];
    rewards.sort((a, b) {
      int rank(_Redemption r) => r.net == null
          ? -2
          : r.wait && !listing
          ? -1
          : r.net!;
      final order = rank(b).compareTo(rank(a));
      if (order != 0) return order;
      return a.cost.compareTo(b.cost);
    });
    final best = rewards
        .where((e) => e.net != null && (!e.wait || listing))
        .firstOrNull;
    final highlighted = best ?? rewards.where((e) => e.net != null).firstOrNull;
    return LayoutBuilder(
      builder: (context, b) {
        final logical = b.maxWidth / MediaQuery.textScalerOf(context).scale(1);
        final narrow = logical < 830, medium = logical < 1050;
        final chooser = Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            ui.choice('By currency', wanted == null, () => showItem(null)),
            ui.choice(
              'By item',
              wanted != null,
              () => showItem(_firstReward()),
            ),
          ],
        );
        final results = wanted != null
            ? _rewardBrowser()
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 302,
                        child: OpenItemSearch(
                          controller: search,
                          focusNode: focus,
                          hint: 'Find currency or reward',
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          showIdleUnderline: true,
                          onChanged: (_) => setState(() {}),
                          onClear: search.text.isEmpty
                              ? null
                              : () {
                                  search.clear();
                                  setState(() {});
                                },
                          submit: () {
                            if (list.isNotEmpty) {
                              widget.seal.value = list.first.item.id;
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 7,
                    children: [
                      ui.choice(
                        'All',
                        !ownedOnly,
                        () => setState(() => ownedOnly = false),
                      ),
                      ui.choice(
                        'Owned',
                        ownedOnly,
                        () => setState(() => ownedOnly = true),
                        icon: Icon(
                          Icons.account_balance_wallet_outlined,
                          size: 17,
                          color: ui.p.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 17),
                  Expanded(
                    child: list.isEmpty
                        ? ui.caption('No matches')
                        : ListView.builder(
                            primary: false,
                            key: ValueKey((search.text, ownedOnly)),
                            itemCount: list.length,
                            itemBuilder: (context, i) {
                              final c = list[i];
                              final chosen = c.id == selected.id;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (i > 0 &&
                                      owned(c) == 0 &&
                                      owned(list[i - 1]) > 0)
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        2,
                                        18,
                                        4,
                                        12,
                                      ),
                                      child: Row(
                                        children: [
                                          Text(
                                            'Other currencies',
                                            style: ui.muted(15),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(child: ui.rule()),
                                        ],
                                      ),
                                    ),
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Material(
                                      color: chosen
                                          ? ui.p.primary.withAlpha(49)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                      clipBehavior: Clip.antiAlias,
                                      child: InkWell(
                                        key: ValueKey(
                                          c.item.id < 0
                                              ? c.id
                                              : 'wallet-${c.item.id}',
                                        ),
                                        onTap: () =>
                                            widget.seal.value = c.item.id,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 9,
                                            horizontal: 9,
                                          ),
                                          child: Row(
                                            children: [
                                              art(c.item.iconAsset, 35),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Text(
                                                  short(c),
                                                  style: ui.txt(
                                                    16,
                                                    weight: chosen
                                                        ? FontWeight.w700
                                                        : FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                              if (owned(c) > 0) ...[
                                                const SizedBox(width: 10),
                                                if (controller != null)
                                                  InventoryCountBadge(
                                                    owned: owned(c).toDouble(),
                                                    density: MarketBadgeDensity
                                                        .comfortable,
                                                  )
                                                else
                                                  Text(
                                                    _num(owned(c)),
                                                    style: ui.txt(
                                                      16,
                                                      color: chosen
                                                          ? ui.p.primaryBright
                                                          : ui.p.textMuted,
                                                    ),
                                                  ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                  ),
                ],
              );
        final ledger = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 22,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    art(selected.item.iconAsset, 55),
                    const SizedBox(width: 15),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            selected.item.name.replaceFirstMapped(
                              RegExp(r' - \[([^\]]+)\]$'),
                              (match) => ' · ${match[1]}',
                            ),
                            style: ui.txt(21, weight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          ui.caption(
                            selected.item.id >= 890061 &&
                                    selected.item.id <= 890066
                                ? 'Imperial delivery  ·  Manage Currency'
                                : selected.sourceActivity,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (comparison != null)
                      IconButton(
                        key: const ValueKey('wallet-use-owned'),
                        tooltip: 'Use saved balance',
                        icon: const Icon(Icons.undo, size: 19),
                        onPressed: clearComparison,
                      ),
                    ui.caption(
                      comparison != null || (controller == null && _trial)
                          ? 'Try amount'
                          : loading
                          ? 'Loading'
                          : unavailable
                          ? 'Unavailable'
                          : controller?.saveError != null
                          ? 'Save failed'
                          : 'You have',
                    ),
                    const SizedBox(width: 9),
                    SizedBox(
                      width: controller == null ? 85 : 128,
                      child: TextField(
                        key: const ValueKey('owned-coins'),
                        controller: coins,
                        enabled:
                            comparison != null || (!loading && !unavailable),
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(
                            controller == null ? 8 : 10,
                          ),
                          if (controller != null)
                            TextInputFormatter.withFunction(
                              (previous, next) =>
                                  (int.tryParse(next.text) ?? 0) <= 1000000000
                                  ? next
                                  : previous,
                            ),
                        ],
                        style: ui.txt(20),
                        onChanged: editBalance,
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
              ],
            ),
            const SizedBox(height: 22),
            if (highlighted != null) ...[
              _winner(highlighted),
              const SizedBox(height: 25),
            ],
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 7,
              spacing: 18,
              children: [
                Text('Compare rewards', style: ui.txt(23).smallCapsHeading),
                if (rewards.any((r) => r.ask != null))
                  Wrap(
                    spacing: 5,
                    runSpacing: 6,
                    children: [
                      ui.choice(
                        'Buy orders',
                        !listing,
                        () => setState(() => listing = false),
                      ),
                      ui.choice(
                        'List for sale',
                        listing,
                        () => setState(() => listing = true),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (!narrow) _head(selected),
            for (final (i, reward) in rewards.indexed)
              _option(reward, i, narrow, selected),
          ],
        );
        return Padding(
          padding: EdgeInsets.fromLTRB(
            narrow ? 17 : 30,
            28,
            narrow ? 17 : 30,
            14,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ui.heading('Exchanges', trailing: ui.stamp('17:50')),
              const SizedBox(height: 24),
              if (previewMarketExchange && narrow) ...[
                chooser,
                const SizedBox(height: 14),
              ],
              Expanded(
                child: narrow
                    ? ListView(
                        controller: scroll,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: ui.choice(
                              wanted == null
                                  ? 'Find currency or reward'
                                  : 'Find an item',
                              findOpen,
                              () => setState(() => findOpen = !findOpen),
                              icon: Icon(
                                findOpen ? Icons.expand_less : Icons.search,
                                size: 19,
                              ),
                            ),
                          ),
                          if (findOpen) SizedBox(height: 310, child: results),
                          const SizedBox(height: 21),
                          wanted == null ? ledger : _compareItem(true),
                        ],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: medium ? 249 : 303,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (previewMarketExchange) ...[
                                  chooser,
                                  const SizedBox(height: 13),
                                ],
                                Expanded(child: results),
                              ],
                            ),
                          ),
                          SizedBox(width: medium ? 14 : 25),
                          VerticalDivider(
                            color: ui.p.trim.withAlpha(100),
                            width: 1,
                          ),
                          SizedBox(width: medium ? 17 : 28),
                          Expanded(
                            child: SingleChildScrollView(
                              controller: scroll,
                              child: StudioEntrance(
                                page: (wanted, active.id),
                                distance: 6,
                                child: wanted == null
                                    ? ledger
                                    : _compareItem(medium),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _winner(_Redemption r) {
    final remainder = r.balance - r.cost * r.trades;
    final summary = [
      r.wait ? 'Best listing' : 'Best return',
      '${_num(r.trades)} ${r.trades == 1 ? 'trade' : 'trades'}',
      if (remainder != 0) '${_num(remainder)} left',
    ].join('  ·  ');
    return ui.surface(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_outlined, size: 19, color: ui.gold),
              const SizedBox(width: 8),
              Expanded(
                child: Text(summary, style: ui.txt(16, color: ui.gold)),
              ),
              const SizedBox(width: 10),
              ui.caption(r.wait ? 'If sold, after tax' : 'After tax'),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              widget.market.itemSources(
                r.title,
                'exchange-winner',
                art(r.art, 54),
                quantity: r.count,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${r.title}  ×${_num(r.count)}',
                      style: ui.txt(21, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      r.wait
                          ? 'List at ${_num(r.ask!)} each'
                          : r.count > r.levels.first[1]
                          ? '${_num(r.count)} at ${_num((_depth(r.levels, r.count) / r.count).round())} avg'
                          : '${_num(r.levels.first[1])} orders at ${_num(r.levels.first[0])}',
                      style: ui.muted(15),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ui.money(r.net!, size: 28, color: r.wait ? ui.gold : ui.good),
            ],
          ),
        ],
      ),
      tinted: true,
    );
  }

  Widget _head(ExchangeCurrency c) => Padding(
    padding: const EdgeInsets.fromLTRB(13, 0, 13, 9),
    child: Row(
      children: [
        Expanded(flex: 40, child: ui.caption('Item per trade')),
        Expanded(
          flex: 13,
          child: Align(
            alignment: Alignment.centerRight,
            child: ui.caption(short(c).endsWith('Seal') ? 'Seals' : 'Cost'),
          ),
        ),
        Expanded(
          flex: 17,
          child: Align(
            alignment: Alignment.centerRight,
            child: ui.caption('You get'),
          ),
        ),
        Expanded(
          flex: 23,
          child: Align(
            alignment: Alignment.centerRight,
            child: ui.caption('After tax'),
          ),
        ),
        const SizedBox(width: 29),
      ],
    ),
  );
  Widget _option(_Redemption r, int i, bool tight, ExchangeCurrency c) {
    final available = r.trades > 0;
    final open = expanded == r.route.id;
    final canSell = r.net != null;
    final show = canSell && (!r.wait || listing);
    final priceWord = r.requiresCheck
        ? '—'
        : available
        ? (canSell
              ? 'List only'
              : r.gift.item?.marketable == true
              ? 'No quote'
              : '—')
        : 'Short ${_num(r.cost - r.balance)}';
    final small = ui.muted(14);
    final label = Text(
      '${r.title}${r.gift.quantity > 1 && r.route.rewards.length == 1 ? '  ×${_num(r.gift.quantity)}' : ''}',
      style: ui.txt(16, color: available ? ui.p.text : ui.p.textMuted),
    );
    final summary = Row(
      children: [
        art(r.art, 43),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              label,
              if (tight)
                Text(
                  r.requiresCheck
                      ? '${_num(r.cost)} per trade'
                      : '${_num(r.cost)} per trade   ·   ${_num(r.count)} total',
                  style: small,
                ),
              if (!r.limit.isRepeatable) Text(r.limit.label, style: small),
            ],
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: ui.clickable(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(flex: 40, child: summary),
                  if (!tight) ...[
                    Expanded(
                      flex: 13,
                      child: Text(
                        _num(r.cost),
                        textAlign: TextAlign.right,
                        style: ui.txt(16, color: ui.p.textMuted),
                      ),
                    ),
                    Expanded(
                      flex: 17,
                      child: Text(
                        available && !r.requiresCheck ? _num(r.count) : '—',
                        textAlign: TextAlign.right,
                        style: ui.txt(17),
                      ),
                    ),
                  ],
                  Expanded(
                    flex: 23,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: show
                          ? ui.money(
                              r.net!,
                              color: r.wait ? ui.gold : ui.good,
                              size: 17,
                            )
                          : Text(
                              priceWord,
                              style: small,
                              textAlign: TextAlign.right,
                            ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Icon(
                    open ? Icons.expand_less : Icons.expand_more,
                    size: 19,
                    color: ui.p.textMuted,
                  ),
                ],
              ),
              if (open) ...[
                const SizedBox(height: 12),
                ui.rule(),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    runSpacing: 9,
                    spacing: 22,
                    children: [
                      if (r.limit.isRepeatable) ui.caption(r.limit.label),
                      ui.caption(r.route.location),
                      if (available && !r.requiresCheck)
                        ui.caption(
                          '${_num(r.trades)} trades  ·  ${_num(r.balance - r.cost * r.trades)} left',
                        ),
                      if (r.wait && r.net != null)
                        ui.caption('If sold  ${_num(r.net!)} after tax'),
                      if (!r.wait && r.net != null)
                        ui.caption('${_num(r.net!)} after tax'),
                      if (r.route.rewards.length > 1)
                        for (final g in r.route.rewards)
                          ui.caption('${g.name} ×${g.quantity}'),
                      for (final info in r.route.requirements) ui.caption(info),
                      if (studioTrial &&
                          !widget.market.widget.rewards &&
                          widget.market.ids.containsKey(r.title))
                        ui.action(
                          Icons.show_chart_rounded,
                          'Price history',
                          () => widget.market._openMarketPage(
                            _MarketSection.browse,
                            item: r.title,
                          ),
                        ),
                      if (previewMarketExchange &&
                          sources[r.id]?.any((s) => s.route == r.route) == true)
                        ui.action(
                          Icons.compare_arrows_rounded,
                          'Compare ways to get ${r.title}',
                          () => showItem(r.id),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        () => setState(() => expanded = open ? null : r.route.id),
        active: open,
        index: i,
        key: ValueKey('reward-${r.route.id}'),
      ),
    );
  }
}
