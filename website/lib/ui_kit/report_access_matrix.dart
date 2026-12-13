import 'package:flutter/material.dart';

Map<String, Set<String>> reportAssignmentsFromJson(dynamic value) {
  if (value is! Map) return {};
  final assignments = value['assignments'];
  if (assignments is List) {
    return {
      for (final item in assignments)
        if (item is Map && item['key'] != null)
          '${item['key']}': ((item['actions'] as List?) ?? const []).map((action) => '$action').toSet(),
    };
  }
  final reports = ((value['reports'] as List?) ?? const []).map((key) => '$key');
  final legacyActions = ((value['actions'] as List?) ?? const []).map((action) => '$action').toSet();
  return {
    for (final key in reports)
      key: {
        ...legacyActions.where((action) => action != 'filter' && action != 'saved-view' && action != 'saved-delete'),
        if (legacyActions.contains('export-excel')) 'export-csv',
      },
  };
}

List<Map<String, dynamic>> reportAssignmentsToJson(
  List<Map<String, dynamic>> categories,
  List<Map<String, dynamic>> actions,
  Map<String, Set<String>> assignments,
) {
  final order = actions.map((action) => '${action['key']}').toList();
  return [
    for (final category in categories)
      for (final report in (category['reports'] as List? ?? const []))
        if (report is Map && (assignments['${report['key']}'] ?? {}).isNotEmpty)
          {
            'key': '${report['key']}',
            'actions': [
              for (final action in order)
                if ((assignments['${report['key']}'] ?? {}).contains(action)) action,
            ],
          },
  ];
}

class ReportAccessMatrix extends StatelessWidget {
  const ReportAccessMatrix({
    super.key,
    required this.categories,
    required this.actions,
    required this.assignments,
    required this.onChanged,
    this.enabled = true,
  });

  final List<Map<String, dynamic>> categories;
  final List<Map<String, dynamic>> actions;
  final Map<String, Set<String>> assignments;
  final ValueChanged<Map<String, Set<String>>> onChanged;
  final bool enabled;

  Map<String, Set<String>> _copy() => {for (final entry in assignments.entries) entry.key: {...entry.value}};

  void _setReport(String key, String action, bool on) {
    final next = _copy();
    final selected = next.putIfAbsent(key, () => <String>{});
    if (on) {
      selected.add(action);
    } else {
      selected.remove(action);
      if (selected.isEmpty) next.remove(key);
    }
    onChanged(next);
  }

  void _setCategory(Map<String, dynamic> category, bool on) {
    final next = _copy();
    final actionKeys = actions.map((action) => '${action['key']}').toSet();
    for (final report in (category['reports'] as List? ?? const [])) {
      if (report is! Map) continue;
      final key = '${report['key']}';
      if (on) {
        next[key] = {...?next[key], ...actionKeys};
      } else {
        next.remove(key);
      }
    }
    onChanged(next);
  }

  void _selectAllReports() {
    final next = _copy();
    for (final category in categories) {
      for (final report in (category['reports'] as List? ?? const [])) {
        if (report is Map) next.putIfAbsent('${report['key']}', () => <String>{}).add('view');
      }
    }
    onChanged(next);
  }

  void _clearAll() => onChanged({});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final assigned = assignments.values.where((actions) => actions.isNotEmpty).length;
    final actionCount = assignments.values.fold<int>(0, (total, actions) => total + actions.length);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('Report Access', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          Wrap(children: [
            TextButton(onPressed: enabled ? _selectAllReports : null, child: const Text('Select All Reports')),
            TextButton(onPressed: enabled ? _clearAll : null, child: const Text('Clear All Reports')),
          ]),
        ],
      ),
      for (final category in categories)
        Card(
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('${category['title']}', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  Wrap(children: [
                    TextButton(onPressed: enabled ? () => _setCategory(category, true) : null, child: const Text('Select All Actions')),
                    TextButton(onPressed: enabled ? () => _setCategory(category, false) : null, child: const Text('Clear Actions')),
                  ]),
                ],
              ),
              for (final report in (category['reports'] as List? ?? const []))
                if (report is Map) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 4),
                    child: Text('${report['title']}', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final action in actions)
                        FilterChip(
                          label: Text('${action['label']}'),
                          selected: (assignments['${report['key']}'] ?? {}).contains(action['key']),
                          onSelected: enabled ? (value) => _setReport('${report['key']}', '${action['key']}', value) : null,
                        ),
                    ],
                  ),
                ],
            ]),
          ),
        ),
      const SizedBox(height: 8),
      Text('$assigned reports assigned · $actionCount actions enabled', style: theme.textTheme.bodySmall),
      if (!enabled)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Enable the Reports module to use these permissions.', style: theme.textTheme.bodySmall),
        ),
    ]);
  }
}
