import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/components/paged_query.dart';
import 'package:milklink_website/components/portal_table.dart';
import 'package:milklink_website/public/public_site.dart';

/// API stub returning [rows] with a total, and recording every query sent.
(ApiClient, List<Map<String, String>>) stubApi(List<Map<String, dynamic>> rows, {int total = 42}) {
  final seen = <Map<String, String>>[];
  final client = MockClient((req) async {
    seen.add(req.url.queryParameters);
    return http.Response(jsonEncode({'success': true, 'data': rows, 'meta': {'total': total}}), 200);
  });
  return (ApiClient(baseUrl: 'http://x', tokenStore: MemoryTokenStore(), httpClient: client), seen);
}

final sampleRows = [
  {'_id': 'a', 'code': 'RQ-1', 'status': 'Approved', 'ml': 300},
  {'_id': 'b', 'code': 'RQ-2', 'status': 'Submitted', 'ml': 150},
];

void main() {
  group('PagedQuery', () {
    test('sends page, limit, sort, search and filters', () async {
      final (api, seen) = stubApi(sampleRows);
      final q = PagedQuery(api: api, path: '/requests', sortKey: 'requestDate');
      await q.load();
      expect(seen.last, {'page': '1', 'limit': '20', 'sort': '-requestDate'});
      expect(q.total, 42);
      expect(q.pages, 3);

      q.setSort('status', true);
      await Future<void>.delayed(Duration.zero);
      expect(seen.last['sort'], 'status');

      q.setFilter('status', 'Approved');
      await Future<void>.delayed(Duration.zero);
      expect(seen.last['status'], 'Approved');
      expect(seen.last['page'], '1');

      q.setFilter('status', null);
      await Future<void>.delayed(Duration.zero);
      expect(seen.last.containsKey('status'), isFalse);
      q.dispose();
    });

    test('search waits for typing to pause', () async {
      final (api, seen) = stubApi(sampleRows);
      final q = PagedQuery(api: api, path: '/x');
      q.setSearch('a');
      q.setSearch('an');
      q.setSearch('ana');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(seen.length, 1);
      expect(seen.single['q'], 'ana');
      q.dispose();
    });

    test('page changes stay within range', () async {
      final (api, seen) = stubApi(sampleRows, total: 45);
      final q = PagedQuery(api: api, path: '/x');
      await q.load();
      q.setPage(99);
      await Future<void>.delayed(Duration.zero);
      expect(seen.last['page'], '3');
      q.dispose();
    });
  });

  group('PortalTable', () {
    Future<PagedQuery> pump(WidgetTester tester, double width, {List<BulkAction> bulk = const []}) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final (api, _) = stubApi(sampleRows);
      final q = PagedQuery(api: api, path: '/requests');
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PortalTable(
              query: q,
              bulkActions: bulk,
              columns: [
                TableCol.field('Request', 'code', sortKey: 'requestNumber'),
                TableCol.status('Status', 'status'),
                TableCol.field('Quantity', 'ml', numeric: true),
              ],
            ),
          ),
        ),
      ));
      await q.load();
      await tester.pumpAndSettle();
      return q;
    }

    testWidgets('wide windows show a table with sortable headers', (tester) async {
      final q = await pump(tester, 1280);
      expect(find.text('Request'), findsOneWidget);
      expect(find.text('RQ-1'), findsOneWidget);
      expect(find.text('Approved'), findsOneWidget);
      expect(find.text('1â€“20 of 42'), findsOneWidget);
      await tester.tap(find.text('Request'));
      await tester.pumpAndSettle();
      expect(q.sortKey, 'requestNumber');
      expect(q.ascending, isTrue);
    });

    testWidgets('narrow windows show record cards with labels', (tester) async {
      await pump(tester, 420);
      expect(find.text('RQ-1'), findsOneWidget);
      // In card form every column after the first is labelled on each card.
      expect(find.text('Status'), findsNWidgets(2));
    });

    testWidgets('selecting rows reveals bulk actions', (tester) async {
      List<Map<String, dynamic>>? ran;
      await pump(tester, 1280, bulk: [
        BulkAction('Archive', Icons.archive_outlined, (rows) async => ran = rows),
      ]);
      expect(find.text('Archive'), findsNothing);
      await tester.tap(find.byType(Checkbox).at(1));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();
      expect(ran!.single['_id'], 'a');
    });
  });

  group('public site sections', () {
    test('nothing official is shown until an admin enters it', () {
      expect(visiblePublicSections(const {}, hasNews: false), isEmpty);
    });

    test('sections appear only with content', () {
      final v = visiblePublicSections({
        'sections': {'about': 'Text', 'donorEligibility': 'Rules', 'recipientProcess': '  '},
        'faqs': [
          {'question': 'Q', 'answer': 'A'},
        ],
        'contact': {'phone': '123'},
      }, hasNews: true);
      expect(v, {PublicSection.about, PublicSection.donate, PublicSection.news, PublicSection.faq, PublicSection.contact});
      expect(v.contains(PublicSection.receive), isFalse);
    });
  });
}
