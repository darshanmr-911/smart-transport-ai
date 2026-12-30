import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class StatusBadge extends StatefulWidget {
  const StatusBadge({
    super.key,
    required this.label,
    this.icon,
    this.compact = false,
    this.pulse,
  });

  final String label;
  final IconData? icon;
  final bool compact;
  final bool? pulse;

  static bool shouldAutoPulse(String text) {
    final lower = text.trim().toLowerCase();
    return lower == 'overloaded' ||
        lower == 'critical' ||
        lower == 'priority 1 - critical';
  }

  @override
  State<StatusBadge> createState() => _StatusBadgeState();
}

class _StatusBadgeState extends State<StatusBadge>
    with SingleTickerProviderStateMixin {
  AnimationController? _pulseController;

  bool get _isPulsing =>
      widget.pulse ?? StatusBadge.shouldAutoPulse(widget.label);

  @override
  void initState() {
    super.initState();
    _syncController();
  }

  @override
  void didUpdateWidget(covariant StatusBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.label != widget.label || oldWidget.pulse != widget.pulse) {
      _syncController();
    }
  }

  void _syncController() {
    if (_isPulsing) {
      _pulseController ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 950),
      )..repeat(reverse: true);
    } else {
      _pulseController?.dispose();
      _pulseController = null;
    }
  }

  @override
  void dispose() {
    _pulseController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final baseColor = AppTheme.badgeColor(widget.label);
    final theme = Theme.of(context);
    final color = AppTheme.accentText(theme, baseColor);
    final controller = _pulseController;

    Widget badgeBody(double glowAlpha) {
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: widget.compact ? 8 : 10,
          vertical: widget.compact ? 3 : 5,
        ),
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            baseColor.withValues(alpha: 0.12 + glowAlpha * 0.10),
            theme.colorScheme.surface,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: color.withValues(alpha: 0.35 + glowAlpha * 0.45),
            width: _isPulsing ? 1.3 : 1.0,
          ),
          boxShadow: _isPulsing
              ? [
                  BoxShadow(
                    color: color.withValues(alpha: 0.22 * glowAlpha),
                    blurRadius: 8 * glowAlpha,
                    spreadRadius: 0.8 * glowAlpha,
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.icon != null) ...[
              Icon(widget.icon, size: widget.compact ? 12 : 14, color: color),
              const SizedBox(width: 4),
            ] else if (_isPulsing) ...[
              Container(
                width: widget.compact ? 6 : 7,
                height: widget.compact ? 6 : 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: widget.compact ? 11 : 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (controller == null) {
      return badgeBody(0);
    }

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final v = Curves.easeInOut.transform(controller.value);
        final scale = 0.96 + (0.07 * v);
        return Transform.scale(scale: scale, child: badgeBody(v));
      },
    );
  }
}
