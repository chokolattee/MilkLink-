import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_shared/milklink_shared.dart';

void main() {
  group('application contact number', () {
    test('accepts 11-digit numbers starting with 09', () {
      expect(phoneValidator('09123456789', Lang.en), isNull);
      expect(phoneValidator('0912 345 6789', Lang.en), isNull);
    });
    test('rejects other formats with the bilingual message', () {
      expect(phoneValidator('', Lang.en), S.t('required', Lang.en));
      for (final bad in ['9123456789', '0912345678', '091234567890', '+639123456789', '08123456789', '09abc456789']) {
        expect(phoneValidator(bad, Lang.en), S.t('invalidPhone', Lang.en), reason: bad);
      }
    });
  });

  group('relationship to the baby', () {
    test('offers the fixed options with Other last', () {
      expect(relationshipOptions.keys, ['Mother', 'Father', 'Grandmother', 'Grandfather', 'Guardian', 'Other']);
    });
    test('sends the option, or the specified text for Other', () {
      final d = RecipientApplicationDraft();
      d.relationshipChoice = 'Grandmother';
      expect(d.relationshipValue, 'Grandmother');
      d.relationshipChoice = 'Other';
      d.relationship.text = ' Aunt ';
      expect(d.relationshipValue, 'Aunt');
      d.dispose();
    });
  });
}
