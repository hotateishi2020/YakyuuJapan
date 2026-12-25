import 'dart:math' as math;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Equal-width columns whose shared height comes from actual wrapped layout.
/// Intrinsic height estimates can miss extra runs in Wrap (e.g. FA badges).
class EqualHeightColumns extends MultiChildRenderObjectWidget {
  const EqualHeightColumns(
      {super.key, required this.columnWidth, super.children});
  final double columnWidth;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderEqualHeightColumns(columnWidth);
  @override
  void updateRenderObject(
      BuildContext context, covariant RenderEqualHeightColumns renderObject) {
    renderObject.columnWidth = columnWidth;
  }
}

class _ColumnData extends ContainerBoxParentData<RenderBox> {}

class RenderEqualHeightColumns extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ColumnData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ColumnData> {
  RenderEqualHeightColumns(this._columnWidth);
  double _columnWidth;
  set columnWidth(double value) {
    if (_columnWidth == value) return;
    _columnWidth = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ColumnData) child.parentData = _ColumnData();
  }

  @override
  void performLayout() {
    final natural = BoxConstraints.tightFor(width: _columnWidth);
    var height = 0.0;
    var child = firstChild;
    while (child != null) {
      child.layout(natural, parentUsesSize: true);
      height = math.max(height, child.size.height);
      child = (child.parentData! as _ColumnData).nextSibling;
    }
    size = constraints.constrain(Size(childCount * _columnWidth, height));
    // A tight height makes each column its own relayout boundary: later API
    // responses can then grow its contents without notifying this parent.
    // Keep height unbounded so content changes always propagate and remeasure.
    final shared = BoxConstraints(
        minWidth: _columnWidth, maxWidth: _columnWidth, minHeight: size.height);
    child = firstChild;
    var index = 0;
    while (child != null) {
      child.layout(shared, parentUsesSize: true);
      final data = child.parentData! as _ColumnData;
      data.offset = Offset(index++ * _columnWidth, 0);
      child = data.nextSibling;
    }
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    var height = 0.0;
    var child = firstChild;
    while (child != null) {
      height = math.max(
          height,
          child
              .getDryLayout(BoxConstraints.tightFor(width: _columnWidth))
              .height);
      child = (child.parentData! as _ColumnData).nextSibling;
    }
    return constraints.constrain(Size(childCount * _columnWidth, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
