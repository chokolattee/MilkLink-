/// Signed-in user as returned by /auth/me and /auth/login.
class AppUser {
  AppUser({
    required this.id,
    required this.fullName,
    required this.username,
    required this.role,
    required this.accountStatus,
    required this.permissions,
    required this.mustChangePassword,
    required this.activationRequired,
    required this.emailNotificationsEnabled,
    this.email,
    this.contactNumber,
    this.termsVersion,
    this.termsAcceptedAt,
    this.privacyVersion,
    this.privacyAcceptedAt,
    this.emailConsentedAt,
    this.facilities = const [],
    this.outposts = const [],
    this.donorId,
    this.recipientId,
    this.profileImageId,
  });

  final String id;
  final String fullName;
  final String username;
  final String role;
  final String accountStatus;
  final List<String> permissions;
  final bool mustChangePassword;
  final bool activationRequired;
  final bool emailNotificationsEnabled;
  final String? email;
  final String? contactNumber;
  final String? termsVersion;
  final DateTime? termsAcceptedAt;
  final String? privacyVersion;
  final DateTime? privacyAcceptedAt;
  final DateTime? emailConsentedAt;
  final List<String> facilities;
  final List<String> outposts;
  final String? donorId;
  final String? recipientId;

  /// Stored profile picture (a File id); open it through /files/:id/access.
  final String? profileImageId;

  bool get isAdmin => role == 'Admin' || role == 'SuperAdmin';
  bool get isSuperAdmin => role == 'SuperAdmin';
  bool get isStaff => role == 'Staff';

  /// Donors and recipients are ordinary `User` accounts. They are told apart
  /// by their linked profiles, never by the role name, and may hold both.
  /// Mirrors backend utils/permissions.js isDonorAccount / isRecipientAccount.
  bool get isDonor => !isStaff && !isAdmin && donorId != null;
  bool get isRecipient => !isStaff && !isAdmin && recipientId != null;

  /// Mirrors backend RBAC: admins pass, staff need one of the permissions.
  bool can(List<String> anyOf) => isAdmin || (isStaff && anyOf.any(permissions.contains));

  static String? _refId(dynamic v) {
    if (v == null) return null;
    if (v is Map) return v['_id']?.toString();
    return v.toString();
  }

  static DateTime? _date(dynamic v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

  factory AppUser.fromJson(Map<String, dynamic> j) {
    final terms = j['termsAcceptance'] as Map?;
    final privacy = j['privacyAcceptance'] as Map?;
    final emailPrefs = (j['emailNotifications'] as Map?) ?? const {};
    return AppUser(
      id: j['_id'].toString(),
      fullName: j['fullName']?.toString() ?? '',
      username: j['username']?.toString() ?? '',
      role: j['role']?.toString() ?? '',
      accountStatus: j['accountStatus']?.toString() ?? '',
      permissions: List<String>.from((j['permissions'] as List?) ?? const []),
      mustChangePassword: j['mustChangePassword'] == true,
      activationRequired: j['activationRequired'] == true,
      emailNotificationsEnabled: emailPrefs['enabled'] == true,
      email: j['email']?.toString(),
      contactNumber: j['contactNumber']?.toString(),
      termsVersion: terms?['version']?.toString(),
      termsAcceptedAt: _date(terms?['acceptedAt']),
      privacyVersion: privacy?['version']?.toString(),
      privacyAcceptedAt: _date(privacy?['acceptedAt']),
      emailConsentedAt: _date(emailPrefs['consentedAt']),
      facilities: List<String>.from((j['facilities'] as List?) ?? const []),
      outposts: List<String>.from((j['outposts'] as List?) ?? const []),
      donorId: _refId(j['donor']),
      recipientId: _refId(j['recipient']),
      profileImageId: _refId(j['profileImage']),
    );
  }
}
