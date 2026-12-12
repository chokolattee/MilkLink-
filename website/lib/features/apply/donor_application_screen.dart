import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

import 'address_section.dart';
import 'application_wizard.dart';
import 'child_fields.dart';
import 'form_fields.dart';

/// Public five-page donor registration (no account needed).
/// Data and payload come from [DonorApplicationDraft]; this file only draws it.
class DonorApplicationScreen extends StatefulWidget {
  const DonorApplicationScreen({super.key, required this.api, required this.onExit});
  final ApiClient api;
  final VoidCallback onExit;

  @override
  State<DonorApplicationScreen> createState() => _DonorApplicationScreenState();
}

class _DonorApplicationScreenState extends State<DonorApplicationScreen> {
  final _d = DonorApplicationDraft();
  late final _service = ApplicationService(widget.api, 'donor');
  ApplicationContract? _contract;
  String? _loadError;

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
    _d.dispose();
    super.dispose();
  }

  void _refresh() => setState(() {});

  Widget _personalPage(BuildContext context) {
    final lang = _d.lang;
    final now = DateTime.now();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FormSectionHeader(S.t('personalInfo', lang)),
      FormTwoColumn(
        left: LField(controller: _d.first, label: S.t('firstName', lang), lang: lang),
        right: LField(controller: _d.middle, label: S.t('middleName', lang), lang: lang, optional: true),
      ),
      FormTwoColumn(
        left: LField(controller: _d.last, label: S.t('lastName', lang), lang: lang),
        right: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DateField(
            label: S.t('dateOfBirth', lang),
            value: _d.dob,
            lang: lang,
            firstDate: DateTime(now.year - 65),
            lastDate: DateTime(now.year - 12, now.month, now.day),
            onChanged: (v) => setState(() => _d.dob = v),
          ),
        ),
      ),
      FormTwoColumn(
        left: LField(controller: _d.email, label: S.t('email', lang), lang: lang, optional: true, keyboardType: TextInputType.emailAddress, validator: (v) => emailValidator(v, lang)),
        right: LField(controller: _d.contact, label: S.t('contactNumber', lang), hint: S.t('phoneHint', lang), lang: lang, keyboardType: TextInputType.phone, validator: (v) => phoneValidator(v, lang)),
      ),
      AddressSection(address: _d.address, lang: lang, onChanged: _refresh),
      FormSectionHeader(S.t('childInfo', lang)),
      for (var i = 0; i < _d.children.length; i++)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Text('${S.t('child', lang)} ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w600)),
                const Spacer(),
                if (_d.children.length > 1)
                  TextButton(
                    onPressed: () => setState(() => _d.children.removeAt(i).dispose()),
                    child: Text(S.t('removeChild', lang)),
                  ),
              ]),
              ChildFields(child: _d.children[i], lang: lang, onChanged: _refresh),
            ]),
          ),
        ),
      if (_d.children.length < DonorApplicationDraft.maxChildren)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: () => setState(() => _d.children.add(ChildInput())), icon: const Icon(Icons.add), label: Text(S.t('addChild', lang))),
        ),
      FormSectionHeader(S.t('donorType', lang)),
      FormField<String>(
        validator: (_) => _d.donorType == null ? S.t('required', lang) : null,
        builder: (field) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            // Values sent to the backend stay English; only the chip label is bilingual.
            for (final t in DonorApplicationDraft.donorTypes)
              ChoiceChip(
                label: Text(S.t('donorType$t', lang)),
                selected: _d.donorType == t,
                onSelected: (_) {
                  setState(() => _d.donorType = t);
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
      QuestionSectionForm(section: _contract!.section(id), answers: _d.answers[id]!, lang: _d.lang, onChanged: _refresh);

  Widget _childHealthPage(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _sectionPage('childHealth'),
        FormSectionHeader(S.t('documents', _d.lang)),
        DocumentPicker(label: S.t('labDocuments', _d.lang), files: _d.labDocs, lang: _d.lang, onChanged: _refresh),
      ]);

  Widget _consentPage(BuildContext context) => ConsentSection(
        contract: _contract!,
        lang: _d.lang,
        accepted: _d.accepted,
        printedName: _d.printedName,
        signaturePng: _d.signature,
        onSignature: (png) => setState(() => _d.signature = png),
      );

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) return ApplicationLoadError(message: _loadError!, onExit: widget.onExit);
    if (_contract == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return ApplicationWizard(
      kind: 'donor',
      service: _service,
      lang: _d.lang,
      pages: _pages,
      stepTitles: [
        S.t('personalInfo', _d.lang),
        _contract!.section('interview').title.of(_d.lang),
        _contract!.section('medicalHistory').title.of(_d.lang),
        _contract!.section('childHealth').title.of(_d.lang),
        _contract!.consentTitle.of(_d.lang),
      ],
      buildSubmission: () => _d.build(_contract!),
      onExit: widget.onExit,
    );
  }
}
