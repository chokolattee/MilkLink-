/// Which of a donor's registered children donated milk is for.
/// Mirrors backend/services/donationService.js `create`: staff never pick a child.
/// A donor with exactly one registered child is linked automatically; with none
/// or several, no record says which child, so the donation shows "Not specified".
library;

const childNotSpecified = 'Not specified';

List<Map<String, dynamic>> _children(dynamic donor) {
  final list = donor is Map ? donor['children'] : null;
  return list is List ? [for (final c in list) if (c is Map) Map<String, dynamic>.from(c)] : const [];
}

/// Child shown while recording a collection, before the donation is saved: the child on
/// the linked [schedule] (chosen by the donor), else the donor's only child.
String collectionChildName(dynamic donor, {Map<String, dynamic>? schedule}) {
  final scheduled = schedule?['childName'];
  if (scheduled != null && '$scheduled'.isNotEmpty) return '$scheduled';
  if (schedule?['child'] != null) return donationChildName(donor, schedule!['child']);
  final children = _children(donor);
  return children.length == 1 ? '${children.first['name']}' : childNotSpecified;
}

/// Registered children a donor can choose from (id and name), for request forms.
List<Map<String, dynamic>> registeredChildren(dynamic donor) => _children(donor);

/// Child of a saved donation, looked up in the donor's registered children.
String donationChildName(dynamic donor, dynamic childId) {
  if (childId == null) return childNotSpecified;
  for (final c in _children(donor)) {
    if ('${c['_id']}' == '$childId') return '${c['name']}';
  }
  return childNotSpecified;
}
