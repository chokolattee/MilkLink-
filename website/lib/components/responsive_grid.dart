import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Responsive column grid: as many columns of at least [minItemWidth] as fit
/// (1 to [maxColumns]); each child takes its span of columns and wraps to the
/// next row when it does not fit.
///
/// It is a render object, not a LayoutBuilder, on purpose. LayoutBuilder
/// cannot report intrinsic sizes, so a grid built on it fails inside
/// AlertDialog, popup menus, IntrinsicHeight or DataTable ("LayoutBuilder does
/// not support returning intrinsic dimensions"). The failed box then has no
/// size, and the next mouse move reports "Cannot hit test a render box with no
/// size" followed by MouseTracker assertions. This grid answers intrinsic
/// and dry-layout queries, so it is safe in any parent.
///
/// With no width limit (inside a Row or a horizontal scroller) children stack
/// in one column at their natural width.
class ResponsiveGrid extends MultiChildRenderObjectWidget {
  ResponsiveGrid({
    super.key,
    required List<Widget> children,
    List<int>? spans,
    required this.minItemWidth,
    this.maxColumns = 3,
    this.spacing = 16,
    this.runSpacing = 16,
  }) : super(children: [
          for (var i = 0; i < children.length; i++) GridSpan(span: spans == null ? 1 : spans[i], child: children[i]),
        ]);

  final double minItemWidth;
  final int maxColumns;
  final double spacing;
  final double runSpacing;

  @override
  RenderResponsiveGrid createRenderObject(BuildContext context) =>
      RenderResponsiveGrid(minItemWidth: minItemWidth, maxColumns: maxColumns, spacing: spacing, runSpacing: runSpacing);

  @override
  void updateRenderObject(BuildContext context, RenderResponsiveGrid renderObject) {
    renderObject
      ..minItemWidth = minItemWidth
      ..maxColumns = maxColumns
      ..spacing = spacing
      ..runSpacing = runSpacing;
  }
}

class GridParentData extends ContainerBoxParentData<RenderBox> {
  int span = 1;
}

/// Number of columns a [ResponsiveGrid] child spans.
class GridSpan extends ParentDataWidget<GridParentData> {
  const GridSpan({super.key, required this.span, required super.child});
  final int span;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as GridParentData;
    if (data.span != span) {
      data.span = span;
      final parent = renderObject.parent;
      if (parent is RenderObject) parent.markNeedsLayout();
    }
  }

  @override
  Type get debugTypicalAncestorWidgetClass => ResponsiveGrid;
}

class RenderResponsiveGrid extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, GridParentData>, RenderBoxContainerDefaultsMixin<RenderBox, GridParentData> {
  RenderResponsiveGrid({required double minItemWidth, required int maxColumns, required double spacing, required double runSpacing})
      : _minItemWidth = minItemWidth,
        _maxColumns = maxColumns,
        _spacing = spacing,
        _runSpacing = runSpacing;

  double _minItemWidth;
  set minItemWidth(double v) {
    if (v == _minItemWidth) return;
    _minItemWidth = v;
    markNeedsLayout();
  }

  int _maxColumns;
  set maxColumns(int v) {
    if (v == _maxColumns) return;
    _maxColumns = v;
    markNeedsLayout();
  }

  double _spacing;
  set spacing(double v) {
    if (v == _spacing) return;
    _spacing = v;
    markNeedsLayout();
  }

  double _runSpacing;
  set runSpacing(double v) {
    if (v == _runSpacing) return;
    _runSpacing = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! GridParentData) child.parentData = GridParentData();
  }

  int _columns(double width) {
    if (!width.isFinite) return 1;
    return ((width + _spacing) / (_minItemWidth + _spacing)).floor().clamp(1, math.max(1, _maxColumns));
  }

  /// Walks the children in grid order. [measure] gets each child and its
  /// column width (null when the width is unbounded) and returns its size.
  /// With [place] the child offsets are stored.
  Size _run(double maxWidth, Size Function(RenderBox child, double? width) measure, {bool place = false}) {
    final cols = _columns(maxWidth);
    final double? unit = maxWidth.isFinite ? math.max(0.0, (maxWidth - (cols - 1) * _spacing) / cols) : null;
    var y = 0.0, rowHeight = 0.0, widest = 0.0;
    var col = 0;
    var any = false;
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as GridParentData;
      final span = data.span.clamp(1, cols);
      if (col > 0 && col + span > cols) {
        y += rowHeight + _runSpacing;
        rowHeight = 0;
        col = 0;
      }
      final double? width = unit == null ? null : (span >= cols ? maxWidth : unit * span + _spacing * (span - 1));
      final s = measure(child, width);
      if (place) data.offset = Offset(unit == null ? 0 : col * (unit + _spacing), y);
      rowHeight = math.max(rowHeight, s.height);
      widest = math.max(widest, s.width);
      col += span;
      if (col >= cols) {
        // Row full: the next child starts a new row.
        y += rowHeight + _runSpacing;
        rowHeight = 0;
        col = 0;
      }
      any = true;
      child = data.nextSibling;
    }
    // Drop the run spacing added after a full last row.
    final height = !any ? 0.0 : (col == 0 ? y - _runSpacing : y + rowHeight);
    return Size(maxWidth.isFinite ? maxWidth : widest, math.max(0.0, height));
  }

  static BoxConstraints _childConstraints(double? width) => width == null ? const BoxConstraints() : BoxConstraints.tightFor(width: width);

  @override
  void performLayout() {
    final measured = _run(
      constraints.maxWidth,
      (child, width) {
        child.layout(_childConstraints(width), parentUsesSize: true);
        return child.size;
      },
      place: true,
    );
    size = constraints.constrain(measured);
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    return constraints.constrain(_run(constraints.maxWidth, (child, width) => child.getDryLayout(_childConstraints(width))));
  }

  double _maxChild(double Function(RenderBox child) f) {
    var result = 0.0;
    var child = firstChild;
    while (child != null) {
      result = math.max(result, f(child));
      child = childAfter(child);
    }
    return result;
  }

  @override
  double computeMinIntrinsicWidth(double height) => _maxChild((c) => c.getMinIntrinsicWidth(double.infinity));

  @override
  double computeMaxIntrinsicWidth(double height) => _maxChild((c) => c.getMaxIntrinsicWidth(double.infinity));

  double _heightFor(double width) =>
      _run(width, (child, w) => Size(0, child.getMaxIntrinsicHeight(w ?? double.infinity))).height;

  @override
  double computeMinIntrinsicHeight(double width) => _heightFor(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _heightFor(width);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) => defaultComputeDistanceToFirstActualBaseline(baseline);

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => defaultHitTestChildren(result, position: position);
}
