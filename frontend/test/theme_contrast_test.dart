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
      final selectedChipLabel = chipTheme.secondaryLabelStyle?.color;
      final unselectedBg = chipTheme.color?.resolve(<WidgetState>{}) ??
          chipTheme.backgroundColor!;
      final selectedBg =
          chipTheme.color?.resolve(const <WidgetState>{WidgetState.selected}) ??
              chipTheme.selectedColor!;
      checkContrast(unselectedChipLabel!, unselectedBg);
      checkContrast(selectedChipLabel!, selectedBg);
      checkContrast(chipTheme.checkmarkColor!, selectedBg);
      for (final label in ['critical', 'high', 'medium', 'low', 'unknown']) {
        final base = AppTheme.badgeColor(label);
        checkContrast(
          AppTheme.accentText(theme, base),
          Color.alphaBlend(base.withValues(alpha: 0.22), scheme.surface),
        );
      }
    });

    testWidgets(
      'Rendered ChoiceChip & FilterChip labels stay readable in ${theme.brightness}',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Choice Unselected'),
                    selected: false,
                    onSelected: (_) {},
                  ),
                  ChoiceChip(
                    label: const Text('Choice Selected'),
                    selected: true,
                    onSelected: (_) {},
                  ),
                  FilterChip(
                    label: const Text('Filter Unselected'),
                    selected: false,
                    onSelected: (_) {},
                  ),
                  FilterChip(
                    label: const Text('Filter Selected'),
                    selected: true,
                    onSelected: (_) {},
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final chipTheme = theme.chipTheme;
        final unselectedBg = chipTheme.color!.resolve(<WidgetState>{})!;
        final selectedBg =
            chipTheme.color!.resolve(const <WidgetState>{WidgetState.selected})!;

        Color? renderedColor(String text) {
          final el = tester.element(find.text(text));
          return DefaultTextStyle.of(el).style.color;
        }

        checkContrast(renderedColor('Choice Unselected')!, unselectedBg);
        checkContrast(renderedColor('Choice Selected')!, selectedBg);
        checkContrast(renderedColor('Filter Unselected')!, unselectedBg);
        checkContrast(renderedColor('Filter Selected')!, selectedBg);
      },
    );
  }
}
