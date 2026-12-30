import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/animations/smooth_page_route.dart';
import '../core/utils/formatters.dart';
import '../core/widgets/bus_loading_widget.dart';
import '../core/widgets/status_badge.dart';
import '../providers/transport_provider.dart';
import 'daily_screen.dart';
import 'demand_calendar_screen.dart';

class DemandPredictionScreen extends StatefulWidget {
  const DemandPredictionScreen({super.key});

  @override
  State<DemandPredictionScreen> createState() => _DemandPredictionScreenState();
}

class _DemandPredictionScreenState extends State<DemandPredictionScreen> {
  Map<String, dynamic>? _mlMetrics;
  Map<String, dynamic>? _intervalPred;
  bool _isLoading = true;
  bool _isRetraining = false;
  bool _isPredicting = false;
  String? _error;

  String _selectedDepot = 'Ramanagara';
  String _selectedSlot = 'EVENING_PEAK';
  String _selectedWeather = 'Normal';
  String _selectedTraffic = 'Normal';
  bool _isHoliday = false;
  bool _festivalActive = false;
  final _dateCtrl = TextEditingController(
    text: DateTime.now()
        .add(const Duration(days: 1))
        .toIso8601String()
        .split('T')
        .first,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadData());
  }

  @override
  void dispose() {
    _dateCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final api = context.read<TransportProvider>().api;
      final metrics = await api.fetchMLModels();
      final preds = await api.predictIntervalDemand({
        'depot': _selectedDepot,
        'target_date': _dateCtrl.text.trim(),
        'time_slot': _selectedSlot,
        'weather': _selectedWeather,
        'traffic': _selectedTraffic,
        'is_holiday': _isHoliday,
        'festival_active': _festivalActive,
        'persist': false,
      });
      if (!mounted) return;
      setState(() {
        _mlMetrics = metrics;
        _intervalPred = preds;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _retrainModels() async {
    setState(() => _isRetraining = true);
    try {
      await context.read<TransportProvider>().api.retrainMLModels();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Chronological ML retraining complete — best model persisted.',
          ),
        ),
      );
      await _loadData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Retraining failed: $e')));
    } finally {
      if (mounted) setState(() => _isRetraining = false);
    }
  }

  Future<void> _runIntervalForecast() async {
    setState(() => _isPredicting = true);
    try {
      final preds = await context
          .read<TransportProvider>()
          .api
          .predictIntervalDemand({
            'depot': _selectedDepot,
            'target_date': _dateCtrl.text.trim(),
            'time_slot': _selectedSlot,
            'weather': _selectedWeather,
            'traffic': _selectedTraffic,
            'is_holiday': _isHoliday,
            'festival_active': _festivalActive,
            'persist': true,
          });
      if (!mounted) return;
      setState(() => _intervalPred = preds);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Forecast error: $e')));
    } finally {
      if (mounted) setState(() => _isPredicting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransportProvider>();
    final compared = (_mlMetrics?['compared_models'] as List<dynamic>?) ?? [];
    final best = _mlMetrics?['selected_best_model'] as Map<String, dynamic>?;
    final predictions = (_intervalPred?['predictions'] as List<dynamic>?) ?? [];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Monthly estimates & ML Lab'),
        actions: [
          IconButton(
            tooltip: 'Daily demand and event calendar',
            icon: const Icon(Icons.calendar_month),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const DailyScreen())),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () {
              Navigator.of(context).push(
                SmoothSlideFadeRoute<void>(page: const DemandCalendarScreen()),
              );
            },
            icon: const Icon(Icons.calendar_month_rounded, size: 18),
            label: const Text('12M Calendar'),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadData,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: _isLoading && _mlMetrics == null
                ? const BusLoadingWidget(
                    message:
                        'Evaluating XGBoost, Random Forest & Ridge models...',
                  )
                : _error != null && _mlMetrics == null
                ? Center(
                    child: Card(
                      margin: const EdgeInsets.all(20),
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Error: $_error'),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: _loadData,
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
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
                                    const Icon(Icons.analytics_outlined),
                                    const SizedBox(width: 8),
                                    const Expanded(
                                      child: Text(
                                        'Chronological Holdout Model Benchmark (Zero Future Leakage)',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    if (provider.isSuperAdmin)
                                      FilledButton.icon(
                                        onPressed: _isRetraining
                                            ? null
                                            : _retrainModels,
                                        icon: const Icon(
                                          Icons.model_training_rounded,
                                          size: 18,
                                        ),
                                        label: Text(
                                          _isRetraining
                                              ? 'Retraining...'
                                              : 'Retrain Models',
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Train Window: ${_mlMetrics?['train_period']} (${_mlMetrics?['train_rows']} rows)  ->  '
                                  'Holdout Test Window: ${_mlMetrics?['test_period']} (${_mlMetrics?['test_rows']} rows)',
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                                if (best != null) ...[
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 8,
                                    children: [
                                      StatusBadge(
                                        label:
                                            'Active Winner: ${best['model_name']}',
                                      ),
                                      StatusBadge(
                                        label: 'RMSE: ${best['rmse']}',
                                        compact: true,
                                      ),
                                      StatusBadge(
                                        label: 'MAE: ${best['mae']}',
                                        compact: true,
                                      ),
                                      StatusBadge(
                                        label: 'R²: ${best['r2_score']}',
                                        compact: true,
                                      ),
                                    ],
                                  ),
                                ],
                                const SizedBox(height: 16),
                                if (compared.isNotEmpty)
                                  SizedBox(
                                    height: 190,
                                    child: BarChart(
                                      BarChartData(
                                        alignment:
                                            BarChartAlignment.spaceAround,
                                        barGroups: List.generate(
                                          compared.length,
                                          (idx) {
                                            final m =
                                                compared[idx]
                                                    as Map<String, dynamic>;
                                            final isBest =
                                                m['is_selected_best'] == true;
                                            return BarChartGroupData(
                                              x: idx,
                                              barRods: [
                                                BarChartRodData(
                                                  toY: (m['rmse'] as num)
                                                      .toDouble(),
                                                  width: 24,
                                                  color: isBest
                                                      ? const Color(0xFF2E7D32)
                                                      : const Color(0xFF1565C0),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                BarChartRodData(
                                                  toY: (m['mae'] as num)
                                                      .toDouble(),
                                                  width: 24,
                                                  color: const Color(
                                                    0xFFEF6C00,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                              ],
                                            );
                                          },
                                        ),
                                        titlesData: FlTitlesData(
                                          topTitles: const AxisTitles(
                                            sideTitles: SideTitles(
                                              showTitles: false,
                                            ),
                                          ),
                                          rightTitles: const AxisTitles(
                                            sideTitles: SideTitles(
                                              showTitles: false,
                                            ),
                                          ),
                                          bottomTitles: AxisTitles(
                                            sideTitles: SideTitles(
                                              showTitles: true,
                                              getTitlesWidget: (val, _) {
                                                final i = val.toInt();
                                                if (i < 0 ||
                                                    i >= compared.length) {
                                                  return const SizedBox.shrink();
                                                }
                                                final m =
                                                    compared[i]
                                                        as Map<String, dynamic>;
                                                return Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        top: 6,
                                                      ),
                                                  child: Text(
                                                    '${m['algorithm']}',
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                const SizedBox(height: 10),
                                Text(
                                  '${_mlMetrics?['data_provenance_note'] ?? ''}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Future Time-Interval Route Demand Forecaster',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 12,
                                  children: [
                                    SizedBox(
                                      width: 170,
                                      child: DropdownButtonFormField<String>(
                                        initialValue: _selectedDepot,
                                        decoration: const InputDecoration(
                                          labelText: 'Depot',
                                          isDense: true,
                                        ),
                                        items:
                                            const [
                                                  'Ramanagara',
                                                  'Harohalli',
                                                  'Kanakapura',
                                                  'Mysuru',
                                                  'Chinnaswamy Stadium Hub',
                                                ]
                                                .map(
                                                  (d) => DropdownMenuItem(
                                                    value: d,
                                                    child: Text(
                                                      d,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                )
                                                .toList(),
                                        onChanged: (v) {
                                          if (v != null) {
                                            setState(() => _selectedDepot = v);
                                          }
                                        },
                                      ),
                                    ),
                                    SizedBox(
                                      width: 150,
                                      child: TextField(
                                        controller: _dateCtrl,
                                        decoration: const InputDecoration(
                                          labelText: 'Date (YYYY-MM-DD)',
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    SizedBox(
                                      width: 175,
                                      child: DropdownButtonFormField<String>(
                                        initialValue: _selectedSlot,
                                        decoration: const InputDecoration(
                                          labelText: 'Time Interval',
                                          isDense: true,
                                        ),
                                        items:
                                            const [
                                                  'MORNING_PEAK',
                                                  'MIDDAY',
                                                  'EVENING_PEAK',
                                                  'NIGHT',
                                                  'FULL_DAY',
                                                ]
                                                .map(
                                                  (s) => DropdownMenuItem(
                                                    value: s,
                                                    child: Text(s),
                                                  ),
                                                )
                                                .toList(),
                                        onChanged: (v) {
                                          if (v != null) {
                                            setState(() => _selectedSlot = v);
                                          }
                                        },
                                      ),
                                    ),
                                    SizedBox(
                                      width: 155,
                                      child: DropdownButtonFormField<String>(
                                        initialValue: _selectedWeather,
                                        decoration: const InputDecoration(
                                          labelText: 'Weather',
                                          isDense: true,
                                        ),
                                        items:
                                            const [
                                                  'Normal',
                                                  'Heavy Rain',
                                                  'Extreme Heat',
                                                  'Bad Weather',
                                                ]
                                                .map(
                                                  (w) => DropdownMenuItem(
                                                    value: w,
                                                    child: Text(w),
                                                  ),
                                                )
                                                .toList(),
                                        onChanged: (v) {
                                          if (v != null) {
                                            setState(
                                              () => _selectedWeather = v,
                                            );
                                          }
                                        },
                                      ),
                                    ),
                                    SizedBox(
                                      width: 185,
                                      child: DropdownButtonFormField<String>(
                                        initialValue: _selectedTraffic,
                                        decoration: const InputDecoration(
                                          labelText: 'Traffic',
                                          isDense: true,
                                        ),
                                        items:
                                            const [
                                                  'Normal',
                                                  'Moderate',
                                                  'Heavy Congestion',
                                                  'Gridlock / Event Dispersal',
                                                ]
                                                .map(
                                                  (t) => DropdownMenuItem(
                                                    value: t,
                                                    child: Text(
                                                      t,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                )
                                                .toList(),
                                        onChanged: (v) {
                                          if (v != null) {
                                            setState(
                                              () => _selectedTraffic = v,
                                            );
                                          }
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 10,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    FilterChip(
                                      label: const Text('Public Holiday'),
                                      selected: _isHoliday,
                                      onSelected: (v) =>
                                          setState(() => _isHoliday = v),
                                    ),
                                    FilterChip(
                                      label: const Text(
                                        'Festival Surge Window',
                                      ),
                                      selected: _festivalActive,
                                      onSelected: (v) =>
                                          setState(() => _festivalActive = v),
                                    ),
                                    FilledButton.icon(
                                      onPressed: _isPredicting
                                          ? null
                                          : _runIntervalForecast,
                                      icon: const Icon(
                                        Icons.auto_graph_rounded,
                                        size: 18,
                                      ),
                                      label: Text(
                                        _isPredicting
                                            ? 'Predicting...'
                                            : 'Predict Interval Demand',
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Predicted Routes (${predictions.length}) · Total Interval Pax: '
                          '${AppFormatters.number(_intervalPred?['total_predicted_passengers'] as num?)} · '
                          'Shortage Buses: ${_intervalPred?['total_shortage_buses'] ?? 0}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14.5,
                          ),
                        ),
                        const SizedBox(height: 10),
                        ...predictions.take(20).map((raw) {
                          final p = raw as Map<String, dynamic>;
                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: ListTile(
                              title: Text(
                                '[${p['route_code']}] ${p['route_name']}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                'ML Baseline: ${p['baseline_ml_passengers']} pax · '
                                'Final: ${p['predicted_passengers']} pax (${p['prediction_method']})\n'
                                'Buses Existing: ${p['existing_buses']} | Required: ${p['required_buses']} | '
                                'Shortage: ${p['shortage_buses']} | Surplus: ${p['surplus_buses']}',
                              ),
                              isThreeLine: true,
                              trailing: StatusBadge(
                                label: '${p['demand_level']}'.replaceAll(
                                  '_',
                                  ' ',
                                ),
                                compact: true,
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
