import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

import 'paged_query.dart';

/// A dropdown filter bound to one query parameter.
class FilterOption {
  const FilterOption(this.param, this.label, this.values, {this.labels});
  final String param;
  final String label;
  final List<String> values;

  /// Display text per value; defaults to the status label of the value.
  final Map<String, String>? labels;
}

/// Search box, dropdown filters and page actions above a [PortalTable].
/// Wraps onto several lines in narrow windows instead of overflowing.
class FilterToolbar extends StatefulWidget {
  const FilterToolbar({
    super.key,
    required this.query,
    this.searchHint = 'Search',
    this.filters = const [],
    this.actions = const [],
    this.showSearch = true,
  });

  final PagedQuery query;
  final String searchHint;
  final List<FilterOption> filters;
  final List<Widget> actions;
  final bool showSearch;

  @override
  State<FilterToolbar> createState() => _FilterToolbarState();
}

class _FilterToolbarState extends State<FilterToolbar> {
  late final TextEditingController _search = TextEditingController(text: widget.query.search);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.query;
    final active = q.filters.isNotEmpty || q.search.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: MilkLinkSpacing.md),
      child: Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (widget.showSearch)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: TextField(
              controller: _search,
              onChanged: q.setSearch,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search),
                hintText: widget.searchHint,
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _search.clear();
                          q.setSearch('');
                          setState(() {});
                        },
                      ),
              ),
            ),
          ),
        for (final f in widget.filters)
          SizedBox(
            width: 220,
            child: DropdownButtonFormField<String>(
              key: ValueKey('${f.param}-${q.filters[f.param]}'),
              initialValue: q.filters[f.param],
              isExpanded: true,
              decoration: InputDecoration(isDense: true, labelText: f.label),
              items: [
                const DropdownMenuItem<String>(value: null, child: Text('All')),
                for (final v in f.values) DropdownMenuItem(value: v, child: Text(f.labels?[v] ?? statusLabel(v), overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => q.setFilter(f.param, v),
            ),
          ),
        if (active)
          TextButton.icon(
            onPressed: () {
              _search.clear();
              q.clearFilters();
              setState(() {});
            },
            icon: const Icon(Icons.filter_alt_off_outlined),
            label: const Text('Clear filters'),
          ),
        ...widget.actions,
      ]),
    );
  }
}
