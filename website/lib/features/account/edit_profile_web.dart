import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/layout.dart';
import '../apply/address_section.dart';

/// Asks before throwing away unsaved profile or password edits.
Future<bool> confirmDiscardProfile(BuildContext context) =>
    confirmDialog(context, title: 'Discard changes?', message: 'Your changes have not been saved.', confirm: 'Discard');

// ---------------------------------------------------------------- Edit profile

/// Website Edit Profile form: avatar (preview before saving), username, email,
/// mobile number and, for donors and recipients, the residential address.
/// Only changed fields are sent. Errors show after the first Save and clear as
/// each field is corrected. [onDirtyChanged] reports unsaved edits to the page.
class EditProfileForm extends StatefulWidget {
  const EditProfileForm({super.key, required this.auth, this.onDirtyChanged, this.onSaved});
  final AuthController auth;
  final ValueChanged<bool>? onDirtyChanged;
  final ValueChanged<String>? onSaved;

  @override
  State<EditProfileForm> createState() => _EditProfileFormState();
}

class _EditProfileFormState extends State<EditProfileForm> {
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
  String _savedAddress = '';
  String? _error;
  bool _lastDirty = false;

  UploadFile? _picked;
  bool _removePicture = false;
  final _serverErrors = <String, String>{};

  @override
  void initState() {
    super.initState();
    _load();
    for (final c in [_username, _email, _phone, _address.houseNumber, _address.street, _address.city, _address.barangayText, _address.province]) {
      c.addListener(_changed);
    }
  }

  @override
  void dispose() {
    for (final c in [_username, _email, _phone]) {
      c.dispose();
    }
    _address.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    final d = _dirty;
    if (d != _lastDirty) {
      _lastDirty = d;
      widget.onDirtyChanged?.call(d);
    }
  }

  String _addressKey() => profileAddressBody(_address).toString();
  String _clean(String s) => s.replaceAll(RegExp(r'[\s-]'), '');

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final p = await _api.load();
      if (!mounted) return;
      _fill(p);
    } catch (e) {
      if (mounted) setState(() => _loadError = errorText(e));
    }
  }

  void _fill(AccountProfile p) {
    _profile = p;
    _username.text = p.user.username;
    _email.text = p.user.email ?? '';
    _phone.text = p.user.contactNumber ?? '';
    fillAddressInput(_address, p.address);
    _savedAddress = _addressKey();
    _picked = null;
    _removePicture = false;
    _submitted = false;
    _serverErrors.clear();
    _changed();
  }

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

  FormFieldValidator<String> _check(String field, FormFieldValidator<String> local) => (v) => local(v) ?? _serverErrors[field];

  void _edited(String field) {
    if (_serverErrors.remove(field) != null) setState(() {});
  }

  Future<void> _pickPicture() async {
    final f = await pickImage(context);
    if (f == null || !mounted) return;
    if (f.bytes.length > maxAvatarBytes) {
      setState(() => _error = 'Use an image up to 3 MB.');
      return;
    }
    _picked = f;
    _removePicture = false;
    _error = null;
    _changed();
  }

  Future<void> _cancel() async {
    if (_saving || _profile == null) return;
    if (_dirty && !await confirmDiscardProfile(context)) return;
    if (mounted) setState(() => _error = null);
    _fill(_profile!);
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (!_form.currentState!.validate()) return;
    final changes = _changes;
    if (changes.isEmpty && _picked == null && !_removePicture) return;

    setState(() => _saving = true);
    try {
      // Details first: a failed picture upload must not lose saved details.
      if (changes.isNotEmpty) _profile = await _api.save(changes);
      if (_removePicture) _profile = await _api.removeAvatar();
      if (_picked != null) {
        try {
          _profile = await _api.uploadAvatar(_picked!);
        } catch (e) {
          if (!mounted) return;
          final kept = _picked;
          _fill(_profile!);
          setState(() {
            _picked = kept; // keep the preview so the user can retry
            _saving = false;
            _error = changes.isEmpty
                ? 'The picture could not be uploaded: ${errorText(e)}'
                : 'Your details were saved, but the picture could not be uploaded: ${errorText(e)}';
          });
          _changed();
          return;
        }
      }
      if (!mounted) return;
      _fill(_profile!);
      setState(() => _saving = false);
      widget.onSaved?.call('Profile updated.');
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
    if (_loadError != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ErrorBanner(_loadError!),
        const SizedBox(height: 12),
        Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Try again'))),
      ]);
    }
    final p = _profile;
    if (p == null) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    final hasPicture = !_removePicture && (_picked != null || p.user.profileImageId != null);
    final theme = Theme.of(context);

    final avatar = Column(mainAxisSize: MainAxisSize.min, children: [
      ProfileAvatar(api: widget.auth.api, user: _removePicture ? _withoutPicture(p.user) : p.user, preview: _picked?.bytes, radius: 48),
      const SizedBox(height: 8),
      Wrap(alignment: WrapAlignment.center, spacing: 4, runSpacing: 4, children: [
        TextButton.icon(
          onPressed: _saving ? null : _pickPicture,
          icon: const Icon(Icons.photo_camera_outlined),
          label: Text(hasPicture ? 'Change picture' : 'Upload picture'),
        ),
        if (hasPicture)
          TextButton.icon(
            onPressed: _saving
                ? null
                : () {
                    if (_picked != null) {
                      _picked = null;
                    } else {
                      _removePicture = true;
                    }
                    _changed();
                  },
            icon: const Icon(Icons.delete_outline, color: MilkLinkColors.error),
            label: Text(_picked != null ? 'Undo' : 'Remove', style: const TextStyle(color: MilkLinkColors.error)),
          ),
      ]),
      if (_picked != null || _removePicture)
        Text(_removePicture ? 'The picture is removed when you save.' : 'Preview. Saved when you save changes.',
            textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
      Text('JPG or PNG, up to 3 MB.', textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
    ]);

    final fields = FormGrid(maxColumns: 2, children: [
      FormSpan(TextFormField(
        controller: _username,
        enabled: !_saving,
        decoration: const InputDecoration(labelText: 'Username *', helperText: '4-40 letters, numbers, . _ -', prefixIcon: Icon(Icons.alternate_email)),
        autocorrect: false,
        autofillHints: const [AutofillHints.username],
        onChanged: (_) => _edited('username'),
        validator: _check('username', Validators.username),
      )),
      FormSpan(TextFormField(
        controller: _phone,
        enabled: !_saving,
        decoration: const InputDecoration(labelText: 'Mobile number *', hintText: '09XXXXXXXXX', prefixIcon: Icon(Icons.phone_outlined)),
        keyboardType: TextInputType.phone,
        maxLength: 13,
        autofillHints: const [AutofillHints.telephoneNumber],
        onChanged: (_) => _edited('contactNumber'),
        validator: _check('contactNumber', Validators.mobileNumber),
      )),
      FormSpan(TextFormField(
        controller: _email,
        enabled: !_saving,
        decoration: const InputDecoration(labelText: 'Email address (optional)', prefixIcon: Icon(Icons.email_outlined)),
        keyboardType: TextInputType.emailAddress,
        autocorrect: false,
        autofillHints: const [AutofillHints.email],
        onChanged: (_) => _edited('email'),
        validator: _check('email', Validators.optionalEmail),
      )),
    ]);

    return Form(
      key: _form,
      autovalidateMode: _submitted ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_saving) const LinearProgressIndicator(),
        if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 12)],
        LayoutBuilder(
          builder: (context, c) => c.maxWidth >= 640
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 200, child: avatar),
                  const SizedBox(width: 24),
                  Expanded(child: fields),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Center(child: avatar), const SizedBox(height: 16), fields]),
        ),
        const SizedBox(height: 8),
        if (p.addressEditable)
          AbsorbPointer(
            absorbing: _saving,
            child: AddressSection(address: _address, lang: Lang.en, showProvince: true, onChanged: _changed),
          )
        else
          const InfoBanner('Staff and admin accounts have no residential address on record.'),
        const SizedBox(height: 16),
        Wrap(spacing: 12, runSpacing: 8, children: [
          FilledButton(
            onPressed: _saving || !_dirty ? null : _save,
            child: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('Save changes'),
          ),
          OutlinedButton(onPressed: _saving || !_dirty ? null : _cancel, child: const Text('Cancel')),
        ]),
      ]),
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

/// Separate Change Password form: current, new and confirm, each with show/hide.
class ChangePasswordForm extends StatefulWidget {
  const ChangePasswordForm({super.key, required this.auth, this.onDirtyChanged, this.onSaved});
  final AuthController auth;
  final ValueChanged<bool>? onDirtyChanged;
  final ValueChanged<String>? onSaved;

  @override
  State<ChangePasswordForm> createState() => _ChangePasswordFormState();
}

class _ChangePasswordFormState extends State<ChangePasswordForm> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _saving = false;
  bool _submitted = false;
  bool _lastDirty = false;
  String? _currentError;
  String? _currentErrorFor;
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final c in [_current, _next, _confirm]) {
      c.addListener(_changed);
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

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (_dirty != _lastDirty) {
      _lastDirty = _dirty;
      widget.onDirtyChanged?.call(_dirty);
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.auth.changePassword(_current.text, _next.text);
      if (!mounted) return;
      _current.clear();
      _next.clear();
      _confirm.clear();
      setState(() {
        _saving = false;
        _submitted = false;
      });
      _form.currentState?.reset();
      widget.onSaved?.call('Password changed. Other devices were signed out.');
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
    return Form(
      key: _form,
      autovalidateMode: _submitted ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
      child: AutofillGroup(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_saving) const LinearProgressIndicator(),
          if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 12)],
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
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: _saving ? null : _submit,
              child: _saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Change password'),
            ),
          ),
        ]),
      ),
    );
  }
}
