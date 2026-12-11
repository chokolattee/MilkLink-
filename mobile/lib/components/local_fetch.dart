import 'package:milklink_shared/milklink_shared.dart';

import 'record_list.dart';

/// Query keys handled by [localPage] itself; every other key is a filter.
const _control = {'page', 'limit', 'sort', 'q'};

/// A [MobileFetch] for endpoints that return the whole list at once (for
/// example `/donations/mine`, `/schedules/mine`, `/requests/mine`). Page 1
/// (refresh, filter change) loads the list again; later pages slice the copy
/// already loaded. Filtering, search and sort happen on the device.
MobileFetch localFetch(
  Future<dynamic> Function() load, {
  List<String> searchKeys = const [],
  bool Function(Map<String, dynamic> row)? keep,
}) {
  var cache = const <Map<String, dynamic>>[];
  return (q) async {
    if ((q['page'] ?? '1') == '1') cache = asMaps(await load());
    return localPage(cache, q, searchKeys: searchKeys, keep: keep);
  };
}

/// One page of [rows] for the query a [MobileListQuery] sends.
ApiResult localPage(
  List<Map<String, dynamic>> rows,
  Map<String, String> q, {
  List<String> searchKeys = const [],
  bool Function(Map<String, dynamic> row)? keep,
}) {
  var list = rows.where((r) => keep == null || keep(r)).toList();
  for (final e in q.entries) {
    if (_control.contains(e.key) || e.value.isEmpty) continue;
    list = list.where((r) => '${r[e.key]}' == e.value).toList();
  }
  final text = (q['q'] ?? '').trim().toLowerCase();
  if (text.isNotEmpty) {
    list = list.where((r) => searchKeys.any((k) => '${r[k] ?? ''}'.toLowerCase().contains(text))).toList();
  }
  final sort = q['sort'];
  if (sort != null && sort.isNotEmpty) {
    final desc = sort.startsWith('-');
    final key = desc ? sort.substring(1) : sort;
    list.sort((a, b) {
      if (a[key] == null || b[key] == null) return _compare(a[key], b[key]); // missing values last either way
      final c = _compare(a[key], b[key]);
      return desc ? -c : c;
    });
  }
  final page = int.tryParse(q['page'] ?? '') ?? 1;
  final limit = int.tryParse(q['limit'] ?? '') ?? 20;
  final start = ((page - 1) * limit).clamp(0, list.length);
  final end = (start + limit).clamp(0, list.length);
  return ApiResult(list.sublist(start, end), {'total': list.length});
}

/// Numbers compare as numbers, everything else as text (ISO dates sort
/// correctly as text). Missing values go last.
int _compare(dynamic a, dynamic b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  if (a is num && b is num) return a.compareTo(b);
  return '$a'.compareTo('$b');
}
