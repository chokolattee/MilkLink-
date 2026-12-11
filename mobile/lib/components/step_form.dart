import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

/// One screen of a [StepForm].
class FormStep {
  const FormStep({required this.title, required this.builder, this.subtitle, this.check});
  final String title;
  final String? subtitle;
  final WidgetBuilder builder;

  /// Extra check beyond the step's form fields (for example "attach at least
  /// one document"). Returns an error message, or null when the step is complete.
  final String? Function()? check;
}

/// Long forms split into one section per screen: progress at the top, the
/// section's fields, and Back / Next buttons at the bottom. Next validates the
/// current section only; the last step shows [submitLabel]. Fields keep their
/// values when moving between steps (controllers belong to the caller).
class StepForm extends StatefulWidget {
  const StepForm({
    super.key,
    required this.steps,
    required this.onSubmit,
    this.submitLabel = 'Submit',
    this.submitting = false,
    this.error,
    this.onStepChanged,
  });

  final List<FormStep> steps;
  final Future<void> Function() onSubmit;
  final String submitLabel;
  final bool submitting;

  /// Error from the last submit, shown above the buttons.
  final String? error;
  final ValueChanged<int>? onStepChanged;

  @override
  State<StepForm> createState() => StepFormState();
}

class StepFormState extends State<StepForm> {
  int _index = 0;
  String? _stepError;
  late final List<GlobalKey<FormState>> _keys = [for (final _ in widget.steps) GlobalKey<FormState>()];
  final _scroll = ScrollController();

  int get index => _index;
  bool get _last => _index == widget.steps.length - 1;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _validateCurrent() {
    final formOk = _keys[_index].currentState?.validate() ?? true;
    final extra = widget.steps[_index].check?.call();
    setState(() => _stepError = extra);
    return formOk && extra == null;
  }

  void _go(int i) {
    setState(() {
      _index = i;
      _stepError = null;
    });
    widget.onStepChanged?.call(i);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// Moves to [step] when every earlier step is valid (used by a review screen's "Edit" links).
  void jumpTo(int step) {
    if (step < _index) _go(step);
  }

  Future<void> _next() async {
    FocusScope.of(context).unfocus();
    if (!_validateCurrent()) return;
    if (_last) {
      await widget.onSubmit();
    } else {
      _go(_index + 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final step = widget.steps[_index];
    return PopScope(
      // The system back button goes to the previous step before leaving the form.
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _index > 0) _go(_index - 1);
      },
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(MilkLinkSpacing.md, 12, MilkLinkSpacing.md, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Step ${_index + 1} of ${widget.steps.length}', style: theme.textTheme.labelMedium),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (_index + 1) / widget.steps.length,
                minHeight: 6,
                backgroundColor: MilkLinkColors.paleBlue,
                // The "Step N of M" text above is read out; newer Flutter only
                // accepts a number for a progress bar's semantics value.
                semanticsLabel: 'Form progress',
              ),
            ),
          ]),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.all(MilkLinkSpacing.md),
            child: Form(
              key: _keys[_index],
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(step.title, style: theme.textTheme.titleLarge),
                if (step.subtitle != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(step.subtitle!)),
                const SizedBox(height: MilkLinkSpacing.md),
                // A key per step, so fields of one step never reuse another step's state.
                KeyedSubtree(key: ValueKey(_index), child: step.builder(context)),
              ]),
            ),
          ),
        ),
        Material(
          elevation: 3,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (_stepError != null) ErrorBanner(_stepError!),
                if (widget.error != null && _last) ErrorBanner(widget.error!),
                Row(children: [
                  if (_index > 0)
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(minTouchTarget)),
                        onPressed: widget.submitting ? null : () => _go(_index - 1),
                        child: const Text('Back'),
                      ),
                    ),
                  if (_index > 0) const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(minTouchTarget)),
                      onPressed: widget.submitting ? null : _next,
                      child: widget.submitting
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : Text(_last ? widget.submitLabel : 'Next'),
                    ),
                  ),
                ]),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
