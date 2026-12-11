import 'package:milklink_shared/milklink_shared.dart';

import 'paged_query.dart';

/// A [PagedQuery] over a small list the backend returns whole (for example a
/// donor's own donations from `/donations/mine`, capped at 100). It fetches
/// once, then searches, filters, sorts and pages in memory, so [PortalTable]
/// and [FilterToolbar] work the same way as with server-side lists.
class LocalQuery extends PagedQuery {
  LocalQuery({
    required super.api,
    required super.path,
    required this.searchKeys,
    super.pageSize,
    super.sortKey,
    super.ascending,
    super.filters,
    this.keep,
    this.params = const {},
  });

  /// Fixed query parameters sent with the one fetch (for example `active=all`).
  final Map<String, String> params;

  /// Fields searched by the search box (dotted paths allowed, e.g. "donor.donorCode").
  final List<String> searchKeys;

  /// Optional fixed condition, for example "open requests only".
  final bool Function(Map<String, dynamic> row)? keep;

  List<Map<String, dynamic>>? _all;
  bool _closed = false;

  /// Reads a dotted path from a row.
  static dynamic valueAt(Map<String, dynamic> row, String path) {
    dynamic v = row;
    for (final part in path.split('.')) {
      if (v is! Map) return null;
      v = v[part];
    }
    return v;
  }

  /// Fetches the list again from the server.
  Future<void> refresh() async {
    _all = null;
    await load();
  }

  @override
  Future<void> load() async {
    if (_all == null) {
      loading = true;
      error = null;
      _changed();
      try {
        final r = await api.get(path, query: params.isEmpty ? null : params);
        _all = asMaps(r.data);
      } catch (e) {
        error = errorText(e);
        loading = false;
        rows = [];
        total = 0;
        _changed();
        return;
      }
    }
    var list = _all!.where((r) => keep == null || keep!(r)).toList();
    for (final f in filters.entries) {
      list = list.where((r) => '${valueAt(r, f.key) ?? ''}' == f.value).toList();
    }
    final q = search.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where((r) => searchKeys.any((k) => '${valueAt(r, k) ?? ''}'.toLowerCase().contains(q))).toList();
    }
    final key = sortKey;
    if (key != null) {
      int cmp(dynamic a, dynamic b) {
        if (a == null && b == null) return 0;
        if (a == null) return -1;
        if (b == null) return 1;
        if (a is num && b is num) return a.compareTo(b);
        return '$a'.compareTo('$b'); // ISO dates sort correctly as text
      }
      list.sort((a, b) => ascending ? cmp(valueAt(a, key), valueAt(b, key)) : cmp(valueAt(b, key), valueAt(a, key)));
    }
    total = list.length;
    final start = ((page - 1) * pageSize).clamp(0, total);
    rows = list.sublist(start, (start + pageSize).clamp(0, total));
    loading = false;
    _changed();
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
