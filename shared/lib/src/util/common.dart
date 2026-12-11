import '../api/api_client.dart';

/// Non-visual helpers both apps use when reading API records and checking input.
/// Widgets live in each app's own UI kit.
List<Map<String, dynamic>> asMaps(dynamic data) =>
    data is List ? data.map((e) => Map<String, dynamic>.from(e as Map)).toList() : <Map<String, dynamic>>[];

DateTime? parseDate(dynamic v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

String _two(int n) => n.toString().padLeft(2, '0');

String formatDate(DateTime? d) => d == null ? '-' : '${d.year}-${_two(d.month)}-${_two(d.day)}';

String formatDateTime(DateTime? d) =>
    d == null ? '-' : '${d.year}-${_two(d.month)}-${_two(d.day)} ${_two(d.hour)}:${_two(d.minute)}';

String formatMl(dynamic v) {
  final n = v is num ? v : num.tryParse('$v') ?? 0;
  return '${n % 1 == 0 ? n.toInt() : n.toStringAsFixed(1)} mL';
}

const openScheduleStatuses = ['Requested', 'Scheduled', 'Assigned', 'Rescheduled'];

/// Readable message for any error thrown by API calls.
String errorText(Object e) => e is ApiException ? e.message : 'Something went wrong. Please try again.';

/// Shared client-side checks. The backend repeats every one of them.
class Validators {
  Validators._();

  static String? required(String? v, [String label = 'This field']) =>
      (v == null || v.trim().isEmpty) ? '$label is required' : null;

  static String? phone(String? v) {
    if (v == null || v.trim().isEmpty) return 'Contact number is required';
    final s = v.replaceAll(RegExp(r'[\s()-]'), '');
    return RegExp(r'^(\+63|0)\d{9,10}$').hasMatch(s) ? null : 'Enter a valid Philippine contact number';
  }

  /// Email is optional: empty passes, anything else must look like an address.
  static String? optionalEmail(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(v.trim()) ? null : 'Enter a valid email address';
  }

  /// Same rules as backend utils/passwords.js.
  static List<String> passwordProblems(String password, {String? username}) {
    final p = <String>[];
    if (password.length < 10) p.add('at least 10 characters');
    if (password.length > 128) p.add('at most 128 characters');
    if (!RegExp('[a-z]').hasMatch(password)) p.add('a lowercase letter');
    if (!RegExp('[A-Z]').hasMatch(password)) p.add('an uppercase letter');
    if (!RegExp(r'\d').hasMatch(password)) p.add('a number');
    if (username != null && username.isNotEmpty && password.toLowerCase().contains(username.toLowerCase())) {
      p.add('must not contain your username');
    }
    return p;
  }
}

const permissionLabels = <String, String>{
  'donors.manage': 'Donor records & applications',
  'recipients.manage': 'Recipient records & applications',
  'requests.manage': 'Milk requests',
  'collection.manage': 'Collection',
  'storage.manage': 'Storage',
  'laboratory.manage': 'Laboratory',
  'pasteurization.manage': 'Pasteurization',
  'inventory.manage': 'Inventory',
  'delivery.manage': 'Delivery',
  'content.manage': 'Content management',
};
