import 'package:flutter/material.dart';

import '../theme/milklink_colors.dart';
import '../util/links.dart';
import 'chat_controller.dart';
import 'milklink_mascot.dart';

const _staffFacebookUrl = 'https://www.facebook.com/pcghhmb';

/// The assistant conversation: messages, suggested questions, typing
/// indicator, errors with retry, and the input box. The website shows it in a
/// floating window and the mobile app on its own screen; both use this widget
/// so the experience is the same.
///
/// Needs a bounded height (it fills it, with the message list scrolling).
class ChatPanel extends StatefulWidget {
  const ChatPanel({super.key, required this.controller});
  final ChatController controller;

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();

  ChatController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.addListener(_onChange);
    _c.init();
  }

  @override
  void dispose() {
    _c.removeListener(_onChange);
    _input.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    setState(() {});
    // Keep the newest message in view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  void _send([String? text]) {
    final q = (text ?? _input.text).trim();
    if (q.isEmpty || _c.sending) return;
    _input.clear();
    _c.send(q);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final empty = _c.messages.isEmpty;
    final isTl = _c.language == ChatLanguage.tl;
    final welcome = isTl
        ? 'Kumusta! Ako ang MilkLink Assistant. Makakasagot ako ng mga tanong tungkol sa pag-donate ng breast milk, '
            'pag-request ng donor milk, mga requirement, event, at sa Pasig City Human Milk Bank.'
        : 'Hi! I am the MilkLink Assistant. I can answer questions about milk donation, requesting donor milk, '
            'requirements, events and the Pasig City Human Milk Bank, using its published information.';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _LanguageBar(language: _c.language, onChanged: _c.setLanguage),
      Expanded(
        child: ColoredBox(
          color: MilkLinkColors.paleBlue,
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.all(12),
            children: [
              _Bubble(fromUser: false, text: welcome),
              if (_c.available == false)
                _Notice(isTl
                    ? 'Hindi available ang assistant sa ngayon. Subukan ulit mamaya o makipag-ugnayan sa milk bank.'
                    : 'The assistant is not available right now. Please try again later or contact the milk bank.'),
              if (empty) ...[
                const SizedBox(height: 8),
                Text(
                  isTl ? 'Mga iminumungkahing tanong' : 'Suggested questions',
                  style: theme.textTheme.labelLarge?.copyWith(color: MilkLinkColors.navy),
                ),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final s in _c.suggestions)
                    ActionChip(
                      label: Text(s, style: const TextStyle(fontSize: 13)),
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: MilkLinkColors.lightBlue),
                      onPressed: _c.sending ? null : () => _send(s),
                    ),
                ]),
              ],
              for (var i = 0; i < _c.messages.length; i++)
                _Bubble(
                  fromUser: _c.messages[i].fromUser,
                  text: _c.messages[i].text,
                  failed: _c.messages[i].failed,
                  onRetry: _c.messages[i].failed && i == _c.messages.length - 1 && !_c.sending ? _c.retry : null,
                ),
              if (_c.sending) _Typing(isTl: isTl),
            ],
          ),
        ),
      ),
      const Divider(height: 1),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: TextField(
              controller: _input,
              focusNode: _focus,
              minLines: 1,
              maxLines: 4,
              maxLength: ChatController.maxMessageLength,
              textInputAction: TextInputAction.send,
              onChanged: (v) => _c.setUserTyping(v.trim().isNotEmpty),
              onSubmitted: (_) => _send(),
              enabled: _c.available != false,
              decoration: InputDecoration(
                hintText: isTl ? 'Magtanong tungkol sa MilkLink…' : 'Ask about MilkLink…',
                counterText: '',
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(20))),
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton.filled(
            tooltip: isTl ? 'Ipadala' : 'Send',
            onPressed: _c.sending || _c.available == false ? null : _send,
            style: IconButton.styleFrom(backgroundColor: MilkLinkColors.primary, foregroundColor: Colors.white),
            icon: _c.sending
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.send),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          children: [
            Text(
              isTl ? 'Kailangan pa ng tulong?' : 'Need further assistance?',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
            ),
            InkWell(
              onTap: () => openExternalUrl(_staffFacebookUrl),
              borderRadius: BorderRadius.circular(4),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.facebook, size: 14, color: MilkLinkColors.primary),
                  const SizedBox(width: 4),
                  Text(
                    isTl ? 'Makipag-usap sa Staff' : 'Talk to our Staff',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      color: MilkLinkColors.primary,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Text(
          isTl
              ? 'Gumagamit lamang ng nakalathalang impormasyon ng MilkLink. Hindi ito payong medikal.'
              : 'Answers use MilkLink\'s published information only. Not medical advice. Do not share personal or medical details.',
          style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
          textAlign: TextAlign.center,
        ),
      ),
    ]);
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.fromUser, required this.text, this.failed = false, this.onRetry});
  final bool fromUser;
  final String text;
  final bool failed;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final bg = fromUser ? MilkLinkColors.primary : Colors.white;
    final fg = fromUser ? Colors.white : (failed ? MilkLinkColors.error : MilkLinkColors.navy);
    return Align(
      alignment: fromUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(14),
                topRight: const Radius.circular(14),
                bottomLeft: Radius.circular(fromUser ? 14 : 4),
                bottomRight: Radius.circular(fromUser ? 4 : 14),
              ),
              border: fromUser ? null : Border.all(color: failed ? MilkLinkColors.error.withValues(alpha: 0.4) : MilkLinkColors.lightBlue),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              SelectableText(text, style: TextStyle(color: fg, height: 1.4)),
              if (onRetry != null)
                TextButton.icon(
                  onPressed: onRetry,
                  style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 32)),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Try again'),
                ),
            ]),
          ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: MilkLinkColors.lightBlue, borderRadius: BorderRadius.circular(8)),
      child: Row(children: [
        const Icon(Icons.info_outline, size: 18, color: MilkLinkColors.navy),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: const TextStyle(color: MilkLinkColors.navy))),
      ]),
    );
  }
}

/// Three dots that pulse while the assistant is answering.
class _LanguageBar extends StatelessWidget {
  const _LanguageBar({required this.language, required this.onChanged});
  final ChatLanguage language;
  final ValueChanged<ChatLanguage> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: MilkLinkColors.cardBorder)),
      ),
      child: Row(children: [
        const Icon(Icons.translate, size: 16, color: MilkLinkColors.navy),
        const SizedBox(width: 6),
        const Text('Language:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: MilkLinkColors.navy)),
        const SizedBox(width: 8),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              _LangChip(label: 'Auto', selected: language == ChatLanguage.auto, onTap: () => onChanged(ChatLanguage.auto)),
              const SizedBox(width: 6),
              _LangChip(label: 'English', selected: language == ChatLanguage.en, onTap: () => onChanged(ChatLanguage.en)),
              const SizedBox(width: 6),
              _LangChip(label: 'Filipino / Tagalog', selected: language == ChatLanguage.tl, onTap: () => onChanged(ChatLanguage.tl)),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _LangChip extends StatelessWidget {
  const _LangChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 12, color: selected ? Colors.white : MilkLinkColors.navy)),
      selected: selected,
      selectedColor: MilkLinkColors.primary,
      backgroundColor: MilkLinkColors.paleBlue,
      side: BorderSide(color: selected ? MilkLinkColors.primary : MilkLinkColors.lightBlue),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onSelected: (_) => onTap(),
    );
  }
}

class _Typing extends StatefulWidget {
  const _Typing({this.isTl = false});
  final bool isTl;

  @override
  State<_Typing> createState() => _TypingState();
}

class _TypingState extends State<_Typing> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        label: 'The assistant is typing',
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: MilkLinkColors.lightBlue),
          ),
          child: AnimatedBuilder(
            animation: _a,
            builder: (_, __) => Row(mainAxisSize: MainAxisSize.min, children: [
              const MilkLinkMascot(mood: MascotMood.thinking, size: 24),
              const SizedBox(width: 8),
              Text(widget.isTl ? 'Nag-iisip' : 'Thinking', style: const TextStyle(fontSize: 12, color: MilkLinkColors.navy)),
              const SizedBox(width: 4),
              for (var i = 0; i < 3; i++)
                Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: MilkLinkColors.primary.withValues(alpha: 0.3 + 0.7 * (((_a.value * 3 - i) % 3) < 1 ? 1 : 0)),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
