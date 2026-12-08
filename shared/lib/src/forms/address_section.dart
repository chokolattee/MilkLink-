import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'contract.dart';
import 'form_fields.dart';
import 'strings.dart';

/// Pasig City barangays grouped by district, loaded from the shared contract
/// (`shared/contracts/pasig-barangays.json`, also used by the backend validator).
class PasigBarangays {
  PasigBarangays._(this.districts);
  final Map<String, List<String>> districts;

  static PasigBarangays? _cache;
  static Future<PasigBarangays> load() async {
    if (_cache != null) return _cache!;
    final raw = await rootBundle.loadString('packages/milklink_shared/contracts/pasig-barangays.json');
    final json = jsonDecode(raw) as Map<String, dynamic>;
    final d = (json['districts'] as Map<String, dynamic>).map((k, v) => MapEntry(k, List<String>.from(v as List)));
    return _cache = PasigBarangays._(d);
  }
}

/// Address state shared by the donor and recipient forms.
/// Kept in the form's State so values survive moving between wizard pages.
class AddressInput {
  bool? inPasig;
  String? district;
  String? barangay; // Pasig dropdown value
  final houseNumber = TextEditingController();
  final street = TextEditingController();
  final city = TextEditingController(); // non-Pasig only
  final barangayText = TextEditingController(); // non-Pasig only
  final province = TextEditingController(); // recipient, non-Pasig, optional

  void dispose() {
    for (final c in [houseNumber, street, city, barangayText, province]) {
      c.dispose();
    }
  }

  /// Backend keys stay the same as before; houseNumber and district are added.
  Map<String, dynamic> toJson() => {
        'houseNumber': houseNumber.text.trim(),
        'street': street.text.trim(),
        if (inPasig == true) ...{
          'district': district ?? '',
          'barangay': barangay ?? '',
        } else ...{
          'barangay': barangayText.text.trim(),
          'city': city.text.trim(),
        },
      };
}

/// Standard address block: "Are you residing in Pasig City?" then the matching fields.
class AddressSection extends StatefulWidget {
  const AddressSection({super.key, required this.address, required this.lang, required this.onChanged, this.showProvince = false});
  final AddressInput address;
  final Lang lang;
  final VoidCallback onChanged;
  final bool showProvince;

  @override
  State<AddressSection> createState() => _AddressSectionState();
}

class _AddressSectionState extends State<AddressSection> {
  PasigBarangays? _data;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    PasigBarangays.load().then((d) {
      if (mounted) setState(() => _data = d);
    }).catchError((Object e) {
      if (mounted) setState(() => _loadError = e.toString());
    });
  }

  AddressInput get a => widget.address;
  Lang get lang => widget.lang;
  String? _req(Object? v) => (v == null || (v is String && v.trim().isEmpty)) ? S.t('required', lang) : null;

  void _setInPasig(bool v, FormFieldState<bool> field) {
    setState(() => a.inPasig = v);
    field.didChange(v);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final err = Theme.of(context).colorScheme.error;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FormSectionHeader(S.t('address', lang)),
      FormField<bool>(
        initialValue: a.inPasig,
        validator: (_) => a.inPasig == null ? S.t('required', lang) : null,
        builder: (field) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${S.t('residesInPasig', lang)} *', style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            ChoiceChip(label: Text(S.t('yes', lang)), selected: a.inPasig == true, onSelected: (_) => _setInPasig(true, field)),
            ChoiceChip(label: Text(S.t('no', lang)), selected: a.inPasig == false, onSelected: (_) => _setInPasig(false, field)),
          ]),
          if (field.hasError) Text(field.errorText!, style: TextStyle(color: err, fontSize: 12)),
          const SizedBox(height: 12),
        ]),
      ),
      if (a.inPasig != null) ...[
        FormTwoColumn(
          left: LField(controller: a.houseNumber, label: S.t('houseNumber', lang), lang: lang),
          right: LField(controller: a.street, label: S.t('street', lang), lang: lang),
        ),
      ],
      if (a.inPasig == true) ..._pasigFields(),
      if (a.inPasig == false) ...[
        FormTwoColumn(
          left: LField(controller: a.city, label: S.t('city', lang), lang: lang),
          right: LField(controller: a.barangayText, label: S.t('barangay', lang), lang: lang),
        ),
        if (widget.showProvince) LField(controller: a.province, label: S.t('province', lang), lang: lang, optional: true),
      ],
    ]);
  }

  List<Widget> _pasigFields() {
    if (_loadError != null) return [Text(_loadError!, style: TextStyle(color: Theme.of(context).colorScheme.error))];
    if (_data == null) return const [Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator())];
    final districts = _data!.districts;
    final barangays = a.district == null ? const <String>[] : districts[a.district] ?? const <String>[];
    // Drop a barangay that no longer belongs to the chosen district.
    if (a.barangay != null && !barangays.contains(a.barangay)) a.barangay = null;
    return [
      FormTwoColumn(
        left: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FieldLabel('${S.t('district', lang)} *'),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: a.district,
              decoration: const InputDecoration(errorMaxLines: 3),
              items: [for (final d in districts.keys) DropdownMenuItem(value: d, child: Text(d, overflow: TextOverflow.ellipsis))],
              validator: _req,
              onChanged: (d) {
                setState(() {
                  if (d != a.district) a.barangay = null;
                  a.district = d;
                });
                widget.onChanged();
              },
            ),
          ),
        ]),
        right: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FieldLabel('${S.t('barangay', lang)} *'),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DropdownButtonFormField<String>(
              // Key on district so the field resets its internal value when district changes.
              key: ValueKey('barangay-${a.district}'),
              isExpanded: true,
              initialValue: a.barangay,
              decoration: InputDecoration(
                helperText: a.district == null ? S.t('selectDistrictFirst', lang) : null,
                helperMaxLines: 2,
                errorMaxLines: 3,
              ),
              items: [for (final b in barangays) DropdownMenuItem(value: b, child: Text(b, overflow: TextOverflow.ellipsis))],
              validator: _req,
              onChanged: a.district == null
                  ? null
                  : (b) {
                      setState(() => a.barangay = b);
                      widget.onChanged();
                    },
            ),
          ),
        ]),
      ),
    ];
  }
}
