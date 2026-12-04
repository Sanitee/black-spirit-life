part of 'recipe_book_item_info_view.dart';

/// Fits a long list using its small set of distinct recipe layouts, while only
/// mounting the actual outputs near the reading position. The invisible sizing
/// tree has no focus, pointer or semantics participation.
class _ReferenceLazyReadingViewport extends MultiChildRenderObjectWidget {
  _ReferenceLazyReadingViewport({
    required Widget measurement,
    required Widget child,
  }) : super(
         children: [
           _ReferenceMeasurement(child: ExcludeFocus(child: measurement)),
           child,
         ],
       );

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderReferenceLazyReadingViewport();
}

class _ReferenceMeasurement extends Offstage {
  const _ReferenceMeasurement({required super.child});
  @override
  RenderOffstage createRenderObject(BuildContext context) =>
      _RenderReferenceMeasurement();
}

class _RenderReferenceMeasurement extends RenderOffstage {
  @override
  bool get sizedByParent => false;
  @override
  void performLayout() {
    child!.layout(constraints, parentUsesSize: true);
    // Report the fitted measurement to our parent, while Offstage still
    // excludes this tree from painting, hit testing and semantics.
    size = child!.size;
  }
}

class _ReferenceLazyParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderReferenceLazyReadingViewport extends RenderBox
    with
        ContainerRenderObjectMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        > {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! ContainerBoxParentData<RenderBox>) {
      child.parentData = _ReferenceLazyParentData();
    }
  }

  @override
  void performLayout() {
    final measurement = firstChild! as _RenderReferenceMeasurement;
    measurement.layout(constraints, parentUsesSize: true);
    size = constraints.constrain(measurement.size);
    lastChild!.layout(BoxConstraints.tight(size), parentUsesSize: true);
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      context.paintChild(lastChild!, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      lastChild!.hitTest(result, position: position);

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      visitor(lastChild!);
}
