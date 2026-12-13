import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/records.dart';

/// Hospital pickup address picker for the donor website.
///
/// Lists the donor's registered address and saved addresses (`/donors/me/addresses`)
/// as selectable cards, default first and pre-selected. Donors can add another
/// address (saved to their address book, or used for this request only), edit
/// saved ones and set the default. The registered profile address is never
/// overwritten here. With no address at all, the add form opens by itself.
///
/// [onChanged] receives the selected entry: `_id` is 'profile' or a saved id
/// (send it as `addressId`), or null for a one-off address.
class PickupAddressPicker extends StatefulWidget {
  const PickupAddressPicker({super.key, required this.api, required this.onChanged});
  final ApiClient api;
  final ValueChanged<Map<String, dynamic>?> onChanged;

  @override
  State<PickupAddressPicker> createState() => _PickupAddressPickerState();
}

class _PickupAddressPickerState extends State<PickupAddressPicker> {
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

  Map<String, dynamic>? get _current {
    if (_selected == '_oneOff') return _oneOff;
    return _items.where((a) => a['_id'] == _selected).firstOrNull;
  }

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
        // No address yet: go straight to the add form.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _edit();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = errorText(e);
          _loading = false;
        });
      }
    }
  }

  /// Adds (no [existing]) or edits a saved address.
  Future<void> _edit([Map<String, dynamic>? existing]) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _AddressFormDialog(initial: existing, allowOneOff: existing == null),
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
    try {
      if (existing == null) {
        final r = await widget.api.post('/donors/me/addresses', body: result);
        final id = mapOf(mapOf(r.data)['address'])['_id'] as String?;
        await _load(select: id);
        if (mounted) showSnack(context, 'Address saved to your profile.');
      } else {
        await widget.api.patch('/donors/me/addresses/${existing['_id']}', body: result);
        await _load(select: existing['_id'] as String?);
        if (mounted) showSnack(context, 'Address updated.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _makeDefault(Map<String, dynamic> a) async {
    try {
      await widget.api.post('/donors/me/addresses/${a['_id']}/default');
      await _load(select: a['_id'] as String?);
      if (mounted) showSnack(context, 'Default address updated.');
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _remove(Map<String, dynamic> a) async {
    final ok = await confirmDialog(context, title: 'Remove this address?', message: pickupAddressLine(a), confirm: 'Remove');
    if (!ok) return;
    try {
      await widget.api.delete('/donors/me/addresses/${a['_id']}');
      await _load(select: _selected == a['_id'] ? null : _selected);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const Icon(Icons.location_on_outlined, color: MilkLinkColors.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text('Pickup address',
              style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
        ),
      ]),
      const SizedBox(height: 8),
      if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 8)],
      for (final a in [..._items, if (_oneOff != null) _oneOff!])
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _AddressCard(
            a: a,
            selected: a['_id'] == null ? _selected == '_oneOff' : _selected == a['_id'],
            onSelect: () {
              setState(() => _selected = a['_id'] as String? ?? '_oneOff');
              _emit();
            },
            onEdit: a['_id'] == null || a['isProfile'] == true ? null : () => _edit(a),
            onDefault: a['_id'] == null || a['isDefault'] == true ? null : () => _makeDefault(a),
            onRemove: a['_id'] == null || a['isProfile'] == true ? null : () => _remove(a),
          ),
        ),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: const Text('Add Another Address'),
      ),
    ]);
  }
}

/// One selectable address card with a radio-style indicator and actions.
class _AddressCard extends StatelessWidget {
  const _AddressCard({required this.a, required this.selected, required this.onSelect, this.onEdit, this.onDefault, this.onRemove});
  final Map<String, dynamic> a;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback? onEdit;
  final VoidCallback? onDefault;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = '${a['label'] ?? ''}';
    final landmark = '${a['landmark'] ?? ''}';
    Widget tag(String text, {bool filled = false}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: filled ? MilkLinkColors.primary : Colors.transparent,
            border: Border.all(color: MilkLinkColors.primary),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: filled ? Colors.white : MilkLinkColors.primary)),
        );
    return Material(
      color: selected ? MilkLinkColors.paleBlue.withValues(alpha: 0.6) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
        side: BorderSide(color: selected ? MilkLinkColors.primary : MilkLinkColors.cardBorder, width: selected ? 2 : 1),
      ),
      child: InkWell(
        onTap: onSelect,
        borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: MilkLinkColors.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('${a['contactPerson'] ?? ''}', style: theme.textTheme.titleSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                  Text('${a['contactNumber'] ?? ''}', style: theme.textTheme.bodySmall),
                ]),
                const SizedBox(height: 4),
                Text('${a['line'] ?? pickupAddressLine(a)}', style: theme.textTheme.bodyMedium),
                if (landmark.isNotEmpty) Text('Landmark: $landmark', style: theme.textTheme.bodySmall),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  if (a['isDefault'] == true) tag('Default', filled: true),
                  if (label.isNotEmpty) tag(label),
                ]),
              ]),
            ),
            if (onEdit != null || onDefault != null || onRemove != null)
              PopupMenuButton<String>(
                tooltip: 'Address options',
                onSelected: (v) => switch (v) { 'edit' => onEdit?.call(), 'default' => onDefault?.call(), _ => onRemove?.call() },
                itemBuilder: (_) => [
                  if (onEdit != null) const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  if (onDefault != null) const PopupMenuItem(value: 'default', child: Text('Set as default')),
                  if (onRemove != null) const PopupMenuItem(value: 'remove', child: Text('Remove')),
                ],
              ),
          ]),
        ),
      ),
    );
  }
}

/// Add or edit a pickup address. Returns the fields plus `_save` (store it in
/// the address book) and `makeDefault`.
class _AddressFormDialog extends StatefulWidget {
  const _AddressFormDialog({this.initial, required this.allowOneOff});
  final Map<String, dynamic>? initial;
  final bool allowOneOff;

  @override
  State<_AddressFormDialog> createState() => _AddressFormDialogState();
}

class _AddressFormDialogState extends State<_AddressFormDialog> {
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
    final label = _c['label']!.text;
    final pasig = _c['city']!.text.toLowerCase().contains('pasig');
    return AlertDialog(
      scrollable: true,
      title: Text(widget.initial == null ? 'Add pickup address' : 'Edit pickup address'),
      content: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 8)],
          Row(children: [
            Expanded(child: _field('contactPerson', 'Contact person *', max: 150)),
            const SizedBox(width: 12),
            Expanded(child: _field('contactNumber', 'Contact number *', type: TextInputType.phone, max: 20)),
          ]),
          Row(children: [
            SizedBox(width: 160, child: _field('houseNumber', 'House / building no.', max: 100)),
            const SizedBox(width: 12),
            Expanded(child: _field('street', 'Street *')),
          ]),
          Row(children: [
            Expanded(
              child: Padding(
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
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(controller: _c['city'], onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'City *')),
              ),
            ),
          ]),
          _field('landmark', 'Landmarks (optional), e.g. near the chapel, blue gate'),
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
              title: const Text('Save this address to my profile for future pickups'),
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
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: Text(_save ? 'Save address' : 'Use this address')),
      ],
    );
  }
}
