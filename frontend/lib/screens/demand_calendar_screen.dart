import '../core/widgets/responsive.dart';

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/formatters.dart';
import '../core/widgets/animated_counter_text.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/filter_header_bar.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';

class DemandCalendarScreen extends StatefulWidget {
  const DemandCalendarScreen({super.key});

  @override
  State<DemandCalendarScreen> createState() => _DemandCalendarScreenState();
}

class _DemandCalendarScreenState extends State<DemandCalendarScreen> {
  Map<String, dynamic>? _calendarData;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadCalendar());
  }

  Future<void> _loadCalendar({int? overrideMonth, int? overrideYear}) async {
    final provider = context.read<TransportProvider>();
    final year = overrideYear ?? provider.selectedYear;
    final month = overrideMonth ?? provider.selectedMonth;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final data = await provider.api.fetchDemandCalendar(
        depot: provider.apiDepot,
        weather: provider.selectedWeather,
        year: year,
        month: month,
      );
      if (!mounted) return;
      setState(() {
        _calendarData = data;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _selectMonth(int monthNo) {
    final provider = context.read<TransportProvider>();
    provider.setPeriod(month: monthNo);
    _loadCalendar(overrideMonth: monthNo);
  }

  void _selectYear(int year) {
    final provider = context.read<TransportProvider>();
    provider.setPeriod(year: year);
    _loadCalendar(overrideYear: year);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    final months = (_calendarData?['months'] as List<dynamic>?) ?? [];
    final detail =
        _calendarData?['selected_month_detail'] as Map<String, dynamic>?;

    return Scaffold(
      appBar: adaptiveBar(
        context,
        title: const Text('Monthly Demand Calendar'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadCalendar,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: RefreshIndicator(
              onRefresh: _loadCalendar,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilterHeaderBar(
                      showWeather: true,
                      onFilterChanged: _loadCalendar,
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        const Text(
                          '12-Month Passenger Forecast Grid',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),

                        DropdownButton<int>(
                          value: provider.selectedYear,
                          items: [
                            for (
                              int y = 2025;
                              y <= DateTime.now().year + 10;
                              y++
                            )
                              DropdownMenuItem(
                                value: y,
                                child: Text(y.toString()),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) _selectYear(v);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_isLoading && _calendarData == null)
                      const BusLoadingWidget(
                        message: 'Forecasting 12-month passenger demand...',
                      )
                    else if (_error != null && _calendarData == null)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            children: [
                              const Icon(
                                Icons.error_outline,
                                color: Colors.red,
                                size: 36,
                              ),
                              const SizedBox(height: 8),
                              Text('Failed to load calendar: $_error'),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: _loadCalendar,
                                icon: const Icon(Icons.refresh),
                                label: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      )
                    else ...[
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final columns =
                              (constraints.maxWidth /
                                      MediaQuery.textScalerOf(context)
                                          .scale(210))
                                  .floor()
                                  .clamp(1, 4);
                          return Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: List.generate(months.length, (idx) {
                              final m = months[idx] as Map<String, dynamic>;
                              final mNo = (m['month_no'] as num).toInt();
                              final isSelected = mNo == provider.selectedMonth;
                              return SizedBox(
                                width:
                                    (constraints.maxWidth -
                                        10 * (columns - 1)) /
                                    columns,
                                child: _MonthGridTile(
                                  monthData: m,
                                  isSelected: isSelected,
                                  onTap: () => _selectMonth(mNo),
                                ),
                              );
                            }),
                          );
                        },
                      ),
                      if (detail != null) ...[
                        const SizedBox(height: 20),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 350),
                          switchInCurve: Curves.easeOutCubic,
                          child: _SelectedMonthDetailCard(
                            key: ValueKey(
                              '${detail['year']}-${detail['month_no']}',
                            ),
                            detail: detail,
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MonthGridTile extends StatelessWidget {
  const _MonthGridTile({
    required this.monthData,
    required this.isSelected,
    required this.onTap,
  });

  final Map<String, dynamic> monthData;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badge = (monthData['demand_badge'] as String?) ?? 'Medium';
    final total = AppFormatters.compact(monthData['total'] as num?);
    final extraBuses =
        (monthData['additional_buses_needed'] as num?)?.toInt() ?? 0;

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isSelected ? theme.colorScheme.primary : theme.dividerColor,
          width: isSelected ? 2.2 : 1.0,
        ),
      ),
      color: isSelected
          ? theme.colorScheme.primaryContainer
          : theme.cardTheme.color ?? theme.colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            spacing: 10,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Text(
                    '${monthData['month_abbr']} ${monthData['year']}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                      color: isSelected
                          ? theme.colorScheme.onPrimaryContainer
                          : theme.colorScheme.onSurface,
                    ),
                  ),

                  StatusBadge(label: badge, compact: true),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$total pax',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    extraBuses > 0
                        ? '+$extraBuses extra buses needed'
                        : 'Fleet capacity sufficient',

                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: isSelected
                          ? theme.colorScheme.onPrimaryContainer
                          : AppTheme.accentText(
                              theme,
                              extraBuses > 0
                                  ? const Color(0xFFC62828)
                                  : const Color(0xFF2E7D32),
                            ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectedMonthDetailCard extends StatelessWidget {
  const _SelectedMonthDetailCard({super.key, required this.detail});

  final Map<String, dynamic> detail;

  @override
  Widget build(BuildContext context) {
    final shakthi = (detail['shakthi'] as num?)?.toInt() ?? 0;
    final nonShakthi = (detail['non_shakthi'] as num?)?.toInt() ?? 0;
    final total = (detail['total'] as num?)?.toInt() ?? 0;
    final shakthiPct = (detail['shakthi_share_pct'] as num?)?.toDouble() ?? 0.0;
    final nonShakthiPct = total > 0 ? (100.0 - shakthiPct) : 0.0;

    final operatingBuses = (detail['operating_buses'] as num?)?.toInt() ?? 0;
    final availableBuses = (detail['available_buses'] as num?)?.toInt() ?? 0;
    final requiredBuses = (detail['required_buses'] as num?)?.toInt() ?? 0;
    final additionalNeeded =
        (detail['additional_buses_needed'] as num?)?.toInt() ?? 0;

    final peakDays = (detail['peak_days'] as List<dynamic>?) ?? [];
    final dailyBreakdown = (detail['daily_breakdown'] as List<dynamic>?) ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${detail['month_name']} ${detail['year']} — Demand & Fleet Analysis',
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    StatusBadge(
                      label: (detail['source'] as String?) ?? 'AI Predicted',
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    _DetailStatBox(
                      title: 'Total Demand',
                      numericValue: total,
                      subtitle:
                          'Avg ${AppFormatters.number(detail['average_daily'] as num?)} / day',
                      accent: AppTheme.primaryBlue,
                    ),
                    _DetailStatBox(
                      title: 'Shakthi Scheme',
                      numericValue: shakthi,
                      subtitle:
                          '${shakthiPct.toStringAsFixed(1)}% of total ridership',
                      accent: AppTheme.shakthiPink,
                    ),
                    _DetailStatBox(
                      title: 'Non-Shakthi Paid',
                      numericValue: nonShakthi,
                      subtitle:
                          '${nonShakthiPct.toStringAsFixed(1)}% of total ridership',
                      accent: AppTheme.nonShakthiBlue,
                    ),
                    _DetailStatBox(
                      title: 'Available Depot Buses',
                      value: '$operatingBuses Op + $availableBuses Spare',
                      subtitle: 'Required Peak: $requiredBuses buses',
                      accent: AppTheme.accentTeal,
                    ),
                    _DetailStatBox(
                      title: 'Additional Buses Needed',
                      numericValue: additionalNeeded,
                      valuePrefix: '+',
                      valueSuffix: ' Buses',
                      subtitle: additionalNeeded > availableBuses
                          ? 'Inter-depot transfer recommended'
                          : 'Covered by depot spare fleet',
                      accent: additionalNeeded > 0
                          ? const Color(0xFFC62828)
                          : const Color(0xFF2E7D32),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                // Shakthi vs Non-Shakthi visual split bar + PieChart
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SizedBox(
                      width: 110,
                      height: 110,
                      child: PieChart(
                        duration: const Duration(milliseconds: 650),
                        curve: Curves.easeOutCubic,
                        PieChartData(
                          centerSpaceRadius: 24,
                          sectionsSpace: 2,
                          sections: [
                            PieChartSectionData(
                              value: shakthi.toDouble(),
                              color: AppTheme.shakthiPink,
                              title: '${shakthiPct.round()}%',
                              radius: 28,
                              titleStyle: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            PieChartSectionData(
                              value: nonShakthi.toDouble(),
                              color: AppTheme.nonShakthiBlue,
                              title: '${nonShakthiPct.round()}%',
                              radius: 28,
                              titleStyle: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    SizedBox(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Shakthi vs Non-Shakthi Ridership Distribution',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(height: 8),
                          _LegendRow(
                            color: AppTheme.shakthiPink,
                            label: 'Shakthi Free Women Transit',
                            value: AppFormatters.number(shakthi),
                          ),
                          const SizedBox(height: 6),
                          _LegendRow(
                            color: AppTheme.nonShakthiBlue,
                            label: 'Non-Shakthi Ticketed Passengers',
                            value: AppFormatters.number(nonShakthi),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (dailyBreakdown.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      const SizedBox(
                        child: Text(
                          'Daily Demand Curve (Peak Days Highlighted)',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: const Color(0xFFD81B60),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 5),
                      const Text('Peak Day', style: TextStyle(fontSize: 11.5)),
                      const SizedBox(width: 12),
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1976D2),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 5),
                      const Text('Regular', style: TextStyle(fontSize: 11.5)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 210,
                    child: BarChart(
                      duration: const Duration(milliseconds: 650),
                      curve: Curves.easeOutCubic,
                      BarChartData(
                        alignment: BarChartAlignment.spaceAround,
                        borderData: FlBorderData(show: false),
                        gridData: const FlGridData(
                          show: true,
                          drawVerticalLine: false,
                        ),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          rightTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 44,
                              getTitlesWidget: (val, _) => Text(
                                AppFormatters.compact(val),
                                style: const TextStyle(fontSize: 10),
                              ),
                            ),
                          ),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              getTitlesWidget: (val, _) {
                                final d = val.toInt();
                                if (d == 1 || d % 5 == 0) {
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      '$d',
                                      style: const TextStyle(fontSize: 10),
                                    ),
                                  );
                                }
                                return const SizedBox.shrink();
                              },
                            ),
                          ),
                        ),
                        barGroups: dailyBreakdown.map((item) {
                          final row = item as Map<String, dynamic>;
                          final day = (row['day'] as num).toInt();
                          final tot = (row['total'] as num).toDouble();
                          final isPeak = row['is_peak'] == true;
                          return BarChartGroupData(
                            x: day,
                            barRods: [
                              BarChartRodData(
                                toY: tot,
                                width: 7,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(3),
                                ),
                                color: isPeak
                                    ? const Color(0xFFD81B60)
                                    : const Color(0xFF1976D2),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Highlighted Peak Ridership Days',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                ...peakDays.map((p) {
                  final row = p as Map<String, dynamic>;
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 17,
                      backgroundColor: const Color(0xFFFCE4EC),
                      child: Text(
                        '${row['day']}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: Color(0xFFC2185B),
                        ),
                      ),
                    ),
                    title: Text(
                      '${row['date']} (${row['weekday']}) — ${row['reason']}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    subtitle: Text(
                      'Shakthi: ${AppFormatters.number(row['shakthi'] as num?)} | Non-Shakthi: ${AppFormatters.number(row['non_shakthi'] as num?)}',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    trailing: Text(
                      '${AppFormatters.number(row['total'] as num?)} pax',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFC2185B),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DetailStatBox extends StatelessWidget {
  const _DetailStatBox({
    required this.title,
    this.value,
    this.numericValue,
    this.valuePrefix = '',
    this.valueSuffix = '',
    required this.subtitle,
    required this.accent,
  });

  final String title;
  final String? value;
  final num? numericValue;
  final String valuePrefix;
  final String valueSuffix;
  final String subtitle;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final valStyle = TextStyle(
      fontSize: 15.5,
      fontWeight: FontWeight.w800,
      color: AppTheme.accentText(theme, accent),
    );
    return Container(
      width: 195,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 11.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          if (numericValue != null)
            AnimatedCounterText(
              value: numericValue!,
              prefix: valuePrefix,
              suffix: valueSuffix,
              style: valStyle,
            )
          else
            Text(value ?? '', style: valStyle),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 11,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5))),
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
        ),
      ],
    );
  }
}
