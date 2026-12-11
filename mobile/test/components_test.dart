import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_mobile/components/cards.dart';
import 'package:milklink_mobile/components/mobile_dialogs.dart';
import 'package:milklink_mobile/components/record_list.dart';
import 'package:milklink_mobile/components/step_form.dart';
import 'package:milklink_mobile/components/upload_tile.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

Widget app(Widget child) => MaterialApp(theme: MobileTheme.light(), home: Scaffold(body: child));

/// A fake list endpoint with [total] numbered rows.
MobileFetch fakeList(int total, List<Map<String, String>> calls) => (q) async {
      calls.add(q);
      final page = int.parse(q['page']!);
      final limit = int.parse(q['limit']!);
      final start = (page - 1) * limit;
      final rows = [for (var i = start; i < start + limit && i < total; i++) {'_id': '$i', 'code': 'R-$i'}];
      return ApiResult(rows, {'total': total});
    };

void main() {
  group('MobileListQuery', () {
    test('appends pages and stops at the total', () async {
      final calls = <Map<String, String>>[];
      final q = MobileListQuery(fetch: fakeList(45, calls), pageSize: 20);
      await q.refresh();
      expect(q.rows.length, 20);
      expect(q.hasMore, isTrue);
      await q.loadMore();
      await q.loadMore();
      expect(q.rows.length, 45);
      expect(q.hasMore, isFalse);
      await q.loadMore(); // nothing left: no request
      expect(calls.length, 3);
      expect(calls.map((c) => c['page']), ['1', '2', '3']);
      q.dispose();
    });

    test('refresh starts again from page 1', () async {
      final calls = <Map<String, String>>[];
      final q = MobileListQuery(fetch: fakeList(45, calls));
      await q.refresh();
      await q.loadMore();
      await q.refresh();
      expect(q.rows.length, 20);
      expect(calls.last['page'], '1');
      q.dispose();
    });

    test('filters and sort are sent; fixed conditions always stay', () async {
      final calls = <Map<String, String>>[];
      final q = MobileListQuery(fetch: fakeList(5, calls), sortKey: 'requestDate', fixed: const {'courierMe': 'true'});
      q.apply(filters: {'status': 'Approved', 'empty': ''}, sortKey: 'childName', ascending: true);
      await Future<void>.delayed(Duration.zero);
      expect(calls.last, containsPair('status', 'Approved'));
      expect(calls.last, containsPair('sort', 'childName'));
      expect(calls.last, containsPair('courierMe', 'true'));
      expect(calls.last.containsKey('empty'), isFalse);
      q.apply(filters: const {});
      await Future<void>.delayed(Duration.zero);
      expect(calls.last.containsKey('status'), isFalse);
      expect(calls.last, containsPair('courierMe', 'true'));
      q.dispose();
    });

    test('an error keeps the rows already loaded', () async {
      var fail = false;
      final q = MobileListQuery(
        fetch: (query) async {
          if (fail) throw ApiException(0, 'NETWORK_ERROR', 'No connection');
          return ApiResult([for (var i = 0; i < 20; i++) {'_id': '$i'}], {'total': 40});
        },
      );
      await q.refresh();
      fail = true;
      await q.loadMore();
      expect(q.rows.length, 20);
      expect(q.error, isNotNull);
      q.dispose();
    });
  });

  testWidgets('RecordList shows cards, then the empty state after filtering everything out', (tester) async {
    final q = MobileListQuery(fetch: (query) async {
      final none = query['status'] == 'Rejected';
      return ApiResult(none ? [] : [{'_id': '1', 'code': 'RQ-1', 'status': 'Approved'}], {'total': none ? 0 : 1});
    });
    await tester.pumpWidget(app(RecordList(
      query: q,
      emptyMessage: 'No requests.',
      itemBuilder: (_, r) => RecordCard(title: '${r['code']}', status: '${r['status']}'),
    )));
    await tester.pumpAndSettle();
    expect(find.text('RQ-1'), findsOneWidget);
    q.apply(filters: const {'status': 'Rejected'});
    await tester.pumpAndSettle();
    expect(find.text('No requests.'), findsOneWidget);
    q.dispose();
  });

  testWidgets('StepForm validates each step before moving on, and Back keeps values', (tester) async {
    final name = TextEditingController();
    var submitted = false;
    await tester.pumpWidget(app(StepForm(
      submitLabel: 'Send',
      onSubmit: () async => submitted = true,
      steps: [
        FormStep(
          title: 'Details',
          builder: (_) => TextFormField(controller: name, validator: (v) => (v ?? '').isEmpty ? 'Enter a name' : null),
        ),
        FormStep(title: 'Documents', builder: (_) => const Text('Attach files'), check: () => null),
        FormStep(title: 'Review', builder: (_) => Text('Name: ${name.text}')),
      ],
    )));
    expect(find.text('Step 1 of 3'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.text('Enter a name'), findsOneWidget);
    expect(find.text('Step 1 of 3'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'Ana');
    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.text('Step 2 of 3'), findsOneWidget);
    await tester.tap(find.text('Back'));
    await tester.pump();
    expect(find.text('Ana'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pump();
    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.text('Name: Ana'), findsOneWidget);
    await tester.tap(find.text('Send'));
    await tester.pump();
    expect(submitted, isTrue);
  });

  testWidgets('a step check blocks Next with its message', (tester) async {
    await tester.pumpWidget(app(StepForm(
      onSubmit: () async {},
      steps: [
        FormStep(title: 'Documents', builder: (_) => const SizedBox(), check: () => 'Attach the prescription'),
        FormStep(title: 'Review', builder: (_) => const SizedBox()),
      ],
    )));
    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.text('Attach the prescription'), findsOneWidget);
    expect(find.text('Step 1 of 2'), findsOneWidget);
  });

  testWidgets('ProgressTimeline shows each request step', (tester) async {
    final steps = requestTimeline({
      'status': 'UnderReview',
      'statusHistory': [
        {'to': 'Submitted', 'at': '2026-05-01T00:00:00Z'},
        {'from': 'Submitted', 'to': 'UnderReview', 'at': '2026-05-02T00:00:00Z'},
      ],
    });
    await tester.pumpWidget(app(SingleChildScrollView(child: ProgressTimeline(steps))));
    expect(find.text(requestLabel('Submitted')), findsOneWidget);
    expect(find.text(requestLabel('Completed')), findsOneWidget);
  });

  testWidgets('UploadTile shows the attached file and removes it', (tester) async {
    UploadFile? file = UploadFile(field: 'file', filename: 'prescription.pdf', bytes: Uint8List(2048), mimeType: 'application/pdf');
    await tester.pumpWidget(app(StatefulBuilder(
      builder: (context, setState) => UploadTile(label: 'Prescription', required: true, file: file, onChanged: (f) => setState(() => file = f)),
    )));
    expect(find.textContaining('prescription.pdf'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove Prescription'));
    await tester.pump();
    expect(file, isNull);
    expect(find.textContaining('Tap to choose'), findsOneWidget);
  });

  testWidgets('reason sheet requires a reason', (tester) async {
    String? result = 'unset';
    await tester.pumpWidget(app(Builder(
      builder: (context) => TextButton(
        onPressed: () async => result = await showReasonSheet(context, title: 'Cancel pickup', confirm: 'Cancel pickup'),
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel pickup'));
    await tester.pump();
    expect(find.text('Enter a reason'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '  Donor away  ');
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel pickup'));
    await tester.pumpAndSettle();
    expect(result, 'Donor away');
  });
}
