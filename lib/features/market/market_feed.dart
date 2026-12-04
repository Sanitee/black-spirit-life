part of 'market_workspace.dart';

/// Only the visible rows and a small buffer are mounted. Read their actual
/// indices after layout so wrapped titles and expanded recipes need no estimates.
class _MarketFeed extends StatefulWidget {
  const _MarketFeed({
    super.key,
    required this.controller,
    required this.header,
    required this.count,
    required this.row,
    required this.onWindow,
    required this.onMotion,
    this.footer,
    this.side,
    this.sideWidth = 0,
    this.sideId,
  });
  final ScrollController controller;
  final Widget header;
  final int count;
  final IndexedWidgetBuilder row;
  final void Function(int first, int end) onWindow;
  final ValueChanged<bool> onMotion;
  final Widget? footer, side;
  final double sideWidth;
  final String? sideId;
  @override
  State<_MarketFeed> createState() => _MarketFeedState();
}

class _MarketFeedState extends State<_MarketFeed> {
  final _list = GlobalKey();
  Timer? _idle;
  bool _moving = false, _queued = false;

  double _sideOffset = 0;
  @override
  void didUpdateWidget(_MarketFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sideId != oldWidget.sideId) {
      final render = _list.currentContext?.findRenderObject();
      _sideOffset = render is RenderSliver && render.geometry != null
          ? render.constraints.scrollOffset
          : 0;
    }
  }

  void _readRange() {
    if (!mounted || _moving) return;
    final render = _list.currentContext?.findRenderObject();
    if (render is RenderSliverMultiBoxAdaptor &&
        render.firstChild != null &&
        render.lastChild != null) {
      widget.onWindow(
        render.indexOf(render.firstChild!),
        render.indexOf(render.lastChild!) + 1,
      );
    } else {
      widget.onWindow(0, 0);
    }
  }

  void _queueRead() {
    if (_queued || _moving) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      _readRange();
    });
  }

  bool _movement(ScrollNotification notice) {
    if (notice.depth != 0) return false;
    if (notice is ScrollStartNotification ||
        notice is ScrollUpdateNotification ||
        notice is ScrollEndNotification) {
      if (!_moving) {
        _moving = true;
        widget.onMotion(true);
      }
      _idle?.cancel();
      _idle = Timer(const Duration(milliseconds: 140), () {
        if (!mounted) return;
        _moving = false;
        widget.onMotion(false);
        _readRange();
      });
    }
    return false;
  }

  @override
  void dispose() {
    _idle?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      _queueRead();
      final list = SliverList.builder(
        key: _list,
        itemCount: widget.count,
        addAutomaticKeepAlives: false,
        itemBuilder: widget.row,
      );
      return NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          _queueRead();
          return false;
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: _movement,
          child: CustomScrollView(
            controller: widget.controller,
            scrollCacheExtent: const ScrollCacheExtent.pixels(520),
            slivers: [
              SliverToBoxAdapter(child: widget.header),
              if (widget.side == null)
                list
              else
                SliverCrossAxisGroup(
                  slivers: [
                    SliverCrossAxisExpanded(flex: 1, sliver: list),
                    SliverConstrainedCrossAxis(
                      maxExtent: widget.sideWidth,
                      sliver: SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.only(left: 20, top: _sideOffset),
                          child: widget.side,
                        ),
                      ),
                    ),
                  ],
                ),
              if (widget.footer != null)
                SliverToBoxAdapter(child: widget.footer),
            ],
          ),
        ),
      );
    },
  );
}
