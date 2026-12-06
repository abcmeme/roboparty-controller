import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Tactile button supporting either instant tap or safe press-and-hold (with fill progress bar)
/// so dangerous/high-motion actions (like supine/prone getup) cannot be triggered by an accidental brush.
class SafetyActionButton extends StatefulWidget {
  const SafetyActionButton({
    super.key,
    required this.label,
    required this.sublabel,
    required this.icon,
    required this.color,
    required this.onTrigger,
    this.enabled = true,
    this.active = false,
    this.holdDuration,
    this.height = 46,
  });

  final String label;
  final String sublabel;
  final IconData icon;
  final Color color;
  final VoidCallback onTrigger;
  final bool enabled;
  final bool active;
  final Duration? holdDuration;
  final double height;

  @override
  State<SafetyActionButton> createState() => _SafetyActionButtonState();
}

class _SafetyActionButtonState extends State<SafetyActionButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _holdCtrl;
  bool _triggered = false;

  @override
  void initState() {
    super.initState();
    _holdCtrl = AnimationController(
      vsync: this,
      duration: widget.holdDuration ?? const Duration(milliseconds: 550),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && !_triggered) {
          _triggered = true;
          HapticFeedback.heavyImpact();
          widget.onTrigger();
          _holdCtrl.reset();
        }
      });
  }

  @override
  void dispose() {
    _holdCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isHold = widget.holdDuration != null;
    final effectiveColor = widget.enabled ? widget.color : Colors.blueGrey;

    return GestureDetector(
      onTap: !isHold && widget.enabled
          ? () {
              HapticFeedback.mediumImpact();
              widget.onTrigger();
            }
          : null,
      onTapDown: isHold && widget.enabled
          ? (_) {
              _triggered = false;
              HapticFeedback.selectionClick();
              _holdCtrl.forward(from: 0.0);
            }
          : null,
      onTapUp: isHold
          ? (_) {
              if (!_triggered) _holdCtrl.reset();
            }
          : null,
      onTapCancel: isHold
          ? () {
              _holdCtrl.reset();
            }
          : null,
      child: AnimatedBuilder(
        animation: _holdCtrl,
        builder: (context, _) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: widget.height,
              decoration: BoxDecoration(
                color: widget.active
                    ? effectiveColor.withValues(alpha: 0.28)
                    : const Color(0xFF151F30),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: widget.active
                      ? effectiveColor
                      : effectiveColor.withValues(alpha: widget.enabled ? 0.45 : 0.16),
                  width: widget.active ? 1.8 : 1.2,
                ),
              ),
              child: Stack(
                children: [
                  if (isHold && _holdCtrl.value > 0)
                    FractionallySizedBox(
                      widthFactor: _holdCtrl.value,
                      heightFactor: 1.0,
                      child: Container(
                        color: effectiveColor.withValues(alpha: 0.35),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          widget.icon,
                          size: 16,
                          color: widget.enabled ? effectiveColor : Colors.white24,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: widget.enabled ? Colors.white : Colors.white38,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                widget.sublabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: widget.enabled ? Colors.white54 : Colors.white24,
                                  fontSize: 9.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
