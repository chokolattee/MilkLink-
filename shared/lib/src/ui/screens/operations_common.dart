import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../widgets.dart';

/// Helpers shared by the Phase 5 collection and storage screens.
List<Map<String, dynamic>> asMaps(dynamic data) =>
    data is List ? data.map((e) => Map<String, dynamic>.from(e as Map)).toList() : <Map<String, dynamic>>[];

DateTime? parseDate(dynamic v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

String formatDate(DateTime? d) =>
    d == null ? '-' : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String formatMl(dynamic v) {
  final n = v is num ? v : num.tryParse('$v') ?? 0;
  return '${n % 1 == 0 ? n.toInt() : n.toStringAsFixed(1)} mL';
}

const openScheduleStatuses = ['Requested', 'Scheduled', 'Assigned', 'Rescheduled'];

void showSnack(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

/// Picks a date and a time. Returns null when cancelled.
Future<DateTime?> pickDateTime(BuildContext context, {DateTime? initial, bool future = true}) async {
  final now = DateTime.now();
  final start = initial ?? (future ? now.add(const Duration(days: 1)) : now);
  final date = await showDatePicker(
    context: context,
    initialDate: start,
    firstDate: future ? DateTime(now.year, now.month, now.day) : now.subtract(const Duration(days: 365)),
    lastDate: future ? now.add(const Duration(days: 180)) : now,
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start));
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

/// Asks for a required reason. Returns null when cancelled.
Future<String?> askReason(BuildContext context, {required String title, String label = 'Reason', String confirm = 'Save'}) {
  final ctrl = TextEditingController();
  final formKey = GlobalKey<FormState>();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: Form(
        key: formKey,
        child: TextFormField(
          controller: ctrl,
          maxLength: 500,
          maxLines: 3,
          decoration: InputDecoration(labelText: label),
          validator: (v) => Validators.required(v, label),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () {
            if (formKey.currentState!.validate()) Navigator.pop(ctx, ctrl.text.trim());
          },
          child: Text(confirm),
        ),
      ],
    ),
  );
}

/// Search field over eligible donors (GET /schedules/donors). No medical data is returned.
class DonorPicker extends StatefulWidget {
  const DonorPicker({super.key, required this.api, required this.onSelected, this.selected});
  final ApiClient api;
  final Map<String, dynamic>? selected;
  final ValueChanged<Map<String, dynamic>?> onSelected;

  @override
  State<DonorPicker> createState() => _DonorPickerState();
}

class _DonorPickerState extends State<DonorPicker> {
  final _q = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  bool _loading = false;
  String? _error;

  Future<void> _search() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await widget.api.get('/schedules/donors', query: {'q': _q.text.trim()});
      setState(() => _results = asMaps(r.data));
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.selected;
    if (s != null) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.person),
          title: Text('${s['fullName']}'),
          subtitle: Text('${s['donorCode']} · ${s['contactNumber']}'),
          trailing: IconButton(tooltip: 'Change donor', icon: const Icon(Icons.close), onPressed: () => widget.onSelected(null)),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextField(
        controller: _q,
        decoration: InputDecoration(
          labelText: 'Find eligible donor (code, name or contact)',
          suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _search),
        ),
        onSubmitted: (_) => _search(),
      ),
      if (_loading) const LinearProgressIndicator(),
      if (_error != null) ErrorBanner(_error!),
      ..._results.map((d) => ListTile(
            dense: true,
            title: Text('${d['fullName']}'),
            subtitle: Text('${d['donorCode']} · ${d['contactNumber']}'),
            onTap: () => widget.onSelected(d),
          )),
    ]);
  }
}
