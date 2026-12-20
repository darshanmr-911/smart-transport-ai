import 'package:material_ui/material_ui.dart';
import '../utils/formatters.dart';

/// Smoothly animates numeric passenger and fleet metrics when values update.
class AnimatedCounterText extends StatelessWidget {
  const AnimatedCounterText({
    super.key,
    required this.value,
    this.prefix = '',
    this.suffix = '',
    this.compact = false,
    this.style,
    this.duration = const Duration(milliseconds: 700),
  });

  final num value;
  final String prefix;
  final String suffix;
  final bool compact;
  final TextStyle? style;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value.toDouble()),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, animatedVal, _) {
        final formatted = compact
            ? AppFormatters.compact(animatedVal)
            : AppFormatters.number(animatedVal);
        return Text(
          '$prefix$formatted$suffix',
          style: style,
        );
      },
    );
  }
}
