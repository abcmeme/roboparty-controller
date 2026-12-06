import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/robot_state.dart';

/// Compact industrial attitude horizon + live velocity & torque HUD card.
class AttitudeHorizonCard extends StatelessWidget {
  const AttitudeHorizonCard({
    super.key,
    required this.telemetry,
    required this.connected,
    required this.targetVx,
    required this.targetVy,
    required this.targetWz,
  });

  final RobotTelemetry telemetry;
  final bool connected;
  final double targetVx;
  final double targetVy;
  final double targetWz;

  @override
  Widget build(BuildContext context) {
    final tiltDeg = math.sqrt(
      telemetry.rollDeg * telemetry.rollDeg + telemetry.pitchDeg * telemetry.pitchDeg,
    );
    final Color tiltColor = !connected
        ? Colors.white38
        : tiltDeg > 22.0
            ? const Color(0xFFFF5252)
            : tiltDeg > 12.0
                ? const Color(0xFFFFB74D)
                : const Color(0xFF2CE5A7);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF111927),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Row(
        children: [
          // Mini artificial horizon circle
          SizedBox(
            width: 56,
            height: 56,
            child: CustomPaint(
              painter: _HorizonPainter(
                rollDeg: telemetry.rollDeg,
                pitchDeg: telemetry.pitchDeg,
                accent: tiltColor,
                active: connected && telemetry.imuAlive,
              ),
            ),
          ),
          const SizedBox(width: 10),
          // Digital telemetry metrics
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    _metric('俯仰', '${telemetry.pitchDeg.toStringAsFixed(1)}°', tiltColor),
                    _metric('横滚', '${telemetry.rollDeg.toStringAsFixed(1)}°', tiltColor),
                    _metric('峰值力矩', '${telemetry.maxTau.toStringAsFixed(0)}Nm', const Color(0xFF64B5F6)),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _metric('Vx', '${targetVx.toStringAsFixed(2)}m/s', const Color(0xFF38BDF8)),
                    _metric('Vy', '${targetVy.toStringAsFixed(2)}m/s', const Color(0xFF38BDF8)),
                    _metric('Wz', '${targetWz.toStringAsFixed(2)}r/s', const Color(0xFFA78BFA)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metric(String label, String value, Color valueColor) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(color: Colors.white38, fontSize: 9.5),
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            value,
            style: TextStyle(
              color: valueColor,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              fontFamily: 'monospace',
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _HorizonPainter extends CustomPainter {
  const _HorizonPainter({
    required this.rollDeg,
    required this.pitchDeg,
    required this.accent,
    required this.active,
  });

  final double rollDeg;
  final double pitchDeg;
  final Color accent;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2 - 2;

    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: center, radius: r)));

    // Sky / Ground split rotated by roll and shifted by pitch
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-rollDeg * math.pi / 180.0);
    final pitchPx = (pitchDeg.clamp(-40.0, 40.0) / 40.0) * (r * 0.75);

    // Sky
    canvas.drawRect(
      Rect.fromLTRB(-r * 2, -r * 2, r * 2, pitchPx),
      Paint()..color = const Color(0xFF162742),
    );
    // Ground
    canvas.drawRect(
      Rect.fromLTRB(-r * 2, pitchPx, r * 2, r * 2),
      Paint()..color = const Color(0xFF282019),
    );
    // Horizon line
    canvas.drawLine(
      Offset(-r * 2, pitchPx),
      Offset(r * 2, pitchPx),
      Paint()
        ..color = active ? accent : Colors.white30
        ..strokeWidth = 1.6,
    );
    canvas.restore();

    // Fixed aircraft/robot center reticle
    final reticlePaint = Paint()
      ..color = Colors.white70
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(center.dx - 11, center.dy), Offset(center.dx - 4, center.dy), reticlePaint);
    canvas.drawLine(Offset(center.dx + 4, center.dy), Offset(center.dx + 11, center.dy), reticlePaint);
    canvas.drawCircle(center, 2.0, Paint()..color = accent);

    // Outer bezel
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = active ? accent.withValues(alpha: 0.75) : Colors.white24,
    );
  }

  @override
  bool shouldRepaint(covariant _HorizonPainter old) {
    return old.rollDeg != rollDeg ||
        old.pitchDeg != pitchDeg ||
        old.accent != accent ||
        old.active != active;
  }
}
