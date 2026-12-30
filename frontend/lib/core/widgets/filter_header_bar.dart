import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../providers/transport_provider.dart';

class FilterHeaderBar extends StatelessWidget {
  const FilterHeaderBar({
    super.key,
    this.showWeather = true,
    this.showPeriod = false,
    this.onFilterChanged,
  });

  final bool showWeather;
  final bool showPeriod;
  final VoidCallback? onFilterChanged;

  static const List<String> depots = ['All Depots', 'Ramanagara', 'Harohalli'];
  static const List<String> weathers = [
    'Normal',
    'Heavy Rain',
    'Extreme Heat',
    'Bad Weather',
  ];

  static IconData weatherIcon(String condition) {
    switch (condition) {
      case 'Heavy Rain':
        return Icons.thunderstorm_outlined;
      case 'Extreme Heat':
        return Icons.wb_sunny_outlined;
      case 'Bad Weather':
        return Icons.warning_amber_rounded;
      default:
        return Icons.cloud_done_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.brightness == Brightness.dark
            ? const Color(0xFF1A2027)
            : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.apartment_rounded,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Text(
                'Depot Scope',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const Spacer(),
              if (showPeriod)
                _PeriodDropdowns(
                  year: provider.selectedYear,
                  month: provider.selectedMonth,
                  onChanged: (year, month) {
                    provider.setPeriod(year: year, month: month);
                    onFilterChanged?.call();
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: depots.map((depotLabel) {
              final isSelected = provider.selectedDepotLabel == depotLabel;
              return ChoiceChip(
                label: Text(
                  depotLabel,
                  style: TextStyle(
                    color: isSelected
                        ? theme.colorScheme.onPrimary
                        : theme.brightness == Brightness.dark
                        ? const Color(0xFFF1F5F9)
                        : const Color(0xFF1E293B),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                selected: isSelected,
                showCheckmark: false,
                selectedColor: theme.colorScheme.primary,
                backgroundColor: theme.brightness == Brightness.dark
                    ? const Color(0xFF29313A)
                    : const Color(0xFFF1F5F9),
                side: BorderSide(
                  color: theme.brightness == Brightness.dark
                      ? const Color(0xFF45515E)
                      : const Color(0xFFD5DDE5),
                ),
                labelStyle: TextStyle(
                  color: isSelected
                      ? theme.colorScheme.onPrimary
                      : theme.brightness == Brightness.dark
                      ? const Color(0xFFE2E8F0)
                      : const Color(0xFF1E293B),
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
                onSelected: (_) {
                  provider.setDepot(depotLabel);
                  onFilterChanged?.call();
                },
              );
            }).toList(),
          ),
          if (showWeather) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  weatherIcon(provider.selectedWeather),
                  size: 18,
                  color: theme.colorScheme.secondary,
                ),
                const SizedBox(width: 6),
                Text(
                  'Weather Demand Adjustment',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: weathers.map((w) {
                final isSelected = provider.selectedWeather == w;
                return ChoiceChip(
                  avatar: Icon(
                    weatherIcon(w),
                    size: 15,
                    color: isSelected
                        ? theme.colorScheme.onPrimary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  label: Text(
                    w,
                    style: TextStyle(
                      color: isSelected
                          ? theme.colorScheme.onPrimary
                          : theme.brightness == Brightness.dark
                          ? const Color(0xFFF1F5F9)
                          : const Color(0xFF1E293B),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  selected: isSelected,
                  showCheckmark: false,
                  selectedColor: theme.colorScheme.primary,
                  backgroundColor: theme.brightness == Brightness.dark
                      ? const Color(0xFF29313A)
                      : const Color(0xFFF1F5F9),
                  side: BorderSide(
                    color: theme.brightness == Brightness.dark
                        ? const Color(0xFF45515E)
                        : const Color(0xFFD5DDE5),
                  ),
                  labelStyle: TextStyle(
                    color: isSelected
                        ? theme.colorScheme.onPrimary
                        : theme.brightness == Brightness.dark
                        ? const Color(0xFFE2E8F0)
                        : const Color(0xFF1E293B),
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                  ),
                  onSelected: (_) {
                    provider.setWeather(w);
                    onFilterChanged?.call();
                  },
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _PeriodDropdowns extends StatelessWidget {
  const _PeriodDropdowns({
    required this.year,
    required this.month,
    required this.onChanged,
  });

  final int year;
  final int month;
  final void Function(int year, int month) onChanged;

  static const List<String> _monthNames = [
    '',
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButton<int>(
          value: month,
          isDense: true,
          underline: const SizedBox.shrink(),
          items: List.generate(12, (idx) {
            final m = idx + 1;
            return DropdownMenuItem<int>(
              value: m,
              child: Text(
                _monthNames[m],
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            );
          }),
          onChanged: (val) {
            if (val != null) onChanged(year, val);
          },
        ),
        const SizedBox(width: 6),
        DropdownButton<int>(
          value: year,
          isDense: true,
          underline: const SizedBox.shrink(),
          items: List.generate(DateTime.now().year + 11 - 2025, (i) => 2025 + i)
              .map((y) {
                return DropdownMenuItem<int>(
                  value: y,
                  child: Text(
                    '$y',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                );
              })
              .toList(),
          onChanged: (val) {
            if (val != null) onChanged(val, month);
          },
        ),
      ],
    );
  }
}
