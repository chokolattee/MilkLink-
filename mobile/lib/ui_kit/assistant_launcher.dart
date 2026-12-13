import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

import 'theme.dart';

/// Floating MilkLink Assistant button above every page. It opens the
/// assistant on its own screen. The conversation lasts while the app runs
/// (until Clear or the app is closed).
class AssistantLauncher extends StatefulWidget {
  const AssistantLauncher({super.key, required this.info, required this.child});
  final AppOverlayContext info;
  final Widget child;

  /// Pages where the button would cover form actions.
  static bool hiddenOn(String location) => location.startsWith('/apply') || location == '/splash' || location == '/activate';

  static bool allowedForUser(AppUser? user) => user?.isDonor == true || user?.isRecipient == true;

  /// Portal pages whose Scaffold shows a FloatingActionButton (bottom right).
  static const _pagesWithFab = {'/app/my-schedule', '/app/schedules', '/app/donations', '/app/batches'};

  /// Distance from the screen bottom to the button. Narrow portal screens
  /// have an 80 px NavigationBar (Material 3 default) on top of the system
  /// inset; pages with their own FAB push the button above it.
  static double bottomOffset(BuildContext context, String location) {
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    final inPortal = location.startsWith('/app');
    final hasBottomBar = inPortal && MediaQuery.sizeOf(context).width < MobileTheme.railWidth;
    var bottom = inset + 16;
    if (hasBottomBar) bottom += 80;
    if (inPortal && _pagesWithFab.contains(location)) bottom += 56 + 16;
    return bottom;
  }

  @override
  State<AssistantLauncher> createState() => _AssistantLauncherState();
}

class _AssistantLauncherState extends State<AssistantLauncher> {
  late final ChatController _chat = ChatController(api: widget.info.api);
  bool _screenOpen = false;

  @override
  void dispose() {
    _chat.dispose();
    super.dispose();
  }

  Future<void> _openScreen() async {
    final nav = widget.info.navigatorKey.currentState;
    if (nav == null) return;
    setState(() => _screenOpen = true);
    await nav.push(MaterialPageRoute<void>(builder: (_) => AssistantScreen(controller: _chat)));
    if (mounted) setState(() => _screenOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    final location = widget.info.location;
    final show = widget.info.assistantAllowed &&
        AssistantLauncher.allowedForUser(widget.info.user) &&
        !_screenOpen &&
        !AssistantLauncher.hiddenOn(location);
    final bottom = AssistantLauncher.bottomOffset(context, location);
    return Stack(children: [
      Positioned.fill(child: widget.child),
      if (show)
        Positioned(
          right: 16,
          bottom: bottom,
          child: Semantics(
            button: true,
            label: 'Open the MilkLink Assistant',
            child: Material(
              color: MilkLinkColors.primary,
              shape: const CircleBorder(),
              elevation: 6,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _openScreen,
                child: const SizedBox(width: 56, height: 56, child: Center(child: MilkLinkMascot(mood: MascotMood.idle, size: 36))),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// Full-screen assistant chat for phones and tablets.
class AssistantScreen extends StatelessWidget {
  const AssistantScreen({super.key, required this.controller});
  final ChatController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: MilkLinkColors.navy,
        foregroundColor: Colors.white,
        title: Row(children: [
          ListenableBuilder(
            listenable: controller,
            builder: (_, __) => MilkLinkMascot(mood: controller.mascotMood, size: 34),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('MilkLink Assistant', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
              Text('Answers from published information', style: TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
          ),
        ]),
        actions: [
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) => IconButton(
              tooltip: 'Clear chat',
              onPressed: controller.messages.isEmpty || controller.sending ? null : controller.clear,
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            // Tablets: a readable column instead of full width.
            constraints: const BoxConstraints(maxWidth: 720),
            child: ChatPanel(controller: controller),
          ),
        ),
      ),
    );
  }
}
