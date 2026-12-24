import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// One vertical viewport and one horizontal offset for the entire table.
/// Only visible rows are built; fixed extents keep the scroll range stable.
class LazyPinnedTable extends StatelessWidget {
  const LazyPinnedTable(
      {super.key,
      required this.horizontal,
      required this.vertical,
      required this.pinnedWidth,
      required this.contentWidth,
      required this.headerHeight,
      required this.header,
      required this.pinnedHeader,
      required this.rowCount,
      required this.rowBuilder,
      required this.pinnedBuilder,
      this.rowHeight = 84,
      this.rowExtent,
      this.footer,
      this.horizontalKey,
      this.verticalKey});
  final ScrollController horizontal, vertical;
  final double pinnedWidth, contentWidth, headerHeight, rowHeight;
  final Widget header, pinnedHeader;
  final int rowCount;
  final IndexedWidgetBuilder rowBuilder, pinnedBuilder;
  final double Function(int)? rowExtent;
  final Widget? footer;
  final Key? horizontalKey, verticalKey;

  Widget _row(Widget body, Widget pinned, double height) => SizedBox(
      height: height,
      child: Stack(children: [
        Row(children: [
          SizedBox(width: pinnedWidth),
          SizedBox(width: contentWidth, height: height, child: body)
        ]),
        if (pinnedWidth > 0)
          Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: AnimatedBuilder(
                  animation: horizontal,
                  child: RepaintBoundary(
                      child: SizedBox(width: pinnedWidth, child: pinned)),
                  builder: (_, child) => Transform.translate(
                      offset: Offset(
                          horizontal.hasClients ? horizontal.offset : 0, 0),
                      child: child))),
      ]));

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final delegate = _KnownExtentDelegate(
            (context, index) => _row(
                rowBuilder(context, index),
                pinnedBuilder(context, index),
                rowExtent?.call(index) ?? rowHeight),
            childCount: rowCount,
            totalExtent: rowExtent == null
                ? rowCount * rowHeight
                : List.generate(rowCount, (i) => rowExtent!(i))
                    .fold<double>(0, (sum, h) => sum + h));
        return ScrollConfiguration(
            behavior:
                ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: Scrollbar(
                controller: vertical,
                notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
                child: Listener(
                    onPointerSignal: (event) {
                      // Wheel scrolling over the fixed header should also move the body. A
                      // child viewport wins the resolver first; boundaries still bubble out.
                      if (event is! PointerScrollEvent ||
                          event.scrollDelta.dy == 0 ||
                          !vertical.hasClients) return;
                      final p = vertical.position;
                      final next = (p.pixels + event.scrollDelta.dy)
                          .clamp(p.minScrollExtent, p.maxScrollExtent);
                      if (next == p.pixels) return;
                      GestureBinding.instance.pointerSignalResolver.register(
                          event, (_) => p.pointerScroll(event.scrollDelta.dy));
                    },
                    child: Scrollbar(
                        controller: horizontal,
                        thumbVisibility: true,
                        notificationPredicate: (n) =>
                            n.metrics.axis == Axis.horizontal,
                        child: SingleChildScrollView(
                          key: horizontalKey,
                          controller: horizontal,
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                              width: math.max(
                                  c.maxWidth, pinnedWidth + contentWidth),
                              height: c.maxHeight,
                              child: Column(children: [
                                RepaintBoundary(
                                    child: _row(
                                        header, pinnedHeader, headerHeight)),
                                Expanded(
                                    child: CustomScrollView(
                                        key: verticalKey,
                                        controller: vertical,
                                        primary: false,
                                        slivers: [
                                      if (rowExtent == null)
                                        SliverFixedExtentList(
                                            itemExtent: rowHeight,
                                            delegate: delegate)
                                      else
                                        SliverVariedExtentList(
                                            itemExtentBuilder: (index, _) =>
                                                index < rowCount
                                                    ? rowExtent!(index)
                                                    : null,
                                            delegate: delegate),
                                      if (footer != null)
                                        SliverToBoxAdapter(
                                            child: Align(
                                                alignment: Alignment.topLeft,
                                                child: AnimatedBuilder(
                                                    animation: horizontal,
                                                    child: SizedBox(
                                                        width: c.maxWidth,
                                                        child: footer),
                                                    builder: (_, child) =>
                                                        Transform.translate(
                                                            offset: Offset(
                                                                horizontal
                                                                        .hasClients
                                                                    ? horizontal
                                                                        .offset
                                                                    : 0,
                                                                0),
                                                            child: child)))),
                                    ])),
                              ])),
                        )))));
      });
}

class _KnownExtentDelegate extends SliverChildBuilderDelegate {
  _KnownExtentDelegate(super.builder,
      {required super.childCount, required this.totalExtent});
  final double totalExtent;
  @override
  double estimateMaxScrollOffset(int firstIndex, int lastIndex,
          double leadingScrollOffset, double trailingScrollOffset) =>
      totalExtent;
}
