import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/mobile_dialogs.dart';
import '../../components/mobile_records.dart';
import '../apply/address_section.dart';

/// Opens Edit Profile as a full screen. Returns true when something was saved.
Future<bool> openEditProfile(BuildContext context, AuthController auth) async {
  final saved = await Navigator.of(context, rootNavigator: true)
      .push<bool>(MaterialPageRoute(builder: (_) => EditProfileMobile(auth: auth)));
  return saved == true;
}

/// Opens Change Password as a full screen.
Future<void> openChangePassword(BuildContext context, AuthController auth) =>
    Navigator.of(context, rootNavigator: true).push<void>(MaterialPageRoute(builder: (_) => ChangePasswordMobile(auth: auth)));

/// Asks before leaving a form with unsaved changes.
Future<bool> _confirmDiscard(BuildContext context) => showConfirmSheet(context,
    title: 'Discard changes?', message: 'Your changes have not been saved.', confirm: 'Discard', destructive: true);

// ---------------------------------------------------------------- Edit profile

/// Avatar, username, email, mobile number and (for donors and recipients) the
/// residential address. Only changed fields are sent. Errors appear after the
/// first Save attempt and clear as each field is corrected.
class EditProfileMobile extends StatefulWidget {
  const EditProfileMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<EditProfileMobile> createState() => _EditProfileMobileState();
}

class _EditProfileMobileState extends State<EditProfileMobile> {
  late final ProfileApi _api = ProfileApi(widget.auth);
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _address = AddressInput();

  AccountProfile? _profile;
  String? _loadError;
  bool _saving = false;
  bool _submitted = false;
  String _savedAddress = ''; // address as loaded, to detect edits
  String? _error;

  UploadFile? _picked; // new picture, not yet saved
  bool _removePicture = false;
  final _serverErrors = <String, String>{};

  @override
  void initState() {
    super.initState();
    _load();
    // Rebuild on typing so Save/discard checks see every change, address included.
    for (final c in [_username, _email, _phone, _address.houseNumber, _address.street, _address.city, _address.barangayText, _address.province]) {
      c.addListener(() => setState(() {}));
    }
  }

  String _addressKey() => profileAddressBody(_address).toString();

  @override
  void dispose() {
    for (final c in [_username, _email, _phone]) {
      c.dispose();
    }
    _address.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final p = await _api.load();
      if (!mounted) return;
      _username.text = p.user.username;
      _email.text = p.user.email ?? '';
      _phone.text = p.user.contactNumber ?? '';
      fillAddressInput(_address, p.address);
      _savedAddress = _addressKey();
      setState(() => _profile = p);
    } catch (e) {
      if (mounted) setState(() => _loadError = errorText(e));
    }
  }

  String _clean(String s) => s.replaceAll(RegExp(r'[\s-]'), '');

  /// Only the fields that differ from the saved profile.
  Map<String, dynamic> get _changes {
    final p = _profile!;
    final u = p.user;
    return {
      if (_username.text.trim().toLowerCase() != u.username) 'username': _username.text.trim().toLowerCase(),
      if (_email.text.trim().toLowerCase() != (u.email ?? '')) 'email': _email.text.trim(),
      if (_clean(_phone.text) != _clean(u.contactNumber ?? '')) 'contactNumber': _clean(_phone.text),
      if (p.addressEditable && _address.inPasig != null && _addressKey() != _savedAddress) 'address': profileAddressBody(_address),
    };
  }

  bool get _dirty => _profile != null && (_changes.isNotEmpty || _picked != null || _removePicture);

  /// Validator that also shows a server message (e.g. username taken) until the field changes.
  FormFieldValidator<String> _check(String field, FormFieldValidator<String> local) => (v) => local(v) ?? _serverErrors[field];

  void _edited(String field) {
    if (_serverErrors.remove(field) != null) setState(() {});
  }

  Future<void> _pickPicture() async {
    final f = await pickImage(context);
    if (f == null || !mounted) return;
    if (f.bytes.length > maxAvatarBytes) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Use an image up to 3 MB.')));
      return;
    }
    setState(() {
      _picked = f;
      _removePicture = false;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (!_form.currentState!.validate()) return;
    final changes = _changes;
    if (changes.isEmpty && _picked == null && !_removePicture) {
      Navigator.of(context).pop(false);
      return;
    }

    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      // Details first: a failed picture upload must not lose saved details.
      if (changes.isNotEmpty) _profile = await _api.save(changes);
      if (_removePicture) _profile = await _api.removeAvatar();
      if (_picked != null) {
        try {
          _profile = await _api.uploadAvatar(_picked!);
        } catch (e) {
          if (!mounted) return;
          setState(() {
            _saving = false;
            _error = changes.isEmpty
                ? 'The picture could not be uploaded: ${errorText(e)}'
                : 'Your details were saved, but the picture could not be uploaded: ${errorText(e)}';
          });
          return;
        }
      }
      if (!mounted) return;
      _picked = null;
      _removePicture = false;
      _savedAddress = _addressKey();
      messenger.showSnackBar(const SnackBar(content: Text('Profile updated.')));
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _serverErrors
          ..clear()
          ..addAll(e.fieldErrors);
        _error = e.message;
      });
      _form.currentState!.validate();
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_dirty || _saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard(context) && context.mounted) Navigator.of(context).pop(false);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Edit profile')),
        body: SafeArea(child: _body()),
      ),
    );
  }

  Widget _body() {
    if (_loadError != null) {
      return ListView(padding: const EdgeInsets.all(MilkLinkSpacing.md), children: [
        ErrorBanner(_loadError!),
        const SizedBox(height: 12),
        OutlinedButton.icon(style: wideOutlined, onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Try again')),
      ]);
    }
    final p = _profile;
    if (p == null) return const Center(child: CircularProgressIndicator());
    final hasPicture = !_removePicture && (_picked != null || p.user.profileImageId != null);

    return Form(
      key: _form,
      autovalidateMode: _submitted ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        // Bottom room keeps Save and Cancel clear of the floating assistant button.
        padding: const EdgeInsets.fromLTRB(MilkLinkSpacing.md, MilkLinkSpacing.md, MilkLinkSpacing.md, 160),
        children: [
          if (_saving) const LinearProgressIndicator(),
          if (_error != null) ErrorBanner(_error!),
          Center(
            child: ProfileAvatar(
              api: widget.auth.api,
              user: _removePicture ? _withoutPicture(p.user) : p.user,
              preview: _picked?.bytes,
              radius: 48,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 4, children: [
            TextButton.icon(
              onPressed: _saving ? null : _pickPicture,
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(hasPicture ? 'Change picture' : 'Add picture'),
            ),
            if (hasPicture)
              TextButton.icon(
                onPressed: _saving
                    ? null
                    : () => setState(() {
                          if (_picked != null) {
                            _picked = null; // undo the unsaved pick
                          } else {
                            _removePicture = true;
                          }
                        }),
                icon: const Icon(Icons.delete_outline, color: MilkLinkColors.error),
                label: const Text('Remove', style: TextStyle(color: MilkLinkColors.error)),
              ),
          ]),
          if (_picked != null || _removePicture)
            Text(_removePicture ? 'The picture is removed when you save.' : 'Preview. The picture is saved when you save.',
                textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: MilkLinkSpacing.md),
          TextFormField(
            controller: _username,
            enabled: !_saving,
            decoration: const InputDecoration(labelText: 'Username *', helperText: 'Used to sign in. 4-40 letters, numbers, . _ -'),
            autocorrect: false,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.username],
            onChanged: (_) => _edited('username'),
            validator: _check('username', Validators.username),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _email,
            enabled: !_saving,
            decoration: const InputDecoration(labelText: 'Email address (optional)'),
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.email],
            onChanged: (_) => _edited('email'),
            validator: _check('email', Validators.optionalEmail),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _phone,
            enabled: !_saving,
            decoration: const InputDecoration(labelText: 'Mobile number *', hintText: '09XXXXXXXXX'),
            keyboardType: TextInputType.phone,
            maxLength: 13, // 11 digits plus optional spaces or dashes
            autofillHints: const [AutofillHints.telephoneNumber],
            onChanged: (_) => _edited('contactNumber'),
            validator: _check('contactNumber', Validators.mobileNumber),
          ),
          if (p.addressEditable) ...[
            const SizedBox(height: 4),
            AbsorbPointer(
              absorbing: _saving,
              child: AddressSection(
                address: _address,
                lang: Lang.en,
                showProvince: true,
                onChanged: () => setState(() {}),
              ),
            ),
          ] else ...[
            const SizedBox(height: 4),
            const InfoBanner('Staff and admin accounts have no residential address on record.'),
          ],
          const SizedBox(height: MilkLinkSpacing.md),
          FilledButton(
            style: wideButton,
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('Save changes'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(style: wideOutlined, onPressed: _saving ? null : () => Navigator.of(context).maybePop(), child: const Text('Cancel')),
        ],
      ),
    );
  }

  AppUser _withoutPicture(AppUser u) => AppUser(
        id: u.id,
        fullName: u.fullName,
        username: u.username,
        role: u.role,
        accountStatus: u.accountStatus,
        permissions: u.permissions,
        mustChangePassword: u.mustChangePassword,
        activationRequired: u.activationRequired,
        emailNotificationsEnabled: u.emailNotificationsEnabled,
      );
}

// ------------------------------------------------------------- Change password

class ChangePasswordMobile extends StatefulWidget {
  const ChangePasswordMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<ChangePasswordMobile> createState() => _ChangePasswordMobileState();
}

class _ChangePasswordMobileState extends State<ChangePasswordMobile> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _saving = false;
  bool _submitted = false;
  String? _currentError; // from the server: wrong current password
  String? _currentErrorFor; // the value it was given for; editing clears it
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final c in [_current, _next, _confirm]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_current, _next, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _dirty => _current.text.isNotEmpty || _next.text.isNotEmpty || _confirm.text.isNotEmpty;

  Future<void> _submit() async {
    if (_saving) return;
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.auth.changePassword(_current.text, _next.text);
      if (!mounted) return;
      _current.clear();
      _next.clear();
      _confirm.clear();
      messenger.showSnackBar(const SnackBar(content: Text('Password changed. Other devices were signed out.')));
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      final msg = errorText(e);
      setState(() {
        _saving = false;
        if (msg.toLowerCase().contains('current password')) {
          _currentError = msg;
          _currentErrorFor = _current.text;
        } else {
          _error = msg;
        }
      });
      _form.currentState!.validate();
    }
  }

  @override
  Widget build(BuildContext context) {
    final username = widget.auth.user?.username;
    return PopScope(
      canPop: !_dirty || _saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard(context) && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Change password')),
        body: SafeArea(
          child: Form(
            key: _form,
            autovalidateMode: _submitted ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
            child: AutofillGroup(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(MilkLinkSpacing.md, MilkLinkSpacing.md, MilkLinkSpacing.md, 160),
                children: [
                  if (_saving) const LinearProgressIndicator(),
                  if (_error != null) ErrorBanner(_error!),
                  const InfoBanner('Changing your password signs you out on your other devices.'),
                  PasswordField(
                    controller: _current,
                    label: 'Current password *',
                    autofillHints: const [AutofillHints.password],
                    validator: (v) => Validators.required(v, 'Current password') ?? (v == _currentErrorFor ? _currentError : null),
                  ),
                  const SizedBox(height: 12),
                  PasswordField(
                    controller: _next,
                    label: 'New password *',
                    autofillHints: const [AutofillHints.newPassword],
                    validator: (v) {
                      final p = Validators.passwordProblems(v ?? '', username: username);
                      if (p.isNotEmpty) return 'Needs: ${p.join(', ')}';
                      if (v == _current.text) return 'Use a password different from your current one';
                      return null;
                    },
                  ),
                  const SizedBox(height: 4),
                  Text('At least 10 characters with an uppercase letter, a lowercase letter and a number.', style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 12),
                  PasswordField(
                    controller: _confirm,
                    label: 'Confirm new password *',
                    autofillHints: const [AutofillHints.newPassword],
                    validator: (v) => (v ?? '').isEmpty ? 'Confirm your new password' : (v == _next.text ? null : 'Passwords do not match'),
                  ),
                  const SizedBox(height: MilkLinkSpacing.md),
                  FilledButton(
                    style: wideButton,
                    onPressed: _saving ? null : _submit,
                    child: _saving
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Change password'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(style: wideOutlined, onPressed: _saving ? null : () => Navigator.of(context).maybePop(), child: const Text('Cancel')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
