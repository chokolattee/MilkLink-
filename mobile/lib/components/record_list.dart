import 'dart:async';

import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

typedef MobileFetch = Future<ApiResult> Function(Map<String, String> query);

/// List state for a mobile screen: pages are appended as the user scrolls
/// ("load more"), and pull-to-refresh starts again from page 1. Sends `page`,
/// `limit`, `sort`, `q`, the user's filters and any [fixed] conditions, and
/// reads `meta.total` from the reply.
class MobileListQuery extends ChangeNotifier {
  MobileListQuery({
    required this.fetch,
    this.pageSize = 20,
    String? sortKey,
    bool ascending = false,
    Map<String, String> filters = const {},
    this.fixed = const {},
  })  : _sortKey = sortKey,
        _ascending = ascending,
        _filters = Map.of(filters);

  /// Shortcut for a plain GET list endpoint.
  factory MobileListQuery.get(
    ApiClient api,
    String path, {
    int pageSize = 20,
    String? sortKey,
    bool ascending = false,
    Map<String, String> filters = const {},
    Map<String, String> fixed = const {},
  }) =>
      MobileListQuery(
        fetch: (q) => api.get(path, query: q),
        pageSize: pageSize,
        sortKey: sortKey,
        ascending: ascending,
        filters: filters,
        fixed: fixed,
      );

  final MobileFetch fetch;
  final int pageSize;

  /// Always sent, never cleared by the user.
  final Map<String, String> fixed;

  final List<Map<String, dynamic>> rows = [];
  int total = 0;
  int _page = 0;
  bool loading = false;
  String? error;

  String? _sortKey;
  bool _ascending;
  String _search = '';
  final Map<String, String> _filters;
  int _generation = 0;
  Timer? _debounce;
  bool _disposed = false;

  String? get sortKey => _sortKey;
  bool get ascending => _ascending;
  String get search => _search;
  Map<String, String> get filters => Map.unmodifiable(_filters);
  bool get hasMore => rows.length < total;

  Map<String, String> queryFor(int page) => {
        'page': '$page',
        'limit': '$pageSize',
        if (_sortKey != null) 'sort': _ascending ? _sortKey! : '-$_sortKey',
        if (_search.trim().isNotEmpty) 'q': _search.trim(),
        for (final e in _filters.entries)
          if (e.value.isNotEmpty) e.key: e.value,
        ...fixed,
      };

  /// Loads page 1 again (pull-to-refresh, or after a filter change).
  Future<void> refresh() => _load(reset: true);

  /// Appends the next page, if any.
  Future<void> loadMore() async {
    if (loading || !hasMore) return;
    await _load(reset: false);
  }

  Future<void> _load({required bool reset}) async {
    final gen = ++_generation;
    final page = reset ? 1 : _page + 1;
    loading = true;
    error = null;
    _notify();
    try {
      final r = await fetch(queryFor(page));
      if (gen != _generation) return;
      final items = asMaps(r.data);
      if (reset) rows.clear();
      rows.addAll(items);
      _page = page;
      total = (r.meta?['total'] as num?)?.toInt() ?? rows.length;
    } catch (e) {
      if (gen != _generation) return;
      error = errorText(e);
    } finally {
      if (gen == _generation) {
        loading = false;
        _notify();
      }
    }
  }

  void setSearch(String text) {
    _search = text;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), refresh);
  }

  /// Replaces the user's filters and sort in one step (from the filter sheet).
  void apply({required Map<String, String> filters, String? sortKey, bool? ascending}) {
    _filters
      ..clear()
      ..addAll({for (final e in filters.entries) if (e.value.isNotEmpty) e.key: e.value});
    if (sortKey != null) _sortKey = sortKey;
    if (ascending != null) _ascending = ascending;
    refresh();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    super.dispose();
  }
}

/// A choice-chip filter on the filter sheet.
class MobileFilter {
  const MobileFilter(this.param, this.label, this.values, {this.labels});
  final String param;
  final String label;
  final List<String> values;
  final Map<String, String>? labels;

  String labelOf(String v) => labels?[v] ?? statusLabel(v);
}

/// A sort the user may pick on the filter sheet.
class MobileSort {
  const MobileSort(this.key, this.label, {this.ascending = false});
  final String key;
  final String label;
  final bool ascending;
}

/// Filter and sort bottom sheet. Changes apply only when the user taps "Show results".
Future<void> showFilterSheet(BuildContext context, MobileListQuery query, {List<MobileFilter> filters = const [], List<MobileSort> sorts = const []}) {
  final values = Map<String, String>.of(query.filters);
  var sort = sorts.where((s) => s.key == query.sortKey && s.ascending == query.ascending).firstOrNull;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.92,
        builder: (_, controller) => Column(children: [
          Expanded(
            child: ListView(controller: controller, padding: const EdgeInsets.symmetric(horizontal: MilkLinkSpacing.md), children: [
              Row(children: [
                Expanded(child: Text('Filter and sort', style: Theme.of(ctx).textTheme.titleLarge)),
                TextButton(onPressed: () => setSheet(values.clear), child: const Text('Reset')),
              ]),
              for (final f in filters) ...[
                const SizedBox(height: 12),
                Text(f.label, style: Theme.of(ctx).textTheme.titleSmall),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  ChoiceChip(label: const Text('All'), selected: values[f.param] == null, onSelected: (_) => setSheet(() => values.remove(f.param))),
                  for (final v in f.values)
                    ChoiceChip(label: Text(f.labelOf(v)), selected: values[f.param] == v, onSelected: (_) => setSheet(() => values[f.param] = v)),
                ]),
              ],
              if (sorts.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('Sort by', style: Theme.of(ctx).textTheme.titleSmall),
                RadioGroup<MobileSort>(
                  groupValue: sort,
                  onChanged: (v) => setSheet(() => sort = v),
                  child: Column(children: [
                    for (final s in sorts) RadioListTile<MobileSort>(value: s, title: Text(s.label), contentPadding: EdgeInsets.zero),
                  ]),
                ),
              ],
              const SizedBox(height: 16),
            ]),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(MilkLinkSpacing.md),
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(minTouchTarget)),
                onPressed: () {
                  query.apply(filters: values, sortKey: sort?.key, ascending: sort?.ascending);
                  Navigator.pop(ctx);
                },
                child: const Text('Show results'),
              ),
            ),
          ),
        ]),
      ),
    ),
  );
}

/// A pull-to-refresh list of records with optional search box and filter
/// button, loading more when the user nears the end. [itemBuilder] usually
/// returns a [RecordCard].
class RecordList extends StatefulWidget {
  const RecordList({
    super.key,
    required this.query,
    required this.itemBuilder,
    this.searchHint,
    this.filters = const [],
    this.sorts = const [],
    this.header = const [],
    this.emptyMessage = 'Nothing here yet.',
    this.emptyIcon = Icons.inbox_outlined,
  });

  final MobileListQuery query;
  final Widget Function(BuildContext context, Map<String, dynamic> row) itemBuilder;

  /// Shows a search box when set.
  final String? searchHint;
  final List<MobileFilter> filters;
  final List<MobileSort> sorts;

  /// Widgets above the list (for example a status card).
  final List<Widget> header;
  final String emptyMessage;
  final IconData emptyIcon;

  @override
  State<RecordList> createState() => _RecordListState();
}

class _RecordListState extends State<RecordList> {
  late final TextEditingController _search = TextEditingController(text: widget.query.search);

  MobileListQuery get q => widget.query;

  @override
  void initState() {
    super.initState();
    q.addListener(_changed);
    if (q.rows.isEmpty && !q.loading) q.refresh();
  }

  @override
  void dispose() {
    q.removeListener(_changed);
    _search.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final active = q.filters.length;
    final toolbar = widget.searchHint != null || widget.filters.isNotEmpty || widget.sorts.isNotEmpty;
    final items = <Widget>[
      if (toolbar)
        Padding(
          padding: const EdgeInsets.fromLTRB(MilkLinkSpacing.md, MilkLinkSpacing.md, MilkLinkSpacing.md, 6),
          child: Row(children: [
            if (widget.searchHint != null)
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: q.setSearch,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search), hintText: widget.searchHint),
                ),
              )
            else
              const Spacer(),
            if (widget.filters.isNotEmpty || widget.sorts.isNotEmpty) ...[
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: active == 0 ? 'Filter and sort' : 'Filter and sort, $active active',
                constraints: const BoxConstraints(minWidth: minTouchTarget, minHeight: minTouchTarget),
                onPressed: () => showFilterSheet(context, q, filters: widget.filters, sorts: widget.sorts),
                icon: Badge(isLabelVisible: active > 0, label: Text('$active'), child: const Icon(Icons.tune)),
              ),
            ],
          ]),
        ),
      ...widget.header,
      if (q.error != null)
        Padding(
          padding: const EdgeInsets.all(MilkLinkSpacing.md),
          child: Column(children: [
            ErrorBanner(q.error!),
            TextButton.icon(onPressed: q.rows.isEmpty ? q.refresh : q.loadMore, icon: const Icon(Icons.refresh), label: const Text('Try again')),
          ]),
        ),
      if (!q.loading && q.error == null && q.rows.isEmpty) EmptyState(widget.emptyMessage, icon: widget.emptyIcon),
      for (final r in q.rows) widget.itemBuilder(context, r),
      if (q.loading)
        const Padding(padding: EdgeInsets.all(MilkLinkSpacing.lg), child: Center(child: CircularProgressIndicator()))
      else if (q.hasMore && q.error == null)
        Padding(
          padding: const EdgeInsets.all(MilkLinkSpacing.md),
          child: OutlinedButton(onPressed: q.loadMore, child: Text('Load more (${q.rows.length} of ${q.total})')),
        ),
      const SizedBox(height: 88), // room above a floating action button
    ];

    return RefreshIndicator(
      onRefresh: q.refresh,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 400 && q.hasMore && !q.loading && q.error == null) q.loadMore();
          return false;
        },
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          // Room below the last card so the floating assistant button
          // (and a page FAB) never hides its actions.
          padding: const EdgeInsets.only(bottom: 160),
          itemCount: items.length,
          itemBuilder: (_, i) => items[i],
        ),
      ),
    );
  }
}
