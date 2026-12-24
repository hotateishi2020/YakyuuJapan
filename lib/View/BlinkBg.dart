import 'package:flutter/material.dart';

// 背景と枠線を点滅させる（テキストは前面で固定）
class BlinkBg extends StatefulWidget {
  final Widget child;
  final BoxDecoration base;
  final Color color;
  final double radius;
  final Duration duration;
  final double fillMin;
  final double fillMax;
  final Color borderColor;
  final double borderWidth;

  const BlinkBg({
    super.key,
    required this.child,
    required this.base,
    required this.color,
    this.radius = 4,
    this.duration = const Duration(milliseconds: 1000),
    this.fillMin = 0,
    this.fillMax = 0.85,
    this.borderColor = Colors.orange,
    this.borderWidth = 1,
  });

  @override
  State<BlinkBg> createState() => _BlinkBgState();
}

class _BlinkBgState extends State<BlinkBg> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final CurvedAnimation _t;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.duration)..repeat(reverse: true);
    _t = CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _ctrl.stop();
      _ctrl.value=1;
    } else if (!_ctrl.isAnimating) {
      _ctrl.repeat(reverse:true);
    }
  }

  @override
  void didUpdateWidget(BlinkBg oldWidget) {
    super.didUpdateWidget(oldWidget);
    if(oldWidget.duration!=widget.duration) _ctrl.duration=widget.duration;
  }

  @override
  void dispose() {
    _t.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child:DecoratedBox(decoration:widget.base,
      child:CustomPaint(painter:_BlinkPaint(widget,_t),
        child:Align(alignment:AlignmentDirectional.topStart,widthFactor:1,heightFactor:1,
          child:RepaintBoundary(child:widget.child)))));
}

/// Repaint only: blinking never rebuilds or relays out the surrounding table.
class _BlinkPaint extends CustomPainter {
  _BlinkPaint(this.config,this.animation):super(repaint:animation);
  final BlinkBg config;
  final Animation<double> animation;
  @override
  void paint(Canvas canvas, Size size) {
    final span=(config.fillMax-config.fillMin).clamp(0.0,1.0);
    final alpha=(config.fillMin+span*animation.value).clamp(0.0,1.0);
    final borderAlpha=(config.fillMin+(1-config.fillMin)*animation.value).clamp(0.0,1.0);
    final rect=Offset.zero & size;
    canvas.drawRRect(RRect.fromRectAndRadius(rect,Radius.circular(config.radius)),
      Paint()..color=config.color.withValues(alpha:alpha));
    if(config.borderWidth>0) {
      final inset=config.borderWidth/2;
      canvas.drawRRect(RRect.fromRectAndRadius(rect.deflate(inset),Radius.circular((config.radius-inset).clamp(0.0,double.infinity))),
        Paint()..color=config.borderColor.withValues(alpha:borderAlpha)..style=PaintingStyle.stroke..strokeWidth=config.borderWidth);
    }
  }
  @override
  bool shouldRepaint(_BlinkPaint old)=>old.config!=config || old.animation!=animation;
}
