import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../features/auth/login_dialog.dart';
import 'package:url_launcher/url_launcher.dart';

/// Anchors on the public page, in order. A link is shown only when its section has content.
enum PublicSection { about, donate, receive, news, faq, contact }

const publicSectionLabels = {
  PublicSection.about: 'About',
  PublicSection.donate: 'Donate Milk',
  PublicSection.receive: 'Request Milk',
  PublicSection.news: 'News and Events',
  PublicSection.faq: 'FAQ',
  PublicSection.contact: 'Contact',
};

/// Which sections have something to show. Text sections come from System
/// Settings; nothing is shown that the milk bank has not entered itself.
Set<PublicSection> visiblePublicSections(Map<String, dynamic> site,
    {required bool hasNews}) {
  final s = Map<String, dynamic>.from((site['sections'] as Map?) ?? const {});
  bool has(String k) => '${s[k] ?? ''}'.trim().isNotEmpty;
  return {
    if (has('about')) PublicSection.about,
    if (has('donationInfo') ||
        has('donationProcess') ||
        has('donorEligibility'))
      PublicSection.donate,
    if (has('recipientProcess') || has('recipientEligibility'))
      PublicSection.receive,
    if (hasNews) PublicSection.news,
    if (((site['faqs'] as List?) ?? const []).isNotEmpty) PublicSection.faq,
    if (((site['contact'] as Map?) ?? const {}).isNotEmpty)
      PublicSection.contact,
  };
}

/// The public website: its own header and footer, never the portal sidebar.
class PublicSite extends StatefulWidget {
  const PublicSite({super.key, required this.apiBaseUrl, this.api, this.auth});
  final String apiBaseUrl;
  final ApiClient? api;
  final AuthController? auth;

  @override
  State<PublicSite> createState() => _PublicSiteState();
}

class _PublicSiteState extends State<PublicSite> {
  late final ApiClient _api = widget.api ??
      ApiClient(baseUrl: widget.apiBaseUrl, tokenStore: MemoryTokenStore());
  final _scroll = ScrollController();
  final Map<PublicSection, GlobalKey> _keys = {
    for (final s in PublicSection.values) s: GlobalKey()
  };
  Map<String, dynamic> _site = const {};
  final Map<String, List<Map<String, dynamic>>> _news = {};

  @override
  void initState() {
    super.initState();
    _api.get('/site', auth: false).then((r) {
      if (mounted)
        setState(() => _site = Map<String, dynamic>.from(r.data as Map));
    }).catchError((Object _) {
      // The page still offers sign-in and applications if settings cannot load.
    });
    for (final t in contentTypes.keys) {
      _api.get('/content/$t', query: {'limit': '3'}, auth: false).then((r) {
        if (mounted) setState(() => _news[t] = asMaps(r.data));
      }).catchError((Object _) {});
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _goTo(PublicSection s) {
    final ctx = _keys[s]!.currentContext;
    if (ctx != null)
      Scrollable.ensureVisible(ctx,
          duration: const Duration(milliseconds: 400), curve: Curves.easeInOut);
  }

  bool _autoLoginChecked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // "/?login=1" (set by the router for protected URLs and /login) opens the modal once.
    if (_autoLoginChecked) return;
    _autoLoginChecked = true;
    final uri = milkLinkCurrentUri(context);
    if (uri.queryParameters['login'] == '1' &&
        widget.auth?.status == AuthStatus.signedOut) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openLogin(context);
      });
    }
  }

  Future<void> _openLogin(BuildContext context) async {
    final auth = widget.auth;
    if (auth == null) return;
    // Already signed in: go to the role's dashboard instead of showing the modal.
    if (auth.status == AuthStatus.signedIn) {
      milkLinkGo(context, '/app/home');
      return;
    }
    final from =
        safeReturnPath(milkLinkCurrentUri(context).queryParameters['from']);
    await LoginDialog.show(
      context,
      auth,
      onApplyDonor: () {
        Navigator.of(context).pop();
        _openApplication(context, '/apply/donor', 'Donor Application');
      },
      onApplyRecipient: () {
        Navigator.of(context).pop();
        _openApplication(context, '/apply/recipient', 'Recipient Application');
      },
    );
    // After sign-in: the page the visitor asked for, else the role's dashboard.
    // The router still checks the role, so a forbidden "from" falls back to /app/home.
    // (Accounts needing activation are sent to /activate by the router.)
    if (mounted && auth.status == AuthStatus.signedIn)
      milkLinkGo(this.context, from ?? '/app/home');
  }

  Future<void> _openApplication(
      BuildContext context, String path, String title) async {
    final uri = Uri.base.replace(fragment: path);
    bool launched = false;
    try {
      launched = await launchUrl(uri, webOnlyWindowName: '_blank');
    } catch (_) {
      launched = false;
    }
    if (launched || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$title: new tab blocked'),
        content: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your browser blocked opening $title in a new tab. '
                  'Allow pop-ups for this site, or copy this link into a new tab:',
                ),
                const SizedBox(height: 8),
                SelectableText(uri.toString(),
                    style: const TextStyle(color: MilkLinkColors.primary)),
              ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close')),
          OutlinedButton.icon(
            onPressed: () async {
              Navigator.of(ctx).pop();
              await launchUrl(uri, webOnlyWindowName: '_blank');
            },
            icon: const Icon(Icons.open_in_new),
            label: const Text('Try New Tab'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(ctx).pop();
              milkLinkGo(context, path);
            },
            icon: const Icon(Icons.arrow_forward),
            label: const Text('Open Here'),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic> get _sections =>
      Map<String, dynamic>.from((_site['sections'] as Map?) ?? const {});

  @override
  Widget build(BuildContext context) {
    final hasNews = _news.values.any((l) => l.isNotEmpty);
    final visible = visiblePublicSections(_site, hasNews: hasNews);
    final links = PublicSection.values.where(visible.contains).toList();
    final compact =
        MediaQuery.sizeOf(context).width < _publicHeaderDesktopBreakpoint;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(compact ? 72 : 92),
        child: _Header(
          links: links,
          compact: compact,
          onLink: _goTo,
          onLogin: () => _openLogin(context),
          onApply: (path) => _openApplication(
            context,
            path,
            path == '/apply/donor'
                ? 'Donor Application'
                : 'Recipient Application',
          ),
        ),
      ),
      endDrawer: compact
          ? Drawer(
              child: ListView(children: [
                const SizedBox(height: 24),
                ListTile(
                  title: const Text('Home'),
                  onTap: () {
                    Navigator.pop(context);
                    _scroll.animateTo(0,
                        duration: const Duration(milliseconds: 350),
                        curve: Curves.easeOut);
                  },
                ),
                ListTile(
                  title: const Text('About'),
                  onTap: () {
                    Navigator.pop(context);
                    _goTo(PublicSection.about);
                  },
                ),
                ListTile(
                  title: const Text('How It Works'),
                  onTap: () {
                    Navigator.pop(context);
                    _goTo(PublicSection.donate);
                  },
                ),
                ListTile(
                  title: const Text('Gallery'),
                  onTap: () {
                    Navigator.pop(context);
                    _goTo(PublicSection.receive);
                  },
                ),
                ListTile(
                  title: const Text('Events & Updates'),
                  onTap: () {
                    Navigator.pop(context);
                    _goTo(PublicSection.news);
                  },
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.login),
                  title: const Text('Login'),
                  onTap: () {
                    Navigator.pop(context);
                    _openLogin(context);
                  },
                ),
              ]),
            )
          : null,
      body: SingleChildScrollView(
        controller: _scroll,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _Hero(
            onApplyDonor: () =>
                _openApplication(context, '/apply/donor', 'Donor Application'),
            onApplyRecipient: () => _openApplication(
                context, '/apply/recipient', 'Recipient Application'),
          ),
          _EntryCards(
            onApplyDonor: () =>
                _openApplication(context, '/apply/donor', 'Donor Application'),
            onApplyRecipient: () => _openApplication(
                context, '/apply/recipient', 'Recipient Application'),
            onLogin: () => _openLogin(context),
          ),
          if (visible.contains(PublicSection.about))
            _Section(
              key: _keys[PublicSection.about],
              title: 'About the Human Milk Bank',
              child: _TextBlock('${_sections['about']}'),
            ),
          if (visible.contains(PublicSection.donate))
            _Section(
              key: _keys[PublicSection.donate],
              title: 'Donate Breast Milk',
              tinted: true,
              child: _Columns([
                if ('${_sections['donationInfo'] ?? ''}'.trim().isNotEmpty)
                  ('Milk donation', '${_sections['donationInfo']}'),
                if ('${_sections['donationProcess'] ?? ''}'.trim().isNotEmpty)
                  ('How donation works', '${_sections['donationProcess']}'),
                if ('${_sections['donorEligibility'] ?? ''}'.trim().isNotEmpty)
                  ('Who can donate', '${_sections['donorEligibility']}'),
              ], action: (
                'Apply as a donor',
                () => _openApplication(
                    context, '/apply/donor', 'Donor Application')
              )),
            ),
          if (visible.contains(PublicSection.receive))
            _Section(
              key: _keys[PublicSection.receive],
              title: 'Request Donor Milk',
              child: _Columns([
                if ('${_sections['recipientProcess'] ?? ''}'.trim().isNotEmpty)
                  ('How to apply', '${_sections['recipientProcess']}'),
                if ('${_sections['recipientEligibility'] ?? ''}'
                    .trim()
                    .isNotEmpty)
                  ('Who can apply', '${_sections['recipientEligibility']}'),
              ], action: (
                'Apply as a recipient',
                () => _openApplication(
                    context, '/apply/recipient', 'Recipient Application')
              )),
            ),
          if (visible.contains(PublicSection.news))
            _Section(
                key: _keys[PublicSection.news],
                title: 'News and Events',
                tinted: true,
                child: _News(news: _news, api: _api)),
          if (visible.contains(PublicSection.faq))
            _Section(
                key: _keys[PublicSection.faq],
                title: 'Frequently Asked Questions',
                child: _Faq(asMaps(_site['faqs']))),
          if (visible.contains(PublicSection.contact))
            _Section(
              key: _keys[PublicSection.contact],
              title: 'Contact Us',
              tinted: true,
              child:
                  _Contact(Map<String, dynamic>.from(_site['contact'] as Map)),
            ),
          _Footer(
              note: '${_site['footerNote'] ?? ''}',
              links: links,
              onLink: _goTo),
        ]),
      ),
    );
  }
}

const double _maxContent = 1180;
const double _publicHeaderDesktopBreakpoint = 1024;
const double _publicHeaderMaxWidth = 1440;

class _Header extends StatelessWidget {
  const _Header({
    required this.links,
    required this.compact,
    required this.onLink,
    required this.onLogin,
    required this.onApply,
  });
  final List<PublicSection> links;
  final bool compact;
  final ValueChanged<PublicSection> onLink;
  final VoidCallback onLogin;
  final ValueChanged<String> onApply;

  @override
  Widget build(BuildContext context) {
    const navigation = <(String, PublicSection)>[
      ('Home', PublicSection.about),
      ('About', PublicSection.about),
      ('How It Works', PublicSection.donate),
      ('Gallery', PublicSection.receive),
      ('Events & Updates', PublicSection.news),
    ];

    final width = MediaQuery.sizeOf(context).width;
    // Scale horizontal padding and link spacing with the viewport so the
    // header uses the available width without crowding mid-size laptops.
    final wide = width >= 1360;
    final hPad = compact ? 16.0 : (wide ? 64.0 : 32.0);
    final linkPad = wide ? 16.0 : 10.0;
    final showTagline = !compact && width >= 1180;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(bottom: BorderSide(color: Color(0xFFE3EAF4))),
        boxShadow: [
          BoxShadow(
              color: const Color(0xFF0B2545).withValues(alpha: 0.06),
              blurRadius: 12,
              offset: const Offset(0, 3)),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.center,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _publicHeaderMaxWidth),
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: hPad, vertical: compact ? 8 : 14),
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                if (compact)
                  Expanded(
                    child: InkWell(
                      onTap: () => onLink(PublicSection.about),
                      borderRadius: BorderRadius.circular(8),
                      child: Row(children: [
                        MilkLinkAssets.logo(height: 42),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            'MilkLink',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  color: MilkLinkColors.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ),
                      ]),
                    ),
                  )
                else
                  InkWell(
                    onTap: () => onLink(PublicSection.about),
                    borderRadius: BorderRadius.circular(8),
                    child: Semantics(
                      label: 'MilkLink â€“ Pasig City Human Milk Bank',
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        MilkLinkAssets.logo(height: 54),
                        const SizedBox(width: 14),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'MilkLink',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(
                                    color: MilkLinkColors.heading,
                                    fontWeight: FontWeight.w700,
                                    height: 1.15,
                                  ),
                              maxLines: 1,
                            ),
                            if (showTagline)
                              Text(
                                'Pasig City Human Milk Bank',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(
                                      color: MilkLinkColors.primary,
                                      fontWeight: FontWeight.w500,
                                    ),
                                maxLines: 1,
                              ),
                          ],
                        ),
                      ]),
                    ),
                  ),
                if (!compact) ...[
                  const SizedBox(width: 24),
                  const Spacer(),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final (label, section) in navigation)
                      TextButton(
                        onPressed: () => onLink(section),
                        style: TextButton.styleFrom(
                          foregroundColor: MilkLinkColors.heading,
                          minimumSize: const Size(0, 48),
                          padding: EdgeInsets.symmetric(horizontal: linkPad),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                          textStyle:
                              const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        child: Text(label),
                      ),
                    SizedBox(width: wide ? 28 : 16),
                    FilledButton(
                      onPressed: onLogin,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(116, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      child: const Text('Login'),
                    ),
                  ]),
                ] else ...[
                  IconButton(
                      tooltip: 'Login',
                      onPressed: onLogin,
                      icon: const Icon(Icons.login)),
                  Builder(
                      builder: (c) => IconButton(
                          tooltip: 'Menu',
                          onPressed: () => Scaffold.of(c).openEndDrawer(),
                          icon: const Icon(Icons.menu))),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.onApplyDonor, required this.onApplyRecipient});
  final VoidCallback onApplyDonor;
  final VoidCallback onApplyRecipient;

  @override
  Widget build(BuildContext context) {
    final compact = Breakpoints.ofContext(context) == WindowClass.compact;
    final theme = Theme.of(context);
    return Container(
      constraints: BoxConstraints(minHeight: compact ? 360 : 460),
      decoration: BoxDecoration(
        image: DecorationImage(
            image: MilkLinkAssets.photo(),
            fit: BoxFit.cover,
            onError: (_, __) {}),
      ),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              MilkLinkColors.heading.withValues(alpha: 0.92),
              MilkLinkColors.primary.withValues(alpha: 0.65)
            ],
          ),
        ),
        alignment: Alignment.center,
        padding: EdgeInsets.symmetric(
            horizontal: MilkLinkSpacing.lg, vertical: compact ? 48 : 80),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxContent),
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text(
                        'Pasig City Human Milk Bank',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text('Every Drop Gives a Newborn a Stronger Start.',
                        style: (compact
                                ? theme.textTheme.headlineMedium
                                : theme.textTheme.displaySmall)
                            ?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w800)),
                    const SizedBox(height: 16),
                    Text(
                      'MilkLink connects breastfeeding mothers who can donate milk with infants in need of safe, screened donor human milk.',
                      style: theme.textTheme.bodyLarge?.copyWith(
                          color: Colors.white, fontSize: compact ? 16 : 18),
                    ),
                    const SizedBox(height: 28),
                    Wrap(spacing: 12, runSpacing: 12, children: [
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: MilkLinkColors.heading,
                          minimumSize: const Size(0, 52),
                          padding: const EdgeInsets.symmetric(horizontal: 22),
                        ),
                        onPressed: onApplyDonor,
                        icon: const Icon(Icons.volunteer_activism_outlined),
                        label: const Text('Become a Milk Donor',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side:
                              const BorderSide(color: Colors.white, width: 1.5),
                          minimumSize: const Size(0, 52),
                          padding: const EdgeInsets.symmetric(horizontal: 22),
                        ),
                        onPressed: onApplyRecipient,
                        icon: const Icon(Icons.favorite_outline),
                        label: const Text('Request Donor Milk',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ]),
                  ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Entry points for each kind of visitor.
class _EntryCards extends StatelessWidget {
  const _EntryCards(
      {required this.onApplyDonor,
      required this.onApplyRecipient,
      required this.onLogin});
  final VoidCallback onApplyDonor;
  final VoidCallback onApplyRecipient;
  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    final cards = [
      (
        Icons.volunteer_activism_outlined,
        'Milk donors',
        'Fill in the donor application and questionnaire online, then sign it electronically.',
        'Apply as a donor',
        onApplyDonor
      ),
      (
        Icons.child_care_outlined,
        'Families',
        'Apply for donor milk for your child and upload the required documents.',
        'Apply as a recipient',
        onApplyRecipient
      ),
      (
        Icons.badge_outlined,
        'Registered users and staff',
        'Log in to see your application, donations, milk requests and notifications.',
        'Log in',
        onLogin
      ),
    ];
    return Container(
      color: MilkLinkColors.paleBlue.withValues(alpha: 0.5),
      padding: const EdgeInsets.symmetric(
          vertical: MilkLinkSpacing.xl, horizontal: MilkLinkSpacing.md),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxContent),
          child: LayoutBuilder(builder: (context, c) {
            final cols = c.maxWidth >= 900 ? 3 : (c.maxWidth >= 600 ? 2 : 1);
            final w = (c.maxWidth - (cols - 1) * 16) / cols;
            return Wrap(spacing: 16, runSpacing: 16, children: [
              for (final (icon, title, text, cta, onTap) in cards)
                SizedBox(
                  width: w,
                  child: Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(MilkLinkSpacing.lg),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(icon, color: MilkLinkColors.primary, size: 32),
                            const SizedBox(height: 12),
                            Text(title,
                                style: Theme.of(context).textTheme.titleLarge),
                            const SizedBox(height: 6),
                            Text(text),
                            const SizedBox(height: 16),
                            TextButton.icon(
                                onPressed: onTap,
                                icon: const Icon(Icons.arrow_forward),
                                label: Text(cta)),
                          ]),
                    ),
                  ),
                ),
            ]);
          }),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(
      {super.key,
      required this.title,
      required this.child,
      this.tinted = false});
  final String title;
  final Widget child;
  final bool tinted;

  @override
  Widget build(BuildContext context) {
    final compact = Breakpoints.ofContext(context) == WindowClass.compact;
    return Container(
      color: tinted
          ? MilkLinkColors.paleBlue.withValues(alpha: 0.35)
          : Colors.white,
      padding: EdgeInsets.symmetric(
          vertical: compact ? MilkLinkSpacing.xl : 64,
          horizontal: MilkLinkSpacing.md),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxContent),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: Theme.of(context).textTheme.headlineMedium),
            Container(
                margin: const EdgeInsets.only(top: 8, bottom: 24),
                width: 56,
                height: 4,
                color: MilkLinkColors.accent),
            child,
          ]),
        ),
      ),
    );
  }
}

/// Plain text entered by admins: blank lines separate paragraphs, "- " starts a bullet.
class _TextBlock extends StatelessWidget {
  const _TextBlock(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyLarge;
    final paragraphs = text.trim().split(RegExp(r'\n\s*\n'));
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 820),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final p in paragraphs)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final line in p.split('\n'))
                line.trimLeft().startsWith('- ')
                    ? Padding(
                        padding: const EdgeInsets.only(left: 8, bottom: 4),
                        child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('â€¢  ', style: style),
                              Expanded(
                                  child: SelectableText(
                                      line.trimLeft().substring(2),
                                      style: style)),
                            ]),
                      )
                    : SelectableText(line, style: style),
            ]),
          ),
      ]),
    );
  }
}

class _Columns extends StatelessWidget {
  const _Columns(this.blocks, {required this.action});
  final List<(String, String)> blocks;
  final (String, VoidCallback) action;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth >= 900 ? blocks.length.clamp(1, 3) : 1;
      final w = (c.maxWidth - (cols - 1) * 24) / cols;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 24, runSpacing: 24, children: [
          for (final (title, text) in blocks)
            SizedBox(
              width: w,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    _TextBlock(text),
                  ]),
            ),
        ]),
        const SizedBox(height: 8),
        FilledButton.icon(
            onPressed: action.$2,
            icon: const Icon(Icons.open_in_new, size: 18),
            label: Text(action.$1)),
      ]);
    });
  }
}

class _News extends StatefulWidget {
  const _News({required this.news, required this.api});
  final Map<String, List<Map<String, dynamic>>> news;

  /// Unauthenticated client: the API only returns Public-audience items to it.
  final ApiClient api;

  @override
  State<_News> createState() => _NewsState();
}

class _NewsState extends State<_News> {
  String _filter = 'all';

  // Category/tag filter. When set, items are fetched from the API with that filter.
  String? _category;
  String? _tag;
  Map<String, List<Map<String, dynamic>>>? _filtered;
  final Set<String> _categories = {};
  final Set<String> _tags = {};

  @override
  void initState() {
    super.initState();
    // Categories and tags used by public content, from the API.
    for (final t in contentTypes.keys) {
      widget.api.get('/content/$t/facets', auth: false).then((r) {
        final d = r.data is Map ? r.data as Map : const {};
        if (!mounted) return;
        setState(() {
          _categories.addAll(
              ((d['categories'] as List?) ?? const []).map((e) => '$e'));
          _tags.addAll(((d['tags'] as List?) ?? const []).map((e) => '$e'));
        });
      }).catchError((Object _) {});
    }
  }

  Future<void> _applyFilter({String? category, String? tag}) async {
    setState(() {
      _category = category;
      _tag = tag;
      _filtered = category == null && tag == null ? null : {};
    });
    if (category == null && tag == null) return;
    for (final t in contentTypes.keys) {
      widget.api
          .get('/content/$t',
              query: {'limit': '6', 'category': category, 'tag': tag},
              auth: false)
          .then((r) {
        if (mounted && _category == category && _tag == tag)
          setState(() => _filtered![t] = asMaps(r.data));
      }).catchError((Object _) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final source = _filtered ?? widget.news;
    final allItems = [
      for (final e in source.entries)
        for (final item in e.value) (e.key, item),
    ];
    final items = _filter == 'all'
        ? allItems
        : allItems.where((x) => x.$1 == _filter).toList();
    final categories = _categories.toList()..sort();
    final tags = _tags.toList()..sort();

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (key, label) in const [
          ('all', 'All'),
          ('articles', 'Articles'),
          ('announcements', 'Announcements'),
          ('events', 'Events'),
        ])
          ChoiceChip(
            label: Text(label),
            selected: _filter == key,
            onSelected: (_) => setState(() => _filter = key),
          ),
      ]),
      if (categories.isNotEmpty || tags.isNotEmpty) ...[
        const SizedBox(height: 12),
        Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (categories.isNotEmpty)
                SizedBox(
                  width: 220,
                  child: DropdownButtonFormField<String?>(
                    key: ValueKey('cat-$_category'),
                    initialValue: _category,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        isDense: true, labelText: 'Category'),
                    items: [
                      const DropdownMenuItem<String?>(
                          value: null, child: Text('All categories')),
                      for (final c in categories)
                        DropdownMenuItem<String?>(
                            value: c,
                            child: Text(c, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => _applyFilter(category: v, tag: _tag),
                  ),
                ),
              if (tags.isNotEmpty)
                SizedBox(
                  width: 220,
                  child: DropdownButtonFormField<String?>(
                    key: ValueKey('tag-$_tag'),
                    initialValue: _tag,
                    isExpanded: true,
                    decoration:
                        const InputDecoration(isDense: true, labelText: 'Tag'),
                    items: [
                      const DropdownMenuItem<String?>(
                          value: null, child: Text('All tags')),
                      for (final t in tags)
                        DropdownMenuItem<String?>(
                            value: t,
                            child:
                                Text('#$t', overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => _applyFilter(category: _category, tag: v),
                  ),
                ),
              if (_category != null || _tag != null)
                TextButton.icon(
                  onPressed: () => _applyFilter(),
                  icon: const Icon(Icons.filter_alt_off_outlined),
                  label: const Text('Clear filters'),
                ),
            ]),
      ],
      const SizedBox(height: 16),
      if (items.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child:
              Center(child: Text('No published items in this category yet.')),
        )
      else
        LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth >= 900 ? 3 : (c.maxWidth >= 600 ? 2 : 1);
          final w = (c.maxWidth - (cols - 1) * 16) / cols;
          return Wrap(spacing: 16, runSpacing: 16, children: [
            for (final (type, item) in items)
              SizedBox(
                width: w,
                child: Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => showContentDialog(
                        context, type, item, actions: [
                      if (type == 'events') const Text('Log in to register.')
                    ]),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (coverUrl(item) != null)
                            Image.network(coverUrl(item)!,
                                height: 160,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const SizedBox.shrink()),
                          Padding(
                            padding: const EdgeInsets.all(MilkLinkSpacing.md),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(contentTypes[type]!.toUpperCase(),
                                      style: const TextStyle(
                                          color: MilkLinkColors.accent,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.8)),
                                  const SizedBox(height: 6),
                                  ContentTaxonomyChips(
                                    item,
                                    maxTags: 3,
                                    onCategory: (c) =>
                                        _applyFilter(category: c, tag: _tag),
                                    onTag: (t) => _applyFilter(
                                        category: _category, tag: t),
                                  ),
                                  const SizedBox(height: 6),
                                  Text('${item['title']}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis),
                                  const SizedBox(height: 4),
                                  Text(contentDate(type, item),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall),
                                  if (contentSummary(item).isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(contentSummary(item),
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis),
                                  ],
                                  const SizedBox(height: 8),
                                  TextButton(
                                    onPressed: () => showContentDialog(
                                        context, type, item, actions: [
                                      if (type == 'events')
                                        const Text('Log in to register.')
                                    ]),
                                    style: TextButton.styleFrom(
                                        padding: EdgeInsets.zero,
                                        minimumSize: const Size(0, 32)),
                                    child: const Text('View Details'),
                                  ),
                                ]),
                          ),
                        ]),
                  ),
                ),
              ),
          ]);
        }),
    ]);
  }
}

class _Faq extends StatelessWidget {
  const _Faq(this.faqs);
  final List<Map<String, dynamic>> faqs;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 880),
      child: Card(
        margin: EdgeInsets.zero,
        child: Column(children: [
          for (var i = 0; i < faqs.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            ExpansionTile(
              title: Text('${faqs[i]['question']}',
                  style: Theme.of(context).textTheme.titleSmall),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [_TextBlock('${faqs[i]['answer']}')],
            ),
          ],
        ]),
      ),
    );
  }
}

class _Contact extends StatelessWidget {
  const _Contact(this.contact);
  final Map<String, dynamic> contact;

  @override
  Widget build(BuildContext context) {
    final rows = [
      (Icons.place_outlined, 'Address', contact['address']),
      (Icons.phone_outlined, 'Phone', contact['phone']),
      (Icons.email_outlined, 'Email', contact['email']),
      (Icons.schedule_outlined, 'Office hours', contact['hours']),
    ].where((r) => r.$3 != null && '${r.$3}'.isNotEmpty);
    return Wrap(spacing: 32, runSpacing: 20, children: [
      for (final (icon, label, value) in rows)
        SizedBox(
          width: 260,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: MilkLinkColors.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: Theme.of(context).textTheme.titleSmall),
                    SelectableText('$value'),
                  ]),
            ),
          ]),
        ),
    ]);
  }
}

class _Footer extends StatelessWidget {
  const _Footer(
      {required this.note, required this.links, required this.onLink});
  final String note;
  final List<PublicSection> links;
  final ValueChanged<PublicSection> onLink;

  Future<void> _legal(BuildContext context, String title, String asset) async {
    String text;
    try {
      text = await rootBundle
          .loadString('packages/milklink_shared/contracts/legal/$asset');
    } catch (_) {
      text = 'This document could not be loaded.';
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
            width: 720,
            child: SingleChildScrollView(child: SelectableText(text))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Close'))
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const light = TextStyle(color: Colors.white70);
    return Container(
      color: MilkLinkColors.heading,
      padding: const EdgeInsets.symmetric(
          vertical: MilkLinkSpacing.xl, horizontal: MilkLinkSpacing.md),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxContent),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 48, runSpacing: 24, children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius:
                                  BorderRadius.circular(MilkLinkRadii.sm)),
                          child: MilkLinkAssets.logo(height: 40),
                        ),
                        const SizedBox(width: 12),
                        const Text('MilkLink',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w700)),
                      ]),
                      const SizedBox(height: 12),
                      const Text('Pasig City Human Milk Bank',
                          style: TextStyle(color: Colors.white)),
                      if (note.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(note, style: light)
                      ],
                    ]),
              ),
              if (links.isNotEmpty)
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('On this page',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  for (final l in links)
                    InkWell(
                        onTap: () => onLink(l),
                        child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child:
                                Text(publicSectionLabels[l]!, style: light))),
                ]),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Legal',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () => _legal(context, 'Privacy Notice', 'privacy.md'),
                  child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: Text('Privacy Notice', style: light)),
                ),
                InkWell(
                  onTap: () =>
                      _legal(context, 'Terms and Conditions', 'terms.md'),
                  child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: Text('Terms and Conditions', style: light)),
                ),
              ]),
            ]),
            const SizedBox(height: 24),
            const Divider(color: Colors.white24),
            const SizedBox(height: 8),
            Text(
                'Â© ${DateTime.now().year} MilkLink. Personal data is handled under RA 10173, the Data Privacy Act of 2012.',
                style: light),
          ]),
        ),
      ),
    );
  }
}
