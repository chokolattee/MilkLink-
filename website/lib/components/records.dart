import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

/// Date text for an API value.
String day(dynamic v) => formatDate(parseDate(v));
String when(dynamic v) => formatDateTime(parseDate(v));
String ml(dynamic v) => v == null ? '—' : formatMl(v);
Map<String, dynamic> mapOf(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

/// Loads data once and shows loading, error (with retry) and content states.
/// The builder gets a `reload` callback for after an action.
class AsyncBody<T> extends StatefulWidget {
  const AsyncBody({super.key, required this.load, required this.builder});
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;

  @override
  State<AsyncBody<T>> createState() => _AsyncBodyState<T>();
}

class _AsyncBodyState<T> extends State<AsyncBody<T>> {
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
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ErrorBanner(_error ?? 'Could not load this page.'),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: _reload, icon: const Icon(Icons.refresh), label: const Text('Try again')),
          ]),
        ),
      );
    }
    return Stack(children: [
      widget.builder(context, _data as T, _reload),
      if (_loading) const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(minHeight: 2)),
    ]);
  }
}

/// Vertical progress timeline with dates and notes.
class StatusTimeline extends StatelessWidget {
  const StatusTimeline(this.steps, {super.key});
  final List<TimelineStep> steps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(children: [
      for (var i = 0; i < steps.length; i++)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: 28,
              child: Column(children: [
                Icon(
                  steps[i].failed
                      ? Icons.cancel
                      : steps[i].done
                          ? Icons.check_circle
                          : steps[i].current
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                  size: 20,
                  color: steps[i].failed
                      ? MilkLinkColors.error
                      : steps[i].done
                          ? MilkLinkColors.success
                          : steps[i].current
                              ? MilkLinkColors.primary
                              : MilkLinkColors.text.withValues(alpha: 0.4),
                ),
                if (i < steps.length - 1)
                  Expanded(child: Container(width: 2, color: steps[i].done ? MilkLinkColors.success : MilkLinkColors.paleBlue)),
              ]),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(steps[i].label,
                      style: steps[i].current || steps[i].failed ? theme.textTheme.titleSmall : theme.textTheme.bodyMedium),
                  if (steps[i].at != null) Text(formatDateTime(steps[i].at), style: theme.textTheme.bodySmall),
                  if (steps[i].note != null) Text(steps[i].note!, style: theme.textTheme.bodySmall),
                ]),
              ),
            ),
          ]),
        ),
    ]);
  }
}

/// Documents with an Open button. Each open asks the backend for a fresh signed link.
class DocumentList extends StatelessWidget {
  const DocumentList({super.key, required this.api, required this.files, this.emptyText = 'No documents.'});
  final ApiClient api;
  final List<Map<String, dynamic>> files;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    if (files.isEmpty) return Text(emptyText, style: Theme.of(context).textTheme.bodySmall);
    return Column(children: [
      for (final f in files)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(f['mimeType'] == 'application/pdf' ? Icons.picture_as_pdf_outlined : Icons.image_outlined),
          title: Text('${f['originalFilename'] ?? 'Document'}', overflow: TextOverflow.ellipsis),
          subtitle: f['category'] == null ? null : Text(statusLabel('${f['category']}')),
          trailing: TextButton.icon(
            onPressed: () => openSignedLink(context, () async => (await api.get('/files/${f['_id']}/access')).data),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: const Text('Open'),
          ),
        ),
    ]);
  }
}

/// Small "label: value" chip row used in panel headers.
class StatLine extends StatelessWidget {
  const StatLine(this.items, {super.key});
  final List<(String, String)> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(spacing: 24, runSpacing: 8, children: [
      for (final (k, v) in items)
        Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(v, style: theme.textTheme.titleLarge),
          Text(k, style: theme.textTheme.bodySmall),
        ]),
    ]);
  }
}

/// Two or three panels side by side on wide screens, stacked on narrow ones.
class PanelRow extends StatelessWidget {
  const PanelRow({super.key, required this.children, this.minWidth = 420, this.flex});
  final List<Widget> children;
  final double minWidth;
  final List<int>? flex;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      // Expanded needs a width limit; without one, stack the panels.
      final fits = c.hasBoundedWidth && c.maxWidth >= minWidth * children.length;
      if (!fits) {
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: MilkLinkSpacing.md), children[i]],
        ]);
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: MilkLinkSpacing.md),
          Expanded(flex: flex?[i] ?? 1, child: children[i]),
        ],
      ]);
    });
  }
}

const gap = SizedBox(height: MilkLinkSpacing.md);
