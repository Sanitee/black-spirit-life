part of 'opportunities_workspace.dart';

class _ExchangeCurrencyBrowser extends StatefulWidget {
  const _ExchangeCurrencyBrowser({
    required this.controller,
    required this.onSelected,
    super.key,
  });

  final OpportunitiesController controller;
  final ValueChanged<ExchangeCurrency> onSelected;

  @override
  State<_ExchangeCurrencyBrowser> createState() =>
      _ExchangeCurrencyBrowserState();
}

class _ExchangeCurrencyBrowserState extends State<_ExchangeCurrencyBrowser>
    with AutomaticKeepAliveClientMixin {
  late final _search = TextEditingController(
    text: widget.controller.preferences.exchangeSearch,
  );
  final _focus = FocusNode();
  final _scroll = ScrollController();

  @override
  bool get wantKeepAlive => true;

  @override
  void didUpdateWidget(_ExchangeCurrencyBrowser oldWidget) {
    super.didUpdateWidget(oldWidget);
    final text = widget.controller.preferences.exchangeSearch;
    if (_search.text != text) {
      _search.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _startOfList() {
    if (_scroll.hasClients && _scroll.offset != 0) _scroll.jumpTo(0);
  }

  void _filterByText(String text) {
    _startOfList();
    widget.controller.change((p) => p.exchangeSearch = text);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final controller = widget.controller;
    final spec = context.visualTheme;
    final query = controller.preferences.exchangeSearch;
    final matches = findExchangeCurrencies(query, owned: controller.balanceFor);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: spec.palette.trimBright.withAlpha(105)),
            ),
          ),
          child: OpenItemSearch(
            key: const ValueKey('exchange-search'),
            controller: _search,
            focusNode: _focus,
            hint: 'Find currency or material',
            fontSize: 18,
            fontWeight: FontWeight.w500,
            onChanged: _filterByText,
            submit: () {
              if (matches.length == 1) {
                widget.onSelected(matches.single);
                return;
              }
              final exact = matches.where(
                (entry) =>
                    entry.item.name.toLowerCase() == query.trim().toLowerCase(),
              );
              if (exact.length == 1) widget.onSelected(exact.single);
            },
            onClear: query.isEmpty
                ? null
                : () {
                    _search.clear();
                    _filterByText('');
                    _focus.requestFocus();
                  },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: matches.isEmpty
              ? SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      'No matching currencies',
                      style: spec.typography.body,
                    ),
                  ),
                )
              : Scrollbar(
                  controller: _scroll,
                  child: ListView.builder(
                    key: const ValueKey('exchange-currency-picker'),
                    controller: _scroll,
                    primary: false,
                    padding: const EdgeInsets.only(right: 6),
                    itemCount: matches.length,
                    itemBuilder: (_, index) {
                      final currency = matches[index];
                      final selected = currency.id == controller.currency.id;
                      final owned = controller.balanceFor(currency);
                      final offers = findExchangeRewardOffers(currency, query);
                      final offer = offers.firstOrNull;
                      return Semantics(
                        selected: selected,
                        button: true,
                        child: Material(
                          color: selected
                              ? spec.palette.primaryBright.withAlpha(22)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                          child: InkWell(
                            key: ValueKey('exchange-currency-${currency.id}'),
                            borderRadius: BorderRadius.circular(6),
                            onTap: () => widget.onSelected(currency),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 7,
                              ),
                              child: Row(
                                children: [
                                  _exchangeIcon(controller, currency.item, 32),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          currency.item.name,
                                          style: spec.typography.body.copyWith(
                                            fontWeight: selected
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                          ),
                                        ),
                                        if (offer != null) ...[
                                          const SizedBox(height: 3),
                                          Text(
                                            '${_quantity(offer.reward.quantity)} ${offer.reward.name} for ${_quantity(offer.route.inputCount)}',
                                            style: spec.typography.meta,
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  if (owned > 0) ...[
                                    const SizedBox(width: 6),
                                    Text(
                                      formatGroupedEditableQuantity(
                                        owned.toDouble(),
                                      ),
                                      style: spec.typography.meta,
                                    ),
                                  ],
                                  if (selected) ...[
                                    const SizedBox(width: 6),
                                    Icon(
                                      Icons.check,
                                      color: spec.palette.primaryBright,
                                      size: 16,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}
