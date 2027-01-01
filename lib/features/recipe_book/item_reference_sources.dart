part of 'recipe_book_item_info_view.dart';

// Only replace the generic availability qualifier. Mixed sources, restrictions,
// prohibitions and legacy notes must retain their exact meaning.
bool _isGenericMarketSource(String value) => const {
  'central market',
  'central market · when in stock',
  'central market · when listed',
}.contains(value.trim().toLowerCase().replaceFirst(RegExp(r'\.$'), ''));

bool _hasMarketPurchaseSource(String value) {
  if (_isGenericMarketSource(value)) return true;
  // Keep compound source prose verbatim, but accompany a positive purchase
  // statement with the same badge. Mentions in prohibitions are not sources.
  if (RegExp(
    r'\b(not|cannot|never|unavailable|no longer)\b',
    caseSensitive: false,
  ).hasMatch(value)) {
    return false;
  }
  return RegExp(
    r'\b(buy\b[^.!?\n]*\b(on|through|from) the central market|sold on the central market|or the central market instead of)\b',
    caseSensitive: false,
  ).hasMatch(value);
}

/// One acquisition section for clicked, hovered, passive and inline references.
class _AcquisitionSection extends StatelessWidget {
  const _AcquisitionSection({
    required this.controller,
    required this.mode,
    required this.name,
    required this.info,
    required this.style,
    this.leadingSpacing = 20,
  });
  final RecipeBookController controller;
  final CraftMode mode;
  final String name;
  final RecipeBookItemInfo info;
  final TextStyle style;
  final double leadingSpacing;

  @override
  Widget build(BuildContext context) {
    final modeController = controller.modeController.owner.modes[mode]!;
    final values = info.acquisitionNotes
        .where((s) => s.trim().isNotEmpty)
        .toList();
    if (values.isEmpty) return const SizedBox.shrink();
    final supplier = isGukbapVendorItem(info.title)
        ? controller.modeController.owner.modes[CraftMode.cooking]!
              .resolveItemSource(info.title)
        : null;
    final vendor = supplier?.vendor?.trim() ?? '';
    final location = supplier?.location?.trim() ?? '';
    final purchase =
        'Buy from $vendor${location.isEmpty ? '' : ' in $location'}.';
    final visualSource = visualItemSourceFor(
      info.title,
      values,
      archived: info.isTemporarilyArchived,
    );
    if (visualSource != null) {
      final replaced = visualSource == VisualItemSource.mysticBeasts
          ? mysticBeastSourceNote
          : mysticalParchmentSourceNote;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _VisualSourcesSection(
            source: visualSource,
            controller: controller,
            mode: mode,
            leadingSpacing: leadingSpacing,
          ),
          if (values.any((value) => value != replaced))
            _AcquisitionSection(
              controller: controller,
              mode: mode,
              name: name,
              info: info.copyWith(
                acquisitionNotes: values
                    .where((value) => value != replaced)
                    .toList(),
              ),
              style: style,
              leadingSpacing: 12,
            ),
        ],
      );
    }
    Widget rows({Widget? marketBadges}) {
      Widget note(String value) => _InfoBullet(
        value: value,
        style: style,
        leadingFor: (line) => _sourceArtwork(context, controller, mode, line),
      );

      return Padding(
        padding: EdgeInsets.only(
          top: _itemInfoSpacing(context, leadingSpacing),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _InfoSectionHeading(
              title: 'How to Obtain',
              spec: context.visualTheme,
            ),
            SizedBox(height: _itemInfoSpacing(context, 8)),
            for (final value in values)
              if (info.exchangesByNote[value] case final exchange?)
                _ExchangeSourceRow(
                  exchange: exchange,
                  book: controller,
                  style: style,
                )
              else if (supplier != null &&
                  vendor.isNotEmpty &&
                  value == purchase)
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const NpcSourceMarker(),
                    Text(
                      [vendor, if (location.isNotEmpty) location].join(' · '),
                      style: style,
                    ),
                    if (supplier.npcPrice > 0)
                      SharedSilverAmount(
                        value: supplier.npcPrice,
                        style: style,
                        textKey: ValueKey('gukbap-vendor-price:${info.title}'),
                      ),
                  ],
                )
              else if (marketBadges != null && _hasMarketPurchaseSource(value))
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      IntrinsicWidth(
                        child: _isGenericMarketSource(value)
                            ? Text('Central Market', style: style)
                            : note(value),
                      ),
                      marketBadges,
                    ],
                  ),
                )
              else
                note(value),
          ],
        ),
      );
    }

    if (info.isTemporarilyArchived) {
      return _InfoSection(
        title: 'How to Obtain',
        values: values,
        style: style,
        leadingSpacing: leadingSpacing,
      );
    }
    if (!values.any(_hasMarketPurchaseSource)) return rows();
    return PlannerChoiceMarket(
      controller: modeController,
      names: [name],
      resolveAcrossModes: true,
      preferNpcSources: false,
      builder: (context, marketFor, now) {
        final market = marketFor(name);
        return rows(
          marketBadges: SourceAvailabilityBadges(
            key: ValueKey('reference-acquisition-stock:$name'),
            density: MarketBadgeDensity.comfortable,
            stock: market?.stockFor(now, sharedMarketFreshness),
            preorders: market?.bookIsFresh(now, sharedMarketFreshness) == true
                ? market?.preorderCount
                : null,
          ),
        );
      },
    );
  }
}

class _ExchangeSourceRow extends StatelessWidget {
  const _ExchangeSourceRow({
    required this.exchange,
    required this.book,
    required this.style,
  });

  final ReferenceExchange exchange;
  final RecipeBookController book;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final palette = context.visualTheme.palette;
    Widget term(ExchangeItem item, int quantity, {required bool reward}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (reward) ...[
          Icon(Icons.arrow_forward_rounded, size: 14, color: palette.textMuted),
          const SizedBox(width: 6),
        ],
        ItemIconFrame(
          size: reward ? 22 : 28,
          grade:
              book.catalogRepository.itemIconGradeById(item.id) ??
              book.catalogRepository.itemIconGrade(item.name),
          child: Image.asset(item.iconAsset, fit: BoxFit.contain),
        ),
        SizedBox(width: reward ? 5 : 8),
        Flexible(
          child: Text.rich(
            TextSpan(
              style: style,
              children: [
                TextSpan(
                  text: item.name,
                  style: style.copyWith(
                    fontWeight: reward ? FontWeight.w500 : FontWeight.w600,
                  ),
                ),
                TextSpan(
                  text: '  ×${formatQuantity(quantity.toDouble())}',
                  style: style.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    return Semantics(
      container: true,
      label: exchange.note,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 3,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  term(exchange.currency, exchange.cost, reward: false),
                  term(exchange.reward, exchange.quantity, reward: true),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 36, top: 2),
                child: Text(
                  [
                    if (exchange.container case final box?) 'From ${box.name}',
                    exchange.details,
                  ].join(' · '),
                  style: ItemDetailStyle.meta(
                    context.visualTheme,
                  ).copyWith(color: palette.textMuted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final _quantityItem = RegExp(r'^\d+\s+(.+)$');

Widget? _sourceArtwork(
  BuildContext context,
  RecipeBookController book,
  CraftMode mode,
  String line,
) {
  final label = line.split(' · ').first;
  final muted = context.visualTheme.palette.textMuted;
  if (label == 'NPC' || _hasMarketPurchaseSource(line)) {
    return AvailabilityGameIcon(
      artwork: label == 'NPC'
          ? AvailabilityArtwork.npc
          : AvailabilityArtwork.stock,
      color: muted,
      size: 19,
    );
  }
  if (label == 'Workers' && line.endsWith(' nodes')) {
    return const SizedBox.square(
      dimension: 22,
      child: FittedBox(
        child: PlannerMapActionEmblem(emblem: PlannerMapEmblem.network),
      ),
    );
  }
  if (label == 'Processing') {
    return const ProfileIcon(artwork: ProfileArtwork.processing, size: 22);
  }
  final asset = switch (label) {
    'Cooking' => 'assets/market-category/cooking.png',
    'Alchemy' => 'assets/market-category/alchemy.png',
    'Gathering' => 'assets/market-category/gathering.png',
    'Hunting' => 'assets/market-category/hunting.png',
    'Fishing' => 'assets/app/bdo_fish_map_tab_icon.webp',
    'Simple Alchemy' => 'assets/treasure/simple-alchemy.png',
    _ => null,
  };
  if (asset != null) return Image.asset(asset, width: 22, height: 22);
  if (const {
    'Hoe',
    'Fluid Collector',
    'Lumbering Axe',
    'Pickaxe',
    'Butcher Knife',
    'Tanning Knife',
    'Milking',
  }.contains(label)) {
    return BdoGatheringToolIcon(tool: label, size: 22);
  }
  // Also cover plain material lists and reviewed trades outside the wallet
  // catalog. Only attach art when the whole input name resolves.
  const prefix = 'Exchange · ';
  final input = line.startsWith(prefix)
      ? line.substring(prefix.length).split(' → ').first
      : line;
  final name = _quantityItem.firstMatch(input)?.group(1);
  if (name == null ||
      book.catalogRepository.iconDataUriAcrossModes(mode, name) == null) {
    return null;
  }
  return ModeItemIcon(
    controller: book.modeController.owner.modes[mode]!,
    catalogRepository: book.catalogRepository,
    name: name,
    size: 24,
    searchAcrossModes: true,
  );
}
