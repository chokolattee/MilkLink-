import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

class WizardPage {
  WizardPage(this.builder);
  final Widget Function(BuildContext context) builder;
  final formKey = GlobalKey<FormState>();
}

/// Website application frame: branded top bar, step list on the left, the
/// current page in a wide card, and Back / Next in the card footer.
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
    return Scaffold(
      backgroundColor: MilkLinkColors.background,
      body: Column(children: [
        ApplicationTopBar(title: title, onClose: _confirmExit),
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: _result != null
                    ? Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 640),
                          child: _SubmittedView(service: widget.service, lang: lang, result: _result!, onDone: widget.onExit),
                        ),
                      )
                    : LayoutBuilder(builder: (context, c) {
                        // Tablet windows put the steps above the card instead of beside it.
                        final side = c.maxWidth >= 900;
                        final steps = _StepList(titles: widget.stepTitles, current: _page, vertical: side);
                        if (!side) {
                          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [steps, const SizedBox(height: 20), _form()]);
                        }
                        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          SizedBox(width: 280, child: steps),
                          const SizedBox(width: 32),
                          Expanded(child: _form()),
                        ]);
                      }),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _form() {
    final last = _page == widget.pages.length - 1;
    final page = widget.pages[_page];
    return Card(
      elevation: 2,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(40, 32, 40, 32),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            S.t('pageOf', lang, {'a': '${_page + 1}', 'b': '${widget.pages.length}'}),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          Text(widget.stepTitles[_page], style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 16),
          // A key per page keeps each page's form state separate.
          Form(
            key: page.formKey,
            autovalidateMode: _attempted.contains(_page) ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
            onChanged: _onFormChanged,
            child: KeyedSubtree(key: ValueKey('page-$_page'), child: page.builder(context)),
          ),
          if (_error != null) ErrorBanner(_error!),
          ..._fieldErrors.map((e) => Text('• $e', style: const TextStyle(color: MilkLinkColors.error, fontSize: 12))),
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 20),
          Row(children: [
            if (_page > 0)
              OutlinedButton.icon(
                onPressed: _busy ? null : _back,
                icon: const Icon(Icons.arrow_back),
                label: Text(S.t('back', lang)),
                style: OutlinedButton.styleFrom(minimumSize: const Size(140, 48)),
              ),
            const Spacer(),
            if (!last)
              FilledButton.icon(
                onPressed: _next,
                icon: const Icon(Icons.arrow_forward),
                label: Text(S.t('next', lang)),
                style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
              ),
            if (last)
              FilledButton(
                onPressed: _busy ? null : _submit,
                style: FilledButton.styleFrom(minimumSize: const Size(200, 48)),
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

/// White website bar above application pages: brand on the left, exit on the right.
class ApplicationTopBar extends StatelessWidget {
  const ApplicationTopBar({super.key, required this.title, required this.onClose});
  final String title;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 80,
      padding: const EdgeInsets.symmetric(horizontal: 40),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: MilkLinkColors.cardBorder)),
      ),
      child: Row(children: [
        MilkLinkAssets.logo(height: 44),
        const SizedBox(width: 12),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('MilkLink', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: MilkLinkColors.primary)),
          ]),
        ),
        const SizedBox(width: 16),
        OutlinedButton.icon(onPressed: onClose, icon: const Icon(Icons.close), label: const Text('Exit / Lumabas')),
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
      backgroundColor: MilkLinkColors.background,
      body: Column(children: [
        ApplicationTopBar(title: '', onClose: onExit),
        Expanded(child: ResponsiveCenter(maxWidth: 640, padding: const EdgeInsets.all(40), child: ErrorBanner(message))),
      ]),
    );
  }
}

class _StepList extends StatelessWidget {
  const _StepList({required this.titles, required this.current, required this.vertical});
  final List<String> titles;
  final int current;
  final bool vertical;

  Widget _dot(int i) => CircleAvatar(
        radius: 14,
        backgroundColor: i < current ? MilkLinkColors.success : (i == current ? MilkLinkColors.primary : Colors.grey.shade300),
        child: i < current
            ? const Icon(Icons.check, size: 16, color: Colors.white)
            : Text('${i + 1}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: i == current ? Colors.white : Colors.black54)),
      );

  @override
  Widget build(BuildContext context) {
    if (!vertical) {
      return Row(children: [
        for (var i = 0; i < titles.length; i++) ...[
          if (i > 0) Expanded(child: Container(height: 2, color: i <= current ? MilkLinkColors.primary : Colors.grey.shade300)),
          Tooltip(message: titles[i], child: _dot(i)),
        ],
      ]);
    }
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(children: [
          for (var i = 0; i < titles.length; i++)
            ListTile(
              leading: _dot(i),
              title: Text(
                titles[i],
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: i == current ? FontWeight.w700 : FontWeight.w500, color: i == current ? MilkLinkColors.primary : null),
              ),
              selected: i == current,
              selectedTileColor: MilkLinkColors.paleBlue.withValues(alpha: 0.5),
            ),
        ]),
      ),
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
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Icon(Icons.check_circle, color: MilkLinkColors.success, size: 64),
          const SizedBox(height: 12),
          Text(S.t('submittedTitle', lang), textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 8),
          Text(S.t('submittedBody', lang), textAlign: TextAlign.center),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: MilkLinkColors.paleBlue.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(MilkLinkRadii.lg)),
            child: Column(children: [
              Text(S.t('referenceNumber', lang)),
              SelectableText(widget.result['referenceNumber'].toString(), style: Theme.of(context).textTheme.headlineMedium),
            ]),
          ),
          const SizedBox(height: 20),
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
        ]),
      ),
    );
  }
}
