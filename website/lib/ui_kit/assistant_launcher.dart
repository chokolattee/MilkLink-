import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

/// Floating MilkLink Assistant button with a chat window, above every page.
/// The conversation lasts for the browser session (until reload or Clear).
class AssistantLauncher extends StatefulWidget {
  const AssistantLauncher({super.key, required this.info, required this.child});
  final AppOverlayContext info;
  final Widget child;

  /// Pages where the button would cover form actions.
  static bool hiddenOn(String location) => location.startsWith('/apply') || location == '/splash' || location == '/activate';

  @override
  State<AssistantLauncher> createState() => _AssistantLauncherState();
}

class _AssistantLauncherState extends State<AssistantLauncher> {
  late final ChatController _chat = ChatController(api: widget.info.api);
  bool _open = false;

  // Built by the Overlay below, not by this State: rebuild it explicitly.
  late final OverlayEntry _entry = OverlayEntry(builder: _layer);

  // The page (router navigator) is the Overlay's bottom entry, so there is one
  // theater for the whole app instead of a second full-screen Overlay stacked
  // over the navigator (which left a _RenderTheater unlaid-out during focus
  // and hit-test passes on the web).
  late final OverlayEntry _page = OverlayEntry(builder: (_) => widget.child, opaque: true, maintainState: true);

  void _setOpen(bool v) {
    setState(() => _open = v);
    _entry.markNeedsBuild();
  }

  @override
  void dispose() {
    _chat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The layer sits above the router's navigator, so it brings its own
    // Overlay (for tooltips and text selection) and Material. The Overlay
    // always stays in the tree (an entry cannot move between overlays);
    // hidden pages get an empty layer instead.
    return Overlay(initialEntries: [_page, _entry]);
  }

  @override
  void didUpdateWidget(AssistantLauncher old) {
    super.didUpdateWidget(old);
    // The page entry is built by the Overlay: hand it the new child now
    // (it is a descendant, so marking it during this build is allowed).
    if (!identical(old.child, widget.child)) _page.markNeedsBuild();
    if (old.info.location != widget.info.location || old.info.user?.role != widget.info.user?.role) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _entry.markNeedsBuild();
      });
    }
  }

  Widget _layer(BuildContext context) {
    if (!widget.info.assistantAllowed || AssistantLauncher.hiddenOn(widget.info.location)) return const SizedBox.shrink();
    final size = MediaQuery.sizeOf(context);
    if (size.width < 200 || size.height < 200) return const SizedBox.shrink();
    final phone = size.width < 600;
    final width = (phone ? size.width - 16 : 400.0).clamp(240.0, size.width);
    final height = (phone ? size.height - 96 : (size.height - 120).clamp(360.0, 620.0)).clamp(200.0, size.height);
    return Stack(children: [
      if (_open)
        Positioned(
          right: phone ? 8 : 24,
          bottom: phone ? 84 : 96,
          width: width,
          height: height,
          child: Material(
            elevation: 12,
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _header(),
              Expanded(child: ChatPanel(controller: _chat)),
            ]),
          ),
        ),
      Positioned(
        right: phone ? 16 : 24,
        bottom: phone ? 16 : 24,
        child: Material(
          type: MaterialType.transparency,
          child: Tooltip(
            message: _open ? 'Close the assistant' : 'Ask the MilkLink Assistant',
            child: FloatingActionButton(
              heroTag: 'milklink-assistant',
              backgroundColor: MilkLinkColors.primary,
              foregroundColor: Colors.white,
              onPressed: () => _setOpen(!_open),
              child: _open ? const Icon(Icons.close) : const MilkLinkMascot(mood: MascotMood.idle, size: 34),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _header() {
    return Container(
      color: MilkLinkColors.navy,
      padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
      child: Row(children: [
        ListenableBuilder(
          listenable: _chat,
          builder: (_, __) => MilkLinkMascot(mood: _chat.mascotMood, size: 36),
        ),
        const SizedBox(width: 10),
        const Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('MilkLink Assistant', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            Text('Answers from published information', style: TextStyle(color: Colors.white70, fontSize: 11)),
          ]),
        ),
        ListenableBuilder(
          listenable: _chat,
          builder: (_, __) => IconButton(
            tooltip: 'Clear chat',
            color: Colors.white,
            onPressed: _chat.messages.isEmpty || _chat.sending ? null : _chat.clear,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
        ),
        IconButton(tooltip: 'Close', color: Colors.white, onPressed: () => _setOpen(false), icon: const Icon(Icons.close)),
      ]),
    );
  }
}
