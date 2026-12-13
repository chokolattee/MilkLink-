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

/// Readable message for any error thrown by API calls. A bare "Validation failed"
/// is replaced by the field messages the server sent with it.
String errorText(Object e) {
  if (e is! ApiException) return 'Something went wrong. Please try again.';
  final fields = e.fieldErrors;
  if (e.message.startsWith('Validation failed') && fields.isNotEmpty) {
    return fields.entries.map((f) => f.value.isEmpty ? '${_fieldLabel(f.key)} is invalid' : '${_fieldLabel(f.key)}: ${f.value}').join('\n');
  }
  return e.message;
}

/// "manual.contactNumber" -> "Contact number".
String _fieldLabel(String path) {
  final last = path.split('.').where((p) => p.isNotEmpty && int.tryParse(p) == null).lastOrNull ?? path;
  var w = last.replaceAllMapped(RegExp(r'(?<=[a-z])([A-Z])'), (m) => ' ${m[1]!.toLowerCase()}').trim();
  if (w.endsWith(' id')) w = w.substring(0, w.length - 3);
  return w.isEmpty ? 'Field' : '${w[0].toUpperCase()}${w.substring(1)}';
}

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

  /// Edit Profile mobile number: 09 followed by 9 digits (11 in all).
  /// Spaces and dashes are ignored. Same rule as backend updateMe.
  static String? mobileNumber(String? v) {
    if (v == null || v.trim().isEmpty) return 'Mobile number is required';
    final s = v.replaceAll(RegExp(r'[\s-]'), '');
    return RegExp(r'^09\d{9}$').hasMatch(s) ? null : 'Enter an 11-digit mobile number starting with 09';
  }

  /// Same rule as the User model: 4-40 lowercase letters, numbers, . _ -
  static String? username(String? v) {
    final s = (v ?? '').trim().toLowerCase();
    if (s.isEmpty) return 'Username is required';
    return RegExp(r'^[a-z0-9._-]{4,40}$').hasMatch(s) ? null : 'Use 4-40 letters, numbers, dots, dashes or underscores';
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
