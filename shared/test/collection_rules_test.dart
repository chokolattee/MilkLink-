import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_shared/milklink_shared.dart';

void main() {
  group('pickup addresses', () {
    final ok = {
      'contactPerson': 'Ana Cruz',
      'contactNumber': '0917 123 4567',
      'houseNumber': '12',
      'street': 'Mabini St.',
      'barangay': 'Kapitolyo',
      'city': 'Pasig City',
    };

    test('a complete address passes and formats on one line', () {
      expect(pickupAddressError(ok), isNull);
      expect(pickupAddressLine(ok), '12, Mabini St., Kapitolyo, Pasig City');
    });

    test('missing or invalid fields are reported', () {
      expect(pickupAddressError({...ok, 'contactPerson': ' '}), 'Enter the contact person');
      expect(pickupAddressError({...ok, 'contactNumber': '12345'}), 'Enter a valid Philippine contact number');
      expect(pickupAddressError({...ok, 'street': ''}), 'Enter the street');
      expect(pickupAddressError({...ok, 'barangay': ''}), 'Enter the barangay');
      expect(pickupAddressError({...ok, 'city': ''}), 'Enter the city');
    });

    test('blank house number is left out of the line', () {
      expect(pickupAddressLine({...ok, 'houseNumber': ''}), 'Mabini St., Kapitolyo, Pasig City');
    });
  });

  group('collection requests', () {
    final tomorrow = DateTime.now().add(const Duration(days: 1));

    test('private donors are offered hospital pickup first', () {
      expect(defaultCollectionMethod('Private'), 'Pickup');
      expect(defaultCollectionMethod('Community'), 'DropOff');
      expect(defaultCollectionMethod(null), 'DropOff');
    });

    test('older records without a method are pickups', () {
      expect(collectionMethodOf({}), 'Pickup');
      expect(collectionMethodOf({'collectionMethod': 'DropOff'}), 'DropOff');
    });

    test('drop-off needs a date and a collection post', () {
      expect(collectionRequestError(method: 'DropOff', at: null, outpost: 'A'), isNotNull);
      expect(collectionRequestError(method: 'DropOff', at: tomorrow), 'Choose a collection post');
      expect(collectionRequestError(method: 'DropOff', at: tomorrow, outpost: 'Sample Post - Rosario'), isNull);
    });

    test('pickup needs a complete address and a contact number', () {
      expect(collectionRequestError(method: 'Pickup', at: tomorrow, address: 'Pasig', contact: '09171234567'), isNotNull);
      expect(collectionRequestError(method: 'Pickup', at: tomorrow, address: '12 Mabini St, Kapitolyo, Pasig City', contact: ''), isNotNull);
      expect(collectionRequestError(method: 'Pickup', at: tomorrow, address: '12 Mabini St, Kapitolyo, Pasig City', contact: '09171234567'), isNull);
    });

    test('past times are rejected', () {
      expect(collectionRequestError(method: 'DropOff', at: DateTime.now().subtract(const Duration(hours: 1)), outpost: 'A'),
          'Choose a future date and time');
    });

    test('stored statuses show workflow names', () {
      expect(statusLabel('Requested'), 'Pending Pickup Request');
      expect(statusLabel('Scheduled'), 'Confirmed');
      expect(statusLabel('Collected'), 'Collected');
      expect(scheduleStatusFlow, containsAll(['Completed', 'Rejected', 'Cancelled']));
    });

    test('tracking timeline follows the stored status', () {
      final pending = collectionRequestTimeline({'status': 'Requested'});
      expect(pending[1].current, isTrue);
      expect(pending.length, 6); // pickups include "Collector assigned"

      final dropOff = collectionRequestTimeline({'status': 'Scheduled', 'collectionMethod': 'DropOff'});
      expect(dropOff.length, 5);
      expect(dropOff[1].done, isTrue);
      expect(dropOff[2].current, isTrue);

      final done = collectionRequestTimeline({'status': 'Completed'});
      expect(done.every((s) => s.done || s.current), isTrue);

      final rejected = collectionRequestTimeline({'status': 'Rejected'});
      expect(rejected.last.failed, isTrue);
      expect(rejected.last.label, 'Request not approved');
    });

    test('outpost details list address, hours and contact', () {
      expect(
        outpostDetails({'address': 'Barangay Rosario', 'operatingDays': ['Tue', 'Fri'], 'operatingHours': '8:00 AM - 12:00 PM'}),
        'Barangay Rosario · Tue, Fri 8:00 AM - 12:00 PM',
      );
    });
  });
}
