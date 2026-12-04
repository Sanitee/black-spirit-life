part of 'opportunities_workspace.dart';

final _namedExchangeCounter = RegExp(r'^(.+?) \(([^)]+)\) · (.+)$');

class _ExchangeCurrencyHeader extends StatelessWidget {
  const _ExchangeCurrencyHeader({
    required this.controller,
    required this.currency,
  });
  final OpportunitiesController controller;
  final ExchangeCurrency currency;

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final counter = _namedExchangeCounter.firstMatch(currency.sourceActivity);
    final subtitle = counter == null
        ? currency.sourceActivity
        : '${counter.group(1)} · ${counter.group(2)}';
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 580 * scale),
        child: OpportunitySurface(
          key: const ValueKey('exchange-toolbar'),
          role: AppSurfaceRole.panel,
          padding: const EdgeInsets.all(14),
          child: Wrap(
            key: const ValueKey('exchange-identity'),
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 20,
            runSpacing: 12,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 350 * scale),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OpportunityItemRegion(
                      controller: controller,
                      name: currency.item.name,
                      stableId: 'exchange-selected:${currency.id}',
                      child: _exchangeIcon(controller, currency.item, 48),
                    ),
                    const SizedBox(width: 11),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          itemNameWithVendor(
                            controller.modeController,
                            currency.item.name,
                            OpportunityCopyName(
                              name: currency.item.name,
                              style: spec.typography.section.copyWith(
                                fontSize: 21,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: spec.typography.meta,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    OpportunityButton.icon(
                      key: const ValueKey('exchange-currency-info'),
                      icon: const Icon(Icons.info_outline, size: 19),
                      semanticLabel: 'About ${currency.item.name}',
                      tooltip: 'About ${currency.item.name}',
                      onPressed: () =>
                          _openCurrencyGuide(context, controller, currency),
                    ),
                  ],
                ),
              ),
              _numberInput(
                'You have',
                controller.owned.toDouble(),
                (value) => controller.change(
                  (p) => p.owned[currency.id] = value.toInt(),
                ),
                width: 150 * scale,
                integer: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _openCurrencyGuide(
  BuildContext context,
  OpportunitiesController controller,
  ExchangeCurrency currency,
) => _dialog(
  context,
  currency.item.name,
  (_) => _CurrencyGuide(controller: controller, currency: currency),
  icon: _exchangeArtwork(controller, currency.item, 50),
  copyTitleName: currency.item.name,
  maxWidth: 450 * math.sqrt(MediaQuery.textScalerOf(context).scale(14) / 14),
);

class _GuideSection extends StatelessWidget {
  const _GuideSection(this.title, this.child);
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 17),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: context.visualTheme.typography.section.copyWith(
            fontSize: 16,
            color: Color.lerp(
              context.visualTheme.palette.text,
              context.visualTheme.palette.primaryBright,
              .45,
            ),
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 7),
        child,
      ],
    ),
  );
}

class _GuideContact extends StatelessWidget {
  const _GuideContact(
    this.name, {
    this.place = '',
    this.detail,
    this.wallet = false,
  });
  final String name;
  final String place;
  final Widget? detail;
  final bool wallet;

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    final asset = _exchangePortraits[name];
    final size = asset == null ? 34.0 : 60.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: spec.palette.surfaceInset,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: spec.palette.trim.withAlpha(96)),
            ),
            clipBehavior: Clip.antiAlias,
            child: asset != null
                ? Image.asset(
                    asset,
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                  )
                : Icon(
                    wallet
                        ? Icons.account_balance_wallet_outlined
                        : Icons.place_outlined,
                    size: 19,
                    color: spec.palette.textMuted,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: spec.typography.body.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (place.isNotEmpty) Text(place, style: spec.typography.meta),
                if (detail != null) ...[const SizedBox(height: 5), detail!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CurrencyGuide extends StatelessWidget {
  const _CurrencyGuide({required this.controller, required this.currency});
  final OpportunitiesController controller;
  final ExchangeCurrency currency;

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    final routes = currency.routes.where((r) => !r.directVendorSale).toList();
    // Several rewards often share exactly the same people and places.
    final locations = <(String, String)>{};
    for (final route in routes) {
      for (final entry in route.location.split(';')) {
        final parts = entry.trim().split(' · ');
        final group = parts.first.split(RegExp(r', | or '));
        final names = group.every(_exchangePortraits.containsKey)
            ? group
            : [parts.first];
        for (final name in names) {
          if (name.isNotEmpty) locations.add((name, parts.skip(1).join(' · ')));
        }
      }
    }
    final single = routes.length == 1 ? routes.single : null;
    final reward = single?.rewards.singleOrNull;
    final simpleTrade =
        single != null &&
        reward?.item != null &&
        single.rewardContainer == null;
    Widget trade() => Padding(
      padding: const EdgeInsets.only(top: 7),
      child: Wrap(
        spacing: 7,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '${_quantity(single!.inputCount)} ${currency.id == 'sangpyeong-chest' ? 'chests' : currency.item.name}',
            style: spec.typography.body,
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.arrow_forward_rounded,
                size: 15,
                color: spec.palette.textMuted,
              ),
              const SizedBox(width: 6),
              _exchangeArtwork(controller, reward!.item!, 24),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '${reward.name} ×${_quantity(reward.quantity)}',
                  style: spec.typography.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    final source = currency.sourceActivity;
    final contactSource = _namedExchangeCounter.firstMatch(source);
    final contactAtEnd = _exchangePortraits.keys
        .where((name) => source.endsWith(' with $name'))
        .firstOrNull;
    final notes = currency.notes.where(
      (note) =>
          !(simpleTrade &&
              currency.id == 'sangpyeong-chest' &&
              note == "Two chests for Miss Myo's quest (once per family)."),
    );
    final terms = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (simpleTrade) trade(),
        if (single != null && !single.limit.isRepeatable)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(single.limit.label, style: spec.typography.meta),
          ),
        if (single != null)
          for (final line in [...single.requirements, ...single.notes])
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(line, style: spec.typography.meta),
            ),
      ],
    );
    final locationRows = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (name, place) in locations)
          _GuideContact(
            name,
            place: place,
            wallet: name == 'Manage Currency',
            detail: locations.length == 1 && single != null ? terms : null,
          ),
        if (locations.length > 1 && single != null) terms,
      ],
    );
    final activityIcon = switch (source) {
      'Cooking' => 'assets/market-category/cooking.png',
      'Alchemy' => 'assets/market-category/alchemy.png',
      'Gathering' => 'assets/market-category/gathering.png',
      'Hunting' => 'assets/market-category/hunting.png',
      'Fishing' => 'assets/app/bdo_fish_map_tab_icon.webp',
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GuideSection(
          'How to obtain',
          contactSource != null
              ? _GuideContact(
                  contactSource.group(1)!,
                  place: contactSource.group(2)!,
                  detail: Text(
                    contactSource.group(3)!,
                    style: spec.typography.body,
                  ),
                )
              : contactAtEnd != null
              ? _GuideContact(
                  contactAtEnd,
                  detail: Text(
                    source.substring(
                      0,
                      source.length - contactAtEnd.length - 6,
                    ),
                    style: spec.typography.body,
                  ),
                )
              : Row(
                  children: [
                    if (activityIcon != null) ...[
                      Image.asset(
                        activityIcon,
                        width: 24,
                        height: 24,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(child: Text(source, style: spec.typography.body)),
                  ],
                ),
        ),
        if (locations.isNotEmpty)
          if (locations.length > 4)
            _GuideDisclosure(
              title: 'Exchange locations (${locations.length})',
              child: locationRows,
            )
          else
            _GuideSection('Where to exchange', locationRows),
        if (notes.isNotEmpty)
          _GuideSection(
            'Exchange notes',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final note in notes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(note, style: spec.typography.body),
                  ),
              ],
            ),
          ),
        if (currency.item.vendorSellPrice case final price?)
          _GuideSection(
            'NPC sale price',
            OpportunitySilverAmount(
              value: price,
              style: spec.typography.body,
              showIcon: true,
            ),
          ),
        if (currency.sources.isNotEmpty)
          _GuideDisclosure(
            title: 'Sources',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final source in currency.sources)
                  OpportunityButton(
                    role: AppButtonRole.infoChip,
                    semanticLabel: source.label,
                    onPressed: () =>
                        unawaited(_openSource(context, source.url)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.open_in_new_rounded, size: 14),
                        const SizedBox(width: 8),
                        Flexible(child: Text(source.label)),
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

class _GuideDisclosure extends StatefulWidget {
  const _GuideDisclosure({required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  State<_GuideDisclosure> createState() => _GuideDisclosureState();
}

class _GuideDisclosureState extends State<_GuideDisclosure> {
  bool open = false;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        expanded: open,
        child: OpportunityButton(
          role: AppButtonRole.infoChip,
          semanticLabel: widget.title,
          onPressed: () => setState(() => open = !open),
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(open ? Icons.expand_less : Icons.expand_more, size: 17),
              const SizedBox(width: 6),
              Flexible(child: Text(widget.title)),
            ],
          ),
        ),
      ),
      if (open)
        Padding(
          padding: const EdgeInsets.only(left: 12, bottom: 8),
          child: widget.child,
        ),
    ],
  );
}

Future<void> _exchangeValueGuide(BuildContext context) => _dialog(
  context,
  'Exchange value',
  (context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _GuideSection(
        'Compare rewards',
        Text(
          'Each card shows one way to spend the same currency. Compare the silver per item. Market sales include tax. NPC sales use the shop value.',
        ),
      ),
      _GuideSection(
        'Your balance',
        Text(
          'Enter how many you have to see the total for whole exchanges. Any leftover currency stays in your balance.',
        ),
      ),
      _GuideSection(
        'Limited exchanges',
        Text(
          'Check how many exchanges you have left in the game and enter that number here.',
        ),
      ),
    ],
  ),
  maxWidth: 460,
);

// Native Knowledge portraits, shared with the map where available.
const _exchangePortraits = <String, String>{
  'Ahryung':
      'packages/bdo_map_core/assets/images/vendor_portraits/ic_02039.webp',
  'Bofin': 'assets/exchange_portraits/ic_00735.webp',
  'Camellia Loggia': 'assets/exchange_portraits/ic_00029.webp',
  'Chulong': 'assets/exchange_portraits/ic_01967.webp',
  'Crio': 'assets/exchange_portraits/ic_00012.webp',
  'Dalishain': 'assets/exchange_portraits/ic_010411.webp',
  'Deokpal':
      'packages/bdo_map_core/assets/images/vendor_portraits/ic_02028.webp',
  'Dohoon': 'assets/exchange_portraits/ic_02077.webp',
  'Dokkebi Princess': 'assets/exchange_portraits/ic_02073.webp',
  'Geowan': 'assets/exchange_portraits/ic_02040.webp',
  'Heo Seungwon': 'assets/exchange_portraits/ic_02298.webp',
  'Hyunyong': 'assets/exchange_portraits/ic_01975.webp',
  'Lafi Bedmountain': 'assets/exchange_portraits/ic_015532.webp',
  'Liana': 'assets/exchange_portraits/ic_011020.webp',
  'Livenia':
      'packages/bdo_map_core/assets/images/vendor_portraits/ic_02144.webp',
  'Maksoon':
      'packages/bdo_map_core/assets/images/vendor_portraits/ic_02006.webp',
  'Miss Myo': 'assets/exchange_portraits/ic_02032.webp',
  'Nadia Rowen':
      'packages/bdo_map_core/assets/images/vendor_portraits/ic_00743.webp',
  'Ravinia':
      'packages/bdo_map_core/assets/images/vendor_portraits/ic_02143.webp',
  'Rebinia': 'assets/exchange_portraits/ic_02139.webp',
  'Revinia': 'assets/exchange_portraits/ic_02140.webp',
  'Rovinia': 'assets/exchange_portraits/ic_02142.webp',
  'Ruvinia': 'assets/exchange_portraits/ic_02141.webp',
  'Wapra': 'packages/bdo_map_core/assets/images/vendor_portraits/ic_00662.webp',
  'Wolim': 'packages/bdo_map_core/assets/images/vendor_portraits/ic_01970.webp',
  'Yooan': 'assets/exchange_portraits/ic_01972.webp',
};
