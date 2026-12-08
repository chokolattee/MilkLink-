import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../theme/milklink_colors.dart';
import '../ui/signature_pad.dart';
import '../ui/widgets.dart';
import 'contract.dart';
import 'strings.dart';

String _req(String label, Lang lang, {bool optional = false}) => optional ? label : '$label *';

/// Field label shown above the input so long bilingual labels wrap instead of
/// being cut off inside the input border on small screens.
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text, softWrap: true, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
      );
}

/// Section header with optional description.
class FormSectionHeader extends StatelessWidget {
  const FormSectionHeader(this.title, {super.key, this.description});
  final String title;
  final String? description;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        if (description != null) ...[const SizedBox(height: 4), Text(description!)],
        const SizedBox(height: 6),
        const Divider(height: 1),
      ]),
    );
  }
}

/// Two-column layout on desktop/tablet (>= 600px), single-column on mobile.
class FormTwoColumn extends StatelessWidget {
  const FormTwoColumn({super.key, required this.left, required this.right});
  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 600) {
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [left, right]);
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: left),
        const SizedBox(width: 16),
        Expanded(child: right),
      ]);
    });
  }
}

/// Renders one contract question and validates it like the backend does.
class QuestionField extends StatelessWidget {
  const QuestionField({super.key, required this.question, required this.answers, required this.lang, required this.onChanged, this.number});

  final Question question;
  final Map<String, dynamic> answers;
  final Lang lang;
  final VoidCallback onChanged;
  final int? number;

  bool get _otherSelected {
    final v = answers[question.id];
    if (question.otherOption == null) return false;
    return v == question.otherOption || (v is List && v.contains(question.otherOption));
  }

  String? _validate() {
    final q = question;
    final v = answers[q.id];
    final empty = v == null || (v is String && v.trim().isEmpty) || (v is List && v.isEmpty);
    if (empty) return q.required ? S.t('answerRequired', lang) : null;
    if (q.type == 'multiSelect' && q.exclusiveOption != null && (v as List).contains(q.exclusiveOption) && v.length > 1) {
      return S.t('noneExclusive', lang);
    }
    if (q.type == 'text' && (v as String).length > 1000) return S.t('outOfRange', lang);
    return null;
  }

  void _set(dynamic value) {
    answers[question.id] = value;
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final q = question;
    final prefix = number != null ? '$number. ' : '';
    final req = q.required ? ' *' : '';

    return FormField<void>(
      key: ValueKey('q-${q.id}'),
      validator: (_) => _validate(),
      builder: (field) {
        void change(dynamic v) {
          _set(v);
          field.didChange(null);
        }

        Widget input;
        switch (q.type) {
          case 'yesNo':
            input = Wrap(spacing: 8, children: [
              ChoiceChip(label: Text(S.t('yes', lang)), selected: answers[q.id] == true, onSelected: (_) => change(true)),
              ChoiceChip(label: Text(S.t('no', lang)), selected: answers[q.id] == false, onSelected: (_) => change(false)),
            ]);
            break;
          case 'select':
            input = Wrap(
              spacing: 8,
              runSpacing: 8,
              children: q.options
                  .map((o) => ChoiceChip(label: Text(o.label.of(lang)), selected: answers[q.id] == o.value, onSelected: (_) => change(o.value)))
                  .toList(),
            );
            break;
          case 'multiSelect':
            final selected = List<String>.from((answers[q.id] as List?) ?? const []);
            input = Column(
              children: q.options
                  .map((o) => CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: selected.contains(o.value),
                        title: Text(o.label.of(lang)),
                        onChanged: (on) {
                          var next = [...selected];
                          if (on == true) {
                            // "None of the above" replaces other choices and vice versa.
                            if (o.value == q.exclusiveOption) {
                              next = [o.value];
                            } else {
                              next.remove(q.exclusiveOption);
                              next.add(o.value);
                            }
                          } else {
                            next.remove(o.value);
                          }
                          change(next);
                        },
                      ))
                  .toList(),
            );
            break;
          default:
            input = TextFormField(
              initialValue: answers[q.id]?.toString(),
              maxLines: 3,
              maxLength: 1000,
              onChanged: (v) => change(v),
            );
        }

        return Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // English question first, Tagalog translation directly underneath.
            Text('$prefix${q.label.en}$req', style: const TextStyle(fontWeight: FontWeight.w600)),
            if (q.label.tl.isNotEmpty && q.label.tl != q.label.en)
              Text(q.label.tl, style: TextStyle(fontSize: 13, color: MilkLinkColors.text.withValues(alpha: 0.75), fontStyle: FontStyle.italic)),
            const SizedBox(height: 8),
            input,
            if (_otherSelected)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextFormField(
                  initialValue: answers['${q.id}Other']?.toString(),
                  decoration: InputDecoration(hintText: '${S.t('specify', lang)} *', hintMaxLines: 2, errorMaxLines: 3),
                  maxLength: 500,
                  onChanged: (v) => answers['${q.id}Other'] = v,
                  validator: (v) => (v == null || v.trim().isEmpty) ? S.t('specify', lang) : null,
                ),
              ),
            if (field.hasError)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(field.errorText!, style: const TextStyle(color: MilkLinkColors.error, fontSize: 12)),
              ),
          ]),
        );
      },
    );
  }
}

/// Renders every visible question of a section; hidden answers are removed.
class QuestionSectionForm extends StatelessWidget {
  const QuestionSectionForm({super.key, required this.section, required this.answers, required this.lang, required this.onChanged});
  final QSection section;
  final Map<String, dynamic> answers;
  final Lang lang;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final visible = section.questions.where((q) => q.isShown(answers)).toList();
    for (final q in section.questions.where((q) => !q.isShown(answers))) {
      answers.remove(q.id);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FormSectionHeader(section.title.of(lang), description: section.description?.of(lang)),
      for (var i = 0; i < visible.length; i++)
        QuestionField(question: visible[i], answers: answers, lang: lang, onChanged: onChanged, number: i + 1),
    ]);
  }
}

class DateField extends StatelessWidget {
  const DateField({super.key, required this.label, required this.value, required this.onChanged, required this.lang, this.firstDate, this.lastDate});
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  final Lang lang;
  final DateTime? firstDate;
  final DateTime? lastDate;

  @override
  Widget build(BuildContext context) {
    return FormField<DateTime>(
      key: ValueKey('date-$label-$value'),
      initialValue: value,
      validator: (v) => v == null ? S.t('required', lang) : null,
      builder: (field) => InkWell(
        onTap: () async {
          final now = DateTime.now();
          final picked = await showDatePicker(
            context: context,
            initialDate: value ?? lastDate ?? now,
            firstDate: firstDate ?? DateTime(now.year - 70),
            lastDate: lastDate ?? now,
          );
          if (picked != null) {
            onChanged(picked);
            field.didChange(picked);
          }
        },
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FieldLabel('$label *'),
          InputDecorator(
            decoration: InputDecoration(errorText: field.errorText, errorMaxLines: 3, suffixIcon: const Icon(Icons.calendar_today)),
            child: Text(value == null ? '' : dateOnly(value!)),
          ),
        ]),
      ),
    );
  }
}

String dateOnly(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Labelled text field with bilingual required marker.
class LField extends StatelessWidget {
  const LField({
    super.key,
    required this.controller,
    required this.label,
    required this.lang,
    this.optional = false,
    this.validator,
    this.keyboardType,
    this.hint,
  });
  final TextEditingController controller;
  final String label;
  final Lang lang;
  final bool optional;
  final FormFieldValidator<String>? validator;
  final TextInputType? keyboardType;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FieldLabel(_req(label, lang, optional: optional)),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          decoration: InputDecoration(hintText: hint, hintMaxLines: 3, errorMaxLines: 3),
          validator: validator ?? (optional ? null : (v) => (v == null || v.trim().isEmpty) ? S.t('required', lang) : null),
        ),
      ]),
    );
  }
}

String? phoneValidator(String? v, Lang lang) => Validators.phone(v) == null ? null : S.t('invalidPhone', lang);
String? emailValidator(String? v, Lang lang) => Validators.optionalEmail(v) == null ? null : S.t('invalidEmail', lang);

String? numberValidator(String? v, Lang lang, double min, double max, {bool integer = false}) {
  if (v == null || v.trim().isEmpty) return S.t('required', lang);
  final n = double.tryParse(v.trim());
  if (n == null || (integer && n != n.roundToDouble())) return S.t('invalidNumber', lang);
  if (n < min || n > max) return S.t('outOfRange', lang);
  return null;
}

/// A document chosen for upload.
class PickedDoc {
  PickedDoc(this.name, this.bytes, this.mimeType);
  final String name;
  final Uint8List bytes;
  final String mimeType;

  UploadFile toUpload(String field) => UploadFile(field: field, filename: name, bytes: bytes, mimeType: mimeType);
}

const _mimeByExt = {'pdf': 'application/pdf', 'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp'};
const _maxDocBytes = 10 * 1024 * 1024;

class DocumentPicker extends StatelessWidget {
  const DocumentPicker({super.key, required this.label, required this.files, required this.lang, required this.onChanged, this.maxFiles = 5});
  final String label;
  final List<PickedDoc> files;
  final Lang lang;
  final VoidCallback onChanged;
  final int maxFiles;

  Future<void> _pick(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    if (files.length >= maxFiles) {
      messenger.showSnackBar(SnackBar(content: Text(S.t('maxFiles', lang))));
      return;
    }
    // file_picker 13: static API, bytes are read on demand.
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: _mimeByExt.keys.toList(),
    );
    for (final f in result) {
      final mime = _mimeByExt[(f.extension ?? '').toLowerCase()];
      if (mime == null) {
        messenger.showSnackBar(SnackBar(content: Text(S.t('fileType', lang))));
        continue;
      }
      final size = f.lengthSync() ?? await f.length() ?? 0;
      if (size > _maxDocBytes) {
        messenger.showSnackBar(SnackBar(content: Text('${f.name}: ${S.t('fileTooLarge', lang)}')));
        continue;
      }
      if (files.length >= maxFiles) break;
      files.add(PickedDoc(f.name, await f.readAsBytes(), mime));
    }
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$label (${S.t('optional', lang)})', style: const TextStyle(fontWeight: FontWeight.w600)),
        Text(S.t('fileHint', lang), style: const TextStyle(fontSize: 12)),
        ...files.map((f) => ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(f.mimeType == 'application/pdf' ? Icons.picture_as_pdf : Icons.image),
              title: Text(f.name, overflow: TextOverflow.ellipsis),
              subtitle: Text('${(f.bytes.length / 1024).toStringAsFixed(0)} KB'),
              trailing: IconButton(
                icon: const Icon(Icons.close),
                onPressed: () {
                  files.remove(f);
                  onChanged();
                },
              ),
            )),
        TextButton.icon(onPressed: () => _pick(context), icon: const Icon(Icons.attach_file), label: Text(S.t('addFile', lang))),
      ]),
    );
  }
}

/// Consent statements, printed name and e-signature, shared by both forms.
class ConsentSection extends StatefulWidget {
  const ConsentSection({
    super.key,
    required this.contract,
    required this.lang,
    required this.accepted,
    required this.printedName,
    required this.onSignature,
    required this.signaturePng,
    this.description,
  });

  final ApplicationContract contract;
  final Lang lang;
  final Map<String, bool> accepted;
  final TextEditingController printedName;
  final ValueChanged<Uint8List?> onSignature;
  final Uint8List? signaturePng;
  final String? description;

  @override
  State<ConsentSection> createState() => _ConsentSectionState();
}

class _ConsentSectionState extends State<ConsentSection> {
  final _pad = SignatureController();

  @override
  void dispose() {
    _pad.dispose();
    super.dispose();
  }

  Future<void> _confirmSignature() async {
    final png = await _pad.toPng();
    widget.onSignature(png);
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.lang;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FormSectionHeader(widget.contract.consentTitle.of(lang), description: widget.description),
      ...widget.contract.consent.map((s) => FormField<bool>(
            key: ValueKey('consent-${s.id}'),
            validator: (_) => widget.accepted[s.id] == true ? null : S.t('consentRequired', lang),
            builder: (field) => Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: CheckboxListTile(
                controlAffinity: ListTileControlAffinity.leading,
                value: widget.accepted[s.id] == true,
                onChanged: (v) {
                  setState(() => widget.accepted[s.id] = v ?? false);
                  field.didChange(v);
                },
                title: Text('${s.text.en} *'),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (s.text.tl.isNotEmpty && s.text.tl != s.text.en)
                    Text(s.text.tl, style: const TextStyle(fontStyle: FontStyle.italic, fontSize: 13)),
                  if (field.hasError) Text(field.errorText!, style: const TextStyle(color: MilkLinkColors.error, fontSize: 12)),
                ]),
              ),
            ),
          )),
      const SizedBox(height: 8),
      LField(
        controller: widget.printedName,
        label: S.t('printedName', lang),
        hint: S.t('printedNameHint', lang),
        lang: lang,
        validator: (v) {
          final s = (v ?? '').trim();
          return s.length >= 3 && s.split(RegExp(r'\s+')).length >= 2 ? null : S.t('printedNameInvalid', lang);
        },
      ),
      FormField<void>(
        key: const ValueKey('signature'),
        validator: (_) => widget.signaturePng == null ? S.t('signatureRequired', lang) : null,
        builder: (field) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${S.t('signature', lang)} *', style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          if (widget.signaturePng == null) ...[
            Text(S.t('signHere', lang)),
            const SizedBox(height: 8),
            SignaturePad(controller: _pad),
            const SizedBox(height: 8),
            ListenableBuilder(
              listenable: _pad,
              builder: (_, __) => Wrap(spacing: 8, children: [
                OutlinedButton.icon(onPressed: _pad.clear, icon: const Icon(Icons.clear), label: Text(S.t('clear', lang))),
                ElevatedButton.icon(
                  onPressed: _pad.isEmpty
                      ? null
                      : () async {
                          await _confirmSignature();
                          field.didChange(null);
                        },
                  icon: const Icon(Icons.check),
                  label: Text(S.t('useSignature', lang)),
                ),
              ]),
            ),
          ] else ...[
            Text(S.t('signaturePreview', lang)),
            const SizedBox(height: 8),
            Container(
              height: 150,
              decoration: BoxDecoration(border: Border.all(color: MilkLinkColors.success), borderRadius: BorderRadius.circular(8)),
              child: Image.memory(widget.signaturePng!, fit: BoxFit.contain),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () {
                  _pad.clear();
                  widget.onSignature(null);
                  field.didChange(null);
                },
                icon: const Icon(Icons.edit),
                label: Text(S.t('redraw', lang)),
              ),
            ),
          ],
          if (field.hasError)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(field.errorText!, style: const TextStyle(color: MilkLinkColors.error, fontSize: 12)),
            ),
        ]),
      ),
    ]);
  }
}
