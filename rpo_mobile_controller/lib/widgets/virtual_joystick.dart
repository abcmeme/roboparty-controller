import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Multi-touch-safe virtual joystick using raw pointer tracking (no GestureArena delay).
///
/// Outputs normalized (x, y) in [-1.0, +1.0]:
///   - x: -1 left, +1 right
///   - y: -1 up,   +1 down
/// When [horizontalOnly] is true, vertical movement is locked to 0 for precision yaw steering.
class VirtualJoystick extends StatefulWidget {
  const VirtualJoystick({
    super.key,
    required this.onChanged,
    required this.accentColor,
    required this.title,
    this.subtitle = '',
    this.horizontalOnly = false,
    this.enabled = true,
    this.topLabel = '前',
    this.bottomLabel = '后',
    this.leftLabel = '左移',
    this.rightLabel = '右移',
    this.deadzone = 0.06,
  });

  final void Function(double x, double y) onChanged;
  final Color accentColor;
  final String title;
  final String subtitle;
  final bool horizontalOnly;
  final bool enabled;
  final String topLabel;
  final String bottomLabel;
  final String leftLabel;
  final String rightLabel;
  final double deadzone;

  @override
  State<VirtualJoystick> createState() => _VirtualJoystickState();
}

class _VirtualJoystickState extends State<VirtualJoystick> {
  int? _pointerId;
  Offset _norm = Offset.zero;

  void _updateFromLocal(Offset localPos, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = (math.min(size.width, size.height) / 2) - 28.0;
    if (maxRadius <= 10) return;

    final delta = localPos - center;
    double dx = delta.dx / maxRadius;
    double dy = widget.horizontalOnly ? 0.0 : (delta.dy / maxRadius);

    final mag = math.sqrt(dx * dx + dy * dy);
    if (mag > 1.0) {
      dx /= mag;
      dy /= mag;
    }

    final double outX = dx.abs() < widget.deadzone ? 0.0 : dx;
    final double outY = dy.abs() < widget.deadzone ? 0.0 : dy;

    setState(() {
      _norm = Offset(dx, dy);
    });
    widget.onChanged(outX, outY);
  }

  void _reset() {
    if (_pointerId != null || _norm != Offset.zero) {
      _pointerId = null;
      setState(() {
        _norm = Offset.zero;
      });
      widget.onChanged(0.0, 0.0);
    }
  }

  @override
  void didUpdateWidget(covariant VirtualJoystick oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && oldWidget.enabled) {
      _reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.min(constraints.maxWidth, constraints.maxHeight);
        final padSize = Size(side, side);
        final active = _pointerId != null;

        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: active ? widget.accentColor : Colors.white24,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  widget.title,
                  style: TextStyle(
                    color: widget.enabled ? Colors.white : Colors.white38,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
                if (widget.subtitle.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Text(
                    widget.subtitle,
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 10.5,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: side,
              height: side,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) {
                  if (!widget.enabled || _pointerId != null) return;
                  _pointerId = e.pointer;
                  HapticFeedback.selectionClick();
                  _updateFromLocal(e.localPosition, padSize);
                },
                onPointerMove: (e) {
                  if (e.pointer != _pointerId || !widget.enabled) return;
                  _updateFromLocal(e.localPosition, padSize);
                },
                onPointerUp: (e) {
                  if (e.pointer != _pointerId) return;
                  HapticFeedback.lightImpact();
                  _reset();
                },
                onPointerCancel: (e) {
                  if (e.pointer != _pointerId) return;
                  _reset();
                },
                child: CustomPaint(
                  size: padSize,
                  painter: _JoystickPainter(
                    norm: _norm,
                    active: active,
                    enabled: widget.enabled,
                    horizontalOnly: widget.horizontalOnly,
                    accent: widget.accentColor,
                    topLabel: widget.topLabel,
                    bottomLabel: widget.bottomLabel,
                    leftLabel: widget.leftLabel,
                    rightLabel: widget.rightLabel,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _JoystickPainter extends CustomPainter {
  const _JoystickPainter({
    required this.norm,
    required this.active,
    required this.enabled,
    required this.horizontalOnly,
    required this.accent,
    required this.topLabel,
    required this.bottomLabel,
    required this.leftLabel,
    required this.rightLabel,
  });

  final Offset norm;
  final bool active;
  final bool enabled;
  final bool horizontalOnly;
  final Color accent;
  final String topLabel;
  final String bottomLabel;
  final String leftLabel;
  final String rightLabel;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = math.min(size.width, size.height) / 2 - 4;
    final travelR = outerR - 26;
    final color = enabled ? accent : Colors.blueGrey;

    // Outer recessed pad housing
    final bgPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFF1A2438),
          const Color(0xFF0E1522),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: outerR));
    canvas.drawCircle(center, outerR, bgPaint);

    // Outer border ring
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = active ? 2.2 : 1.4
      ..color = active ? color.withValues(alpha: 0.85) : Colors.white.withValues(alpha: 0.14);
    canvas.drawCircle(center, outerR, borderPaint);

    // Concentric calibration rings
    final guidePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = Colors.white.withValues(alpha: 0.08);
    canvas.drawCircle(center, outerR * 0.62, guidePaint);
    canvas.drawCircle(center, outerR * 0.25, guidePaint);

    // Crosshairs or horizontal yaw rail
    if (horizontalOnly) {
      final railRect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: center, width: outerR * 1.72, height: 34),
        const Radius.circular(17),
      );
      canvas.drawRRect(
        railRect,
        Paint()..color = Colors.white.withValues(alpha: 0.05),
      );
      canvas.drawRRect(
        railRect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = color.withValues(alpha: 0.22),
      );
    } else {
      canvas.drawLine(
        Offset(center.dx - outerR * 0.82, center.dy),
        Offset(center.dx + outerR * 0.82, center.dy),
        guidePaint,
      );
      canvas.drawLine(
        Offset(center.dx, center.dy - outerR * 0.82),
        Offset(center.dx, center.dy + outerR * 0.82),
        guidePaint,
      );
    }

    // Directional labels inside ring
    void drawDirLabel(String text, Offset pos) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: Colors.white.withValues(alpha: enabled ? 0.45 : 0.20),
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
    }

    if (!horizontalOnly) {
      drawDirLabel(topLabel, Offset(center.dx, center.dy - outerR + 15));
      drawDirLabel(bottomLabel, Offset(center.dx, center.dy + outerR - 15));
      drawDirLabel(leftLabel, Offset(center.dx - outerR + 19, center.dy));
      drawDirLabel(rightLabel, Offset(center.dx + outerR - 19, center.dy));
    } else {
      drawDirLabel('左右滑动转向', Offset(center.dx, center.dy - outerR * 0.56));
      drawDirLabel(leftLabel, Offset(center.dx - outerR * 0.56, center.dy + outerR * 0.50));
      drawDirLabel(rightLabel, Offset(center.dx + outerR * 0.56, center.dy + outerR * 0.50));
    }

    // Knob position & glowing vector line
    final knobCenter = center + Offset(norm.dx * travelR, norm.dy * travelR);
    if (norm.distance > 0.03) {
      canvas.drawLine(
        center,
        knobCenter,
        Paint()
          ..color = color.withValues(alpha: 0.7)
          ..strokeWidth = 3.0
          ..strokeCap = StrokeCap.round,
      );
    }

    // Knob glow
    if (active) {
      canvas.drawCircle(
        knobCenter,
        31,
        Paint()
          ..color = color.withValues(alpha: 0.24)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );
    }

    // Knob cap
    final knobR = 25.0;
    final knobPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.25, -0.3),
        colors: [
          active ? color : const Color(0xFF33415C),
          active ? color.withValues(alpha: 0.55) : const Color(0xFF1C2538),
        ],
      ).createShader(Rect.fromCircle(center: knobCenter, radius: knobR));
    canvas.drawCircle(knobCenter, knobR, knobPaint);

    canvas.drawCircle(
      knobCenter,
      knobR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = active ? Colors.white.withValues(alpha: 0.9) : color.withValues(alpha: 0.55),
    );
    canvas.drawCircle(
      knobCenter,
      5.5,
      Paint()..color = active ? Colors.white : color.withValues(alpha: 0.8),
    );
  }

  @override
  bool shouldRepaint(covariant _JoystickPainter old) {
    return old.norm != norm ||
        old.active != active ||
        old.enabled != enabled ||
        old.horizontalOnly != horizontalOnly ||
        old.accent != accent;
  }
}
