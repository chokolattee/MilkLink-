import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart' show TextEditingController;

import '../api/api_client.dart';
import '../util/common.dart';
import 'contract.dart';
import 'strings.dart';

/// Non-visual building blocks of the public donor and recipient applications.
/// Each app draws its own form; the data, validation and payload live here.

String dateOnly(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Philippine mobile number for the applications: starts with 09, 11 digits
/// (e.g. 09123456789). Spaces and dashes are ignored.
bool isPhMobile(String? v) => RegExp(r'^09\d{9}$').hasMatch((v ?? '').replaceAll(RegExp(r'[\s-]'), ''));

String? phoneValidator(String? v, Lang lang) {
  if (v == null || v.trim().isEmpty) return S.t('required', lang);
  return isPhMobile(v) ? null : S.t('invalidPhone', lang);
}

/// Relationship to the baby, offered as a dropdown. "Other" asks the user to specify.
const relationshipOptions = <String, Bilingual>{
  'Mother': Bilingual('Mother', 'Ina'),
  'Father': Bilingual('Father', 'Ama'),
  'Grandmother': Bilingual('Grandmother', 'Lola'),
  'Grandfather': Bilingual('Grandfather', 'Lolo'),
  'Guardian': Bilingual('Guardian', 'Tagapag-alaga'),
  'Other': Bilingual('Other', 'Iba pa'),
};
String? emailValidator(String? v, Lang lang) => Validators.optionalEmail(v) == null ? null : S.t('invalidEmail', lang);

String? numberValidator(String? v, Lang lang, double min, double max, {bool integer = false}) {
  if (v == null || v.trim().isEmpty) return S.t('required', lang);
  final n = double.tryParse(v.trim());
  if (n == null || (integer && n != n.roundToDouble())) return S.t('invalidNumber', lang);
  if (n < min || n > max) return S.t('outOfRange', lang);
  return null;
}

/// Validates one contract answer like the backend does.
String? validateAnswer(Question q, Map<String, dynamic> answers, Lang lang) {
  final v = answers[q.id];
  final empty = v == null || (v is String && v.trim().isEmpty) || (v is List && v.isEmpty);
  if (q.type == 'multiSelect') {
    // Answer is a list of option values; at least one, each from the contract.
    final picked = Question.selections(v);
    if (picked.isEmpty) return q.required ? S.t('selectAtLeastOne', lang) : null;
    final allowed = q.options.map((o) => o.value).toSet();
    if (picked.any((p) => !allowed.contains(p))) return S.t('invalidOption', lang);
    if (q.exclusiveOption != null && picked.contains(q.exclusiveOption) && picked.length > 1) {
      return S.t('noneExclusive', lang);
    }
    return null;
  }
  if (empty) return q.required ? S.t('answerRequired', lang) : null;
  if (q.type == 'text' && (v as String).length > 1000) return S.t('outOfRange', lang);
  return null;
}

/// Next multi-select value after toggling [option]: "None of the above" replaces other choices and vice versa.
List<String> toggleMultiSelect(Question q, List<String> selected, String option, bool on) {
  var next = [...selected];
  if (on) {
    if (option == q.exclusiveOption) {
      next = [option];
    } else {
      next.remove(q.exclusiveOption);
      next.add(option);
    }
  } else {
    next.remove(option);
  }
  return next;
}

/// Printed name must have at least two words.
String? printedNameValidator(String? v, Lang lang) {
  final s = (v ?? '').trim();
  return s.length >= 3 && s.split(RegExp(r'\s+')).length >= 2 ? null : S.t('printedNameInvalid', lang);
}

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

/// A document chosen for upload.
class PickedDoc {
  PickedDoc(this.name, this.bytes, this.mimeType);
  final String name;
  final Uint8List bytes;
  final String mimeType;

  UploadFile toUpload(String field) => UploadFile(field: field, filename: name, bytes: bytes, mimeType: mimeType);
}

const applicationDocMimeTypes = {'pdf': 'application/pdf', 'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp'};
const applicationDocMaxBytes = 10 * 1024 * 1024;

typedef ApplicationSubmission = ({Map<String, dynamic> data, List<UploadFile> files});

/// Donor application state and payload. Five pages: personal, interview,
/// medical history, child health (+ lab documents), consent.
class DonorApplicationDraft {
  Lang lang = Lang.en;
  final first = TextEditingController();
  final middle = TextEditingController();
  final last = TextEditingController();
  final email = TextEditingController();
  final contact = TextEditingController();
  final address = AddressInput();
  DateTime? dob;
  String? donorType;
  final List<ChildInput> children = [ChildInput()];
  final Map<String, Map<String, dynamic>> answers = {'interview': {}, 'medicalHistory': {}, 'childHealth': {}};
  final List<PickedDoc> labDocs = [];
  final Map<String, bool> accepted = {};
  final printedName = TextEditingController();
  Uint8List? signature;

  static const donorTypes = ['Community', 'Private', 'Employee'];
  static const maxChildren = 10;

  void dispose() {
    for (final c in [first, middle, last, email, contact, printedName]) {
      c.dispose();
    }
    address.dispose();
    for (final c in children) {
      c.dispose();
    }
  }

  ApplicationSubmission? build(ApplicationContract contract) {
    if (signature == null || dob == null || address.inPasig == null) return null;
    return (
      data: {
        'language': lang.name,
        'personal': {
          'firstName': first.text.trim(),
          'middleName': middle.text.trim(),
          'lastName': last.text.trim(),
          'email': email.text.trim(),
          'dateOfBirth': dateOnly(dob!),
          'contactNumber': contact.text.trim(),
        },
        'address': {'outsidePasig': address.inPasig == false, ...address.toJson()},
        'children': children.map((c) => c.toJson()).toList(),
        'donorType': donorType,
        'answers': answers,
        'consent': {
          for (final s in contract.consent) s.id: accepted[s.id] == true,
          'printedName': printedName.text.trim(),
        },
      },
      files: [
        UploadFile(field: 'signature', filename: 'signature.png', bytes: signature!, mimeType: 'image/png'),
        ...labDocs.map((d) => d.toUpload('labDocuments')),
      ],
    );
  }
}

/// Recipient application state and payload. Five pages: guardian, child,
/// feeding/medical, request (+ documents), consent.
class RecipientApplicationDraft {
  Lang lang = Lang.en;
  final first = TextEditingController();
  final middle = TextEditingController();
  final last = TextEditingController();
  /// Key from [relationshipOptions]; [relationship] holds the text when "Other".
  String? relationshipChoice;
  final relationship = TextEditingController();
  final contact = TextEditingController();
  final email = TextEditingController();
  final address = AddressInput();
  final child = ChildInput();

  /// Value sent to the backend: the chosen option, or the specified text for Other.
  String get relationshipValue => relationshipChoice == 'Other' ? relationship.text.trim() : (relationshipChoice ?? '');
  final Map<String, Map<String, dynamic>> answers = {'feedingMedical': {}, 'request': {}};
  final List<PickedDoc> prescription = [];
  final List<PickedDoc> clinicalAbstract = [];
  final List<PickedDoc> others = [];
  final Map<String, bool> accepted = {};
  final printedName = TextEditingController();
  Uint8List? signature;

  static const consentDescription = Bilingual(
    'Review and confirm your information and consent to its use for recipient assessment and milk assistance coordination.',
    'Basahin at kumpirmahin ang inyong impormasyon at pahintulot sa paggamit nito para sa pagsusuri ng recipient at koordinasyon ng donor milk assistance.',
  );

  void dispose() {
    for (final c in [first, middle, last, relationship, contact, email, printedName]) {
      c.dispose();
    }
    address.dispose();
    child.dispose();
  }

  ApplicationSubmission? build(ApplicationContract contract) {
    if (signature == null || address.inPasig == null || child.dateOfBirth == null) return null;
    return (
      data: {
        'language': lang.name,
        'guardian': {
          'firstName': first.text.trim(),
          'middleName': middle.text.trim(),
          'lastName': last.text.trim(),
          'relationship': relationshipValue,
          'contactNumber': contact.text.trim(),
          'email': email.text.trim(),
          'residesInPasig': address.inPasig,
          ...address.toJson(),
          if (address.inPasig == false) 'province': address.province.text.trim(),
        },
        'child': child.toJson(),
        'answers': answers,
        'consent': {
          for (final s in contract.consent) s.id: accepted[s.id] == true,
          'printedName': printedName.text.trim(),
        },
      },
      files: [
        UploadFile(field: 'signature', filename: 'signature.png', bytes: signature!, mimeType: 'image/png'),
        ...prescription.map((d) => d.toUpload('prescription')),
        ...clinicalAbstract.map((d) => d.toUpload('clinicalAbstract')),
        ...others.map((d) => d.toUpload('supportingDocuments')),
      ],
    );
  }
}

/// Submits a public application and fetches its signed PDF. One instance per
/// form session: retries reuse the idempotency key, so the backend returns the
/// same application instead of creating a duplicate.
class ApplicationService {
  ApplicationService(this.api, this.kind);
  final ApiClient api;
  final String kind; // donor | recipient
  final String submissionKey = uuidV4();

  Future<Map<String, dynamic>> submit(ApplicationSubmission s) async {
    final r = await api.multipart(
      '/$kind-applications',
      fields: {'data': jsonEncode(s.data)},
      files: s.files,
      auth: false,
      headers: {'Idempotency-Key': submissionKey},
    );
    return Map<String, dynamic>.from(r.data as Map);
  }

  Map<String, String> _headers(Map<String, dynamic> result) => {'X-Applicant-Token': result['applicantToken'].toString()};
  String _base(Map<String, dynamic> result) => '/$kind-applications/${result['applicationId']}';

  /// Signed download URL of the application PDF.
  Future<String> pdfUrl(Map<String, dynamic> result) async {
    final r = await api.get('${_base(result)}/pdf', query: {'download': 'true'}, auth: false, headers: _headers(result));
    return (r.data as Map)['url'].toString();
  }

  /// Asks the backend to generate the PDF again; returns the new status.
  Future<String> retryPdf(Map<String, dynamic> result) async {
    final r = await api.post('${_base(result)}/pdf/retry', auth: false, headers: _headers(result));
    return (r.data as Map)['pdfStatus'].toString();
  }
}
