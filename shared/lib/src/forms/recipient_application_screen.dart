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

/// Public five-page recipient application (no account needed).
class RecipientApplicationScreen extends StatefulWidget {
  const RecipientApplicationScreen({super.key, required this.api, required this.onExit});
  final ApiClient api;
  final VoidCallback onExit;

  @override
  State<RecipientApplicationScreen> createState() => _RecipientApplicationScreenState();
}

class _RecipientApplicationScreenState extends State<RecipientApplicationScreen> {
  Lang _lang = Lang.en;
  ApplicationContract? _contract;
  String? _loadError;

  final _first = TextEditingController();
  final _middle = TextEditingController();
  final _last = TextEditingController();
  final _relationship = TextEditingController();
  final _contact = TextEditingController();
  final _email = TextEditingController();
  final _address = AddressInput();
  final _child = ChildInput();

  final Map<String, Map<String, dynamic>> _answers = {'feedingMedical': {}, 'request': {}};
  final List<PickedDoc> _prescription = [];
  final List<PickedDoc> _abstract = [];
  final List<PickedDoc> _others = [];

  final Map<String, bool> _accepted = {};
  final _printedName = TextEditingController();
  Uint8List? _signature;

  late final List<WizardPage> _pages = [
    WizardPage(_guardianPage),
    WizardPage(_childPage),
    WizardPage((_) => _sectionPage('feedingMedical')),
    WizardPage(_requestPage),
    WizardPage(_consentPage),
  ];

  static const _consentDesc = Bilingual(
    'Review and confirm your information and consent to its use for recipient assessment and milk assistance coordination.',
    'Basahin at kumpirmahin ang inyong impormasyon at pahintulot sa paggamit nito para sa pagsusuri ng recipient at koordinasyon ng donor milk assistance.',
  );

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
    for (final c in [_first, _middle, _last, _relationship, _contact, _email, _printedName]) {
      c.dispose();
    }
    _address.dispose();
    _child.dispose();
    super.dispose();
  }

  void _refresh() => setState(() {});

  Widget _guardianPage(BuildContext context) {
    final lang = _lang;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FormSectionHeader(S.t('guardianInfo', lang), description: S.t('guardianDesc', lang)),
      FormTwoColumn(
        left: LField(controller: _first, label: S.t('firstName', lang), lang: lang),
        right: LField(controller: _middle, label: S.t('middleName', lang), lang: lang),
      ),
      FormTwoColumn(
        left: LField(controller: _last, label: S.t('lastName', lang), lang: lang),
        right: LField(controller: _relationship, label: S.t('relationship', lang), lang: lang),
      ),
      FormTwoColumn(
        left: LField(controller: _contact, label: S.t('contactNumber', lang), lang: lang, keyboardType: TextInputType.phone, validator: (v) => phoneValidator(v, lang)),
        right: LField(controller: _email, label: S.t('email', lang), lang: lang, optional: true, keyboardType: TextInputType.emailAddress, validator: (v) => emailValidator(v, lang)),
      ),
      AddressSection(address: _address, lang: lang, onChanged: _refresh, showProvince: true),
    ]);
  }

  Widget _childPage(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FormSectionHeader(S.t('childInfo', _lang), description: S.t('childDesc', _lang)),
        ChildFields(child: _child, lang: _lang, onChanged: _refresh, gestationLabelKey: 'gestationAtBirth'),
      ]);

  Widget _sectionPage(String id) =>
      QuestionSectionForm(section: _contract!.section(id), answers: _answers[id]!, lang: _lang, onChanged: _refresh);

  Widget _requestPage(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _sectionPage('request'),
        FormSectionHeader(S.t('documents', _lang)),
        DocumentPicker(label: S.t('prescription', _lang), files: _prescription, lang: _lang, onChanged: _refresh, maxFiles: 3),
        DocumentPicker(label: S.t('clinicalAbstract', _lang), files: _abstract, lang: _lang, onChanged: _refresh, maxFiles: 3),
        DocumentPicker(label: S.t('otherDocuments', _lang), files: _others, lang: _lang, onChanged: _refresh, maxFiles: 5),
      ]);

  Widget _consentPage(BuildContext context) => ConsentSection(
        contract: _contract!,
        lang: _lang,
        accepted: _accepted,
        printedName: _printedName,
        signaturePng: _signature,
        description: _consentDesc.of(_lang),
        onSignature: (png) => setState(() => _signature = png),
      );

  ({Map<String, dynamic> data, List<UploadFile> files})? _build() {
    if (_signature == null || _address.inPasig == null || _child.dateOfBirth == null) return null;
    return (
      data: {
        'language': _lang.name,
        'guardian': {
          'firstName': _first.text.trim(),
          'middleName': _middle.text.trim(),
          'lastName': _last.text.trim(),
          'relationship': _relationship.text.trim(),
          'contactNumber': _contact.text.trim(),
          'email': _email.text.trim(),
          'residesInPasig': _address.inPasig,
          ..._address.toJson(),
          if (_address.inPasig == false) 'province': _address.province.text.trim(),
        },
        'child': _child.toJson(),
        'answers': _answers,
        'consent': {
          for (final s in _contract!.consent) s.id: _accepted[s.id] == true,
          'printedName': _printedName.text.trim(),
        },
      },
      files: [
        UploadFile(field: 'signature', filename: 'signature.png', bytes: _signature!, mimeType: 'image/png'),
        ..._prescription.map((d) => d.toUpload('prescription')),
        ..._abstract.map((d) => d.toUpload('clinicalAbstract')),
        ..._others.map((d) => d.toUpload('supportingDocuments')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) return Scaffold(appBar: AppBar(), body: ResponsiveCenter(child: ErrorBanner(_loadError!)));
    if (_contract == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return ApplicationWizard(
      kind: 'recipient',
      api: widget.api,
      lang: _lang,
      onLangChanged: (l) => setState(() => _lang = l),
      pages: _pages,
      buildSubmission: _build,
      onExit: widget.onExit,
    );
  }
}
