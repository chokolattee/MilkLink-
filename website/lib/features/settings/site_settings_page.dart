import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/layout.dart';

/// Public website sections an admin can fill in. Empty About, Mission and
/// Vision show general MilkLink text; the other empty sections stay hidden.
const siteSectionLabels = {
  'about': 'About the Human Milk Bank',
  'mission': 'Mission',
  'vision': 'Vision',
  'donationInfo': 'Milk donation information',
  'donationProcess': 'How the donation process works',
  'donorEligibility': 'Donor eligibility',
  'recipientProcess': 'How to apply as a recipient',
  'recipientEligibility': 'Recipient eligibility',
};

const siteContactLabels = {'address': 'Address', 'phone': 'Phone', 'email': 'Email', 'hours': 'Office hours'};

/// Admin editor for the public website text. Only enter officially approved wording.
class SiteSettingsPage extends StatefulWidget {
  const SiteSettingsPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<SiteSettingsPage> createState() => _SiteSettingsPageState();
}

class _SiteSettingsPageState extends State<SiteSettingsPage> {
  final _form = GlobalKey<FormState>();
  final Map<String, TextEditingController> _sections = {for (final k in siteSectionLabels.keys) k: TextEditingController()};
  final Map<String, TextEditingController> _contact = {for (final k in siteContactLabels.keys) k: TextEditingController()};
  final _footer = TextEditingController();
  final List<(TextEditingController, TextEditingController)> _faqs = [];
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  String? _error;
  DateTime? _updatedAt;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [..._sections.values, ..._contact.values, _footer]) {
      c.dispose();
    }
    for (final (q, a) in _faqs) {
      q.dispose();
      a.dispose();
    }
    super.dispose();
  }

  void _markDirty() {
    if (!_dirty) setState(() => _dirty = true);
  }

  TextEditingController _watch(TextEditingController c) => c..addListener(_markDirty);

  Future<void> _load() async {
    try {
      final r = await widget.auth.api.get('/site/admin');
      final d = Map<String, dynamic>.from(r.data as Map);
      final sections = Map<String, dynamic>.from((d['sections'] as Map?) ?? const {});
      final contact = Map<String, dynamic>.from((d['contact'] as Map?) ?? const {});
      for (final e in _sections.entries) {
        _watch(e.value).text = '${sections[e.key] ?? ''}';
      }
      for (final e in _contact.entries) {
        _watch(e.value).text = '${contact[e.key] ?? ''}';
      }
      _watch(_footer).text = '${d['footerNote'] ?? ''}';
      for (final f in asMaps(d['faqs'])) {
        _faqs.add((_watch(TextEditingController(text: '${f['question']}')), _watch(TextEditingController(text: '${f['answer']}'))));
      }
      _updatedAt = parseDate(d['updatedAt']);
      _dirty = false;
    } catch (e) {
      _error = errorText(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final r = await widget.auth.api.put('/site', body: {
        'sections': {for (final e in _sections.entries) e.key: e.value.text.trim()},
        'contact': {for (final e in _contact.entries) e.key: e.value.text.trim()},
        'footerNote': _footer.text.trim(),
        'faqs': [
          for (final (q, a) in _faqs)
            if (q.text.trim().isNotEmpty && a.text.trim().isNotEmpty) {'question': q.text.trim(), 'answer': a.text.trim()},
        ],
      });
      _updatedAt = parseDate((r.data as Map)['updatedAt']);
      setState(() => _dirty = false);
      if (mounted) showSnack(context, 'Website content saved. It is now live on the public site.');
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _moveFaq(int i, int to) {
    setState(() {
      final item = _faqs.removeAt(i);
      _faqs.insert(to, item);
      _dirty = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return Form(
      key: _form,
      child: PortalPage(
        title: 'System Settings',
        subtitle: _updatedAt == null ? 'Public website content' : 'Public website content · last saved ${formatDateTime(_updatedAt)}',
        actions: [
          FilledButton.icon(
            onPressed: _saving || !_dirty ? null : _save,
            icon: const Icon(Icons.save_outlined),
            label: Text(_saving ? 'Saving…' : (_dirty ? 'Save changes' : 'Saved')),
          ),
        ],
        children: [
          const InfoBanner('Enter only officially approved wording from the Pasig City Human Milk Bank. '
              'Sections left empty are hidden on the public website. Do not enter clinical instructions that have not been approved.'),
          if (_error != null) ErrorBanner(_error!),
          const SizedBox(height: MilkLinkSpacing.md),
          Panel(
            title: 'Website sections',
            child: FormGrid(maxColumns: 2, minFieldWidth: 380, children: [
              for (final e in siteSectionLabels.entries)
                FormSpan(TextFormField(
                  controller: _sections[e.key],
                  minLines: 4,
                  maxLines: 12,
                  maxLength: 10000,
                  decoration: InputDecoration(labelText: e.value, alignLabelWithHint: true),
                )),
            ]),
          ),
          const SizedBox(height: MilkLinkSpacing.md),
          Panel(
            title: 'Frequently asked questions',
            trailing: TextButton.icon(
              onPressed: _faqs.length >= 50
                  ? null
                  : () => setState(() {
                        _faqs.add((_watch(TextEditingController()), _watch(TextEditingController())));
                        _dirty = true;
                      }),
              icon: const Icon(Icons.add),
              label: const Text('Add question'),
            ),
            child: Column(children: [
              if (_faqs.isEmpty) const Text('No questions yet. The FAQ section is hidden until one is added.'),
              for (var i = 0; i < _faqs.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: MilkLinkSpacing.md),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: FormGrid(maxColumns: 2, minFieldWidth: 300, children: [
                        FormSpan(TextFormField(
                          controller: _faqs[i].$1,
                          maxLength: 300,
                          decoration: InputDecoration(labelText: 'Question ${i + 1}'),
                          validator: (v) => (v ?? '').trim().isEmpty && _faqs[i].$2.text.trim().isNotEmpty ? 'Enter the question' : null,
                        )),
                        FormSpan(TextFormField(
                          controller: _faqs[i].$2,
                          minLines: 2,
                          maxLines: 6,
                          maxLength: 3000,
                          decoration: const InputDecoration(labelText: 'Answer', alignLabelWithHint: true),
                          validator: (v) => (v ?? '').trim().isEmpty && _faqs[i].$1.text.trim().isNotEmpty ? 'Enter the answer' : null,
                        )),
                      ]),
                    ),
                    Column(children: [
                      IconButton(tooltip: 'Move up', onPressed: i == 0 ? null : () => _moveFaq(i, i - 1), icon: const Icon(Icons.arrow_upward)),
                      IconButton(
                          tooltip: 'Move down',
                          onPressed: i == _faqs.length - 1 ? null : () => _moveFaq(i, i + 1),
                          icon: const Icon(Icons.arrow_downward)),
                      IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.delete_outline, color: MilkLinkColors.error),
                        onPressed: () => setState(() {
                          _faqs.removeAt(i);
                          _dirty = true;
                        }),
                      ),
                    ]),
                  ]),
                ),
            ]),
          ),
          const SizedBox(height: MilkLinkSpacing.md),
          Panel(
            title: 'Contact information and footer',
            child: FormGrid(children: [
              for (final e in siteContactLabels.entries)
                FormSpan(
                  TextFormField(
                    controller: _contact[e.key],
                    decoration: InputDecoration(labelText: e.value),
                    validator: e.key == 'email' ? (v) => (v ?? '').trim().isEmpty ? null : Validators.optionalEmail(v) : null,
                  ),
                  span: e.key == 'address' ? 2 : 1,
                ),
              FormSpan(
                TextFormField(controller: _footer, maxLength: 500, decoration: const InputDecoration(labelText: 'Footer note (institutional line)')),
                span: 3,
              ),
            ]),
          ),
        ],
      ),
    );
  }
}
