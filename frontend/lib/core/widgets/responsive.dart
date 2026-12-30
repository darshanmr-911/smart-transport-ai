import 'package:material_ui/material_ui.dart';

/// Fields share the available card width, even inside dialogs and split views.
class FormColumns extends StatelessWidget {
  const FormColumns({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final minWidth = MediaQuery.textScalerOf(context).scale(16) * 16;
      final count = ((box.maxWidth + 12) / (minWidth + 12)).floor().clamp(1, 3);
      return Wrap(
        spacing: 12,
        runSpacing: 16,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final field in children)
            SizedBox(
              width: (box.maxWidth - 12 * (count - 1)) / count,
              child: field,
            ),
        ],
      );
    },
  );
}

/// A dialog keeps long values readable with large fonts and keyboard navigation.
class ChoiceField<T> extends StatelessWidget {
  const ChoiceField({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.search = false,
  });
  final String label;
  final T? value;
  final Map<T, String> options;
  final ValueChanged<T?> onChanged;
  final bool search;

  Future<void> _choose(BuildContext context) async {
    String query = '';
    final result = await showDialog<T>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) {
          final matches = options.entries
              .where((e) => e.value.toLowerCase().contains(query))
              .toList();
          return SimpleDialog(
            title: Text(label),
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 24,
            ),
            children: [
              if (search)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                    decoration: const InputDecoration(
                      labelText: 'Search',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (v) =>
                        update(() => query = v.trim().toLowerCase()),
                  ),
                ),
              if (matches.isEmpty) const ListTile(title: Text('No matches')),
              for (final entry in matches)
                ListTile(
                  selected: value == entry.key,
                  title: Text(entry.value),
                  onTap: () => Navigator.pop(dialog, entry.key),
                ),
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Cancel'),
              ),
            ],
          );
        },
      ),
    );
    if (context.mounted && result != null) onChanged(result);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 4),
      OutlinedButton(
        onPressed: options.isEmpty ? null : () => _choose(context),
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          foregroundColor: Theme.of(context).colorScheme.onSurface,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                options[value] ?? 'Select',
                textAlign: TextAlign.start,
              ),
            ),
            const Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
    ],
  );
}

String displayLabel(String code) {
  const labels = {
    'MANUAL_MANAGER': 'Manual Manager Report',
    'SIMULATED_REALTIME': 'Simulated Real-Time Data',
    'CCTV_OPTIONAL': 'CCTV Connector',
    'GPS_OPTIONAL': 'GPS Connector',
  };
  if (labels.containsKey(code)) return labels[code]!;
  if (code != code.toUpperCase()) return code;
  return code
      .split('_')
      .where((s) => s.isNotEmpty)
      .map((s) => s[0] + s.substring(1).toLowerCase())
      .join(' ');
}

class BarAction extends StatelessWidget {
  const BarAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final Widget icon;
  final Text label;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    style: TextButton.styleFrom(
      foregroundColor: Theme.of(context).appBarTheme.foregroundColor,
    ),
    onPressed: onPressed,
    icon: icon,
    label: label,
  );
}

AppBar adaptiveBar(
  BuildContext context, {
  required Text title,
  PreferredSizeWidget? bottom,
  Widget? logo,
  List<Widget> actions = const [],
}) {
  final width = MediaQuery.sizeOf(context).width;
  final scaler = MediaQuery.textScalerOf(context);
  final narrow = width < scaler.scale(16) * 52;
  final secondary = actions.whereType<BarAction>().toList();
  final visible = actions.where((a) => !narrow || a is! BarAction).toList();
  if (narrow && actions.length > 1) {
    for (final item in visible.whereType<IconButton>()) {
      if (item.tooltip != null) {
        secondary.add(
          BarAction(
            icon: item.icon,
            label: Text(item.tooltip!),
            onPressed: item.onPressed,
          ),
        );
      }
    }
    visible.removeWhere((a) => a is IconButton && a.tooltip != null);
  }
  if (narrow && secondary.isNotEmpty) {
    visible.insert(
      0,
      PopupMenuButton<int>(
        tooltip: 'More actions',
        onSelected: (i) => secondary[i].onPressed?.call(),
        itemBuilder: (_) => [
          for (final (i, a) in secondary.indexed)
            PopupMenuItem(
              value: i,
              enabled: a.onPressed != null,
              child: Row(
                children: [
                  a.icon,
                  const SizedBox(width: 8),
                  Expanded(child: a.label),
                ],
              ),
            ),
        ],
      ),
    );
  }
  final style =
      (Theme.of(context).appBarTheme.titleTextStyle ??
              Theme.of(context).textTheme.titleLarge!)
          .copyWith(fontSize: 18);
  final painter =
      TextPainter(
        text: TextSpan(text: title.data, style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout(
        maxWidth:
            (width -
                    80 -
                    (logo == null ? 0 : 38) -
                    visible.fold<double>(
                      0,
                      (total, item) =>
                          total +
                          (item is Center
                              ? scaler.scale(70) + 24
                              : item is BarAction
                              ? scaler.scale(150)
                              : 52),
                    ))
                .clamp(60.0, width),
      );
  final height = (painter.height + 16).clamp(kToolbarHeight, double.infinity);
  final lines = painter.computeLineMetrics().length;
  painter.dispose();
  return AppBar(
    bottom: bottom,
    titleSpacing: 8,
    toolbarHeight: height,
    title: Row(
      children: [
        if (logo != null) ...[logo, const SizedBox(width: 8)],
        Expanded(
          child: Text(
            title.data!,
            style: style,
            softWrap: true,
            maxLines: lines,
          ),
        ),
      ],
    ),
    actions: visible,
  );
}
