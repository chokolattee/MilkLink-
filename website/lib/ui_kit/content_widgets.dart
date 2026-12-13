import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

import 'ui_kit.dart';


String _nameOf(dynamic data) => data is Map ? '${data['name'] ?? ''}' : '';

/// Category and tag chips of a content item. Tapping calls [onCategory]/[onTag] when given.
class ContentTaxonomyChips extends StatelessWidget {
  const ContentTaxonomyChips(this.item, {super.key, this.onCategory, this.onTag, this.maxTags});
  final Map<String, dynamic> item;
  final ValueChanged<String>? onCategory;
  final ValueChanged<String>? onTag;
  final int? maxTags;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final category = item['category']?.toString();
    var tags = contentTags(item);
    final hidden = maxTags != null && tags.length > maxTags! ? tags.length - maxTags! : 0;
    if (hidden > 0) tags = tags.take(maxTags!).toList();
    if ((category == null || category.isEmpty) && tags.isEmpty) return const SizedBox.shrink();
    Widget chip(String label, {required bool primary, VoidCallback? onTap}) => Semantics(
          button: onTap != null,
          label: primary ? 'Category $label' : 'Tag $label',
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: primary ? scheme.primary.withValues(alpha: 0.12) : scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(primary ? label : '#$label',
                  style: TextStyle(fontSize: 12, fontWeight: primary ? FontWeight.w600 : FontWeight.w500, color: primary ? scheme.primary : scheme.onSurfaceVariant)),
            ),
          ),
        );
    return Wrap(spacing: 6, runSpacing: 6, children: [
      if (category != null && category.isNotEmpty) chip(category, primary: true, onTap: onCategory == null ? null : () => onCategory!(category)),
      for (final t in tags) chip(t, primary: false, onTap: onTag == null ? null : () => onTag!(t)),
      if (hidden > 0) Text('+$hidden', style: const TextStyle(fontSize: 12)),
    ]);
  }
}

/// Cover image of a content item; nothing when it has none or fails to load.
class ContentCover extends StatelessWidget {
  const ContentCover(this.url, {super.key, this.height = 160});
  final String? url;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (url == null) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(url!,
          height: height,
          width: double.infinity,
          fit: BoxFit.cover,
          semanticLabel: 'Cover image',
          errorBuilder: (_, __, ___) => const SizedBox.shrink()),
    );
  }
}

/// Opens [urls] full size, starting at [index]; arrows move between them.
Future<void> showImagePreview(BuildContext context, List<String> urls, {int index = 0}) {
  return showDialog(
    context: context,
    barrierColor: Colors.black87,
    builder: (_) => _ImagePreview(urls: urls, start: index),
  );
}

class _ImagePreview extends StatefulWidget {
  const _ImagePreview({required this.urls, required this.start});
  final List<String> urls;
  final int start;

  @override
  State<_ImagePreview> createState() => _ImagePreviewState();
}

class _ImagePreviewState extends State<_ImagePreview> {
  late int _i = widget.start;

  @override
  Widget build(BuildContext context) {
    final many = widget.urls.length > 1;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Stack(alignment: Alignment.center, children: [
        InteractiveViewer(
          child: Image.network(widget.urls[_i],
              fit: BoxFit.contain,
              semanticLabel: 'Image ${_i + 1} of ${widget.urls.length}',
              errorBuilder: (_, __, ___) => const Text('Image unavailable', style: TextStyle(color: Colors.white))),
        ),
        Positioned(
          top: 0,
          right: 0,
          child: IconButton.filledTonal(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
        ),
        if (many) ...[
          Positioned(
            left: 0,
            child: IconButton.filledTonal(
                tooltip: 'Previous', icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => _i = (_i - 1) % widget.urls.length)),
          ),
          Positioned(
            right: 0,
            child: IconButton.filledTonal(
                tooltip: 'Next', icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => _i = (_i + 1) % widget.urls.length)),
          ),
          Positioned(
            bottom: 0,
            child: Text('${_i + 1} / ${widget.urls.length}', style: const TextStyle(color: Colors.white)),
          ),
        ],
      ]),
    );
  }
}

/// Gallery of a content item: fixed 4:3 thumbnails in a wrapping grid.
/// Tapping one opens it full size. Nothing when the item has no images.
class ContentGallery extends StatelessWidget {
  const ContentGallery(this.item, {super.key, this.tileWidth = 160});
  final Map<String, dynamic> item;
  final double tileWidth;

  @override
  Widget build(BuildContext context) {
    final urls = contentImages(item).map((e) => e.url).toList();
    if (urls.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (var i = 0; i < urls.length; i++)
        SizedBox(
          width: tileWidth,
          height: tileWidth * 3 / 4,
          child: Material(
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              onTap: () => showImagePreview(context, urls, index: i),
              child: Image.network(urls[i],
                  fit: BoxFit.cover,
                  semanticLabel: 'Image ${i + 1}',
                  errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image_outlined))),
            ),
          ),
        ),
    ]);
  }
}

/// Shows a content item in full ("View details").
Future<void> showContentDialog(BuildContext context, String type, Map<String, dynamic> item,
    {List<Widget> actions = const [], bool showAudience = false}) {
  final body = '${item['content'] ?? item['description'] ?? ''}';
  final summary = '${item['summary'] ?? ''}'.trim();
  final author = item['author'] is Map ? '${(item['author'] as Map)['fullName'] ?? ''}' : '';
  final audience = ((item['targetAudience'] as List?) ?? const []).join(', ');
  return showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('${item['title']}'),
      content: SizedBox(
        width: 720,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            ContentCover(coverUrl(item), height: 260),
            const SizedBox(height: 10),
            ContentTaxonomyChips(item),
            const SizedBox(height: 8),
            if (type == 'events') ...[
              Text(eventWhen(item), style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(eventCapacity(item)),
              if (item['registrationDeadline'] != null) Text('Register by ${formatDate(parseDate(item['registrationDeadline']))}'),
            ] else
              Text(
                [
                  if (item['publicationDate'] != null || item['createdAt'] != null) 'Published ${formatDate(parseDate(item['publicationDate'] ?? item['createdAt']))}',
                  if (author.isNotEmpty) 'by $author',
                ].join(' '),
                style: const TextStyle(fontSize: 12),
              ),
            if (showAudience && audience.isNotEmpty) Text('Audience: $audience', style: const TextStyle(fontSize: 12)),
            if (showAudience && item['status'] != null) ...[const SizedBox(height: 4), StatusBadge('${item['status']}')],
            const SizedBox(height: 12),
            if (summary.isNotEmpty) ...[
              Text(summary, style: const TextStyle(fontStyle: FontStyle.italic)),
              const SizedBox(height: 12),
            ],
            SelectableText(body, style: const TextStyle(height: 1.5)),
            if (contentImages(item).isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text('Gallery', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              ContentGallery(item),
            ],
          ]),
        ),
      ),
      actions: [...actions, TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ),
  );
}

/// A reader card: cover, category and tags, title, date and description, and View Details.
class ContentCard extends StatelessWidget {
  const ContentCard({super.key, required this.type, required this.item, required this.onOpen, this.footer, this.onCategory, this.onTag});
  final String type;
  final Map<String, dynamic> item;
  final VoidCallback onOpen;
  final Widget? footer;
  final ValueChanged<String>? onCategory;
  final ValueChanged<String>? onTag;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cover = coverUrl(item);
    final summary = contentSummary(item);
    // Member website: every card has a picture (the cover, or brand artwork)
    // and sits in a rounded card like the landing page's news cards.
    final member = MemberSite.of(context);
    final art = MemberArtwork(
        icon: switch (type) { 'events' => Icons.event_outlined, 'articles' => Icons.menu_book_outlined, _ => Icons.campaign_outlined }, height: 170);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      elevation: member ? 0 : null,
      shape: member
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(MilkLinkRadii.xl), side: const BorderSide(color: MilkLinkColors.cardBorder))
          : null,
      child: InkWell(
        onTap: onOpen,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          if (cover != null)
            Image.network(cover,
                height: member ? 170 : 160,
                fit: BoxFit.cover,
                semanticLabel: 'Cover image',
                errorBuilder: (_, __, ___) => member ? art : const SizedBox.shrink())
          else if (member)
            art,
          Padding(
            padding: EdgeInsets.all(member ? 18 : 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              ContentTaxonomyChips(item, onCategory: onCategory, onTag: onTag, maxTags: 3),
              const SizedBox(height: 6),
              Text('${item['title']}', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              Text(contentDate(type, item), style: theme.textTheme.bodySmall),
              if (summary.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(summary, style: theme.textTheme.bodyMedium, maxLines: 3, overflow: TextOverflow.ellipsis),
              ],
              if (footer != null) ...[const SizedBox(height: 6), footer!],
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(onPressed: onOpen, icon: const Icon(Icons.arrow_forward, size: 18), label: const Text('View details')),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ============================================================ editor

/// What the editor returns: the JSON body, plus cover image changes to apply
/// after the item is saved (the cover is a separate upload).
class ContentEditorResult {
  const ContentEditorResult(
      {required this.body, this.newCover, this.removeCover = false, this.newImages = const [], this.removedImageIds = const []});
  final Map<String, dynamic> body;
  final UploadFile? newCover;
  final bool removeCover;

  /// Gallery images to upload after the save, in order.
  final List<UploadFile> newImages;

  /// Saved gallery images the admin removed; all others are kept.
  final List<String> removedImageIds;
}

/// Editor for all three content types. Loads categories and tags from
/// `/content/admin/taxonomy`; new tags are created there before being selected.
class ContentEditorDialog extends StatefulWidget {
  const ContentEditorDialog({super.key, required this.type, required this.api, this.initial, this.isAdmin = false});
  final String type;
  final ApiClient api;
  final Map<String, dynamic>? initial;

  /// Admins may target the Admin audience and add categories.
  final bool isAdmin;

  @override
  State<ContentEditorDialog> createState() => _ContentEditorDialogState();
}

class _ContentEditorDialogState extends State<ContentEditorDialog> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.initial?['title']?.toString());
  late final _summary = TextEditingController(text: widget.initial?['summary']?.toString());
  late final _body = TextEditingController(text: (widget.initial?['content'] ?? widget.initial?['description'])?.toString());
  late final _venue = TextEditingController(text: widget.initial?['venue']?.toString());
  late final _limit = TextEditingController(text: widget.initial?['participantLimit']?.toString());
  late final Set<String> _audience = {
    ...((widget.initial?['targetAudience'] as List?)?.map((e) => '$e') ?? (widget.type == 'announcements' ? const ['All'] : const ['Public']))
  };
  late final List<String> _tags = contentTags(widget.initial ?? const {});
  late String? _category = widget.initial?['category']?.toString();
  late DateTime? _date = parseDate(widget.initial?['date']);
  late TimeOfDay? _start = _parseTime(widget.initial?['time']);
  late TimeOfDay? _end = _parseTime(widget.initial?['endTime']);
  late DateTime? _deadline = parseDate(widget.initial?['registrationDeadline']);
  late DateTime? _published = parseDate(widget.initial?['publicationDate'])?.toLocal();
  late final String _status = widget.initial?['status']?.toString() ?? 'Draft';
  late bool _regOpen = widget.initial?['registrationStatus'] != 'Closed';

  late final String? _existingCover = coverUrl(widget.initial ?? const {});
  UploadFile? _newCover;
  bool _removeCover = false;

  late final List<({String id, String url})> _savedImages = contentImages(widget.initial ?? const {});
  final Set<String> _removedImages = {};
  final List<UploadFile> _newImages = [];

  List<String> _categories = [];
  List<String> _knownTags = [];
  String? _error;

  bool get _event => widget.type == 'events';
  bool get _article => widget.type == 'articles';
  bool get _editing => widget.initial != null;
  String get _noun => contentTypes[widget.type]!.toLowerCase().replaceAll(RegExp(r's$'), '');

  static TimeOfDay? _parseTime(dynamic v) {
    final m = RegExp(r'^(\d{2}):(\d{2})$').firstMatch('${v ?? ''}');
    return m == null ? null : TimeOfDay(hour: int.parse(m.group(1)!), minute: int.parse(m.group(2)!));
  }

  static String _hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    _loadTaxonomy();
  }

  Future<void> _loadTaxonomy() async {
    try {
      final r = await Future.wait([
        widget.api.get('/content/admin/taxonomy/category'),
        widget.api.get('/content/admin/taxonomy/tag'),
      ]);
      if (!mounted) return;
      setState(() {
        _categories = asMaps(r[0].data).map((e) => '${e['name']}').toList();
        _knownTags = asMaps(r[1].data).map((e) => '${e['name']}').toList();
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load categories and tags: ${errorText(e)}');
    }
  }

  Future<void> _addCategory() async {
    final name = await _askName('New category', 'Category name', 80);
    if (name == null) return;
    try {
      final r = await widget.api.post('/content/admin/taxonomy', body: {'kind': 'category', 'name': name});
      final saved = _nameOf(r.data);
      if (!mounted) return;
      setState(() {
        if (!_categories.contains(saved)) _categories = [..._categories, saved]..sort();
        _category = saved;
      });
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _createTag(String name) async {
    try {
      final r = await widget.api.post('/content/admin/taxonomy', body: {'kind': 'tag', 'name': name});
      final saved = _nameOf(r.data);
      if (!mounted) return;
      setState(() {
        if (!_knownTags.contains(saved)) _knownTags = [..._knownTags, saved]..sort();
        _addTag(saved);
      });
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  void _addTag(String t) {
    if (_tags.any((x) => x.toLowerCase() == t.toLowerCase())) return;
    if (_tags.length >= 15) {
      showSnack(context, 'Use at most 15 tags.');
      return;
    }
    _tags.add(t);
  }

  Future<String?> _askName(String title, String label, int max) async {
    final c = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true, maxLength: max, decoration: InputDecoration(labelText: label)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Add')),
        ],
      ),
    );
    c.dispose();
    return v == null || v.isEmpty ? null : v;
  }

  @override
  void dispose() {
    for (final c in [_title, _summary, _body, _venue, _limit]) {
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

  Future<void> _pickCover() async {
    final f = await pickImage(context);
    if (f != null && mounted) {
      setState(() {
        _newCover = f;
        _removeCover = false;
      });
    }
  }

  /// Validates and closes with [status]. Publishing and archiving ask first.
  Future<void> _submit(String status) async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    if (_audience.isEmpty) return setState(() => _error = 'Choose at least one audience');
    if (_event && _date == null) return setState(() => _error = 'Choose the event date');
    if (_event && _deadline != null && _deadline!.isAfter(_date!)) return setState(() => _error = 'The deadline must be on or before the event date');
    if (_event && _start != null && _end != null && _hhmm(_end!).compareTo(_hhmm(_start!)) <= 0) {
      return setState(() => _error = 'The end time must be after the start time');
    }
    if (_event && _end != null && _start == null) return setState(() => _error = 'Choose a start time first');

    if (status != _status && (status == 'Published' || status == 'Archived')) {
      final publish = status == 'Published';
      final ok = await confirmDialog(
        context,
        title: publish ? 'Publish this $_noun?' : 'Archive this $_noun?',
        message: publish
            ? 'It becomes visible to: ${_audience.join(', ')}.'
            : 'It is hidden from readers but kept for administrators. You can restore it later.',
        confirm: publish ? 'Publish' : 'Archive',
      );
      if (!ok || !mounted) return;
    }

    final body = <String, dynamic>{
      'title': _title.text.trim(),
      _event ? 'description' : 'content': _body.text.trim(),
      'status': status,
      'targetAudience': _audience.toList(),
      'category': _category,
      'tags': _tags,
    };
    if (_article) body['summary'] = _summary.text.trim();
    // Sent only when chosen: an empty field keeps the date the server stamped on publishing.
    if (!_event && _published != null) {
      body['publicationDate'] = DateTime(_published!.year, _published!.month, _published!.day, 8).toUtc().toIso8601String();
    }
    if (_event) {
      body['venue'] = _venue.text.trim();
      body['date'] = DateTime(_date!.year, _date!.month, _date!.day, 12).toUtc().toIso8601String();
      if (_start != null) body['time'] = _hhmm(_start!);
      body['endTime'] = _end == null ? null : _hhmm(_end!);
      body['registrationDeadline'] = _deadline == null ? null : DateTime(_deadline!.year, _deadline!.month, _deadline!.day, 23, 59).toUtc().toIso8601String();
      body['participantLimit'] = int.tryParse(_limit.text.trim());
      body['registrationStatus'] = _regOpen ? 'Open' : 'Closed';
    }
    if (!mounted) return;
    Navigator.pop(
      context,
      ContentEditorResult(
        body: body,
        newCover: _newCover,
        removeCover: _removeCover,
        newImages: List.of(_newImages),
        removedImageIds: _removedImages.toList(),
      ),
    );
  }

  int get _imageCount => _savedImages.length - _removedImages.length + _newImages.length;

  Future<void> _addImages() async {
    final r = await pickImages(room: maxContentImages - _imageCount);
    if (!mounted) return;
    setState(() => _newImages.addAll(r.files));
    if (r.messages.isNotEmpty) showSnack(context, r.messages.join('\n'));
  }

  /// One gallery tile: 4:3 preview with a remove (or undo) button.
  Widget _imageTile({required Widget image, required VoidCallback onToggle, bool removed = false, VoidCallback? onOpen, String? label}) {
    return SizedBox(
      width: 150,
      height: 112,
      child: Stack(fit: StackFit.expand, children: [
        Material(
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(onTap: onOpen, child: Opacity(opacity: removed ? 0.35 : 1, child: image)),
        ),
        if (label != null)
          Positioned(
            left: 4,
            bottom: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
              child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 11)),
            ),
          ),
        Positioned(
          top: 4,
          right: 4,
          child: IconButton.filledTonal(
            visualDensity: VisualDensity.compact,
            tooltip: removed ? 'Keep this image' : 'Remove this image',
            icon: Icon(removed ? Icons.undo : Icons.close, size: 18),
            onPressed: onToggle,
          ),
        ),
      ]),
    );
  }

  Widget _galleryField() {
    final kept = _savedImages.where((e) => !_removedImages.contains(e.id)).map((e) => e.url).toList();
    return _section(
      'Gallery images (optional)',
      help: 'Shown in the details, separate from the cover. JPG, PNG or WebP, up to 5 MB each, at most $maxContentImages images.',
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in _savedImages)
            _imageTile(
              image: Image.network(s.url, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image_outlined))),
              removed: _removedImages.contains(s.id),
              onOpen: kept.contains(s.url) ? () => showImagePreview(context, kept, index: kept.indexOf(s.url)) : null,
              onToggle: () => setState(() => _removedImages.contains(s.id) ? _removedImages.remove(s.id) : _removedImages.add(s.id)),
            ),
          for (final f in _newImages)
            _imageTile(
              image: Image.memory(f.bytes, fit: BoxFit.cover, semanticLabel: f.filename),
              label: 'New',
              onToggle: () => setState(() => _newImages.remove(f)),
            ),
        ]),
        if (_removedImages.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${_removedImages.length} image(s) will be removed when you save.', style: Theme.of(context).textTheme.bodySmall),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _imageCount >= maxContentImages ? null : _addImages,
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: const Text('Add images'),
        ),
      ]),
    );
  }

  Widget _section(String label, Widget child, {String? help}) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (help != null) Text(help, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          child,
        ]),
      );

  Widget _coverField() {
    final showExisting = _newCover == null && !_removeCover && _existingCover != null;
    final has = _newCover != null || showExisting;
    final preview = _newCover != null
        ? Image.memory(_newCover!.bytes, height: 180, width: double.infinity, fit: BoxFit.cover, semanticLabel: 'Selected cover image')
        : showExisting
            ? Image.network(_existingCover, height: 180, width: double.infinity, fit: BoxFit.cover, semanticLabel: 'Current cover image',
                errorBuilder: (_, __, ___) => const SizedBox(height: 180, child: Center(child: Text('Image unavailable'))))
            : null;
    final scheme = Theme.of(context).colorScheme;
    return _section(
      'Cover image (optional)',
      help: 'JPG, JPEG, PNG or WebP, up to 5 MB.',
      Container(
        decoration: BoxDecoration(border: Border.all(color: scheme.outlineVariant), borderRadius: BorderRadius.circular(8)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          preview ??
              InkWell(
                onTap: _pickCover,
                child: SizedBox(
                  height: 120,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.add_photo_alternate_outlined, size: 36, color: scheme.primary),
                    const SizedBox(height: 4),
                    const Text('Choose an image'),
                  ]),
                ),
              ),
          if (has)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                if (_newCover != null) Text(_newCover!.filename, overflow: TextOverflow.ellipsis),
                OutlinedButton.icon(onPressed: _pickCover, icon: const Icon(Icons.swap_horiz), label: const Text('Replace')),
                TextButton.icon(
                  onPressed: () => setState(() {
                    _newCover = null;
                    _removeCover = _existingCover != null;
                  }),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Remove'),
                ),
              ]),
            ),
          if (_removeCover)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                const Expanded(child: Text('The current image will be removed when you save.')),
                TextButton(onPressed: () => setState(() => _removeCover = false), child: const Text('Undo')),
              ]),
            ),
        ]),
      ),
    );
  }

  Widget _categoryField() {
    final options = {..._categories, if (_category != null && _category!.isNotEmpty) _category!}.toList()..sort();
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: DropdownButtonFormField<String?>(
          key: ValueKey('category-$_category-${options.length}'),
          initialValue: _category,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Category'),
          items: [
            const DropdownMenuItem<String?>(value: null, child: Text('No category')),
            for (final c in options) DropdownMenuItem<String?>(value: c, child: Text(c)),
          ],
          onChanged: (v) => setState(() => _category = v),
        ),
      ),
      if (widget.isAdmin) ...[
        const SizedBox(width: 8),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: IconButton.outlined(tooltip: 'Add category', onPressed: _addCategory, icon: const Icon(Icons.add)),
        ),
      ],
    ]);
  }

  Widget _audienceField() {
    final options = contentAudiences.where((a) => a != 'Admin' || widget.isAdmin || _audience.contains('Admin'));
    return _section(
      'Audience',
      help: 'Who can read this once it is published. Choose one or more.',
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final a in options)
            Tooltip(
              message: contentAudienceDescriptions[a] ?? a,
              child: FilterChip(
                label: Text(a),
                selected: _audience.contains(a),
                onSelected: a == 'Admin' && !widget.isAdmin ? null : (v) => setState(() => v ? _audience.add(a) : _audience.remove(a)),
              ),
            ),
        ]),
        const SizedBox(height: 6),
        for (final a in contentAudiences.where(_audience.contains))
          Text('• $a: ${contentAudienceDescriptions[a]}', style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }

  Widget _timeTile(String label, TimeOfDay? value, ValueChanged<TimeOfDay?> set) => Expanded(
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.schedule),
          title: Text(value == null ? label : '$label: ${_hhmm(value)}'),
          trailing: value == null ? null : IconButton(tooltip: 'Clear $label', icon: const Icon(Icons.clear), onPressed: () => set(null)),
          onTap: () async {
            final t = await showTimePicker(context: context, initialTime: value ?? const TimeOfDay(hour: 9, minute: 0));
            if (t != null) set(t);
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final published = _status == 'Published';
    return AlertDialog(
      title: Row(children: [
        Expanded(child: Text('${_editing ? 'Edit' : 'New'} $_noun')),
        if (_editing) StatusBadge(_status),
      ]),
      content: SizedBox(
        width: 760,
        height: size.height * 0.72,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_error != null) ErrorBanner(_error!),
              TextFormField(
                controller: _title,
                maxLength: 200,
                decoration: InputDecoration(labelText: _event ? 'Event title' : 'Title'),
                validator: (v) => Validators.required(v, 'Title'),
              ),
              if (_article)
                TextFormField(
                  controller: _summary,
                  maxLength: 500,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: 'Short description', helperText: 'Shown on article cards.', alignLabelWithHint: true),
                ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _body,
                keyboardType: TextInputType.multiline,
                minLines: _article ? 14 : 8,
                maxLines: _article ? 30 : 18,
                maxLength: _article ? 50000 : 20000,
                decoration: InputDecoration(
                  labelText: _event ? 'Description' : (_article ? 'Full article content' : 'Content'),
                  helperText: 'Leave a blank line between paragraphs.',
                  alignLabelWithHint: true,
                  border: const OutlineInputBorder(),
                ),
                validator: (v) => Validators.required(v, _event ? 'Description' : 'Content'),
              ),
              _coverField(),
              _galleryField(),
              _section('Category and tags', Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _categoryField(),
                const SizedBox(height: 12),
                ContentTagSelector(
                  selected: _tags,
                  available: _knownTags,
                  onAdd: (t) => setState(() => _addTag(t)),
                  onRemove: (t) => setState(() => _tags.remove(t)),
                  onCreate: _createTag,
                ),
              ])),
              if (_event)
                _section('Schedule and venue', Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextFormField(controller: _venue, maxLength: 300, decoration: const InputDecoration(labelText: 'Venue'), validator: (v) => Validators.required(v, 'Venue')),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event),
                    title: Text(_date == null ? 'Event date (required)' : 'Event date: ${formatDate(_date)}'),
                    onTap: () async {
                      final d = await _pickDate(_date);
                      if (d != null) setState(() => _date = d);
                    },
                  ),
                  Row(children: [
                    _timeTile('Start time', _start, (t) => setState(() => _start = t)),
                    const SizedBox(width: 8),
                    _timeTile('End time', _end, (t) => setState(() => _end = t)),
                  ]),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.timer_outlined),
                    title: Text(_deadline == null ? 'Registration deadline (optional)' : 'Register by ${formatDate(_deadline)}'),
                    trailing: _deadline == null
                        ? null
                        : IconButton(tooltip: 'Clear deadline', icon: const Icon(Icons.clear), onPressed: () => setState(() => _deadline = null)),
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
                ])),
              if (!_event)
                _section(
                  'Publication date',
                  help: 'Shown on the item. A future date keeps a published item hidden until that day. Leave empty to use the day it is published.',
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event_available_outlined),
                    title: Text(_published == null ? 'Set automatically on publishing' : formatDate(_published)),
                    trailing: _published == null
                        ? null
                        : IconButton(tooltip: 'Clear publication date', icon: const Icon(Icons.clear), onPressed: () => setState(() => _published = null)),
                    onTap: () async {
                      final d = await _pickDate(_published);
                      if (d != null) setState(() => _published = d);
                    },
                  ),
                ),
              _audienceField(),
              _section(
                'Status',
                Text(switch (_status) {
                  'Published' => 'Published: visible to the selected audience.',
                  'Archived' => 'Archived: hidden from readers, kept for administrators.',
                  _ => 'Draft: visible only to content managers.',
                }),
              ),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        if (_editing && _status != 'Archived')
          TextButton.icon(onPressed: () => _submit('Archived'), icon: const Icon(Icons.archive_outlined), label: const Text('Archive')),
        OutlinedButton(onPressed: () => _submit('Draft'), child: Text(published ? 'Unpublish to draft' : 'Save draft')),
        FilledButton.icon(
          onPressed: () => _submit('Published'),
          icon: const Icon(Icons.publish),
          label: Text(published ? 'Save changes' : 'Publish'),
        ),
      ],
    );
  }
}

/// Searchable multi-select for tags. Selected tags show as removable chips;
/// typing a name that does not exist offers to create it.
class ContentTagSelector extends StatefulWidget {
  const ContentTagSelector({
    super.key,
    required this.selected,
    required this.available,
    required this.onAdd,
    required this.onRemove,
    this.onCreate,
  });
  final List<String> selected;
  final List<String> available;
  final ValueChanged<String> onAdd;
  final ValueChanged<String> onRemove;

  /// Creates a new tag; null hides the option.
  final Future<void> Function(String name)? onCreate;

  @override
  State<ContentTagSelector> createState() => _ContentTagSelectorState();
}

class _ContentTagSelectorState extends State<ContentTagSelector> {
  static const _createPrefix = '\u0000create:';
  TextEditingController? _field;

  Iterable<String> _options(TextEditingValue v) {
    final q = v.text.trim().toLowerCase();
    final chosen = widget.selected.map((e) => e.toLowerCase()).toSet();
    final matches = widget.available.where((t) => !chosen.contains(t.toLowerCase()) && (q.isEmpty || t.toLowerCase().contains(q))).take(20).toList();
    final exact = widget.available.any((t) => t.toLowerCase() == q) || chosen.contains(q);
    if (q.isNotEmpty && !exact && widget.onCreate != null && q.length <= 40) matches.add('$_createPrefix${v.text.trim()}');
    return matches;
  }

  Future<void> _choose(String v) async {
    _field?.clear();
    if (v.startsWith(_createPrefix)) {
      await widget.onCreate!(v.substring(_createPrefix.length));
    } else {
      widget.onAdd(v);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Autocomplete<String>(
        optionsBuilder: _options,
        displayStringForOption: (o) => o.startsWith(_createPrefix) ? o.substring(_createPrefix.length) : o,
        onSelected: _choose,
        optionsViewBuilder: (context, onSelected, options) => Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240, maxWidth: 420),
              child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
                for (final o in options)
                  ListTile(
                    dense: true,
                    leading: Icon(o.startsWith(_createPrefix) ? Icons.add : Icons.sell_outlined, size: 18),
                    title: Text(o.startsWith(_createPrefix) ? 'Create tag "${o.substring(_createPrefix.length)}"' : o),
                    onTap: () => onSelected(o),
                  ),
              ]),
            ),
          ),
        ),
        fieldViewBuilder: (context, controller, focus, onSubmit) {
          _field = controller;
          return TextField(
            controller: controller,
            focusNode: focus,
            maxLength: 40,
            decoration: const InputDecoration(
              labelText: 'Tags',
              hintText: 'Search tags, or type a new one',
              prefixIcon: Icon(Icons.search),
              counterText: '',
            ),
            onSubmitted: (_) => onSubmit(),
          );
        },
      ),
      const SizedBox(height: 8),
      if (widget.selected.isEmpty)
        Text('No tags selected.', style: Theme.of(context).textTheme.bodySmall)
      else
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final t in widget.selected)
            InputChip(label: Text(t), onDeleted: () => widget.onRemove(t), deleteButtonTooltipMessage: 'Remove $t'),
        ]),
    ]);
  }
}
