import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import 'paged_query.dart';

typedef RecordRow = Map<String, dynamic>;

/// One table column. [sortKey] makes the header sortable (sent to the backend).
class TableCol {
  const TableCol(this.label, this.cell, {this.sortKey, this.numeric = false, this.flex = 1, this.text});
  final String label;
  final Widget Function(RecordRow row) cell;
  final String? sortKey;
  final bool numeric;
  final int flex;

  /// Plain text of the cell, used by the card layout on narrow windows.
  final String Function(RecordRow row)? text;

  /// A column showing one field as text.
  static TableCol field(String label, String key, {String? sortKey, bool numeric = false, int flex = 1}) => TableCol(
        label,
        (r) => Text('${r[key] ?? ''}', overflow: TextOverflow.ellipsis),
        sortKey: sortKey,
        numeric: numeric,
        flex: flex,
        text: (r) => '${r[key] ?? ''}',
      );

  /// A column showing a status badge.
  static TableCol status(String label, String key, {String? sortKey}) => TableCol(
        label,
        (r) => r[key] == null ? const SizedBox.shrink() : Align(alignment: Alignment.centerLeft, child: StatusBadge('${r[key]}')),
        sortKey: sortKey,
        text: (r) => r[key] == null ? '' : statusLabel('${r[key]}'),
      );
}

class RowAction {
  const RowAction(this.label, this.icon, this.onSelected, {this.visible, this.destructive = false});
  final String label;
  final IconData icon;
  final void Function(RecordRow row) onSelected;
  final bool Function(RecordRow row)? visible;
  final bool destructive;
}

class BulkAction {
  const BulkAction(this.label, this.icon, this.onRun);
  final String label;
  final IconData icon;
  final Future<void> Function(List<RecordRow> rows) onRun;
}

/// Desktop data table driven by a [PagedQuery]: sortable headers, row
/// actions, optional selection with bulk actions, and pagination. Below
/// [cardBreakpoint] pixels of available width it shows record cards instead.
class PortalTable extends StatefulWidget {
  const PortalTable({
    super.key,
    required this.query,
    required this.columns,
    this.onRowTap,
    this.rowActions = const [],
    this.bulkActions = const [],
    this.emptyMessage = 'No records found.',
    this.idKey = '_id',
    this.cardBreakpoint = 720,
  });

  final PagedQuery query;
  final List<TableCol> columns;
  final void Function(RecordRow row)? onRowTap;
  final List<RowAction> rowActions;
  final List<BulkAction> bulkActions;
  final String emptyMessage;
  final String idKey;
  final double cardBreakpoint;

  @override
  State<PortalTable> createState() => _PortalTableState();
}

class _PortalTableState extends State<PortalTable> {
  final Set<String> _selected = {};
  bool _running = false;

  PagedQuery get q => widget.query;

  @override
  void initState() {
    super.initState();
    q.addListener(_changed);
  }

  @override
  void didUpdateWidget(PortalTable old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) {
      old.query.removeListener(_changed);
      widget.query.addListener(_changed);
    }
  }

  @override
  void dispose() {
    q.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    // Selection only covers rows still on screen.
    final ids = q.rows.map((r) => '${r[widget.idKey]}').toSet();
    _selected.removeWhere((id) => !ids.contains(id));
    setState(() {});
  }

  bool get _selectable => widget.bulkActions.isNotEmpty;

  Future<void> _runBulk(BulkAction a) async {
    final rows = q.rows.where((r) => _selected.contains('${r[widget.idKey]}')).toList();
    setState(() => _running = true);
    try {
      await a.onRun(rows);
      _selected.clear();
      await q.load();
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Donor and recipient website: records as cards, never a data table.
    if (MemberSite.of(context)) return _memberCards(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_selectable && _selected.isNotEmpty) _bulkBar(context),
        if (q.loading) const LinearProgressIndicator(minHeight: 2) else const SizedBox(height: 2),
        if (q.error != null) Padding(padding: const EdgeInsets.all(12), child: ErrorBanner(q.error!)),
        LayoutBuilder(builder: (context, c) {
          if (!q.loading && q.rows.isEmpty && q.error == null) {
            return EmptyState(widget.emptyMessage, icon: Icons.search_off);
          }
          return c.maxWidth < widget.cardBreakpoint ? _cards(context) : _table(context);
        }),
        const Divider(height: 1),
        _pager(context),
      ]),
    );
  }

  /// Member website layout: a responsive grid of rounded activity cards. The
  /// first column is the card title; a status column becomes a badge; other
  /// columns are label and value lines. Paging stays at the bottom.
  Widget _memberCards(BuildContext context) {
    final theme = Theme.of(context);
    // The status column (by its heading) becomes a badge under the title.
    final statusCol = widget.columns.where((c) => c.label == 'Status' || c.label == 'Collection').firstOrNull;
    final rest = widget.columns.skip(1).where((c) => c != statusCol).toList();
    Widget card(RecordRow r) {
      return MemberCard(
        onTap: widget.onRowTap == null ? null : () => widget.onRowTap!(r),
        padding: const EdgeInsets.all(MilkLinkSpacing.md + 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: DefaultTextStyle.merge(
                style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700),
                child: widget.columns.first.cell(r),
              ),
            ),
            if (widget.rowActions.isNotEmpty) _actionsMenu(r),
          ]),
          if (statusCol != null) ...[const SizedBox(height: 8), statusCol.cell(r)],
          const SizedBox(height: 12),
          for (final c in rest)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 110, child: Text(c.label, style: theme.textTheme.bodySmall)),
                Expanded(child: DefaultTextStyle.merge(style: theme.textTheme.bodyMedium, child: c.cell(r))),
              ]),
            ),
        ]),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (q.loading) const LinearProgressIndicator(minHeight: 2),
      if (q.error != null) ErrorBanner(q.error!),
      if (!q.loading && q.rows.isEmpty && q.error == null)
        MemberCard(child: EmptyState(widget.emptyMessage, icon: Icons.inbox_outlined))
      else
        MemberGrid(minWidth: 320, children: [for (final r in q.rows) card(r)]),
      if (q.total > q.pageSize) ...[const SizedBox(height: 12), _pager(context)],
    ]);
  }

  Widget _bulkBar(BuildContext context) => Container(
        color: MilkLinkColors.paleBlue,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        // Wrap so the bulk buttons move to a new line on narrow screens.
        child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('${_selected.length} selected', style: Theme.of(context).textTheme.titleSmall),
          for (final a in widget.bulkActions)
            OutlinedButton.icon(onPressed: _running ? null : () => _runBulk(a), icon: Icon(a.icon, size: 18), label: Text(a.label)),
          TextButton(onPressed: () => setState(_selected.clear), child: const Text('Clear selection')),
        ]),
      );

  Widget _header(BuildContext context) {
    final style = Theme.of(context).textTheme.labelLarge?.copyWith(color: MilkLinkColors.heading);
    final allIds = q.rows.map((r) => '${r[widget.idKey]}').toSet();
    final all = allIds.isNotEmpty && _selected.containsAll(allIds);
    return Container(
      color: MilkLinkColors.paleBlue.withValues(alpha: 0.6),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      height: 48,
      child: Row(children: [
        if (_selectable)
          Checkbox(
            value: all ? true : (_selected.isEmpty ? false : null),
            tristate: true,
            onChanged: (_) => setState(() => all ? _selected.clear() : _selected.addAll(allIds)),
          ),
        for (final c in widget.columns)
          Expanded(
            flex: c.flex,
            child: c.sortKey == null
                // Fixed 48 px header: narrow (tablet) columns must not wrap past 2 lines.
                ? Text(c.label, style: style, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: c.numeric ? TextAlign.right : TextAlign.left)
                : InkWell(
                    onTap: () => q.setSort(c.sortKey!, q.sortKey == c.sortKey ? !q.ascending : true),
                    child: Row(mainAxisAlignment: c.numeric ? MainAxisAlignment.end : MainAxisAlignment.start, children: [
                      Flexible(child: Text(c.label, style: style, overflow: TextOverflow.ellipsis)),
                      Icon(
                        q.sortKey == c.sortKey ? (q.ascending ? Icons.arrow_upward : Icons.arrow_downward) : Icons.unfold_more,
                        size: 16,
                        color: q.sortKey == c.sortKey ? MilkLinkColors.primary : MilkLinkColors.text.withValues(alpha: 0.5),
                      ),
                    ]),
                  ),
          ),
        if (widget.rowActions.isNotEmpty) const SizedBox(width: 48),
      ]),
    );
  }

  Widget _table(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _header(context),
      for (final r in q.rows) ...[
        InkWell(
          onTap: widget.onRowTap == null ? null : () => widget.onRowTap!(r),
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: _selected.contains('${r[widget.idKey]}') ? MilkLinkColors.paleBlue.withValues(alpha: 0.5) : null,
            child: Row(children: [
              if (_selectable)
                Checkbox(
                  value: _selected.contains('${r[widget.idKey]}'),
                  onChanged: (v) => setState(() => v == true ? _selected.add('${r[widget.idKey]}') : _selected.remove('${r[widget.idKey]}')),
                ),
              for (final c in widget.columns)
                Expanded(
                  flex: c.flex,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Align(alignment: c.numeric ? Alignment.centerRight : Alignment.centerLeft, child: c.cell(r)),
                  ),
                ),
              if (widget.rowActions.isNotEmpty) SizedBox(width: 48, child: _actionsMenu(r)),
            ]),
          ),
        ),
        const Divider(height: 1),
      ],
    ]);
  }

  Widget _cards(BuildContext context) {
    final theme = Theme.of(context);
    return Column(children: [
      for (final r in q.rows)
        Card(
          margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          elevation: 0,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: MilkLinkColors.paleBlue.withValues(alpha: 0.9)),
            borderRadius: BorderRadius.circular(MilkLinkRadii.md),
          ),
          child: InkWell(
            onTap: widget.onRowTap == null ? null : () => widget.onRowTap!(r),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    DefaultTextStyle.merge(style: theme.textTheme.titleSmall, child: widget.columns.first.cell(r)),
                    const SizedBox(height: 6),
                    for (final c in widget.columns.skip(1))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          SizedBox(width: 120, child: Text(c.label, style: theme.textTheme.bodySmall)),
                          Expanded(child: c.cell(r)),
                        ]),
                      ),
                  ]),
                ),
                if (widget.rowActions.isNotEmpty) _actionsMenu(r),
              ]),
            ),
          ),
        ),
      const SizedBox(height: 8),
    ]);
  }

  Widget _actionsMenu(RecordRow r) {
    final actions = widget.rowActions.where((a) => a.visible == null || a.visible!(r)).toList();
    if (actions.isEmpty) return const SizedBox.shrink();
    return PopupMenuButton<RowAction>(
      tooltip: 'Actions',
      icon: const Icon(Icons.more_vert),
      onSelected: (a) => a.onSelected(r),
      itemBuilder: (_) => [
        for (final a in actions)
          PopupMenuItem(
            value: a,
            child: Row(children: [
              Icon(a.icon, size: 18, color: a.destructive ? MilkLinkColors.error : null),
              const SizedBox(width: 10),
              Text(a.label, style: a.destructive ? const TextStyle(color: MilkLinkColors.error) : null),
            ]),
          ),
      ],
    );
  }

  Widget _pager(BuildContext context) {
    final from = q.total == 0 ? 0 : (q.page - 1) * q.pageSize + 1;
    final to = (q.page * q.pageSize).clamp(0, q.total);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, children: [
        const Text('Rows per page'),
        DropdownButton<int>(
          value: q.pageSize,
          underline: const SizedBox.shrink(),
          items: const [10, 20, 50, 100].map((n) => DropdownMenuItem(value: n, child: Text('$n'))).toList(),
          onChanged: (n) => n == null ? null : q.setPageSize(n),
        ),
        Text('$from–$to of ${q.total}'),
        IconButton(tooltip: 'First page', onPressed: q.page > 1 ? () => q.setPage(1) : null, icon: const Icon(Icons.first_page)),
        IconButton(tooltip: 'Previous page', onPressed: q.page > 1 ? () => q.setPage(q.page - 1) : null, icon: const Icon(Icons.chevron_left)),
        IconButton(
            tooltip: 'Next page', onPressed: q.page < q.pages ? () => q.setPage(q.page + 1) : null, icon: const Icon(Icons.chevron_right)),
        IconButton(tooltip: 'Last page', onPressed: q.page < q.pages ? () => q.setPage(q.pages) : null, icon: const Icon(Icons.last_page)),
      ]),
    );
  }
}
