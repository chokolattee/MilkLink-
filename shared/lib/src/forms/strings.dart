import 'contract.dart';

/// Static form labels and messages in English and Tagalog.
/// Questionnaire text comes from the shared contract JSON instead.
class S {
  S._();

  static const _t = <String, Bilingual>{
    // Navigation
    'next': Bilingual('Next', 'Susunod'),
    'back': Bilingual('Back', 'Bumalik'),
    'submit': Bilingual('Submit application', 'Isumite ang aplikasyon'),
    'pageOf': Bilingual('Page {a} of {b}', 'Pahina {a} ng {b}'),
    'fixErrors': Bilingual('Please correct the highlighted fields.', 'Pakitama ang mga naka-highlight na field.'),
    // Common validation
    'required': Bilingual('This field is required', 'Kinakailangan ang field na ito'),
    'answerRequired': Bilingual('Please answer this question', 'Pakisagot ang tanong na ito'),
    'selectAtLeastOne': Bilingual('Please select at least one option.', 'Pumili ng kahit isang sagot.'),
    'invalidOption': Bilingual('Choose from the listed options.', 'Pumili mula sa mga nakalistang sagot.'),
    'specify': Bilingual('Please specify', 'Pakitukoy'),
    'invalidPhone': Bilingual('Enter an 11-digit mobile number starting with 09 (e.g. 09123456789)',
        'Maglagay ng 11-digit na mobile number na nagsisimula sa 09 (hal. 09123456789)'),
    'phoneHint': Bilingual('09XXXXXXXXX (11 digits)', '09XXXXXXXXX (11 numero)'),
    'chooseRelationship': Bilingual('Select the relationship to the baby', 'Piliin ang relasyon sa sanggol'),
    'specifyRelationship': Bilingual('Specify the relationship', 'Tukuyin ang relasyon'),
    'invalidEmail': Bilingual('Enter a valid email address', 'Maglagay ng wastong email address'),
    'invalidNumber': Bilingual('Enter a valid number', 'Maglagay ng wastong numero'),
    'outOfRange': Bilingual('Value is outside the expected range', 'Ang halaga ay wala sa inaasahang saklaw'),
    'noneExclusive': Bilingual('"None of the above" cannot be combined', 'Hindi maaaring isama ang "Wala sa nabanggit"'),
    'yes': Bilingual('Yes', 'Oo'),
    'no': Bilingual('No', 'Hindi'),
    'optional': Bilingual('optional', 'opsyonal'),
    // Personal
    'personalInfo': Bilingual('Personal Information', 'Personal na Impormasyon'),
    'firstName': Bilingual('First Name', 'Pangalan'),
    'middleName': Bilingual('Middle Name', 'Gitnang Pangalan'),
    'lastName': Bilingual('Last Name', 'Apelyido'),
    'email': Bilingual('Email Address (Optional)', 'Email Address (Opsyonal)'),
    'dateOfBirth': Bilingual('Date of Birth', 'Petsa ng Kapanganakan'),
    'contactNumber': Bilingual('Contact Number', 'Numero ng Telepono'),
    'address': Bilingual('Address', 'Tirahan'),
    'outsidePasig': Bilingual('Currently residing outside Pasig City', 'Kasalukuyang naninirahan sa labas ng Pasig City'),
    'street': Bilingual('Street', 'Kalye'),
    'houseNumber': Bilingual('House Number / Building Name', 'Numero ng Bahay / Pangalan ng Gusali'),
    'district': Bilingual('District', 'Distrito'),
    'selectDistrictFirst': Bilingual('Select a district first', 'Pumili muna ng distrito'),
    'streetBuilding': Bilingual('Street / Building / House', 'Kalye / Gusali / Bahay'),
    'barangay': Bilingual('Barangay', 'Barangay'),
    'city': Bilingual('City', 'Lungsod'),
    'province': Bilingual('Province (if applicable)', 'Lalawigan (kung naaangkop)'),
    'donorType': Bilingual('Donor Type', 'Uri ng Donor'),
    'donorTypeCommunity': Bilingual('Community', 'Komunidad'),
    'donorTypePrivate': Bilingual('Private', 'Pribado'),
    'donorTypeEmployee': Bilingual('Employee', 'Empleyado'),
    // Child
    'childInfo': Bilingual('Child Information', 'Impormasyon ng Anak'),
    'childName': Bilingual("Child's Name", 'Pangalan ng Anak'),
    'sex': Bilingual('Sex', 'Kasarian'),
    'male': Bilingual('Male', 'Lalaki'),
    'female': Bilingual('Female', 'Babae'),
    'birthWeight': Bilingual('Birth Weight (kg)', 'Timbang sa Kapanganakan (kg)'),
    'gestation': Bilingual('Age of Gestation (weeks)', 'Edad ng Pagbubuntis (linggo)'),
    'gestationAtBirth': Bilingual('Age of Gestation at Birth (weeks)', 'Edad ng Pagbubuntis sa Kapanganakan (linggo)'),
    'addChild': Bilingual('Add another child', 'Magdagdag ng isa pang anak'),
    'removeChild': Bilingual('Remove', 'Alisin'),
    'child': Bilingual('Child', 'Anak'),
    // Guardian
    'guardianInfo': Bilingual('Parent / Guardian Information', 'Impormasyon ng Magulang / Tagapag-alaga'),
    'guardianDesc': Bilingual(
      'Provide your personal information so the Human Milk Bank staff can contact you regarding your recipient application.',
      'Ibigay ang inyong personal na impormasyon upang makontak kayo ng Human Milk Bank staff tungkol sa inyong aplikasyon para makatanggap ng donor milk.',
    ),
    'childDesc': Bilingual(
      "Provide your baby's basic information to help the Human Milk Bank assess and identify the intended recipient.",
      'Ibigay ang mga pangunahing impormasyon tungkol sa inyong sanggol upang matukoy at masuri ng Human Milk Bank ang posibleng recipient.',
    ),
    'relationship': Bilingual('Relationship to the Baby', 'Relasyon sa Sanggol'),
    'residesInPasig': Bilingual('Are you currently residing in Pasig City?', 'Kasalukuyan ka bang naninirahan sa Lungsod ng Pasig?'),
    // Documents
    'documents': Bilingual('Supporting Documents', 'Mga Sumusuportang Dokumento'),
    'labDocuments': Bilingual('Laboratory Documents (if available)', 'Mga Dokumento ng Laboratoryo (kung mayroon)'),
    'prescription': Bilingual('Prescription or Medical Recommendation', 'Reseta o Rekomendasyong Medikal'),
    'clinicalAbstract': Bilingual('Clinical Abstract', 'Clinical Abstract'),
    'otherDocuments': Bilingual('Other Supporting Documents', 'Iba pang Sumusuportang Dokumento'),
    'addFile': Bilingual('Add file', 'Magdagdag ng file'),
    'fileHint': Bilingual('PDF, JPG, PNG or WEBP, up to 10 MB each', 'PDF, JPG, PNG o WEBP, hanggang 10 MB bawat isa'),
    'fileTooLarge': Bilingual('File is larger than 10 MB', 'Ang file ay mas malaki sa 10 MB'),
    'fileType': Bilingual('Only PDF, JPG, PNG or WEBP files are allowed', 'PDF, JPG, PNG o WEBP lamang ang pinapayagan'),
    'maxFiles': Bilingual('Maximum number of files reached', 'Naabot na ang maximum na bilang ng file'),
    // Consent
    'printedName': Bilingual('Full Name (Printed Confirmation)', 'Buong Pangalan (Nakalimbag na Kumpirmasyon)'),
    'printedNameHint': Bilingual('Enter your complete legal name', 'Ilagay ang inyong kumpletong legal na pangalan'),
    'printedNameInvalid': Bilingual('Enter your complete legal name (first and last name)', 'Ilagay ang inyong kumpletong legal na pangalan (pangalan at apelyido)'),
    'signature': Bilingual('E-Signature', 'E-Signature'),
    'signHere': Bilingual('Sign inside the box using your finger, mouse or trackpad.', 'Pumirma sa loob ng kahon gamit ang daliri, mouse o trackpad.'),
    'clear': Bilingual('Clear', 'Burahin'),
    'redraw': Bilingual('Redraw', 'Pumirma muli'),
    'useSignature': Bilingual('Use this signature', 'Gamitin ang pirmang ito'),
    'signaturePreview': Bilingual('Signature preview', 'Preview ng pirma'),
    'signatureRequired': Bilingual('Please sign and confirm your signature', 'Pakipirma at kumpirmahin ang inyong pirma'),
    'consentRequired': Bilingual('You must accept this statement to submit', 'Kailangan ninyong tanggapin ang pahayag na ito upang makapagsumite'),
    // Result
    'submitting': Bilingual('Submitting your application...', 'Isinusumite ang inyong aplikasyon...'),
    'submittedTitle': Bilingual('Application submitted', 'Naisumite na ang aplikasyon'),
    'submittedBody': Bilingual(
      'Thank you. The Human Milk Bank will review your application and contact you using the contact number you provided.',
      'Salamat. Susuriin ng Human Milk Bank ang inyong aplikasyon at kokontakin kayo gamit ang numerong inyong ibinigay.',
    ),
    'referenceNumber': Bilingual('Reference Number', 'Reference Number'),
    'downloadPdf': Bilingual('View / Download signed PDF', 'Tingnan / I-download ang pinirmahang PDF'),
    'pdfPending': Bilingual('Your signed PDF is still being prepared.', 'Inihahanda pa ang inyong pinirmahang PDF.'),
    'retryPdf': Bilingual('Try generating the PDF again', 'Subukang gawin muli ang PDF'),
    'pdfLinkNote': Bilingual(
      'Save the PDF now. This download link works for 24 hours; afterwards, ask the Human Milk Bank or sign in once your account is issued.',
      'I-save ang PDF ngayon. Gumagana ang link na ito sa loob ng 24 oras; pagkatapos nito, makipag-ugnayan sa Human Milk Bank o mag-sign in kapag naibigay na ang inyong account.',
    ),
    'done': Bilingual('Done', 'Tapos na'),
    'submitFailed': Bilingual(
      'Submission failed. Your answers are kept; press Submit again to retry.',
      'Hindi naisumite. Nakatago pa rin ang inyong mga sagot; pindutin muli ang Isumite upang subukan.',
    ),
    // Application kinds
    'donorApplication': Bilingual('Donor Registration', 'Rehistrasyon ng Donor'),
    'recipientApplication': Bilingual('Recipient Application', 'Aplikasyon ng Recipient'),
    'applyDonor': Bilingual('Apply as a milk donor', 'Mag-apply bilang milk donor'),
    'applyRecipient': Bilingual('Apply to receive donor milk', 'Mag-apply upang makatanggap ng donor milk'),
  };

  static String t(String key, Lang lang, [Map<String, String> args = const {}]) {
    var s = _t[key]?.of(lang) ?? key;
    args.forEach((k, v) => s = s.replaceAll('{$k}', v));
    return s;
  }

  /// Returns both English and Tagalog separated by ` / ` (or once if identical).
  static String bi(String key, [Map<String, String> args = const {}]) {
    final b = _t[key];
    if (b == null) return key;
    var en = b.en;
    var tl = b.tl;
    args.forEach((k, v) {
      en = en.replaceAll('{$k}', v);
      tl = tl.replaceAll('{$k}', v);
    });
    return en == tl ? en : '$en / $tl';
  }
}
