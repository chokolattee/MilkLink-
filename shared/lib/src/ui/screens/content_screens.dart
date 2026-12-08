import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../auth/auth_controller.dart';
import '../../auth/token_store.dart';
import '../widgets.dart';
import 'operations_common.dart';

const contentTypes = {'announcements': 'Announcements', 'articles': 'Articles', 'events': 'Events'};
const contentAudiences = ['All', 'Public', 'Donor', 'Recipient', 'Staff'];

String? coverUrl(Map<String, dynamic> item) {
  final c = item['coverImage'];
  return c is Map ? c['secureUrl']?.toString() : null;
}

/// One line describing when and where an event happens.
String eventWhen(Map<String, dynamic> e) =>
    '${formatDate(parseDate(e['date']))}${e['time'] != null ? ' ${e['time']}' : ''} · ${e['venue'] ?? ''}';

/// Text summary of event capacity, e.g. "12 / 30 registered".
String eventCapacity(Map<String, dynamic> e) {
  final n = e['registeredCount'] ?? 0;
  final limit = e['participantLimit'];
  return limit == null ? '$n registered' : '$n / $limit registered';
}

class _Cover extends StatelessWidget {
  const _Cover(this.url, {this.height = 160});
  final String? url;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (url == null) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(url!, height: height, width: double.infinity, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
    );
  }
}

/// Shows a content item in full.
Future<void> showContentDialog(BuildContext context, String type, Map<String, dynamic> item, {List<Widget> actions = const []}) {
  final body = '${item['content'] ?? item['description'] ?? ''}';
  return showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('${item['title']}'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            _Cover(coverUrl(item), height: 220),
            const SizedBox(height: 8),
            if (type == 'events') ...[
              Text(eventWhen(item), style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(eventCapacity(item)),
              if (item['registrationDeadline'] != null) Text('Register by ${formatDate(parseDate(item['registrationDeadline']))}'),
              const SizedBox(height: 8),
            ] else
              Text(formatDate(parseDate(item['publicationDate'] ?? item['createdAt'])), style: const TextStyle(fontSize: 12)),
            SelectableText(body),
          ]),
        ),
      ),
      actions: [...actions, TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ),
  );
}

/// Published content for signed-in users, filtered by audience on the server.
class NewsScreen extends StatefulWidget {
  const NewsScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends State<NewsScreen> {
  String _type = 'announcements';
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await widget.auth.api.get('/content/$_type', query: {'limit': '50'});
      setState(() => _items = asMaps(r.data));
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleRegistration(Map<String, dynamic> e) async {
    final registered = e['registered'] == true;
    try {
      await widget.auth.api.post('/content/events/${e['_id']}/${registered ? 'unregister' : 'register'}');
      if (mounted) showSnack(context, registered ? 'Registration cancelled.' : 'You are registered.');
      await _load();
    } catch (err) {
      if (mounted) showSnack(context, errorText(err));
    }
  }

  void _open(Map<String, dynamic> item) {
    showContentDialog(context, _type, item, actions: [
      if (_type == 'events')
        ElevatedButton(
          onPressed: () {
            Navigator.pop(context);
            _toggleRegistration(item);
          },
          child: Text(item['registered'] == true ? 'Cancel registration' : 'Register'),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Text('News and events', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: contentTypes.entries.map((e) => ButtonSegment(value: e.key, label: Text(e.value))).toList(),
          selected: {_type},
          onSelectionChanged: (s) {
            _type = s.first;
            _load();
          },
        ),
        const SizedBox(height: 8),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) ErrorBanner(_error!),
        if (!_loading && _items.isEmpty) const EmptyState('Nothing here yet.', icon: Icons.campaign_outlined),
        ..._items.map((item) => Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _open(item),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _Cover(coverUrl(item), height: 140),
                    const SizedBox(height: 6),
                    Text('${item['title']}', style: Theme.of(context).textTheme.titleMedium),
                    if (_type == 'events') ...[
                      Text(eventWhen(item)),
                      Row(children: [
                        Text(eventCapacity(item)),
                        const SizedBox(width: 8),
                        if (item['registered'] == true) const StatusBadge('Registered'),
                      ]),
                    ] else
                      Text(formatDate(parseDate(item['publicationDate'] ?? item['createdAt'])), style: const TextStyle(fontSize: 12)),
                  ]),
                ),
              ),
            )),
      ]),
    );
  }
}

/// Public section for the website landing page. Uses unauthenticated calls,
/// so only content published for the public is returned.
class PublicContentSection extends StatefulWidget {
  const PublicContentSection({super.key, required this.apiBaseUrl, this.api});
  final String apiBaseUrl;
  final ApiClient? api;

  @override
  State<PublicContentSection> createState() => _PublicContentSectionState();
}

class _PublicContentSectionState extends State<PublicContentSection> {
  late final ApiClient _api = widget.api ?? ApiClient(baseUrl: widget.apiBaseUrl, tokenStore: MemoryTokenStore());
  final Map<String, List<Map<String, dynamic>>> _data = {};

  @override
  void initState() {
    super.initState();
    for (final t in contentTypes.keys) {
      _api.get('/content/$t', query: {'limit': '4'}, auth: false).then((r) {
        if (mounted) setState(() => _data[t] = asMaps(r.data));
      }).catchError((Object _) {
        // The landing page still works if content cannot load.
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sections = contentTypes.entries.where((e) => (_data[e.key] ?? const []).isNotEmpty).toList();
    if (sections.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final s in sections) ...[
        const SizedBox(height: 24),
        Text(s.value, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: _data[s.key]!
              .map((item) => SizedBox(
                    width: 280,
                    child: Card(
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => showContentDialog(context, s.key, item, actions: [
                          if (s.key == 'events') const Text('Sign in to register.'),
                        ]),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            _Cover(coverUrl(item), height: 120),
                            const SizedBox(height: 6),
                            Text('${item['title']}', style: const TextStyle(fontWeight: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
                            Text(s.key == 'events' ? eventWhen(item) : formatDate(parseDate(item['publicationDate'] ?? item['createdAt'])),
                                style: const TextStyle(fontSize: 12)),
                          ]),
                        ),
                      ),
                    ),
                  ))
              .toList(),
        ),
      ],
    ]);
  }
}

/// Admin: create, edit, publish and archive content; manage event attendance.
class ContentAdminScreen extends StatefulWidget {
  const ContentAdminScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<ContentAdminScreen> createState() => _ContentAdminScreenState();
}

class _ContentAdminScreenState extends State<ContentAdminScreen> {
  String _type = 'announcements';
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String? _error;

  ApiClient get _api => widget.auth.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await _api.get('/content/admin/$_type', query: {'limit': '100'});
      setState(() => _items = asMaps(r.data));
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<void> Function() f, String done) async {
    try {
      await f();
      if (mounted) showSnack(context, done);
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _edit([Map<String, dynamic>? item]) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => ContentEditorDialog(type: _type, initial: item));
    if (body == null) return;
    await _run(
      () => item == null ? _api.post('/content/admin/$_type', body: body) : _api.patch('/content/admin/$_type/${item['_id']}', body: body),
      'Saved.',
    );
  }

  Future<void> _cover(Map<String, dynamic> item) async {
    const mimes = {'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp'};
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: mimes.keys.toList());
    if (f == null) return;
    final mime = mimes[(f.extension ?? '').toLowerCase()];
    final size = f.lengthSync() ?? await f.length() ?? 0;
    if (mime == null || size > 5 * 1024 * 1024) {
      if (mounted) showSnack(context, 'Use a JPG, PNG or WEBP image up to 5 MB.');
      return;
    }
    final bytes = await f.readAsBytes();
    await _run(
      () => _api.multipart('/content/admin/$_type/${item['_id']}/cover',
          fields: const {}, files: [UploadFile(field: 'file', filename: f.name, bytes: bytes, mimeType: mime)]),
      'Cover image updated.',
    );
  }

  Future<void> _participants(Map<String, dynamic> item) async {
    try {
      final r = await _api.get('/content/admin/events/${item['_id']}');
      if (!mounted) return;
      await showDialog(context: context, builder: (_) => _ParticipantsDialog(api: _api, event: Map<String, dynamic>.from(r.data as Map)));
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('New')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text('Content management', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: contentTypes.entries.map((e) => ButtonSegment(value: e.key, label: Text(e.value))).toList(),
            selected: {_type},
            onSelectionChanged: (s) {
              _type = s.first;
              _load();
            },
          ),
          const SizedBox(height: 8),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null) ErrorBanner(_error!),
          if (!_loading && _items.isEmpty) const EmptyState('Nothing yet.'),
          ..._items.map((item) => Card(
                child: ListTile(
                  title: Text('${item['title']}'),
                  subtitle: Text(_type == 'events'
                      ? eventWhen(item)
                      : _type == 'announcements'
                          ? 'For: ${(item['targetAudience'] as List?)?.join(', ') ?? '-'}'
                          : '${item['category'] ?? 'Uncategorized'}'),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    StatusBadge('${item['status']}'),
                    PopupMenuButton<String>(
                      onSelected: (v) {
                        switch (v) {
                          case 'edit':
                            _edit(item);
                          case 'cover':
                            _cover(item);
                          case 'publish':
                            _run(() => _api.patch('/content/admin/$_type/${item['_id']}', body: {'status': 'Published'}), 'Published.');
                          case 'archive':
                            _run(() => _api.post('/content/admin/$_type/${item['_id']}/archive'), 'Archived.');
                          case 'people':
                            _participants(item);
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'edit', child: Text('Edit')),
                        const PopupMenuItem(value: 'cover', child: Text('Set cover image')),
                        if (item['status'] != 'Published') const PopupMenuItem(value: 'publish', child: Text('Publish')),
                        if (item['status'] != 'Archived') const PopupMenuItem(value: 'archive', child: Text('Archive')),
                        if (_type == 'events') const PopupMenuItem(value: 'people', child: Text('Participants')),
                      ],
                    ),
                  ]),
                ),
              )),
          const SizedBox(height: 72),
        ]),
      ),
    );
  }
}

/// Editor for all three content types.
class ContentEditorDialog extends StatefulWidget {
  const ContentEditorDialog({super.key, required this.type, this.initial});
  final String type;
  final Map<String, dynamic>? initial;

  @override
  State<ContentEditorDialog> createState() => _ContentEditorDialogState();
}

class _ContentEditorDialogState extends State<ContentEditorDialog> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.initial?['title']?.toString());
  late final _body = TextEditingController(text: (widget.initial?['content'] ?? widget.initial?['description'])?.toString());
  late final _category = TextEditingController(text: widget.initial?['category']?.toString());
  late final _venue = TextEditingController(text: widget.initial?['venue']?.toString());
  late final _time = TextEditingController(text: widget.initial?['time']?.toString());
  late final _limit = TextEditingController(text: widget.initial?['participantLimit']?.toString());
  late final Set<String> _audience = {...((widget.initial?['targetAudience'] as List?)?.map((e) => '$e') ?? const ['All'])};
  late DateTime? _date = parseDate(widget.initial?['date']);
  late DateTime? _deadline = parseDate(widget.initial?['registrationDeadline']);
  late String _status = widget.initial?['status']?.toString() ?? 'Draft';
  late bool _regOpen = widget.initial?['registrationStatus'] != 'Closed';
  String? _error;

  bool get _event => widget.type == 'events';

  @override
  void dispose() {
    for (final c in [_title, _body, _category, _venue, _time, _limit]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<DateTime?> _pickDate(DateTime? initial) => showDatePicker(
        context: context,
        initialDate: initial ?? DateTime.now(),
        firstDate: DateTime.now().subtract(const Duration(days: 365)),
        lastDate: DateTime.now().add(const Duration(days: 730)),
      );

  void _save() {
    if (!_form.currentState!.validate()) return;
    if (widget.type == 'announcements' && _audience.isEmpty) return setState(() => _error = 'Choose at least one audience');
    if (_event && _date == null) return setState(() => _error = 'Choose the event date');
    if (_event && _deadline != null && _deadline!.isAfter(_date!)) return setState(() => _error = 'The deadline must be on or before the event date');
    final body = <String, dynamic>{
      'title': _title.text.trim(),
      _event ? 'description' : 'content': _body.text.trim(),
      'status': _status,
    };
    if (widget.type == 'announcements') body['targetAudience'] = _audience.toList();
    if (widget.type == 'articles' && _category.text.trim().isNotEmpty) body['category'] = _category.text.trim();
    if (_event) {
      body['venue'] = _venue.text.trim();
      body['date'] = DateTime(_date!.year, _date!.month, _date!.day, 12).toUtc().toIso8601String();
      if (_time.text.trim().isNotEmpty) body['time'] = _time.text.trim();
      body['registrationDeadline'] = _deadline == null ? null : DateTime(_deadline!.year, _deadline!.month, _deadline!.day, 23, 59).toUtc().toIso8601String();
      body['participantLimit'] = int.tryParse(_limit.text.trim());
      body['registrationStatus'] = _regOpen ? 'Open' : 'Closed';
    }
    Navigator.pop(context, body);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${widget.initial == null ? 'New' : 'Edit'} ${contentTypes[widget.type]!.toLowerCase().replaceAll(RegExp(r's$'), '')}'),
      content: SizedBox(
        width: 640,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (_error != null) ErrorBanner(_error!),
              TextFormField(controller: _title, maxLength: 200, decoration: const InputDecoration(labelText: 'Title'), validator: (v) => Validators.required(v, 'Title')),
              TextFormField(
                controller: _body,
                minLines: 5,
                maxLines: 14,
                decoration: InputDecoration(labelText: _event ? 'Description' : 'Content', alignLabelWithHint: true),
                validator: (v) => Validators.required(v, _event ? 'Description' : 'Content'),
              ),
              if (widget.type == 'announcements') ...[
                const SizedBox(height: 8),
                const Text('Audience'),
                Wrap(
                  spacing: 6,
                  children: contentAudiences
                      .map((a) => FilterChip(
                            label: Text(a),
                            selected: _audience.contains(a),
                            onSelected: (v) => setState(() => v ? _audience.add(a) : _audience.remove(a)),
                          ))
                      .toList(),
                ),
              ],
              if (widget.type == 'articles') TextFormField(controller: _category, maxLength: 80, decoration: const InputDecoration(labelText: 'Category (optional)')),
              if (_event) ...[
                TextFormField(controller: _venue, maxLength: 300, decoration: const InputDecoration(labelText: 'Venue'), validator: (v) => Validators.required(v, 'Venue')),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event),
                  title: Text(_date == null ? 'Event date' : 'Date: ${formatDate(_date)}'),
                  onTap: () async {
                    final d = await _pickDate(_date);
                    if (d != null) setState(() => _date = d);
                  },
                ),
                TextFormField(
                  controller: _time,
                  decoration: const InputDecoration(labelText: 'Time, 24-hour HH:MM (optional)'),
                  validator: (v) => (v == null || v.isEmpty || RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(v)) ? null : 'Use HH:MM',
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.timer_outlined),
                  title: Text(_deadline == null ? 'Registration deadline (optional)' : 'Register by ${formatDate(_deadline)}'),
                  trailing: _deadline == null ? null : IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(() => _deadline = null)),
                  onTap: () async {
                    final d = await _pickDate(_deadline);
                    if (d != null) setState(() => _deadline = d);
                  },
                ),
                TextFormField(
                  controller: _limit,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Participant limit (blank = no limit)'),
                  validator: (v) => (v == null || v.isEmpty || (int.tryParse(v) ?? 0) >= 1) ? null : 'Enter a whole number of at least 1',
                ),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Registration open'), value: _regOpen, onChanged: (v) => setState(() => _regOpen = v)),
              ],
              DropdownButtonFormField<String>(
                initialValue: _status,
                decoration: const InputDecoration(labelText: 'Status'),
                items: const ['Draft', 'Published', 'Archived'].map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                onChanged: (v) => _status = v ?? _status,
              ),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

class _ParticipantsDialog extends StatefulWidget {
  const _ParticipantsDialog({required this.api, required this.event});
  final ApiClient api;
  final Map<String, dynamic> event;

  @override
  State<_ParticipantsDialog> createState() => _ParticipantsDialogState();
}

class _ParticipantsDialogState extends State<_ParticipantsDialog> {
  late Map<String, dynamic> _event = widget.event;

  Future<void> _mark(String userId, String attendance) async {
    try {
      final r = await widget.api.patch('/content/admin/events/${_event['_id']}/attendance', body: {'userId': userId, 'attendance': attendance});
      setState(() => _event = Map<String, dynamic>.from(r.data as Map));
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = asMaps(_event['participants']).where((p) => p['status'] == 'Registered').toList();
    return AlertDialog(
      title: Text('Participants · ${_event['title']}'),
      content: SizedBox(
        width: 560,
        height: 420,
        child: people.isEmpty
            ? const EmptyState('No one has registered yet.')
            : ListView(
                children: people.map((p) {
                  final u = (p['user'] as Map?) ?? const {};
                  return ListTile(
                    title: Text('${u['fullName'] ?? '-'}'),
                    subtitle: Text('${u['role'] ?? ''} · ${u['contactNumber'] ?? ''}'),
                    trailing: SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'Attended', label: Text('Attended')),
                        ButtonSegment(value: 'Absent', label: Text('Absent')),
                      ],
                      emptySelectionAllowed: true,
                      selected: {if (p['attendance'] != 'Pending') '${p['attendance']}'},
                      onSelectionChanged: (s) => _mark('${u['_id']}', s.isEmpty ? 'Pending' : s.first),
                    ),
                  );
                }).toList(),
              ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }
}
