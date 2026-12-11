import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

/// Display text for API values.
String day(dynamic v) => formatDate(parseDate(v));
String when(dynamic v) => formatDateTime(parseDate(v));
String ml(dynamic v) => v == null ? 'â€”' : formatMl(v);
Map<String, dynamic> mapOf(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

/// A GET whose failure should not block the screen (returns an empty list).
Future<List<Map<String, dynamic>>> optionalList(Future<ApiResult> call) async {
  try {
    return asMaps((await call).data);
  } catch (_) {
    return const [];
  }
}

/// Full-width button with a 48 dp touch target.
ButtonStyle get wideButton => FilledButton.styleFrom(minimumSize: const Size.fromHeight(minTouchTarget));
ButtonStyle get wideOutlined => OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(minTouchTarget));

/// Loads data, then shows a pull-to-refresh list built from it. Loading,
/// error (with retry) and refresh are handled here.
class MobileAsync<T> extends StatefulWidget {
  const MobileAsync({super.key, required this.load, required this.builder});
  final Future<T> Function() load;
  final List<Widget> Function(BuildContext context, T data, Future<void> Function() reload) builder;

  @override
  State<MobileAsync<T>> createState() => _MobileAsyncState<T>();
}

class _MobileAsyncState<T> extends State<MobileAsync<T>> {
  T? _data;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await widget.load();
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_data == null) {
      if (_loading) return const Center(child: CircularProgressIndicator());
      return ListView(padding: const EdgeInsets.all(MilkLinkSpacing.md), children: [
        ErrorBanner(_error ?? 'Could not load this page.'),
        const SizedBox(height: 12),
        OutlinedButton.icon(style: wideOutlined, onPressed: _reload, icon: const Icon(Icons.refresh), label: const Text('Try again')),
      ]);
    }
    return Stack(children: [
      RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: 6, bottom: 96),
          children: widget.builder(context, _data as T, _reload),
        ),
      ),
      if (_loading) const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(minHeight: 2)),
    ]);
  }
}

/// Horizontal padding for banners and buttons placed between cards.
class Inset extends StatelessWidget {
  const Inset(this.child, {super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.symmetric(horizontal: MilkLinkSpacing.md, vertical: 6), child: child);
}

/// Uploaded documents. Each Open asks the backend for a fresh signed link.
class DocumentTiles extends StatelessWidget {
  const DocumentTiles({super.key, required this.api, required this.files, this.emptyText = 'No documents.'});
  final ApiClient api;
  final List<Map<String, dynamic>> files;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    if (files.isEmpty) return Text(emptyText, style: Theme.of(context).textTheme.bodySmall);
    return Column(children: [
      for (final f in files)
        ListTile(
          contentPadding: EdgeInsets.zero,
          minTileHeight: minTouchTarget,
          leading: Icon(f['mimeType'] == 'application/pdf' ? Icons.picture_as_pdf_outlined : Icons.image_outlined),
          title: Text('${f['originalFilename'] ?? 'Document'}', overflow: TextOverflow.ellipsis),
          subtitle: f['category'] == null ? null : Text(statusLabel('${f['category']}')),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => openSignedLink(context, () async => (await api.get('/files/${f['_id']}/access')).data),
        ),
    ]);
  }
}

/// Picks a future date, then a time. Returns null when cancelled.
Future<DateTime?> pickFutureDateTime(BuildContext context, {DateTime? initial}) async {
  final now = DateTime.now();
  final start = initial ?? now.add(const Duration(days: 1));
  final d = await showDatePicker(
    context: context,
    initialDate: start.isBefore(now) ? now : start,
    firstDate: DateTime(now.year, now.month, now.day),
    lastDate: now.add(const Duration(days: 180)),
  );
  if (d == null || !context.mounted) return null;
  final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start));
  if (t == null) return null;
  return DateTime(d.year, d.month, d.day, t.hour, t.minute);
}

/// Runs an action, shows [done] or the error as a snack bar, then reloads.
Future<bool> runAction(BuildContext context, Future<void> Function() call, String done, {Future<void> Function()? reload}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await call();
    messenger.showSnackBar(SnackBar(content: Text(done)));
    if (reload != null) await reload();
    return true;
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(errorText(e))));
    return false;
  }
}
