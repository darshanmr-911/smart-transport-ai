import 'package:material_ui/material_ui.dart';

class AllocationComparison extends StatelessWidget {
  const AllocationComparison(this.pair, {super.key});
  final Map pair;
  String percent(dynamic value) => value == null ? 'No capacity' : '$value%';
  Widget side(BuildContext context, Map r, bool source) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '${source ? "From" : "To"} · ${r["depot"]} / ${r["route"]}',
        style: Theme.of(context).textTheme.titleSmall,
      ),
      Text('${r["origin"]} → ${r["destination"]}'),
      Text('Demand ${r["demand"]} · Required buses ${r["required"]}'),
      Text(
        'Buses ${r["buses"]} → ${r["after_buses"]} · Occupancy ${percent(r["occupancy"])} → ${percent(r["after_occupancy"])}',
      ),
      Text('Remaining unmet demand ${r["after_unmet"]}'),
    ],
  );
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          side(context, pair['source'], true),
          const Divider(),
          Text(
            '↓  ${pair["count"]} bus${pair["count"] == 1 ? "" : "es"} · ${pair["distance"]} km · ${pair["minutes"]} min · ₹${pair["cost"]}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const Divider(),
          side(context, pair['destination'], false),
          const SizedBox(height: 10),
          Text(pair['reason']),
        ],
      ),
    ),
  );
}

class SmartRouteDashboard extends StatefulWidget {
  const SmartRouteDashboard({
    super.key,
    required this.rows,
    required this.history,
    required this.allocations,
    required this.routeCard,
    required this.transfer,
    required this.submit,
    required this.duration,
  });
  final List<Map> rows, history, allocations;
  final Widget Function(Map) routeCard, transfer;
  final Future<void> Function()? submit;
  final int duration;
  @override
  State<SmartRouteDashboard> createState() => _SmartRouteDashboardState();
}

class _SmartRouteDashboardState extends State<SmartRouteDashboard> {
  static const sections = [
    'Overcrowded Routes',
    'Underutilized Routes',
    'Recommended Transfers',
    'Before and After Analysis',
    'Active Reallocations',
    'Reallocation History',
  ];
  int section = 2, limit = 10;

  Future<void> review() async {
    final submit = widget.submit;
    final pairs = widget.allocations;
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Review full allocation plan'),
        content: SizedBox(
          width: 720,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'All authorized routes · ${widget.duration} min deployment. Counts after transfer include all sources. Each bus needs approval before dispatch.',
                ),
                for (final pair in pairs) AllocationComparison(pair),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Back'),
          ),
          if (submit != null)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Request Approval'),
            ),
        ],
      ),
    );
    if (approved == true && mounted && submit != null) await submit();
  }

  @override
  Widget build(BuildContext context) {
    final ids = widget.rows.map((r) => r['id']).toSet();
    final pairs = widget.allocations
        .where(
          (p) =>
              ids.contains(p['source']['id']) ||
              ids.contains(p['destination']['id']),
        )
        .toList();
    final history = widget.history;
    final pending = history.where(
      (h) => ['PENDING_APPROVAL', 'PROPOSED', 'APPROVED'].contains(h['status']),
    );
    final active = history.where(
      (h) => [
        'DISPATCHED',
        'IN_TRANSIT',
        'ARRIVED',
        'ACTIVE',
      ].contains(h['status']),
    );
    final routes = widget.rows
        .where(
          (r) =>
              section == 3 ||
              r['status'] == (section == 0 ? 'Overcrowded' : 'Underutilized'),
        )
        .toList();
    final items = switch (section) {
      2 => [
        ...pending.map(widget.transfer),
        for (final pair in pairs) AllocationComparison(pair),
      ],
      4 => active.map(widget.transfer).toList(),
      5 => history.map(widget.transfer).toList(),
      _ => routes.map(widget.routeCard).toList(),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (int i = 0; i < sections.length; i++)
              ChoiceChip(
                label: Text(sections[i]),
                selected: section == i,
                onSelected: (_) => setState(() {
                  section = i;
                  limit = 10;
                }),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          '${sections[section]} · ${items.length}',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (section == 2) ...[
          const Text(
            'After counts include all sources. Review the complete network plan before requesting approval.',
          ),
          if (pairs.isNotEmpty)
            OutlinedButton(
              onPressed: review,
              child: const Text('View Allocation Details'),
            ),
          if (pairs.isEmpty)
            const Text('No new eligible transfers for these routes.'),
        ],
        if (section == 5) const Text('All service dates for selected routes.'),
        if (section != 2 && items.isEmpty) const Text('No matching records.'),
        ...items.take(limit),
        if (items.length > limit)
          TextButton(
            onPressed: () => setState(() => limit += 10),
            child: const Text('Show more'),
          ),
      ],
    );
  }
}
