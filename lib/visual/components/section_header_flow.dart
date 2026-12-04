import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Keep a section name intact before giving its actions the same row.
/// Measures actual controls once; no intrinsic pass or post-frame resize.
class SectionHeaderFlow extends MultiChildRenderObjectWidget {
  SectionHeaderFlow({
    required Widget title,
    required Widget actions,
    required this.minimumTitleWidth,
    required this.forceStack,
    required this.direction,
    required this.horizontalGap,
    required this.verticalGap,
    super.key,
  }) : super(children: [title, actions]);

  final double minimumTitleWidth;
  final bool forceStack;
  final TextDirection direction;
  final double horizontalGap;
  final double verticalGap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _HeaderFlowRender(this);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _HeaderFlowRender).configuration = this;
  }
}

class _HeaderParentData extends ContainerBoxParentData<RenderBox> {}

class _HeaderFlowRender extends RenderBox
    with
        ContainerRenderObjectMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        >,
        RenderBoxContainerDefaultsMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        > {
  _HeaderFlowRender(this._configuration);
  SectionHeaderFlow _configuration;
  set configuration(SectionHeaderFlow value) {
    if (_configuration.minimumTitleWidth != value.minimumTitleWidth ||
        _configuration.forceStack != value.forceStack ||
        _configuration.direction != value.direction ||
        _configuration.horizontalGap != value.horizontalGap ||
        _configuration.verticalGap != value.verticalGap) {
      markNeedsLayout();
    }
    _configuration = value;
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! ContainerBoxParentData<RenderBox>) {
      child.parentData = _HeaderParentData();
    }
  }

  @override
  void performLayout() {
    assert(constraints.hasBoundedWidth);
    final title = firstChild!;
    final actions = lastChild!;
    final width = constraints.maxWidth;
    actions.layout(BoxConstraints(maxWidth: width), parentUsesSize: true);
    final gap = actions.size.isEmpty ? 0.0 : _configuration.horizontalGap;
    final remaining = math.max(0.0, width - actions.size.width - gap);
    final stacked =
        _configuration.forceStack ||
        remaining < _configuration.minimumTitleWidth;
    title.layout(
      BoxConstraints.tightFor(width: stacked ? width : remaining),
      parentUsesSize: true,
    );
    final verticalGap = actions.size.isEmpty ? 0.0 : _configuration.verticalGap;
    final height = stacked
        ? title.size.height + verticalGap + actions.size.height
        : math.max(title.size.height, actions.size.height);
    size = constraints.constrain(Size(width, height));
    final rtl = _configuration.direction == TextDirection.rtl;
    (title.parentData! as ContainerBoxParentData<RenderBox>).offset = Offset(
      rtl && !stacked ? width - title.size.width : 0,
      stacked ? 0 : (height - title.size.height) / 2,
    );
    (actions.parentData! as ContainerBoxParentData<RenderBox>).offset = Offset(
      rtl ? 0 : width - actions.size.width,
      stacked
          ? title.size.height + verticalGap
          : (height - actions.size.height) / 2,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
