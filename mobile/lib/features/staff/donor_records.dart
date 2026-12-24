import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/mobile_records.dart';
import '../../components/record_list.dart';
import 'recipient_records.dart' show WebsiteNote;

String donorName(Map<String, dynamic> d) => [d['firstName'], d['middleName'], d['lastName']].where((x) => x != null && '$x'.isNotEmpty).join(' ');

/// Donor records for staff with donors.manage. Same API (/donors) and filters
/// as the website Donor Management page; account issuing and archiving stay
/// on the website, like recipient records.
class DonorsMobile extends StatefulWidget {
  const DonorsMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<DonorsMobile> createState() => _DonorsMobileState();
}

class _DonorsMobileState extends State<DonorsMobile> {
  late final MobileListQuery _q = MobileListQuery.get(widget.auth.api, '/donors', sortKey: 'applicationDate');

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RecordList(
      query: _q,
      searchHint: 'Donor code, name or contact number',
      emptyMessage: 'No donors match.',
      filters: const [
        MobileFilter('eligibilityStatus', 'Screening', donorScreeningStatuses),
        MobileFilter('verificationStatus', 'Verification', ['Unverified', 'Verified']),
        MobileFilter('donorType', 'Donor type', ['Community', 'Private', 'Employee']),
      ],
      sorts: const [
        MobileSort('applicationDate', 'Newest first'),
        MobileSort('lastName', 'Last name', ascending: true),
        MobileSort('donorCode', 'Donor code', ascending: true),
      ],
      itemBuilder: (context, d) => RecordCard(
        title: donorName(d).isEmpty ? 'Donor' : donorName(d),
        subtitle: '${d['donorCode']} · ${d['donorType'] ?? ''}',
        status: '${d['eligibilityStatus']}',
        lines: [
          (Icons.phone_outlined, '${d['contactNumber'] ?? ''}'),
          (Icons.verified_outlined, '${d['verificationStatus'] ?? 'Unverified'}'),
          (Icons.event_outlined, 'Registered ${day(d['applicationDate'])}'),
        ],
        onTap: () => milkLinkGo(context, '${Modules.donors.path}/${d['_id']}'),
      ),
    );
  }
}

class DonorRecordMobile extends StatelessWidget {
  const DonorRecordMobile({super.key, required this.auth, required this.id});
  final AuthController auth;
  final String id;

  @override
  Widget build(BuildContext context) {
    final api = auth.api;
    return MobileAsync<(Map<String, dynamic>, List<Map<String, dynamic>>)>(
      load: () async {
        final r = await Future.wait([
          api.get('/donors/$id'),
          api.get('/donations', query: {'donor': id, 'sort': '-collectionDate', 'limit': '10'}),
        ]);
        return (mapOf(r[0].data), asMaps(r[1].data));
      },
      builder: (context, data, reload) {
        final (d, donations) = data;
        final addr = mapOf(d['address']);
        final app = mapOf(d['latestApplication']);
        final archived = d['archivedAt'] != null;
        final children = asMaps(d['children']);
        return [
          StatusCard(
            title: donorName(d),
            status: archived ? 'Archived' : '${d['eligibilityStatus']}',
            icon: Icons.volunteer_activism_outlined,
            message: '${d['donorCode']} · ${d['donorType']} donor · registered ${day(d['applicationDate'])}',
          ),
          SectionCard(
            title: 'Screening decision',
            child: FactList([
              ('Verification', d['verificationStatus']?.toString()),
              ('Screening status', statusLabel('${d['eligibilityStatus']}')),
              ('Remarks', (d['eligibilityNotes'] ?? '').toString().isEmpty ? null : '${d['eligibilityNotes']}'),
              ('Assessed by', mapOf(mapOf(d['screeningDecision'])['decidedBy'])['fullName']?.toString()),
              ('Assessed on', mapOf(d['screeningDecision'])['decidedAt'] == null ? null : day(mapOf(d['screeningDecision'])['decidedAt'])),
              ('Postpartum', d['postpartumEligibility'] == null ? null : postpartumSummary(d['postpartumEligibility']).text),
            ]),
          ),
          // Government-ID-style donor card with the permanent donor QR (every donor).
          // Personal details reveal only on an explicit, audited request.
          Inset(DonorIdCard(api: api, donorId: id, canViewPersonal: auth.user!.canDo('donors', 'view'))),
          SectionCard(
            title: 'Personal information',
            child: FactList([
              ('Date of birth', day(d['dateOfBirth'])),
              ('Contact number', d['contactNumber']?.toString()),
              ('Email', d['email']?.toString() ?? 'Not provided'),
              ('Address', [addr['street'], addr['barangay'], addr['city']].where((x) => x != null && '$x'.isNotEmpty).join(', ')),
              ('Account', d['user'] == null ? 'No account' : statusLabel('${d['accountStatus']}')),
            ]),
          ),
          SectionCard(
            title: 'Children',
            child: children.isEmpty
                ? const Text('No children recorded.')
                : Column(children: [
                    for (final c in children)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.child_care_outlined),
                        title: Text('${c['name']}'),
                        subtitle: Text([day(c['dateOfBirth']), if (c['sex'] != null) '${c['sex']}'].join(' · ')),
                      ),
                  ]),
          ),
          SectionCard(
            title: 'Donations',
            child: donations.isEmpty
                ? const Text('No donations recorded.')
                : Column(children: [
                    for (final r in donations)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('${r['donationCode']} · ${donationVolumeText(r)}'),
                        subtitle: Text('${day(r['collectionDate'])} · ${donationVolumeText(r)}'),
                        trailing: StatusBadge(donationStageNames['${r['donationStage']}'] ?? '${r['donationStage']}'),
                        onTap: () => milkLinkGo(context, '${Modules.donations.path}/${r['_id']}'),
                      ),
                  ]),
          ),
          if (app.isNotEmpty)
            SectionCard(
              title: 'Application ${app['referenceNumber'] ?? ''}',
              trailing: StatusBadge('${app['status']}'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                OutlinedButton(
                    style: wideOutlined,
                    onPressed: () => milkLinkGo(context, '/app/applications/donor/${app['_id']}'),
                    child: const Text('Open application')),
                if (mapOf(app['pdf'])['status'] == 'Generated') ...[
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    style: wideButton,
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Signed PDF'),
                    onPressed: () => openSignedLink(context, () async => (await api.get('/donor-applications/${app['_id']}/pdf', query: {'download': 'true'})).data),
                  ),
                ],
              ]),
            ),
          if (!archived) const WebsiteNote('Issuing an account and archiving a donor are done on the MilkLink website.'),
        ];
      },
    );
  }
}
