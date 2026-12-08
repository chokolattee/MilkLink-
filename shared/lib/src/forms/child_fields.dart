import 'package:flutter/material.dart';

import 'contract.dart';
import 'form_fields.dart';
import 'strings.dart';

/// Editable child record shared by both application forms.
class ChildInput {
  final name = TextEditingController();
  DateTime? dateOfBirth;
  String? sex;
  final weight = TextEditingController();
  final gestation = TextEditingController();

  Map<String, dynamic> toJson() => {
        'name': name.text.trim(),
        'dateOfBirth': dateOnly(dateOfBirth!),
        'sex': sex,
        'birthWeightKg': double.parse(weight.text.trim()),
        'gestationWeeks': int.parse(gestation.text.trim()),
      };

  void dispose() {
    name.dispose();
    weight.dispose();
    gestation.dispose();
  }
}

class ChildFields extends StatelessWidget {
  const ChildFields({super.key, required this.child, required this.lang, required this.onChanged, this.gestationLabelKey = 'gestation'});
  final ChildInput child;
  final Lang lang;
  final VoidCallback onChanged;
  final String gestationLabelKey;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LField(controller: child.name, label: S.t('childName', lang), lang: lang),
      FormTwoColumn(
        left: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DateField(
            label: S.t('dateOfBirth', lang),
            value: child.dateOfBirth,
            lang: lang,
            firstDate: DateTime(now.year - 6),
            onChanged: (d) {
              child.dateOfBirth = d;
              onChanged();
            },
          ),
        ),
        right: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FormField<String>(
            key: ValueKey('sex-${child.hashCode}'),
            initialValue: child.sex,
            validator: (_) => child.sex == null ? S.t('required', lang) : null,
            builder: (field) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FieldLabel('${S.t('sex', lang)} *'),
              Wrap(spacing: 8, children: [
                for (final s in ['Male', 'Female'])
                  ChoiceChip(
                    label: Text(S.t(s.toLowerCase(), lang)),
                    selected: child.sex == s,
                    onSelected: (_) {
                      child.sex = s;
                      field.didChange(s);
                      onChanged();
                    },
                  ),
              ]),
              if (field.hasError) Text(field.errorText!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12)),
            ]),
          ),
        ),
      ),
      FormTwoColumn(
        left: LField(
          controller: child.weight,
          label: S.t('birthWeight', lang),
          lang: lang,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) => numberValidator(v, lang, 0.2, 8),
        ),
        right: LField(
          controller: child.gestation,
          label: S.t(gestationLabelKey, lang),
          lang: lang,
          keyboardType: TextInputType.number,
          validator: (v) => numberValidator(v, lang, 20, 45, integer: true),
        ),
      ),
    ]);
  }
}
