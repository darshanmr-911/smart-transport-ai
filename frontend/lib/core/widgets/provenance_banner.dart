import 'package:material_ui/material_ui.dart';

const String kLiveKsrtcUnavailableMessage =
    'Live KSRTC integration is currently unavailable. Displayed operational '
    'information is based on historical records, estimates, or simulations.';

const String kAiEstimatedDisclaimer =
    'AI-Estimated Date — Not Officially Confirmed';

const String kEmptyConfirmedEventsMessage =
    'No verified upcoming events are currently available. '
    'Historical patterns can be used to estimate possible event periods.';

const String kInsufficientEventDataMessage =
    'Insufficient historical data is available to generate a reliable event-based prediction.';

class ProvenanceChip extends StatelessWidget {
  const ProvenanceChip({super.key, required this.provenance, this.compact = true});

  final String provenance;
  final bool compact;

  static (String label, Color color, IconData icon) meta(String raw) {
    switch (raw.trim().toUpperCase()) {
      case 'LIVE_DATA':
      case 'LIVE DATA':
        return ('Live Data', const Color(0xFF1B5E20), Icons.sensors_rounded);
      case 'OFFICIAL_DATA':
      case 'OFFICIAL DATA':
      case 'CONFIRMED':
        return ('Official Data', const Color(0xFF0D47A1), Icons.verified_rounded);
      case 'HISTORICAL_DATA':
      case 'HISTORICAL DATA':
      case 'HISTORICAL':
        return ('Historical Data', const Color(0xFF455A64), Icons.history_rounded);
      case 'SOURCE_DERIVED':
      case 'SOURCE-DERIVED DATA':
        return ('Source-Derived', const Color(0xFF00695C), Icons.account_tree_outlined);
      case 'SYNTHETIC_DATA':
      case 'SYNTHETIC DATA':
      case 'SYNTHETIC':
        return ('Synthetic Data', const Color(0xFF6A1B9A), Icons.science_outlined);
      case 'ESTIMATED_DATA':
      case 'ESTIMATED DATA':
      case 'AI-ESTIMATED':
        return ('Estimated Data', const Color(0xFFE65100), Icons.auto_awesome_outlined);
      case 'AI_PREDICTION':
      case 'AI PREDICTION':
        return ('AI Prediction', const Color(0xFF1565C0), Icons.psychology_outlined);
      case 'SIMULATED_DATA':
      case 'SIMULATED DATA':
      case 'SIMULATION':
        return ('Simulated Data', const Color(0xFFAD1457), Icons.tune_rounded);
      default:
        return (raw.replaceAll('_', ' '), const Color(0xFF546E7A), Icons.info_outline_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (label, baseColor, icon) = meta(provenance);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Color.lerp(baseColor, Colors.white, 0.4)! : baseColor;
    final bg = baseColor.withValues(alpha: isDark ? 0.22 : 0.10);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: fg.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: compact ? 12 : 14, color: fg),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: compact ? 10.5 : 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class KsrtcLimitationBanner extends StatelessWidget {
  const KsrtcLimitationBanner({
    super.key,
    this.message = kLiveKsrtcUnavailableMessage,
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF2B2218) : const Color(0xFFFFF8E1);
    final border = isDark ? const Color(0xFF7A5D2E) : const Color(0xFFFFCC80);
    final fg = isDark ? const Color(0xFFFFE0A3) : const Color(0xFF5D4037);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ConnectionStatusStrip extends StatelessWidget {
  const ConnectionStatusStrip({
    super.key,
    required this.connectionState,
    this.dashboardRefreshedAt,
    this.sourceObservationPeriod,
    this.staleWarning = false,
    this.detailMessage,
    this.onRefresh,
  });

  /// One of: CONNECTED, UPDATING, DISCONNECTED, DATA_UNAVAILABLE, STALE_DATA, SIMULATION_MODE
  final String connectionState;
  final String? dashboardRefreshedAt;
  final String? sourceObservationPeriod;
  final bool staleWarning;
  final String? detailMessage;
  final VoidCallback? onRefresh;

  static (String label, Color color, IconData icon) stateMeta(String raw) {
    switch (raw.trim().toUpperCase()) {
      case 'CONNECTED':
        return ('Connected', const Color(0xFF2E7D32), Icons.cloud_done_rounded);
      case 'LOCAL_AVAILABLE':
        return (
          'Event calendar available',
          const Color(0xFF2E7D32),
          Icons.event_available_rounded,
        );
      case 'UPDATING':
        return ('Updating', const Color(0xFF1565C0), Icons.sync_rounded);
      case 'DISCONNECTED':
        return ('Disconnected', const Color(0xFFC62828), Icons.cloud_off_rounded);
      case 'STALE_DATA':
        return ('Stale data', const Color(0xFFEF6C00), Icons.schedule_rounded);
      case 'SIMULATION_MODE':
        return ('Simulation Mode', const Color(0xFFAD1457), Icons.science_rounded);
      default:
        return ('Data unavailable', const Color(0xFF546E7A), Icons.link_off_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (label, color, icon) = stateMeta(connectionState);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fg = isDark ? Color.lerp(color, Colors.white, 0.35)! : color;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: staleWarning ? const Color(0xFFEF6C00).withValues(alpha: 0.6) : theme.dividerColor,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 16, color: fg),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: fg,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (staleWarning)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF6C00).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'Stale source',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFEF6C00),
                        ),
                      ),
                    ),
                ],
              ),
              if (onRefresh != null)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  ),
                  onPressed: connectionState.toUpperCase() == 'UPDATING' ? null : onRefresh,
                  icon: const Icon(Icons.refresh_rounded, size: 15),
                  label: const Text('Refresh', style: TextStyle(fontSize: 11.5)),
                ),
            ],
          ),
          if (dashboardRefreshedAt != null || sourceObservationPeriod != null) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 14,
              runSpacing: 2,
              children: [
                if (dashboardRefreshedAt != null)
                  Text(
                    'UI refreshed: ${_shortTs(dashboardRefreshedAt!)}',
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 10.5),
                  ),
                if (sourceObservationPeriod != null)
                  Text(
                    'Source period: $sourceObservationPeriod',
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 10.5),
                  ),
              ],
            ),
          ],
          if (detailMessage != null && detailMessage!.trim().isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              detailMessage!,
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }

  String _shortTs(String raw) {
    final normalized = raw.replaceFirst('T', ' ');
    return normalized.length > 16 ? normalized.substring(0, 16) : normalized;
  }
}

/// Compact single-card status strip that summarizes operational mode,
/// provenance tags, freshness, and timestamps while placing detailed KSRTC
/// limitations, dataset validation discrepancies, and technical diagnostics
/// inside an accessible dialog.
class CompactDataStatusBar extends StatelessWidget {
  const CompactDataStatusBar({
    super.key,
    required this.connectionState,
    this.summaryMessage,
    this.provenanceTags = const <String>[],
    this.dashboardRefreshedAt,
    this.sourceObservationPeriod,
    this.staleWarning = false,
    this.onRefresh,
    this.infoButtonLabel = 'View Data Info',
    this.ksrtcLimitationMessage = kLiveKsrtcUnavailableMessage,
    this.requiredIntegrations = const <String>[],
    this.statusBreakdown = const <String, bool>{},
    this.timestamps = const <String, dynamic>{},
    this.discrepancies = const <dynamic>[],
    this.technicalDetail,
    this.recentSyncHistory = const <dynamic>[],
  });

  final String connectionState;
  final String? summaryMessage;
  final List<String> provenanceTags;
  final String? dashboardRefreshedAt;
  final String? sourceObservationPeriod;
  final bool staleWarning;
  final VoidCallback? onRefresh;
  final String infoButtonLabel;
  final String ksrtcLimitationMessage;
  final List<String> requiredIntegrations;
  final Map<String, bool> statusBreakdown;
  final Map<String, dynamic> timestamps;
  final List<dynamic> discrepancies;
  final String? technicalDetail;
  final List<dynamic> recentSyncHistory;

  static String _shortTs(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '—';
    final normalized = raw.replaceFirst('T', ' ');
    return normalized.length > 16 ? normalized.substring(0, 16) : normalized;
  }

  void _openInfoDialog(BuildContext context) {
    final theme = Theme.of(context);
    final hasDiagnostics =
        (technicalDetail != null && technicalDetail!.trim().isNotEmpty) ||
        recentSyncHistory.isNotEmpty;

    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 20),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Data Status & Provenance',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KsrtcLimitationBanner(message: ksrtcLimitationMessage),
                if (statusBreakdown.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'System Availability',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final entry in statusBreakdown.entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Icon(
                            entry.value
                                ? Icons.check_circle_rounded
                                : Icons.cancel_outlined,
                            size: 16,
                            color: entry.value
                                ? const Color(0xFF2E7D32)
                                : const Color(0xFF78909C),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              entry.key,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            entry.value ? 'Available' : 'Unavailable',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: entry.value
                                  ? const Color(0xFF2E7D32)
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                if (timestamps.isNotEmpty ||
                    dashboardRefreshedAt != null ||
                    sourceObservationPeriod != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Timestamps & Observation Period',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  _tsRow(
                    theme,
                    'Historical period',
                    timestamps['historical_observation_period']?.toString() ??
                        sourceObservationPeriod ??
                        '—',
                  ),
                  if (timestamps.containsKey('dataset_imported_at'))
                    _tsRow(
                      theme,
                      'Dataset imported',
                      _shortTs(timestamps['dataset_imported_at']?.toString()),
                    ),
                  if (timestamps.containsKey('model_trained_at'))
                    _tsRow(
                      theme,
                      'Model trained',
                      _shortTs(timestamps['model_trained_at']?.toString()),
                    ),
                  if (timestamps.containsKey('last_event_verified_at'))
                    _tsRow(
                      theme,
                      'Last event verified',
                      _shortTs(timestamps['last_event_verified_at']?.toString()),
                    ),
                  if (timestamps.containsKey('last_external_sync_at'))
                    _tsRow(
                      theme,
                      'External sync',
                      _shortTs(timestamps['last_external_sync_at']?.toString()),
                    ),
                  _tsRow(
                    theme,
                    'UI refreshed',
                    _shortTs(
                      timestamps['ui_refreshed_at']?.toString() ??
                          dashboardRefreshedAt,
                    ),
                  ),
                ],
                if (requiredIntegrations.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 8),
                    title: const Text(
                      'Required Live Integrations',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    children: [
                      for (final item in requiredIntegrations)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(
                              '• $item',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                if (discrepancies.isNotEmpty)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 8),
                    title: Text(
                      'Data Audit Discrepancies (${discrepancies.length})',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    children: [
                      for (final raw in discrepancies)
                        if (raw is Map)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHighest
                                  .withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: theme.dividerColor),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${raw['worksheet'] ?? 'Sheet'} · Row ${raw['row_number'] ?? '?'}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Original value preserved: ${raw['raw_value'] ?? '—'}',
                                  style: theme.textTheme.bodySmall,
                                ),
                                if (raw['validated_year_month'] != null)
                                  Text(
                                    'Validated section: ${raw['validated_year_month']}',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                if (raw['note'] != null)
                                  Text(
                                    '${raw['note']}',
                                    style: theme.textTheme.bodySmall,
                                  ),
                              ],
                            ),
                          ),
                    ],
                  ),
                if (hasDiagnostics)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 8),
                    title: const Text(
                      'Administrator Technical Diagnostics',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    children: [
                      if (technicalDetail != null &&
                          technicalDetail!.trim().isNotEmpty)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            technicalDetail!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                      if (recentSyncHistory.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        for (final lg in recentSyncHistory.take(4))
                          if (lg is Map)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  '• [${lg['connection_status']}] ${_shortTs(lg['checked_at']?.toString())} — ${lg['status_message'] ?? ''}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ],
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _tsRow(ThemeData theme, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 136,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (label, color, icon) = ConnectionStatusStrip.stateMeta(connectionState);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fg = isDark ? Color.lerp(color, Colors.white, 0.38)! : color;
    final displayText =
        (summaryMessage != null && summaryMessage!.trim().isNotEmpty)
            ? summaryMessage!.trim()
            : label;
    final isUpdating = connectionState.trim().toUpperCase() == 'UPDATING';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: staleWarning
              ? const Color(0xFFEF6C00).withValues(alpha: 0.65)
              : theme.dividerColor,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  displayText,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ),
              if (onRefresh != null)
                IconButton(
                  tooltip: 'Refresh data status',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  padding: EdgeInsets.zero,
                  onPressed: isUpdating ? null : onRefresh,
                  icon: Icon(
                    Icons.refresh_rounded,
                    size: 17,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          if (staleWarning || provenanceTags.isNotEmpty) ...[
            const SizedBox(height: 5),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (staleWarning)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF6C00).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFFEF6C00).withValues(alpha: 0.45),
                      ),
                    ),
                    child: const Text(
                      'Stale source',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFEF6C00),
                      ),
                    ),
                  ),
                for (final tag in provenanceTags)
                  ProvenanceChip(provenance: tag, compact: true),
              ],
            ),
          ],
          const SizedBox(height: 4),
          Wrap(
            spacing: 10,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (dashboardRefreshedAt != null)
                Text(
                  'Refreshed: ${_shortTs(dashboardRefreshedAt)}',
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 10.5),
                ),
              if (sourceObservationPeriod != null &&
                  sourceObservationPeriod!.trim().isNotEmpty)
                Text(
                  'Source: $sourceObservationPeriod',
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 10.5),
                ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(0, 26),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
                ),
                onPressed: () => _openInfoDialog(context),
                icon: Icon(
                  discrepancies.isNotEmpty
                      ? Icons.fact_check_outlined
                      : Icons.info_outline_rounded,
                  size: 13.5,
                ),
                label: Text(
                  infoButtonLabel,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
