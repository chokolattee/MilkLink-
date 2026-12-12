import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

import 'address_section.dart';
import 'application_wizard.dart';
import 'child_fields.dart';
import 'form_fields.dart';

/// Public five-page recipient application (no account needed).
/// Data and payload come from [RecipientApplicationDraft]; this file only draws it.
class RecipientApplicationScreen extends StatefulWidget {
  const RecipientApplicationScreen({super.key, required this.api, required this.onExit});
  final ApiClient api;
  final VoidCallback onExit;

  @override
  State<RecipientApplicationScreen> createState() => _RecipientApplicationScreenState();
}

class _RecipientApplicationScreenState extends State<RecipientApplicationScreen> {
  final _d = RecipientApplicationDraft();
  late final _service = ApplicationService(widget.api, 'recipient');
  ApplicationContract? _contract;
  String? _loadError;

  late final List<WizardPage> _pages = [
    WizardPage(_guardianPage),
    WizardPage(_childPage),
    WizardPage((_) => _sectionPage('feedingMedical')),
    WizardPage(_requestPage),
    WizardPage(_consentPage),
  ];

  @override
  void initState() {
    super.initState();
    ApplicationContract.load('recipient').then((c) => setState(() => _contract = c)).catchError((e) {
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

  Widget _guardianPage(BuildContext context) {
    final lang = _d.lang;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FormSectionHeader(S.t('guardianInfo', lang), description: S.t('guardianDesc', lang)),
      FormTwoColumn(
        left: LField(controller: _d.first, label: S.t('firstName', lang), lang: lang),
        right: LField(controller: _d.middle, label: S.t('middleName', lang), lang: lang),
      ),
      FormTwoColumn(
        left: LField(controller: _d.last, label: S.t('lastName', lang), lang: lang),
        right: RelationshipField(
          choice: _d.relationshipChoice,
          other: _d.relationship,
          lang: lang,
          onChanged: (v) => setState(() => _d.relationshipChoice = v),
        ),
      ),
      FormTwoColumn(
        left: LField(
            controller: _d.contact,
            label: S.t('contactNumber', lang),
            hint: S.t('phoneHint', lang),
            lang: lang,
            keyboardType: TextInputType.phone,
            validator: (v) => phoneValidator(v, lang)),
        right: LField(controller: _d.email, label: S.t('email', lang), lang: lang, optional: true, keyboardType: TextInputType.emailAddress, validator: (v) => emailValidator(v, lang)),
      ),
      AddressSection(address: _d.address, lang: lang, onChanged: _refresh, showProvince: true),
    ]);
  }

  Widget _childPage(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FormSectionHeader(S.t('childInfo', _d.lang), description: S.t('childDesc', _d.lang)),
        ChildFields(child: _d.child, lang: _d.lang, onChanged: _refresh, gestationLabelKey: 'gestationAtBirth'),
      ]);

  Widget _sectionPage(String id) =>
      QuestionSectionForm(section: _contract!.section(id), answers: _d.answers[id]!, lang: _d.lang, onChanged: _refresh);

  Widget _requestPage(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _sectionPage('request'),
        FormSectionHeader(S.t('documents', _d.lang)),
        DocumentPicker(label: S.t('prescription', _d.lang), files: _d.prescription, lang: _d.lang, onChanged: _refresh, maxFiles: 3),
        DocumentPicker(label: S.t('clinicalAbstract', _d.lang), files: _d.clinicalAbstract, lang: _d.lang, onChanged: _refresh, maxFiles: 3),
        DocumentPicker(label: S.t('otherDocuments', _d.lang), files: _d.others, lang: _d.lang, onChanged: _refresh, maxFiles: 5),
      ]);

  Widget _consentPage(BuildContext context) => ConsentSection(
        contract: _contract!,
        lang: _d.lang,
        accepted: _d.accepted,
        printedName: _d.printedName,
        signaturePng: _d.signature,
        description: RecipientApplicationDraft.consentDescription.of(_d.lang),
        onSignature: (png) => setState(() => _d.signature = png),
      );

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) return ApplicationLoadError(message: _loadError!, onExit: widget.onExit);
    if (_contract == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return ApplicationWizard(
      kind: 'recipient',
      service: _service,
      lang: _d.lang,
      pages: _pages,
      stepTitles: [
        S.t('guardianInfo', _d.lang),
        S.t('childInfo', _d.lang),
        _contract!.section('feedingMedical').title.of(_d.lang),
        _contract!.section('request').title.of(_d.lang),
        _contract!.consentTitle.of(_d.lang),
      ],
      buildSubmission: () => _d.build(_contract!),
      onExit: widget.onExit,
    );
  }
}
