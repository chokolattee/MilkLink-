import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

import '../../components/mobile_records.dart';

/// Hospital pickup address picker for the Android app.
///
/// Shows the donor's registered and saved addresses (`/donors/me/addresses`) as
/// tappable cards, default first and pre-selected. "Add Another Address" opens a
/// full-screen form; the address can be saved to the profile's address book or
/// used for this request only. Saved addresses can be edited, removed or made
/// the default. The registered profile address is never overwritten here.
/// Opens the add form by itself when the donor has no address.
///
/// [onChanged] receives the selected entry: `_id` is 'profile' or a saved id
/// (send it as `addressId`), or null for a one-off address.
class PickupAddressPickerMobile extends StatefulWidget {
  const PickupAddressPickerMobile({super.key, required this.api, required this.onChanged});
  final ApiClient api;
  final ValueChanged<Map<String, dynamic>?> onChanged;

  @override
  State<PickupAddressPickerMobile> createState() => _PickupAddressPickerMobileState();
}

class _PickupAddressPickerMobileState extends State<PickupAddressPickerMobile> {
  List<Map<String, dynamic>> _items = const [];
  Map<String, dynamic>? _oneOff;
  String? _selected; // entry id, or '_oneOff'
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(select: null);
  }

  Map<String, dynamic>? get _current =>
      _selected == '_oneOff' ? _oneOff : _items.where((a) => a['_id'] == _selected).firstOrNull;

  void _emit() => widget.onChanged(_current);

  Future<void> _load({required String? select}) async {
    try {
      final r = await widget.api.get('/donors/me/addresses');
      if (!mounted) return;
      final items = asMaps(r.data);
      setState(() {
        _items = items;
        _error = null;
        _loading = false;
        final keep = select ?? _selected;
        _selected = keep == '_oneOff' || items.any((a) => a['_id'] == keep)
            ? keep
            : items.where((a) => a['isDefault'] == true).firstOrNull?['_id'] as String? ?? items.firstOrNull?['_id'] as String?;
      });
      _emit();
      if (items.isEmpty && _oneOff == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _edit();
        });
      }
    } catch (e) {
      // Offline: the donor can still type an address for this request (the request is queued).
      if (mounted) {
        setState(() {
          _error = 'Saved addresses need a connection. You can still add an address for this request.';
          _loading = false;
        });
      }
    }
  }

  Future<void> _edit([Map<String, dynamic>? existing]) async {
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => _AddressFormPage(initial: existing, allowOneOff: existing == null)),
    );
    if (result == null || !mounted) return;
    final save = result.remove('_save') == true;
    if (!save) {
      setState(() {
        _oneOff = {...result, '_id': null, 'label': 'This request only', 'line': pickupAddressLine(result)};
        _selected = '_oneOff';
      });
      _emit();
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (existing == null) {
        final r = await widget.api.post('/donors/me/addresses', body: result);
        await _load(select: mapOf(mapOf(r.data)['address'])['_id'] as String?);
        messenger.showSnackBar(const SnackBar(content: Text('Address saved to your profile.')));
      } else {
        await widget.api.patch('/donors/me/addresses/${existing['_id']}', body: result);
        await _load(select: existing['_id'] as String?);
        messenger.showSnackBar(const SnackBar(content: Text('Address updated.')));
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _makeDefault(Map<String, dynamic> a) async {
    try {
      await widget.api.post('/donors/me/addresses/${a['_id']}/default');
      await _load(select: a['_id'] as String?);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _remove(Map<String, dynamic> a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove this address?'),
        content: Text(pickupAddressLine(a)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.api.delete('/donors/me/addresses/${a['_id']}');
      await _load(select: _selected == a['_id'] ? null : _selected);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Pickup address', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      if (_error != null) ...[Text(_error!, style: const TextStyle(color: MilkLinkColors.error)), const SizedBox(height: 8)],
      for (final a in [..._items, if (_oneOff != null) _oneOff!])
        _card(context, a, a['_id'] == null ? _selected == '_oneOff' : _selected == a['_id']),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: const Text('Add Another Address'),
      ),
    ]);
  }

  Widget _card(BuildContext context, Map<String, dynamic> a, bool selected) {
    final theme = Theme.of(context);
    final saved = a['_id'] != null && a['isProfile'] != true;
    final label = '${a['label'] ?? ''}';
    final landmark = '${a['landmark'] ?? ''}';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: selected ? MilkLinkColors.paleBlue : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? MilkLinkColors.primary : Colors.black12, width: selected ? 2 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          setState(() => _selected = a['_id'] as String? ?? '_oneOff');
          _emit();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: MilkLinkColors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${a['contactPerson'] ?? ''} | ${a['contactNumber'] ?? ''}', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text('${a['line'] ?? pickupAddressLine(a)}'),
                if (landmark.isNotEmpty) Text('Landmark: $landmark', style: theme.textTheme.bodySmall),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  if (a['isDefault'] == true) _tag('Default', filled: true),
                  if (label.isNotEmpty) _tag(label),
                ]),
              ]),
            ),
            if (a['_id'] != null && (saved || a['isDefault'] != true))
              PopupMenuButton<String>(
                tooltip: 'Address options',
                onSelected: (v) => switch (v) { 'edit' => _edit(a), 'default' => _makeDefault(a), _ => _remove(a) },
                itemBuilder: (_) => [
                  if (saved) const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  if (a['isDefault'] != true) const PopupMenuItem(value: 'default', child: Text('Set as default')),
                  if (saved) const PopupMenuItem(value: 'remove', child: Text('Remove')),
                ],
              ),
          ]),
        ),
      ),
    );
  }

  Widget _tag(String text, {bool filled = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: filled ? MilkLinkColors.primary : Colors.transparent,
          border: Border.all(color: MilkLinkColors.primary),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: filled ? Colors.white : MilkLinkColors.primary)),
      );
}

/// Full-screen add/edit form. Pops the fields plus `_save` and `makeDefault`.
class _AddressFormPage extends StatefulWidget {
  const _AddressFormPage({this.initial, required this.allowOneOff});
  final Map<String, dynamic>? initial;
  final bool allowOneOff;

  @override
  State<_AddressFormPage> createState() => _AddressFormPageState();
}

class _AddressFormPageState extends State<_AddressFormPage> {
  late final Map<String, TextEditingController> _c = {
    for (final k in ['contactPerson', 'contactNumber', 'houseNumber', 'street', 'barangay', 'city', 'landmark', 'label'])
      k: TextEditingController(text: '${widget.initial?[k] ?? (k == 'city' ? 'Pasig City' : '')}'),
  };
  List<String> _barangays = const [];
  bool _save = true;
  bool _default = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    PasigBarangays.load().then((b) {
      if (mounted) setState(() => _barangays = b.districts.values.expand((x) => x).toList()..sort());
    }).catchError((Object _) {});
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final body = {for (final e in _c.entries) e.key: e.value.text.trim()};
    final err = pickupAddressError(body);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    Navigator.pop(context, {...body, '_save': _save, 'makeDefault': _save && _default});
  }

  Widget _field(String key, String label, {TextInputType? type, int max = 200}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(controller: _c[key], keyboardType: type, maxLength: max, decoration: InputDecoration(labelText: label, counterText: '')),
      );

  @override
  Widget build(BuildContext context) {
    final pasig = _c['city']!.text.toLowerCase().contains('pasig');
    final label = _c['label']!.text;
    return Scaffold(
      appBar: AppBar(title: Text(widget.initial == null ? 'Add pickup address' : 'Edit pickup address')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (_error != null) ...[Text(_error!, style: const TextStyle(color: MilkLinkColors.error)), const SizedBox(height: 8)],
          _field('contactPerson', 'Contact person *', max: 150),
          _field('contactNumber', 'Contact number *', type: TextInputType.phone, max: 20),
          _field('houseNumber', 'House / building no.', max: 100),
          _field('street', 'Street *'),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: pasig && _barangays.isNotEmpty
                ? Autocomplete<String>(
                    initialValue: TextEditingValue(text: _c['barangay']!.text),
                    optionsBuilder: (v) => _barangays.where((b) => b.toLowerCase().contains(v.text.toLowerCase())),
                    onSelected: (v) => _c['barangay']!.text = v,
                    fieldViewBuilder: (context, ctrl, focus, _) => TextField(
                      controller: ctrl,
                      focusNode: focus,
                      onChanged: (v) => _c['barangay']!.text = v,
                      decoration: const InputDecoration(labelText: 'Barangay *'),
                    ),
                  )
                : TextField(controller: _c['barangay'], decoration: const InputDecoration(labelText: 'Barangay *')),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextField(controller: _c['city'], onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'City *')),
          ),
          _field('landmark', 'Landmarks (optional)'),
          const Text('Label'),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            for (final l in pickupAddressLabels)
              ChoiceChip(label: Text(l), selected: label == l, onSelected: (on) => setState(() => _c['label']!.text = on ? l : '')),
          ]),
          const SizedBox(height: 8),
          if (widget.allowOneOff)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _save,
              onChanged: (v) => setState(() => _save = v ?? true),
              title: const Text('Save to my profile for future pickups'),
              subtitle: const Text('Your registered address stays as it is.'),
            ),
          if (_save)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _default,
              onChanged: (v) => setState(() => _default = v ?? false),
              title: const Text('Set as my default pickup address'),
            ),
          const SizedBox(height: 12),
          FilledButton(style: wideButton, onPressed: _submit, child: Text(_save ? 'Save address' : 'Use this address')),
        ]),
      ),
    );
  }
}
