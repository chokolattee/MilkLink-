import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

class WizardPage {
  WizardPage(this.builder);
  final Widget Function(BuildContext context) builder;
  final formKey = GlobalKey<FormState>();
}

/// Android application frame: app bar with a progress strip, one scrolling
/// column of fields, and Back / Next pinned above the system navigation bar.
/// Submission, retries and the PDF go through the shared [ApplicationService].
class ApplicationWizard extends StatefulWidget {
  const ApplicationWizard({
    super.key,
    required this.kind,
    required this.service,
    required this.lang,
    required this.pages,
    required this.stepTitles,
    required this.buildSubmission,
    required this.onExit,
  });

  final String kind; // donor | recipient
  final ApplicationService service;
  final Lang lang;
  final List<WizardPage> pages;
  final List<String> stepTitles;

  /// Returns the JSON payload and files, or null if something is missing.
  final ApplicationSubmission? Function() buildSubmission;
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

  Lang get lang => widget.lang;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _top() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// Pages where Next or Submit was pressed. Fields stay quiet while the user
  /// types until then; afterwards each field re-checks as it is corrected.
  final Set<int> _attempted = {};

  bool _validateCurrent() {
    _attempted.add(_page);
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
      final r = await widget.service.submit(submission);
      setState(() => _result = r);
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
    final done = _result != null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit();
      },
      child: Scaffold(
        appBar: AppBar(
          // Forms are always bilingual, so there is no language toggle.
          title: Text(title, maxLines: 2, softWrap: true, style: const TextStyle(fontSize: 16)),
          leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: _confirmExit),
          bottom: done
              ? null
              : PreferredSize(
                  preferredSize: const Size.fromHeight(40),
                  child: _ProgressStrip(current: _page, total: widget.pages.length, title: widget.stepTitles[_page], lang: lang),
                ),
        ),
        body: SafeArea(
          bottom: false,
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(MilkLinkSpacing.md, MilkLinkSpacing.md, MilkLinkSpacing.md, MilkLinkSpacing.lg),
            child: done ? _SubmittedView(service: widget.service, lang: lang, result: _result!, onDone: widget.onExit) : _form(),
          ),
        ),
        bottomNavigationBar: done ? null : _actions(),
      ),
    );
  }

  Widget _form() {
    final page = widget.pages[_page];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // A key per page keeps each page's form state separate.
      Form(
        key: page.formKey,
        autovalidateMode: _attempted.contains(_page) ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
        onChanged: _onFormChanged,
        child: KeyedSubtree(key: ValueKey('page-$_page'), child: page.builder(context)),
      ),
      if (_error != null) ErrorBanner(_error!),
      ..._fieldErrors.map((e) => Text('• $e', style: const TextStyle(color: MilkLinkColors.error, fontSize: 12))),
    ]);
  }

  Widget _actions() {
    final last = _page == widget.pages.length - 1;
    return Material(
      color: Colors.white,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(MilkLinkSpacing.md, MilkLinkSpacing.sm, MilkLinkSpacing.md, MilkLinkSpacing.sm),
          child: Row(children: [
            if (_page > 0) ...[
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : _back,
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(minTouchTarget)),
                  child: Text(S.t('back', lang), textAlign: TextAlign.center),
                ),
              ),
              const SizedBox(width: MilkLinkSpacing.sm),
            ],
            Expanded(
              child: FilledButton(
                onPressed: _busy ? null : (last ? _submit : _next),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(minTouchTarget)),
                child: _busy
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text(S.t(last ? 'submit' : 'next', lang), textAlign: TextAlign.center),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _ProgressStrip extends StatelessWidget {
  const _ProgressStrip({required this.current, required this.total, required this.title, required this.lang});
  final int current;
  final int total;
  final String title;
  final Lang lang;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        LinearProgressIndicator(value: (current + 1) / total, minHeight: 4),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: MilkLinkSpacing.md, vertical: 10),
          child: Row(children: [
            Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, color: MilkLinkColors.heading))),
            Text('${current + 1}/$total', style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      ]),
    );
  }
}

/// Shown when the application contract cannot be loaded.
class ApplicationLoadError extends StatelessWidget {
  const ApplicationLoadError({super.key, required this.message, required this.onExit});
  final String message;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: onExit)),
      body: Padding(padding: const EdgeInsets.all(MilkLinkSpacing.md), child: ErrorBanner(message)),
    );
  }
}

/// Confirmation with reference number and access to the signed PDF.
class _SubmittedView extends StatefulWidget {
  const _SubmittedView({required this.service, required this.lang, required this.result, required this.onDone});
  final ApplicationService service;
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

  Future<void> _open() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await openExternalUrl(await widget.service.pdfUrl(widget.result));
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
      final status = await widget.service.retryPdf(widget.result);
      setState(() => _pdfStatus = status);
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
      const SizedBox(height: MilkLinkSpacing.md),
      Center(child: MilkLinkAssets.logo(height: 72)),
      const SizedBox(height: MilkLinkSpacing.md),
      const Icon(Icons.check_circle, color: MilkLinkColors.success, size: 56),
      Text(S.t('submittedTitle', lang), textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: MilkLinkSpacing.sm),
      Text(S.t('submittedBody', lang), textAlign: TextAlign.center),
      const SizedBox(height: MilkLinkSpacing.md),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(MilkLinkSpacing.md),
          child: Column(children: [
            Text(S.t('referenceNumber', lang)),
            SelectableText(widget.result['referenceNumber'].toString(), style: Theme.of(context).textTheme.headlineSmall),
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
      OutlinedButton(
        onPressed: widget.onDone,
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(minTouchTarget)),
        child: Text(S.t('done', lang)),
      ),
      const SizedBox(height: MilkLinkSpacing.xl),
    ]);
  }
}
