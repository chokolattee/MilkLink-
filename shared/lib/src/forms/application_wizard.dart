import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api_client.dart';
import '../assets.dart';
import '../theme/milklink_colors.dart';
import '../ui/widgets.dart';
import 'contract.dart';
import 'strings.dart';

class WizardPage {
  WizardPage(this.builder);
  final Widget Function(BuildContext context) builder;
  final formKey = GlobalKey<FormState>();
}

/// Multi-page form frame: language switch, page validation, retry-safe submit,
/// and the confirmation view with the signed PDF.
class ApplicationWizard extends StatefulWidget {
  const ApplicationWizard({
    super.key,
    required this.kind,
    required this.api,
    required this.lang,
    required this.onLangChanged,
    required this.pages,
    required this.buildSubmission,
    required this.onExit,
  });

  final String kind; // donor | recipient
  final ApiClient api;
  final Lang lang;
  final ValueChanged<Lang> onLangChanged;
  final List<WizardPage> pages;

  /// Returns the JSON payload and files, or null if something is missing.
  final ({Map<String, dynamic> data, List<UploadFile> files})? Function() buildSubmission;
  final VoidCallback onExit;

  @override
  State<ApplicationWizard> createState() => _ApplicationWizardState();
}

class _ApplicationWizardState extends State<ApplicationWizard> {
  int _page = 0;
  bool _busy = false;
  String? _error;
  List<String> _fieldErrors = const [];
  Map<String, dynamic>? _result;
  final _scroll = ScrollController();

  // One key per form session: retries after a failure reuse it, so the
  // backend returns the same application instead of creating a duplicate.
  final String _submissionKey = uuidV4();

  Lang get lang => widget.lang;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _top() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  bool _validateCurrent() {
    final ok = widget.pages[_page].formKey.currentState?.validate() ?? true;
    setState(() => _error = ok ? null : S.t('fixErrors', lang));
    return ok;
  }

  void _onFormChanged() {
    if (_error == S.t('fixErrors', lang)) {
      final ok = widget.pages[_page].formKey.currentState?.validate() ?? true;
      if (ok) setState(() => _error = null);
    }
  }

  void _next() {
    if (!_validateCurrent()) return;
    setState(() => _page += 1);
    _top();
  }

  void _back() {
    setState(() {
      _page -= 1;
      _error = null;
    });
    _top();
  }

  Future<void> _confirmExit() async {
    if (_result != null) {
      widget.onExit();
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leave Application? / Aalis sa Aplikasyon?'),
        content: const Text('Unsaved progress will be lost. / Mawawala ang hindi na-save na impormasyon.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(S.t('back', lang))),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Leave / Umalis')),
        ],
      ),
    );
    if (ok == true) widget.onExit();
  }

  Future<void> _submit() async {
    if (!_validateCurrent()) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Submit Application? / Ipasa ang Aplikasyon?'),
        content: const Text('Please confirm all information is accurate before submitting. / Kumpirmahin na tama ang lahat ng impormasyon bago ipasa.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(S.t('back', lang))),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(S.t('submit', lang))),
        ],
      ),
    );
    if (confirmed != true) return;
    final submission = widget.buildSubmission();
    if (submission == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _fieldErrors = const [];
    });
    try {
      final r = await widget.api.multipart(
        '/${widget.kind}-applications',
        fields: {'data': jsonEncode(submission.data)},
        files: submission.files,
        auth: false,
        headers: {'Idempotency-Key': _submissionKey},
      );
      setState(() => _result = Map<String, dynamic>.from(r.data as Map));
      _top();
    } on ApiException catch (e) {
      setState(() {
        _error = '${S.t('submitFailed', lang)}\n${e.message}';
        _fieldErrors = e.fieldErrors.entries.map((x) => '${x.key}: ${x.value}').toList();
      });
    } catch (e) {
      setState(() => _error = '${S.t('submitFailed', lang)}\n${errorText(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = S.t(widget.kind == 'donor' ? 'donorApplication' : 'recipientApplication', lang);
    return Scaffold(
      appBar: AppBar(
        // Forms are always bilingual, so there is no language toggle.
        title: Text(title, maxLines: 2, softWrap: true, style: const TextStyle(fontSize: 16)),
        leading: IconButton(icon: const Icon(Icons.close), onPressed: _confirmExit),
      ),
      body: SingleChildScrollView(
        controller: _scroll,
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: ResponsiveCenter(
          maxWidth: 920,
          child: _result != null ? _SubmittedView(kind: widget.kind, api: widget.api, lang: lang, result: _result!, onDone: widget.onExit) : _form(),
        ),
      ),
    );
  }

  Widget _stepProgress() {
    return Row(
      children: [
        for (var i = 0; i < widget.pages.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 2,
                color: i <= _page ? Theme.of(context).colorScheme.primary : Colors.grey.shade300,
              ),
            ),
          CircleAvatar(
            radius: 14,
            backgroundColor: i < _page
                ? MilkLinkColors.success
                : i == _page
                    ? Theme.of(context).colorScheme.primary
                    : Colors.grey.shade300,
            child: i < _page
                ? const Icon(Icons.check, size: 16, color: Colors.white)
                : Text(
                    '${i + 1}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: i == _page ? Colors.white : Colors.black54),
                  ),
          ),
        ],
      ],
    );
  }

  Widget _form() {
    final last = _page == widget.pages.length - 1;
    final page = widget.pages[_page];
    final isWide = MediaQuery.sizeOf(context).width >= 600;
    return Card(
      elevation: isWide ? 2 : 0,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: EdgeInsets.all(isWide ? 28 : 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _stepProgress(),
          const SizedBox(height: 8),
          Text(
            S.t('pageOf', lang, {'a': '${_page + 1}', 'b': '${widget.pages.length}'}),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 16),
          // A key per page keeps each page's form state separate.
          Form(
            key: page.formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            onChanged: _onFormChanged,
            child: KeyedSubtree(key: ValueKey('page-$_page'), child: page.builder(context)),
          ),
          if (_error != null) ErrorBanner(_error!),
          ..._fieldErrors.map((e) => Text('• $e', style: const TextStyle(color: MilkLinkColors.error, fontSize: 12))),
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 16),
          Row(children: [
            if (_page > 0) OutlinedButton(onPressed: _busy ? null : _back, child: Text(S.t('back', lang))),
            const Spacer(),
            if (!last) ElevatedButton(onPressed: _next, child: Text(S.t('next', lang))),
            if (last)
              ElevatedButton(
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? Row(mainAxisSize: MainAxisSize.min, children: [
                        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                        const SizedBox(width: 8),
                        Text(S.t('submitting', lang)),
                      ])
                    : Text(S.t('submit', lang)),
              ),
          ]),
        ]),
      ),
    );
  }
}

/// Confirmation with reference number and access to the signed PDF.
class _SubmittedView extends StatefulWidget {
  const _SubmittedView({required this.kind, required this.api, required this.lang, required this.result, required this.onDone});
  final String kind;
  final ApiClient api;
  final Lang lang;
  final Map<String, dynamic> result;
  final VoidCallback onDone;

  @override
  State<_SubmittedView> createState() => _SubmittedViewState();
}

class _SubmittedViewState extends State<_SubmittedView> {
  late String _pdfStatus = widget.result['pdfStatus']?.toString() ?? 'Pending';
  bool _busy = false;
  String? _error;

  Map<String, String> get _headers => {'X-Applicant-Token': widget.result['applicantToken'].toString()};
  String get _base => '/${widget.kind}-applications/${widget.result['applicationId']}';

  Future<void> _open() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.api.get('$_base/pdf', query: {'download': 'true'}, auth: false, headers: _headers);
      final url = (r.data as Map)['url'].toString();
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } on ApiException catch (e) {
      setState(() {
        _error = e.message;
        if (e.code == 'PDF_NOT_READY') _pdfStatus = (e.details is Map ? e.details['pdfStatus'] : null)?.toString() ?? _pdfStatus;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _retry() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.api.post('$_base/pdf/retry', auth: false, headers: _headers);
      setState(() => _pdfStatus = (r.data as Map)['pdfStatus'].toString());
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.lang;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 16),
      Center(child: MilkLinkAssets.logo(height: 90)),
      const SizedBox(height: 16),
      const Icon(Icons.check_circle, color: MilkLinkColors.success, size: 56),
      Text(S.t('submittedTitle', lang), textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 8),
      Text(S.t('submittedBody', lang), textAlign: TextAlign.center),
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Text(S.t('referenceNumber', lang)),
            SelectableText(widget.result['referenceNumber'].toString(), style: Theme.of(context).textTheme.headlineMedium),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      if (_error != null) ErrorBanner(_error!),
      if (_pdfStatus == 'Generated') ...[
        InfoBanner(S.t('pdfLinkNote', lang)),
        PrimaryButton(label: S.t('downloadPdf', lang), loading: _busy, onPressed: _open),
      ] else ...[
        InfoBanner(S.t('pdfPending', lang), color: MilkLinkColors.warning),
        PrimaryButton(label: S.t('retryPdf', lang), loading: _busy, onPressed: _retry),
      ],
      const SizedBox(height: 12),
      OutlinedButton(onPressed: widget.onDone, child: Text(S.t('done', lang))),
      const SizedBox(height: 32),
    ]);
  }
}
