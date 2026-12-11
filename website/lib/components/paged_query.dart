import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:milklink_shared/milklink_shared.dart';

/// Server-side list state for a website table: page, page size, sort, search
/// and filters. It sends `page`, `limit`, `sort` ("field" or "-field"), `q`
/// and each filter as query parameters, and reads `meta.total` from the reply.
class PagedQuery extends ChangeNotifier {
  PagedQuery({
    required this.api,
    required this.path,
    this.pageSize = 20,
    String? sortKey,
    bool ascending = false,
    Map<String, String> filters = const {},
    this.fixed = const {},
  })  : _sortKey = sortKey,
        _ascending = ascending,
        _filters = Map.of(filters);

  final ApiClient api;
  final String path;
  int pageSize;

  /// Conditions that are always sent and never cleared by the user
  /// (for example "pending transfers only"). Not shown as filters.
  final Map<String, String> fixed;

  List<Map<String, dynamic>> rows = [];
  int total = 0;
  int page = 1;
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
  int get pages => total == 0 ? 1 : (total / pageSize).ceil();

  /// The query sent to the backend. Exposed for tests.
  Map<String, String> get query => {
        'page': '$page',
        'limit': '$pageSize',
        if (_sortKey != null) 'sort': _ascending ? _sortKey! : '-$_sortKey',
        if (_search.trim().isNotEmpty) 'q': _search.trim(),
        ...fixed,
        for (final e in _filters.entries)
          if (e.value.isNotEmpty) e.key: e.value,
      };

  Future<void> load() async {
    // Only the latest request may update the table, so slow replies never overwrite newer ones.
    final gen = ++_generation;
    loading = true;
    error = null;
    _notify();
    try {
      final r = await api.get(path, query: query);
      if (gen != _generation) return;
      rows = asMaps(r.data);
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

  void setPage(int p) {
    page = p.clamp(1, pages);
    load();
  }

  void setPageSize(int size) {
    pageSize = size;
    page = 1;
    load();
  }

  void setSort(String key, bool asc) {
    _sortKey = key;
    _ascending = asc;
    page = 1;
    load();
  }

  /// Typing waits 350 ms before searching.
  void setSearch(String text) {
    _search = text;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      page = 1;
      load();
    });
  }

  void setFilter(String key, String? value) {
    if (value == null || value.isEmpty) {
      _filters.remove(key);
    } else {
      _filters[key] = value;
    }
    page = 1;
    load();
  }

  void clearFilters() {
    _filters.clear();
    _search = '';
    page = 1;
    load();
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
