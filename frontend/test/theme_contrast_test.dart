import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_transport_ai/core/theme/app_theme.dart';

void checkContrast(Color text, Color background) {
  final a = text.computeLuminance() + 0.05;
  final b = background.computeLuminance() + 0.05;
  expect(
    a > b ? a / b : b / a,
    greaterThanOrEqualTo(4.5),
    reason: '$text on $background',
  );
}

void main() {
  for (final theme in [AppTheme.lightTheme(), AppTheme.darkTheme()]) {
    test('Readable labels in ${theme.brightness}', () {
      final scheme = theme.colorScheme;
      checkContrast(scheme.onPrimary, scheme.primary);
      checkContrast(scheme.onSurface, theme.inputDecorationTheme.fillColor!);
      checkContrast(scheme.onSurfaceVariant, scheme.surfaceContainerHigh);
      checkContrast(scheme.onSurface, scheme.surfaceContainerHighest);
      checkContrast(
        theme.snackBarTheme.contentTextStyle?.color ?? scheme.onInverseSurface,
        theme.snackBarTheme.backgroundColor!,
      );
      final chipTheme = theme.chipTheme;
      final unselectedChipLabel = WidgetStateProperty.resolveAs(
        chipTheme.labelStyle,
        <WidgetState>{},
      )?.color;
      final selectedChipLabel = WidgetStateProperty.resolveAs(
        chipTheme.labelStyle,
        const <WidgetState>{WidgetState.selected},
      )?.color;
      checkContrast(unselectedChipLabel!, chipTheme.backgroundColor!);
      checkContrast(selectedChipLabel!, chipTheme.selectedColor!);
      checkContrast(chipTheme.checkmarkColor!, chipTheme.selectedColor!);
      for (final label in ['critical', 'high', 'medium', 'low', 'unknown']) {
        final base = AppTheme.badgeColor(label);
        checkContrast(
          AppTheme.accentText(theme, base),
          Color.alphaBlend(base.withValues(alpha: 0.22), scheme.surface),
        );
      }
    });
  }
}
