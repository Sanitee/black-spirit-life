part of 'market_workspace.dart';

class _MarketChartStack extends StatefulWidget {
  const _MarketChartStack({
    required super.key,
    required this.data,
    required this.modes,
    required this.loadingPrice,
    required this.loadingActivity,
    required this.endDay,
    required this.dateLabel,
    required this.expanded,
  });
  final Map<String, dynamic> data;
  final List<String> modes;
  final bool loadingPrice, loadingActivity, expanded;
  final DateTime endDay;
  final String Function(DateTime) dateLabel;

  @override
  State<_MarketChartStack> createState() => _MarketChartStackState();
}

class _MarketChartStackState extends State<_MarketChartStack> {
  int? _day;
  int get _period => (widget.data['stock'] as List).length - 1;

  void _setDay(int? day) {
    if (_day != day) setState(() => _day = day);
  }

  @override
  void didUpdateWidget(_MarketChartStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.data['stock'] as List).length != _period + 1 ||
        oldWidget.endDay != widget.endDay) {
      _day = null;
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      void inspect(double x) {
        final width = math.max(1.0, constraints.maxWidth - 8);
        _setDay(((x - 4) / width * _period).round().clamp(0, _period));
      }

      final charts = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final mode in widget.modes) _lane(context, mode)],
      );
      return MouseRegion(
        onEnter: (e) => inspect(e.localPosition.dx),
        onHover: (e) => inspect(e.localPosition.dx),
        onExit: (_) => _setDay(null),
        child: widget.expanded
            ? GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (e) => inspect(e.localPosition.dx),
                child: charts,
              )
            : charts,
      );
    },
  );

  Widget _lane(BuildContext context, String mode) {
    final spec = context.visualTheme;
    final style = spec.typography.meta.copyWith(
      fontSize: widget.expanded ? 14 : 12,
    );
    final values = widget.data[mode] as List;
    final day = _day;
    final index = day == null ? -1 : day - (mode == 'sales' ? 1 : 0);
    final value = index >= 0 && index < values.length
        ? values[index] as num?
        : null;
    final loading = mode == 'price'
        ? widget.loadingPrice
        : widget.loadingActivity;
    final missing = !loading && !values.any((v) => v != null);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                graphName(mode),
                style: style.copyWith(color: graphInk(mode, spec)),
              ),
              if (day != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    value == null ? '—' : formatQuantity(value.toDouble()),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.copyWith(color: spec.palette.text),
                  ),
                ),
                if (widget.modes.first == mode)
                  Text(
                    widget.dateLabel(
                      widget.endDay.subtract(Duration(days: _period - day)),
                    ),
                    style: style.copyWith(color: spec.palette.textMuted),
                  ),
              ],
            ],
          ),
          SizedBox(
            height: widget.expanded
                ? 77
                : widget.modes.length == 1
                ? 59
                : 40,
            child: CustomPaint(
              painter: MarketGraphPainter(
                widget.data,
                mode,
                spec.palette.trim,
                graphInk(mode, spec),
                large: widget.expanded,
                dayIndex: day,
              ),
              child: missing
                  ? Center(
                      child: Text(
                        'History unavailable',
                        style: style.copyWith(color: spec.palette.textMuted),
                      ),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
