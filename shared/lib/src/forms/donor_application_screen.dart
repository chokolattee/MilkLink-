import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../ui/widgets.dart';
import 'address_section.dart';
import 'application_wizard.dart';
import 'child_fields.dart';
import 'contract.dart';
import 'form_fields.dart';
import 'strings.dart';

/// Public five-page donor registration (no account needed).
class DonorApplicationScreen extends StatefulWidget {
  const DonorApplicationScreen({super.key, required this.api, required this.onExit});
  final ApiClient api;
  final VoidCallback onExit;

  @override
  State<DonorApplicationScreen> createState() => _DonorApplicationScreenState();
}

class _DonorApplicationScreenState extends State<DonorApplicationScreen> {
  Lang _lang = Lang.en;
  ApplicationContract? _contract;
  String? _loadError;

  final _first = TextEditingController();
  final _middle = TextEditingController();
  final _last = TextEditingController();
  final _email = TextEditingController();
  final _contact = TextEditingController();
  final _address = AddressInput();
  DateTime? _dob;
  String? _donorType;
  final List<ChildInput> _children = [ChildInput()];

  final Map<String, Map<String, dynamic>> _answers = {'interview': {}, 'medicalHistory': {}, 'childHealth': {}};
  final List<PickedDoc> _labDocs = [];

  final Map<String, bool> _accepted = {};
  final _printedName = TextEditingController();
  Uint8List? _signature;

  late final List<WizardPage> _pages = [
    WizardPage(_personalPage),
    WizardPage((_) => _sectionPage('interview')),
    WizardPage((_) => _sectionPage('medicalHistory')),
    WizardPage(_childHealthPage),
    WizardPage(_consentPage),
  ];

  @override
  void initState() {
    super.initState();
    ApplicationContract.load('donor').then((c) => setState(() => _contract = c)).catchError((e) {
      setState(() => _loadError = errorText(e));
      return null;
    });
  }

  @override
  void dispose() {
    for (final c in [_first, _middle, _last, _email, _contact, _printedName]) {
      c.dispose();
    }
    _address.dispose();
    for (final c in _children) {
      c.dispose();
    }
    super.dispose();
  }

  void _refresh() => setState(() {});

  Widget _personalPage(BuildContext context) {
    final lang = _lang;
    final now = DateTime.now();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FormSectionHeader(S.t('personalInfo', lang)),
      FormTwoColumn(
        left: LField(controller: _first, label: S.t('firstName', lang), lang: lang),
        right: LField(controller: _middle, label: S.t('middleName', lang), lang: lang, optional: true),
      ),
      FormTwoColumn(
        left: LField(controller: _last, label: S.t('lastName', lang), lang: lang),
        right: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DateField(
            label: S.t('dateOfBirth', lang),
            value: _dob,
            lang: lang,
            firstDate: DateTime(now.year - 65),
            lastDate: DateTime(now.year - 12, now.month, now.day),
            onChanged: (d) => setState(() => _dob = d),
          ),
        ),
      ),
      FormTwoColumn(
        left: LField(controller: _email, label: S.t('email', lang), lang: lang, optional: true, keyboardType: TextInputType.emailAddress, validator: (v) => emailValidator(v, lang)),
        right: LField(controller: _contact, label: S.t('contactNumber', lang), lang: lang, keyboardType: TextInputType.phone, validator: (v) => phoneValidator(v, lang)),
      ),
      AddressSection(address: _address, lang: lang, onChanged: _refresh),
      FormSectionHeader(S.t('childInfo', lang)),
      for (var i = 0; i < _children.length; i++)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Text('${S.t('child', lang)} ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w600)),
                const Spacer(),
                if (_children.length > 1)
                  TextButton(
                    onPressed: () => setState(() => _children.removeAt(i).dispose()),
                    child: Text(S.t('removeChild', lang)),
                  ),
              ]),
              ChildFields(child: _children[i], lang: lang, onChanged: _refresh),
            ]),
          ),
        ),
      if (_children.length < 10)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: () => setState(() => _children.add(ChildInput())), icon: const Icon(Icons.add), label: Text(S.t('addChild', lang))),
        ),
      FormSectionHeader(S.t('donorType', lang)),
      FormField<String>(
        validator: (_) => _donorType == null ? S.t('required', lang) : null,
        builder: (field) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, children: [
            // Values sent to the backend stay English; only the chip label is bilingual.
            for (final t in ['Community', 'Private', 'Employee'])
              ChoiceChip(
                label: Text(S.t('donorType$t', lang)),
                selected: _donorType == t,
                onSelected: (_) {
                  setState(() => _donorType = t);
                  field.didChange(t);
                },
              ),
          ]),
          if (field.hasError) Text(field.errorText!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12)),
        ]),
      ),
      const SizedBox(height: 16),
    ]);
  }

  Widget _sectionPage(String id) =>
      QuestionSectionForm(section: _contract!.section(id), answers: _answers[id]!, lang: _lang, onChanged: _refresh);

  Widget _childHealthPage(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _sectionPage('childHealth'),
        FormSectionHeader(S.t('documents', _lang)),
        DocumentPicker(label: S.t('labDocuments', _lang), files: _labDocs, lang: _lang, onChanged: _refresh),
      ]);

  Widget _consentPage(BuildContext context) => ConsentSection(
        contract: _contract!,
        lang: _lang,
        accepted: _accepted,
        printedName: _printedName,
        signaturePng: _signature,
        onSignature: (png) => setState(() => _signature = png),
      );

  ({Map<String, dynamic> data, List<UploadFile> files})? _build() {
    if (_signature == null || _dob == null || _address.inPasig == null) return null;
    return (
      data: {
        'language': _lang.name,
        'personal': {
          'firstName': _first.text.trim(),
          'middleName': _middle.text.trim(),
          'lastName': _last.text.trim(),
          'email': _email.text.trim(),
          'dateOfBirth': dateOnly(_dob!),
          'contactNumber': _contact.text.trim(),
        },
        'address': {'outsidePasig': _address.inPasig == false, ..._address.toJson()},
        'children': _children.map((c) => c.toJson()).toList(),
        'donorType': _donorType,
        'answers': _answers,
        'consent': {
          for (final s in _contract!.consent) s.id: _accepted[s.id] == true,
          'printedName': _printedName.text.trim(),
        },
      },
      files: [
        UploadFile(field: 'signature', filename: 'signature.png', bytes: _signature!, mimeType: 'image/png'),
        ..._labDocs.map((d) => d.toUpload('labDocuments')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) return Scaffold(appBar: AppBar(), body: ResponsiveCenter(child: ErrorBanner(_loadError!)));
    if (_contract == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return ApplicationWizard(
      kind: 'donor',
      api: widget.api,
      lang: _lang,
      onLangChanged: (l) => setState(() => _lang = l),
      pages: _pages,
      buildSubmission: _build,
      onExit: widget.onExit,
    );
  }
}
