import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_shared/milklink_shared.dart';

void main() {
  group('donations', () {
    final cleared = {'collectionStatus': 'Received', 'screeningStatus': 'Cleared', 'totalVolumeMl': 300};
    final pending = {'collectionStatus': 'Recorded', 'screeningStatus': 'Pending', 'totalVolumeMl': 200};
    final failed = {'collectionStatus': 'Received', 'screeningStatus': 'Failed', 'totalVolumeMl': 500};
    final cancelled = {'collectionStatus': 'Cancelled', 'screeningStatus': 'Pending', 'totalVolumeMl': 400};

    test('only valid collected donations count toward the donated volume', () {
      expect(donatedVolumeMl([cleared, pending, failed, cancelled]), 500);
    });

    test('stages', () {
      expect(donationStage(cleared), 'Completed');
      expect(donationStage(pending), 'InProgress');
      expect(donationStage(failed), 'NotAccepted');
      expect(donationStage(cancelled), 'Cancelled');
    });

    test('dated updates come from the status history, with the next step pending', () {
      final steps = donationUpdates({
        'collectionStatus': 'Received',
        'screeningStatus': 'Pending',
        'statusHistory': [
          {'to': 'Recorded', 'at': '2026-05-01T00:00:00Z'},
          {'from': 'Recorded', 'to': 'Received', 'at': '2026-05-02T00:00:00Z'},
        ],
      });
      expect(steps.length, 3);
      expect(steps.last.current, isTrue);
      expect(steps.first.at, isNotNull);
    });

    test('date ranges are inclusive by day', () {
      expect(inDateRange('2026-05-10T10:00:00Z', DateTime(2026, 5, 10), DateTime(2026, 5, 10)), isTrue);
      expect(inDateRange('2026-05-09T10:00:00Z', DateTime(2026, 5, 10), null), isFalse);
      expect(inDateRange(null, null, null), isTrue);
    });
  });

  group('requests', () {
    test('groups match the dashboard', () {
      expect(requestGroupOf('UnderReview'), 'pending');
      expect(requestGroupOf('WaitingForMilkAvailability'), 'approved');
      expect(requestGroupOf('Completed'), 'fulfilled');
      expect(requestGroupOf('Rejected'), 'closed');
    });

    test('remarks come from staff notes and the decision reason, newest first', () {
      final r = {
        'status': 'ForCorrection',
        'statusHistory': [
          {'to': 'Submitted', 'at': '2026-05-01T00:00:00Z', 'note': 'my own note'},
          {'from': 'Submitted', 'to': 'ForCorrection', 'at': '2026-05-03T00:00:00Z', 'note': 'Attach prescription'},
        ],
        'approval': {'decisionReason': 'Attach prescription'},
      };
      final remarks = requestRemarks(r);
      expect(remarks.map((m) => m.text), ['Attach prescription']);
    });

    test('fulfilment date only for completed requests', () {
      expect(requestFulfilledAt({'status': 'Approved'}), isNull);
      expect(requestFulfilledAt({'status': 'Completed', 'statusHistory': [{'to': 'Completed', 'at': '2026-06-01T00:00:00Z'}]}), isNotNull);
    });
  });

  group('events', () {
    final now = DateTime(2026, 6, 1, 9);
    Map<String, dynamic> e([Map<String, dynamic> extra = const {}]) =>
        {'date': '2026-06-10T00:00:00', 'registrationStatus': 'Open', 'registeredCount': 2, 'participantLimit': 5, ...extra};

    test('registration follows status, deadline, date and slots', () {
      expect(eventRegistrationBlock(e(), now: now), isNull);
      expect(eventRegistrationBlock(e({'registrationStatus': 'Closed'}), now: now), isNotNull);
      expect(eventRegistrationBlock(e({'registrationDeadline': '2026-05-30T00:00:00'}), now: now), isNotNull);
      expect(eventRegistrationBlock(e({'registeredCount': 5}), now: now), 'This event is full');
      expect(eventRegistrationBlock(e({'date': '2026-05-01T00:00:00'}), now: now), isNotNull);
      expect(eventRegistrationBlock(e({'registered': true, 'registrationStatus': 'Closed'}), now: now), isNull);
    });

    test('slots left', () {
      expect(eventSlotsLeft(e()), 3);
      expect(eventSlotsLeft(e({'participantLimit': null})), isNull);
    });
  });

  test('new content is published within a week', () {
    final now = DateTime(2026, 6, 10);
    expect(isNewContent({'publicationDate': '2026-06-08T00:00:00'}, now: now), isTrue);
    expect(isNewContent({'publicationDate': '2026-05-01T00:00:00'}, now: now), isFalse);
  });
}
