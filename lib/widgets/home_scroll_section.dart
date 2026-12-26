import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Retain expensive HOME tables without running their animations off screen or
/// competing with the page's scroll animation. Data updates remain enabled.
class HomeScrollSection extends StatefulWidget {
  const HomeScrollSection({super.key, required this.child});
  final Widget child;

  /// Decode and apply large responses after wheel/drag scrolling settles.
  /// Outside HOME the caller proceeds immediately.
  static Future<void> waitForIdle(BuildContext context) {
    if (!context.mounted) return Future<void>.value();
    return context.findAncestorStateOfType<_HomeScrollSectionState>()?._waitForIdle()
        ?? Future<void>.value();
  }

  @override
  State<HomeScrollSection> createState() => _HomeScrollSectionState();
}

class _HomeScrollSectionState extends State<HomeScrollSection>
    with AutomaticKeepAliveClientMixin {
  ScrollPosition? _position;
  final _animate = ValueNotifier(false);
  bool _checkScheduled = false;
  Timer? _scrollSettled;
  bool _moving = false;
  Completer<void>? _idle;
  bool get _isMoving => _moving || (_position?.isScrollingNotifier.value ?? false);

  Future<void> _waitForIdle() {
    if (!_isMoving) return Future<void>.value();
    return (_idle ??= Completer<void>()).future;
  }

  void _releaseUpdates() {
    _idle?.complete();
    _idle = null;
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (_position != position) {
      _removeListeners();
      _position = position;
      position?.addListener(_scrollChanged);
      position?.isScrollingNotifier.addListener(_scheduleCheck);
    }
    _scheduleCheck();
  }

  void _removeListeners() {
    _position?.removeListener(_scrollChanged);
    _position?.isScrollingNotifier.removeListener(_scheduleCheck);
  }

  void _scrollChanged() {
    // Wheel/trackpad pointerScroll can enter and leave the scrolling activity
    // in the same event. Keep animations quiet until the wheel stream ends too.
    _moving = true;
    _scrollSettled?.cancel();
    _scrollSettled = Timer(const Duration(milliseconds: 120), () {
      _moving = false;
      _scheduleCheck();
      WidgetsBinding.instance.ensureVisualUpdate();
    });
    _scheduleCheck();
  }

  void _scheduleCheck() {
    if (_checkScheduled) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (!mounted) return;
      final box = context.findRenderObject();
      var visible = false;
      if (box is RenderBox && box.attached && box.hasSize) {
        final viewport = RenderAbstractViewport.maybeOf(box);
        if (viewport != null) {
          final transform = box.getTransformTo(viewport);
          // A sliver returns a zero matrix for children in its keep-alive
          // bucket. Such a retained child is not actually on screen.
          if (transform.determinant() != 0) {
            final bounds =
                MatrixUtils.transformRect(transform, Offset.zero & box.size);
            visible = bounds.overlaps(viewport.paintBounds);
          }
        } else {
          visible = true;
        }
      }
      if (!_isMoving) _releaseUpdates();
      _animate.value = visible &&
          !_moving &&
          !(_position?.isScrollingNotifier.value ?? false);
    });
  }

  @override
  void dispose() {
    _removeListeners();
    _releaseUpdates();
    _scrollSettled?.cancel();
    _animate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    _scheduleCheck();
    return ValueListenableBuilder<bool>(
      valueListenable: _animate,
      child: RepaintBoundary(child: widget.child),
      builder: (_, enabled, child) =>
          TickerMode(enabled: enabled, child: child!),
    );
  }
}
