Map<String, dynamic> _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

/// Pickup personnel on a collection schedule: either a MilkLink staff account
/// (`assignedPersonnel`) or a collector without an account (`manualPersonnel`).
/// Mirrors backend/services/scheduleService.js `assign`.
class PickupPersonnel {
  const PickupPersonnel({required this.name, required this.hasAccount, this.contactNumber, this.username});

  final String name;

  /// True for a linked account (notified in the app); false for a manually entered collector.
  final bool hasAccount;
  final String? contactNumber;
  final String? username;

  /// Reads the assignment from a schedule record; null when nobody is assigned.
  static PickupPersonnel? of(Map<String, dynamic> schedule) {
    final account = _map(schedule['assignedPersonnel']);
    if (account['fullName'] != null) {
      return PickupPersonnel(
        name: '${account['fullName']}',
        hasAccount: true,
        contactNumber: _text(account['contactNumber']),
        username: _text(account['username']),
      );
    }
    final manual = _map(schedule['manualPersonnel']);
    if (manual['fullName'] != null) {
      return PickupPersonnel(name: '${manual['fullName']}', hasAccount: false, contactNumber: _text(manual['contactNumber']));
    }
    return null;
  }

  /// "Name" for accounts, "Name (no account)" for manual entries.
  String get label => hasAccount ? name : '$name (no account)';

  /// Label plus contact number when known, for tables and cards.
  String get detail => [label, if (contactNumber != null) contactNumber!].join(' · ');

  static String? _text(dynamic v) {
    final s = v?.toString().trim();
    return s == null || s.isEmpty ? null : s;
  }
}

/// Request body for POST /schedules/:id/assign with an existing account.
Map<String, dynamic> assignAccountBody(String personnelId) => {'personnelId': personnelId};

/// Request body for POST /schedules/:id/assign with a collector who has no account.
Map<String, dynamic> assignManualBody(String fullName, String? contactNumber) => {
      'manual': {
        'fullName': fullName.trim(),
        if (contactNumber != null && contactNumber.trim().isNotEmpty) 'contactNumber': contactNumber.trim(),
      },
    };

/// Validation for the manual entry; mirrors the backend `assign` validator.
String? manualPersonnelNameError(String? v) {
  final s = (v ?? '').trim();
  if (s.length < 2) return 'Enter the full name';
  if (s.length > 150) return 'Use 150 characters or fewer';
  return null;
}

String? manualPersonnelContactError(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return null;
  if (s.length > 20) return 'Use 20 characters or fewer';
  if (!RegExp(r'^[0-9+()\-\s]*$').hasMatch(s)) return 'Use digits only';
  return null;
}
