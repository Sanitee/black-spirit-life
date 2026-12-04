part of 'recipe_book_item_info_view.dart';

/// Measure the existing laid-out content, without building a hidden second copy.
/// A reading window fits its introduction and longest recipe; the rest scrolls.
class _ReferenceReadingSection extends SingleChildRenderObjectWidget {
  const _ReferenceReadingSection({
    required this.recipe,
    this.heading = false,
    required super.child,
  });
  final bool recipe;
  final bool heading;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderReferenceReadingSection(recipe, heading);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderReferenceReadingSection renderObject,
  ) {
    if (renderObject.recipe == recipe && renderObject.heading == heading) {
      return;
    }
    renderObject
      ..recipe = recipe
      ..heading = heading
      ..markNeedsLayout();
  }
}

class _RenderReferenceReadingSection extends RenderProxyBox {
  _RenderReferenceReadingSection(this.recipe, this.heading);
  bool recipe, heading;
  double readingHeight = 0;

  @override
  void performLayout() {
    super.performLayout();
    readingHeight = size.height;
  }
}

class _ReferenceReadingViewport extends SingleChildRenderObjectWidget {
  const _ReferenceReadingViewport({
    this.fitExchangeList = false,
    required super.child,
  });
  final bool fitExchangeList;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderReferenceReadingViewport(fitExchangeList);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderReferenceReadingViewport renderObject,
  ) {
    if (renderObject.fitExchangeList == fitExchangeList) return;
    renderObject
      ..fitExchangeList = fitExchangeList
      ..markNeedsLayout();
  }
}

class _RenderReferenceReadingViewport extends RenderProxyBox {
  _RenderReferenceReadingViewport(this.fitExchangeList);
  bool fitExchangeList;
  double? _recipeHeightLimit;
  @override
  void performLayout() {
    final content = child;
    if (content == null) {
      size = constraints.smallest;
      return;
    }
    var readingConstraints = constraints;
    if (fitExchangeList) {
      _layoutExchangeContent(content);
    } else {
      // Reuse the fitted height during measurement. Briefly expanding the
      // scroll viewport on every layout clamps its offset to the larger
      // viewport, replaying the top of the content during smooth scrolling.
      if (_recipeHeightLimit case final height?) {
        readingConstraints = _constraintsForReadingHeight(height);
      }
      content.layout(readingConstraints, parentUsesSize: true);
    }
    var introduction = 0.0;
    var recipe = 0.0;
    double? firstHeading;
    void measure(RenderObject node) {
      if (node is _RenderReferenceReadingSection) {
        if (node.heading) {
          // Later outputs can have long effect descriptions. They remain in
          // the scroll content instead of making every reading window tall.
          firstHeading ??= node.readingHeight;
        } else if (node.recipe) {
          recipe = math.max(recipe, node.readingHeight);
        } else {
          introduction += node.readingHeight;
        }
        return;
      }
      node.visitChildren(measure);
    }

    content.visitChildren(measure);
    final height = introduction + (firstHeading ?? 0) + recipe;
    if (!fitExchangeList) {
      _recipeHeightLimit = recipe > 0 ? height : null;
      final fittedConstraints = recipe > 0
          ? _constraintsForReadingHeight(height)
          : constraints;
      if (fittedConstraints != readingConstraints) {
        content.layout(fittedConstraints, parentUsesSize: true);
      }
    }
    size = constraints.constrain(content.size);
  }

  BoxConstraints _constraintsForReadingHeight(double height) =>
      constraints.copyWith(
        minHeight: math.min(constraints.minHeight, height),
        maxHeight: math.min(constraints.maxHeight, height),
      );

  void _layoutExchangeContent(RenderBox content) {
    // Measure the actual header/search/note space, rather than guessing a
    // pixel reserve or reducing the list just because text is enlarged.
    final lists = <_RenderReferenceExchangeViewport>[];
    _RenderReferenceReadingContent? readingContent;
    void findExchangeLists(RenderObject node) {
      if (node is RenderOffstage && node.offstage) return;
      if (node is _RenderReferenceExchangeViewport) {
        lists.add(node);
        return;
      }
      if (node is _RenderReferenceReadingContent) readingContent = node;
      node.visitChildren(findExchangeLists);
    }

    content.layout(constraints, parentUsesSize: true);
    // LayoutBuilder may have created a list during the first layout.
    lists.clear();
    content.visitChildren(findExchangeLists);
    if (lists.isNotEmpty && readingContent != null) {
      // Reconstruct the natural height from measured content plus the rows
      // currently omitted. Measuring with an expanded list would disturb its
      // scroll position before it was shrunk again in the same frame.
      var overflow = readingContent!.readingHeight - constraints.maxHeight;
      for (final list in lists) {
        overflow += list.naturalHeight - list.readingHeight;
      }
      var resized = false;
      invokeLayoutCallback<BoxConstraints>((_) {
        for (final list in lists) {
          final before = list.fittedHeight;
          list.heightLimit = overflow > 0
              ? math.max(list.rowHeights.first, list.naturalHeight - overflow)
              : double.infinity;
          overflow -= list.naturalHeight - list.fittedHeight;
          resized = resized || (list.fittedHeight - before).abs() > .01;
        }
      });
      if (resized) content.layout(constraints, parentUsesSize: true);
    }
  }
}

/// Marks the natural scroll-content height, including notes and padding.
class _ReferenceReadingContent extends SingleChildRenderObjectWidget {
  const _ReferenceReadingContent({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderReferenceReadingContent();
}

class _RenderReferenceReadingContent extends RenderProxyBox {
  double readingHeight = 0;

  @override
  void performLayout() {
    super.performLayout();
    readingHeight = size.height;
  }
}

/// Only the exchange list gives up height when the complete popup cannot fit.
/// Keep rows whole and preserve the normal outer scroll at extreme sizes.
class _ReferenceExchangeViewport extends SingleChildRenderObjectWidget {
  const _ReferenceExchangeViewport({
    required this.rowHeights,
    required super.child,
  });
  final List<double> rowHeights;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderReferenceExchangeViewport(rowHeights);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderReferenceExchangeViewport renderObject,
  ) {
    renderObject
      ..rowHeights = rowHeights
      ..markNeedsLayout();
  }
}

class _RenderReferenceExchangeViewport extends RenderProxyBox {
  _RenderReferenceExchangeViewport(this.rowHeights);
  List<double> rowHeights;
  double readingHeight = 0;
  double _heightLimit = double.infinity;

  set heightLimit(double value) {
    if (_heightLimit == value) return;
    final before = fittedHeight;
    _heightLimit = value;
    if ((fittedHeight - before).abs() > .01) markNeedsLayout();
  }

  double get naturalHeight => rowHeights.fold(0, (height, row) => height + row);

  double get fittedHeight {
    var height = 0.0;
    for (final row in rowHeights) {
      if (height > 0 && height + row > _heightLimit + .01) break;
      height += row;
    }
    return height;
  }

  @override
  void performLayout() {
    final height = constraints.constrainHeight(fittedHeight);
    child!.layout(constraints.tighten(height: height), parentUsesSize: true);
    size = constraints.constrain(child!.size);
    readingHeight = size.height;
  }
}
