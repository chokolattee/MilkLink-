import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_shared/milklink_shared.dart';

void main() {
  group('donations', () {
    final completed = {'donationStage': 'Completed', 'totalVolumeMl': 300};
    final waiting = {'donationStage': 'DonorScreening', 'totalVolumeMl': 200};
    final rejected = {'donationStage': 'Rejected', 'totalVolumeMl': 500};
    final processing = {'donationStage': 'ScheduledForPasteurization', 'totalVolumeMl': 400};

    test('rejected donations do not count toward the donated volume', () {
      expect(donatedVolumeMl([completed, waiting, rejected, processing]), 900);
    });

    test('overall state comes from donationStage only', () {
      expect(donationStage(completed), 'Completed');
      expect(donationStage(waiting), 'InProgress');
      expect(donationStage(processing), 'InProgress');
      expect(donationStage(rejected), 'NotAccepted');
      expect(donationStage({'collectionStatus': 'Received', 'screeningStatus': 'Cleared'}), 'InProgress');
    });

    test('dated updates come from the stage history, with the next step pending', () {
      final steps = donationUpdates({
        'donationStage': 'ScheduledForPasteurization',
        'stageHistory': [
          {'to': 'DonorScreening', 'at': '2026-05-01T00:00:00Z'},
          {'from': 'DonorScreening', 'to': 'ScheduledForPasteurization', 'at': '2026-05-02T00:00:00Z'},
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
      expect(requestGroupOf('Pending'), 'pending');
      expect(requestGroupOf('Reserved'), 'reserved');
      expect(requestGroupOf('Done'), 'fulfilled');
      expect(requestGroupOf('Canceled'), 'closed');
    });

    test('remarks come from staff notes and the cancel reason, newest first', () {
      final r = {
        'status': 'Canceled',
        'statusHistory': [
          {'to': 'Pending', 'at': '2026-05-01T00:00:00Z', 'note': 'my own note'},
          {'from': 'Pending', 'to': 'Canceled', 'at': '2026-05-03T00:00:00Z', 'note': 'Patient discharged'},
        ],
        'cancellation': {'reason': 'Patient discharged'},
      };
      final remarks = requestRemarks(r);
      expect(remarks.map((m) => m.text), ['Patient discharged']);
    });

    test('fulfilment date only for done requests', () {
      expect(requestFulfilledAt({'status': 'Reserved'}), isNull);
      expect(requestFulfilledAt({'status': 'Done', 'statusHistory': [{'to': 'Done', 'at': '2026-06-01T00:00:00Z'}]}), isNotNull);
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
