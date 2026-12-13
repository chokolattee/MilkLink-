import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../auth/app_user.dart';
import '../auth/auth_controller.dart';
import '../forms/application_models.dart';
import '../theme/milklink_colors.dart';

/// Largest profile picture the backend accepts (config/fileCategories.js).
const maxAvatarBytes = 3 * 1024 * 1024;

/// The signed-in user's own profile, from GET /account/me: the account plus
/// the residential address kept on the linked donor or recipient record.
/// Staff and admin accounts have no address on record ([addressEditable] false).
class AccountProfile {
  AccountProfile({required this.user, required this.address, required this.addressEditable});

  final AppUser user;
  final Map<String, dynamic>? address;
  final bool addressEditable;

  factory AccountProfile.fromJson(Map<String, dynamic> j) => AccountProfile(
        user: AppUser.fromJson(j),
        address: j['address'] is Map ? Map<String, dynamic>.from(j['address'] as Map) : null,
        addressEditable: j['addressEditable'] == true,
      );

  /// One line for display, e.g. "12 Rizal St., Brgy. Kapitolyo, Pasig City".
  String get addressLine {
    final a = address;
    if (a == null) return '';
    final parts = [
      [a['houseNumber'], a['street']].where((x) => x != null && '$x'.trim().isNotEmpty).join(' '),
      a['barangay'],
      a['city'],
      a['province'],
    ].where((x) => x != null && '$x'.trim().isNotEmpty).map((x) => '$x'.trim());
    return parts.join(', ');
  }
}

/// Fills an [AddressInput] (the application address form) from a stored address.
void fillAddressInput(AddressInput input, Map<String, dynamic>? a) {
  if (a == null) return;
  final inPasig = a['outsidePasig'] != true;
  input.inPasig = inPasig;
  input.houseNumber.text = '${a['houseNumber'] ?? ''}';
  input.street.text = '${a['street'] ?? ''}';
  if (inPasig) {
    final d = '${a['district'] ?? ''}';
    final b = '${a['barangay'] ?? ''}';
    input.district = d.isEmpty ? null : d;
    input.barangay = b.isEmpty ? null : b;
  } else {
    input.city.text = '${a['city'] ?? ''}';
    input.barangayText.text = '${a['barangay'] ?? ''}';
    input.province.text = '${a['province'] ?? ''}';
  }
}

/// Request body for the address in PATCH /account/me.
Map<String, dynamic> profileAddressBody(AddressInput input) => {
      'outsidePasig': input.inPasig == false,
      ...input.toJson(),
      if (input.inPasig == false) 'province': input.province.text.trim(),
    };

/// Own-account calls. The backend only ever changes the signed-in user.
class ProfileApi {
  ProfileApi(this.auth);
  final AuthController auth;
  ApiClient get _api => auth.api;

  Future<AccountProfile> load() async => _apply((await _api.get('/account/me')).data);

  /// Saves only the given fields (username, email, contactNumber, address).
  Future<AccountProfile> save(Map<String, dynamic> changes) async => _apply((await _api.patch('/account/me', body: changes)).data);

  /// Uploads a new picture. The old one is removed by the backend only after
  /// the new one is stored, so a failed upload keeps the current picture.
  Future<AccountProfile> uploadAvatar(UploadFile file) async {
    await _api.multipart('/account/me/profile-image', fields: const {}, files: [file]);
    AvatarCache.clear();
    return load();
  }

  Future<AccountProfile> removeAvatar() async {
    final p = _apply((await _api.delete('/account/me/profile-image')).data);
    AvatarCache.clear();
    return p;
  }

  AccountProfile _apply(dynamic data) {
    final json = Map<String, dynamic>.from(data as Map);
    // Keep the session user (header, menus, hub) in step with the saved profile.
    auth.updateUser(json);
    return AccountProfile.fromJson(json);
  }
}

/// Short-lived signed links for profile pictures. Each link the backend
/// issues is audited, so one is reused until shortly before it expires.
class AvatarCache {
  AvatarCache._();
  static final _links = <String, (String, DateTime)>{};

  static void clear() => _links.clear();

  static Future<String?> url(ApiClient api, String fileId) async {
    final hit = _links[fileId];
    if (hit != null && hit.$2.isAfter(DateTime.now().add(const Duration(seconds: 30)))) return hit.$1;
    try {
      final d = (await api.get('/files/$fileId/access')).data as Map;
      final url = d['url']?.toString();
      if (url == null || url.isEmpty) return null;
      final expires = DateTime.tryParse('${d['expiresAt']}')?.toLocal() ?? DateTime.now().add(const Duration(minutes: 5));
      _links[fileId] = (url, expires);
      return url;
    } catch (_) {
      return null;
    }
  }
}

/// Round profile picture. Shows [preview] bytes when given (a picked image
/// not yet saved), else the stored picture, else the user's initial.
class ProfileAvatar extends StatefulWidget {
  const ProfileAvatar({super.key, required this.api, required this.user, this.radius = 40, this.preview});
  final ApiClient api;
  final AppUser user;
  final double radius;
  final Uint8List? preview;

  @override
  State<ProfileAvatar> createState() => _ProfileAvatarState();
}

class _ProfileAvatarState extends State<ProfileAvatar> {
  String? _url;
  String? _loadedFor;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ProfileAvatar old) {
    super.didUpdateWidget(old);
    if (old.user.profileImageId != widget.user.profileImageId) _load();
  }

  Future<void> _load() async {
    final id = widget.user.profileImageId;
    _loadedFor = id;
    if (id == null) {
      if (mounted) setState(() => _url = null);
      return;
    }
    final url = await AvatarCache.url(widget.api, id);
    if (mounted && _loadedFor == id) setState(() => _url = url);
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.user.fullName.trim();
    final initial = name.isEmpty ? '?' : name[0].toUpperCase();
    ImageProvider? image;
    if (widget.preview != null) {
      image = MemoryImage(widget.preview!);
    } else if (_url != null && widget.user.profileImageId != null) {
      image = NetworkImage(_url!);
    }
    return CircleAvatar(
      radius: widget.radius,
      backgroundColor: MilkLinkColors.primary,
      foregroundImage: image,
      // A broken or expired link falls back to the initial.
      onForegroundImageError: image == null ? null : (_, __) {},
      child: Text(initial, style: TextStyle(color: Colors.white, fontSize: widget.radius * 0.8, fontWeight: FontWeight.w600)),
    );
  }
}
