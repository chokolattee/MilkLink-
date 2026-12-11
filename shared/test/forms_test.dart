import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_shared/milklink_shared.dart';

ApplicationContract loadContract(String kind) =>
    ApplicationContract.parse(jsonDecode(File('contracts/$kind-application.json').readAsStringSync()) as Map<String, dynamic>);

void main() {
  test('donor contract: all pages and 17 medical questions, bilingual', () {
    final c = loadContract('donor');
    expect(c.sections.map((s) => s.id), ['interview', 'medicalHistory', 'childHealth']);
    expect(c.section('medicalHistory').questions, hasLength(17));
    expect(c.section('childHealth').questions, hasLength(5));
    for (final q in c.sections.expand((s) => s.questions)) {
      expect(q.label.en, isNotEmpty);
      expect(q.label.tl, isNotEmpty);
    }
    expect(c.consent.map((s) => s.id), containsAll(['informationAccuracy', 'dataPrivacy', 'acknowledgment', 'termsAccepted']));
  });

  test('recipient contract: hospital name only shows when admitted', () {
    final c = loadContract('recipient');
    final hospital = c.section('feedingMedical').questions.firstWhere((q) => q.id == 'hospitalName');
    expect(hospital.required, isFalse);
    expect(hospital.isShown({'hospitalAdmitted': false}), isFalse);
    expect(hospital.isShown({'hospitalAdmitted': true}), isTrue);
  });

  test('recipient reasons allow several choices including Other', () {
    final reasons = loadContract('recipient').section('request').questions.firstWhere((q) => q.id == 'reasons');
    expect(reasons.type, 'multiSelect');
    expect(reasons.options, hasLength(6));
    final text = ApplicationContract.formatAnswer(reasons, ['premature', 'other'], {'reasonsOther': 'NICU'}, Lang.en);
    expect(text, 'Premature Birth; Other: NICU');
  });

  test('answers format in both languages', () {
    final q = loadContract('donor').section('medicalHistory').questions.first;
    expect(ApplicationContract.formatAnswer(q, true, const {}, Lang.en), 'Yes');
    expect(ApplicationContract.formatAnswer(q, false, const {}, Lang.tl), 'Hindi');
  });

  test('static strings exist in both languages', () {
    // Forms are always bilingual: short text "EN / TL", identical text once.
    expect(S.t('submit', Lang.en), 'Submit application / Isumite ang aplikasyon');
    expect(S.t('submit', Lang.tl), 'Submit application / Isumite ang aplikasyon');
    expect(S.t('barangay', Lang.en), 'Barangay');
    expect(S.t('pageOf', Lang.tl, {'a': '2', 'b': '5'}), 'Page 2 of 5 / Pahina 2 ng 5');
    // Long text: English line, Tagalog underneath.
    expect(S.t('residesInPasig', Lang.en),
        'Are you currently residing in Pasig City?\nKasalukuyan ka bang naninirahan sa Lungsod ng Pasig?');
  });

  test('"None of the above" replaces other choices and vice versa', () {
    final reasons = loadContract('donor')
        .sections
        .expand((s) => s.questions)
        .firstWhere((q) => q.type == 'multiSelect' && q.exclusiveOption != null, orElse: () => throw StateError('none'));
    final other = reasons.options.firstWhere((o) => o.value != reasons.exclusiveOption).value;
    expect(toggleMultiSelect(reasons, [other], reasons.exclusiveOption!, true), [reasons.exclusiveOption]);
    expect(toggleMultiSelect(reasons, [reasons.exclusiveOption!], other, true), [other]);
    expect(toggleMultiSelect(reasons, [other], other, false), isEmpty);
  });

  test('printed name needs two words', () {
    expect(printedNameValidator('Ana', Lang.en), isNotNull);
    expect(printedNameValidator('Ana Santos', Lang.en), isNull);
  });

  test('donor draft builds nothing until signed', () {
    final draft = DonorApplicationDraft();
    expect(draft.build(loadContract('donor')), isNull);
    draft.dispose();
  });

  test('idempotency keys are UUID v4', () {
    final key = uuidV4();
    expect(key, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    expect(uuidV4(), isNot(key));
  });
}
