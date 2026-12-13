import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../features/auth/login_dialog.dart';
import 'package:url_launcher/url_launcher.dart';

/// Anchors on the public page, in page order.
enum PublicSection { home, about, howItWorks, updates, faq, contact }

const publicSectionLabels = {
  PublicSection.home: 'Home',
  PublicSection.about: 'About',
  PublicSection.howItWorks: 'How It Works',
  PublicSection.updates: 'Events & Updates',
  PublicSection.faq: 'FAQ',
  PublicSection.contact: 'Contact',
};

/// Header links, in order. FAQ and Contact are reached from the footer.
const publicHeaderSections = [
  PublicSection.home,
  PublicSection.about,
  PublicSection.howItWorks,
  PublicSection.updates,
];

const _officialFacebookUrl = 'https://www.facebook.com/pcghhmb';
const _officialEmail = 'pcghmilkbank@gmail.com';
const _officialPhone = '0945 804 8919';

/// Which sections the page shows. The main sections are always present (with
/// general text or an empty state), so every header link has a target.
Set<PublicSection> visiblePublicSections(Map<String, dynamic> site) {
  return {
    PublicSection.home,
    PublicSection.about,
    PublicSection.howItWorks,
    PublicSection.updates,
    PublicSection.faq,
    PublicSection.contact,
  };
}

/// General page text, used only while System Settings has none for a section.
/// It describes the service in general terms; rules and requirements specific
/// to the milk bank come from System Settings.
const publicDefaultText = {
  'about':
      'MilkLink is the online platform of the Pasig City Human Milk Bank. It connects breastfeeding mothers who have extra milk with infants who need safe, screened donor human milk, such as premature or sick babies whose mothers cannot yet provide enough milk.\n\n'
          'Through MilkLink, donors apply and track their donations, families apply for donor milk and follow their requests, and milk bank staff manage screening, collection, storage and dispensing in one place.',
  'mission':
      'To give every infant in need access to safe, screened donor human milk by making donation and requests simple, transparent and well organized.',
  'vision':
      'A Pasig City where no infant goes without breast milk, supported by a caring community of donor mothers and a trusted human milk bank.',
};

const _defaultFaqs = [
  {
    'question': 'Who can donate breast milk?',
    'answer':
        'Healthy breastfeeding mothers with more milk than their own baby needs may apply. Every applicant answers a screening questionnaire, and the milk bank reviews it before accepting a donor.',
  },
  {
    'question': 'What do I need to apply as a donor?',
    'answer':
        'Fill in the online donor application and questionnaire and sign it electronically. The milk bank contacts you if it needs documents or a screening visit.',
  },
  {
    'question': 'How does a family request donor milk?',
    'answer':
        'Submit the recipient application online and upload the documents it asks for, such as the doctor\'s prescription or referral. Staff review the application and assess how much milk the infant needs.',
  },
  {
    'question': 'Is donor milk safe?',
    'answer':
        'Donors are screened, and donated milk is processed, tested and stored by the milk bank before it is dispensed.',
  },
  {
    'question': 'How do I follow my application?',
    'answer': 'Log in to MilkLink to see the status of your application, your donations or your milk requests, and your notifications.',
  },
];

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
  late final ApiClient _api = widget.api ?? ApiClient(baseUrl: widget.apiBaseUrl, tokenStore: MemoryTokenStore());
  final _scroll = ScrollController();
  final Map<PublicSection, GlobalKey> _keys = {for (final s in PublicSection.values) s: GlobalKey()};
  Map<String, dynamic> _site = const {};

  /// Published, Public-audience content. Keys: announcements, articles,
  /// events (upcoming) and pastEvents. A key is missing while it loads.
  final Map<String, List<Map<String, dynamic>>> _content = {};
  final Set<String> _failed = {};
  PublicSection _active = PublicSection.home;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_trackActive);
    _api.get('/site', auth: false).then((r) {
      if (mounted) setState(() => _site = Map<String, dynamic>.from(r.data as Map));
    }).catchError((Object _) {
      // The page still offers sign-in and applications if settings cannot load.
    });
    // Newest first (upcoming events: soonest first). Past events are the
    // "Our Milk Bank Activities" cards.
    _load('announcements', '/content/announcements', {'limit': '8'});
    _load('events', '/content/events', {'limit': '8'});
    _load('pastEvents', '/content/events', {'limit': '8', 'when': 'past'});
    _load('articles', '/content/articles', {'limit': '8'});
  }

  void _load(String key, String path, Map<String, String> query) {
    _api.get(path, query: query, auth: false).then((r) {
      if (mounted) setState(() => _content[key] = asMaps(r.data));
    }).catchError((Object _) {
      if (mounted) setState(() => _failed.add(key));
    });
  }

  @override
  void dispose() {
    _scroll.removeListener(_trackActive);
    _scroll.dispose();
    super.dispose();
  }

  double get _headerHeight => MediaQuery.sizeOf(context).width < _publicHeaderDesktopBreakpoint ? 72 : 92;

  /// Highlights the last section whose top has passed just below the header.
  void _trackActive() {
    final line = MediaQuery.paddingOf(context).top + _headerHeight + 120;
    var current = PublicSection.home;
    for (final s in PublicSection.values) {
      final box = _keys[s]!.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize || !box.attached) continue;
      if (box.localToGlobal(Offset.zero).dy <= line) current = s;
    }
    // At the very bottom, the last section is active even if it is short.
    if (_scroll.hasClients && _scroll.position.pixels >= _scroll.position.maxScrollExtent - 4) {
      current = PublicSection.values.lastWhere((s) => _keys[s]!.currentContext != null, orElse: () => current);
    }
    if (current != _active) setState(() => _active = current);
  }

  void _goTo(PublicSection s) {
    if (s == PublicSection.home) {
      if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 450), curve: Curves.easeInOut);
      return;
    }
    final ctx = _keys[s]!.currentContext;
    if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 450), curve: Curves.easeInOut);
  }

  bool _autoLoginChecked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // "/?login=1" (set by the router for protected URLs and /login) opens the modal once.
    if (_autoLoginChecked) return;
    _autoLoginChecked = true;
    final uri = milkLinkCurrentUri(context);
    if (uri.queryParameters['login'] == '1' && widget.auth?.status == AuthStatus.signedOut) {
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
    final from = safeReturnPath(milkLinkCurrentUri(context).queryParameters['from']);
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
    if (mounted && auth.status == AuthStatus.signedIn) milkLinkGo(this.context, from ?? '/app/home');
  }

  Future<void> _openApplication(BuildContext context, String path, String title) async {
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
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              'Your browser blocked opening $title in a new tab. '
              'Allow pop-ups for this site, or copy this link into a new tab:',
            ),
            const SizedBox(height: 8),
            SelectableText(uri.toString(), style: const TextStyle(color: MilkLinkColors.primary)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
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

  void _applyDonor() => _openApplication(context, '/apply/donor', 'Donor Application');
  void _applyRecipient() => _openApplication(context, '/apply/recipient', 'Recipient Application');

  Map<String, dynamic> get _sections => Map<String, dynamic>.from((_site['sections'] as Map?) ?? const {});

  /// System Settings text for [key], else the general default (or '').
  String _text(String key) {
    final v = '${_sections[key] ?? ''}'.trim();
    return v.isNotEmpty ? v : (publicDefaultText[key] ?? '');
  }

  List<Map<String, dynamic>> get _faqs {
    final custom = asMaps(_site['faqs']);
    return custom.isNotEmpty ? custom : [for (final f in _defaultFaqs) Map<String, dynamic>.from(f)];
  }

  @override
  Widget build(BuildContext context) {
    final visible = visiblePublicSections(_site);
    final compact = MediaQuery.sizeOf(context).width < _publicHeaderDesktopBreakpoint;
    final contact = Map<String, dynamic>.from((_site['contact'] as Map?) ?? const {});

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(compact ? 72 : 92),
        child: _Header(
          compact: compact,
          active: _active,
          onLink: _goTo,
          onLogin: () => _openLogin(context),
        ),
      ),
      endDrawer: compact
          ? Drawer(
              child: SafeArea(
                child: ListView(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Row(children: [
                      MilkLinkAssets.logo(height: 40),
                      const SizedBox(width: 10),
                      Text('MilkLink', style: Theme.of(context).textTheme.titleMedium?.copyWith(color: MilkLinkColors.primary, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                  const Divider(),
                  for (final s in publicHeaderSections)
                    ListTile(
                      title: Text(publicSectionLabels[s]!),
                      selected: _active == s,
                      selectedColor: MilkLinkColors.primary,
                      onTap: () {
                        Navigator.pop(context);
                        _goTo(s);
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
              ),
            )
          : null,
      body: SingleChildScrollView(
        controller: _scroll,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          KeyedSubtree(
            key: _keys[PublicSection.home],
            child: _Hero(onApplyDonor: _applyDonor, onApplyRecipient: _applyRecipient),
          ),
          _EntryCards(onApplyDonor: _applyDonor, onApplyRecipient: _applyRecipient, onLogin: () => _openLogin(context)),
          _Section(
            key: _keys[PublicSection.about],
            eyebrow: 'About MilkLink',
            title: 'About the Pasig City Human Milk Bank',
            child: _About(about: _text('about'), mission: _text('mission'), vision: _text('vision')),
          ),
          _Section(
            key: _keys[PublicSection.howItWorks],
            eyebrow: 'How It Works',
            title: 'Simple steps for donors and families',
            tinted: true,
            child: _HowItWorks(
              sections: _sections,
              onApplyDonor: _applyDonor,
              onApplyRecipient: _applyRecipient,
            ),
          ),
          // White background, navy headings and outlined cards, as in the reference design.
          _Section(
            key: _keys[PublicSection.updates],
            eyebrow: 'Events & Updates',
            title: 'News from the milk bank',
            child: _Updates(content: _content, failed: _failed),
          ),
          _CallToAction(onApplyDonor: _applyDonor, onApplyRecipient: _applyRecipient),
          _Section(
            key: _keys[PublicSection.faq],
            eyebrow: 'FAQ',
            title: 'Frequently asked questions',
            child: _Faq(_faqs),
          ),
          if (visible.contains(PublicSection.contact))
            _Section(
              key: _keys[PublicSection.contact],
              eyebrow: 'Contact',
              title: 'Contact us',
              tinted: true,
              child: _Contact(contact),
            ),
          _Footer(
            note: '${_site['footerNote'] ?? ''}',
            contact: contact,
            links: [for (final s in PublicSection.values) if (visible.contains(s)) s],
            onLink: _goTo,
            onApplyDonor: _applyDonor,
            onApplyRecipient: _applyRecipient,
          ),
        ]),
      ),
    );
  }
}

const double _maxContent = 1180;
const double _publicHeaderDesktopBreakpoint = 1024;
const double _publicHeaderMaxWidth = 1440;

/// Columns for a card grid of [width]: 3 from 900 px, 2 from 600 px, else 1.
int _columns(double width, {int max = 3}) => (width >= 900 ? 3 : (width >= 600 ? 2 : 1)).clamp(1, max);

/// Equal-width cards in rows, from a measured width.
Widget _cardGrid(List<Widget> children, {int max = 3, double gap = 16}) {
  return LayoutBuilder(builder: (context, c) {
    final cols = _columns(c.maxWidth, max: max);
    final w = (c.maxWidth - (cols - 1) * gap) / cols;
    return Wrap(spacing: gap, runSpacing: gap, children: [for (final child in children) SizedBox(width: w, child: child)]);
  });
}

class _Header extends StatelessWidget {
  const _Header({required this.compact, required this.active, required this.onLink, required this.onLogin});
  final bool compact;
  final PublicSection active;
  final ValueChanged<PublicSection> onLink;
  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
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
        border: const Border(bottom: BorderSide(color: MilkLinkColors.cardBorder)),
        boxShadow: [
          BoxShadow(color: MilkLinkColors.shadow.withValues(alpha: 0.06), blurRadius: 12, offset: const Offset(0, 3)),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.center,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _publicHeaderMaxWidth),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: compact ? 8 : 14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                if (compact)
                  Expanded(
                    child: InkWell(
                      onTap: () => onLink(PublicSection.home),
                      borderRadius: BorderRadius.circular(8),
                      child: Row(children: [
                        // Icon-only mark stays legible at phone widths.
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.asset(
                            MilkLinkAssets.markPath,
                            package: MilkLinkAssets.package,
                            height: 40,
                            width: 40,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => MilkLinkAssets.logo(height: 40),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            'MilkLink',
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(color: MilkLinkColors.primary, fontWeight: FontWeight.w700),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ),
                      ]),
                    ),
                  )
                else
                  InkWell(
                    onTap: () => onLink(PublicSection.home),
                    borderRadius: BorderRadius.circular(8),
                    child: Semantics(
                      label: 'MilkLink – Pasig City Human Milk Bank',
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        MilkLinkAssets.logo(height: 54),
                        const SizedBox(width: 14),
                        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(
                            'MilkLink',
                            style: Theme.of(context).textTheme.titleLarge?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700, height: 1.15),
                            maxLines: 1,
                          ),
                          if (showTagline)
                            Text(
                              'Pasig City Human Milk Bank',
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: MilkLinkColors.primary, fontWeight: FontWeight.w500),
                              maxLines: 1,
                            ),
                        ]),
                      ]),
                    ),
                  ),
                if (!compact) ...[
                  const SizedBox(width: 24),
                  const Spacer(),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final s in publicHeaderSections) _NavLink(label: publicSectionLabels[s]!, active: active == s, padding: linkPad, onTap: () => onLink(s)),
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
                  IconButton(tooltip: 'Login', onPressed: onLogin, icon: const Icon(Icons.login)),
                  Builder(builder: (c) => IconButton(tooltip: 'Menu', onPressed: () => Scaffold.of(c).openEndDrawer(), icon: const Icon(Icons.menu))),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Header link with an underline on the section in view.
class _NavLink extends StatelessWidget {
  const _NavLink({required this.label, required this.active, required this.padding, required this.onTap});
  final String label;
  final bool active;
  final double padding;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: active ? MilkLinkColors.primary : MilkLinkColors.heading,
        minimumSize: const Size(0, 48),
        padding: EdgeInsets.symmetric(horizontal: padding),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(label),
        const SizedBox(height: 4),
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 3,
          width: active ? 24 : 0,
          decoration: BoxDecoration(color: MilkLinkColors.accent, borderRadius: BorderRadius.circular(2)),
        ),
      ]),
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
      decoration: const BoxDecoration(
        color: MilkLinkColors.heading,
      ),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [MilkLinkColors.heading, MilkLinkColors.primary],
          ),
        ),
        alignment: Alignment.center,
        padding: EdgeInsets.symmetric(horizontal: MilkLinkSpacing.lg, vertical: compact ? 48 : 80),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxContent),
          child: LayoutBuilder(builder: (context, c) {
            final text = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20)),
                  child: const Text('Pasig City Human Milk Bank', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(height: 16),
                Text('Every Drop Gives a Newborn a Stronger Start.',
                    style: (compact ? theme.textTheme.headlineMedium : theme.textTheme.displaySmall)?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                const SizedBox(height: 16),
                Text(
                  'MilkLink connects breastfeeding mothers who can donate milk with infants in need of safe, screened donor human milk.',
                  style: theme.textTheme.bodyLarge?.copyWith(color: Colors.white, fontSize: compact ? 16 : 18),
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
                    label: const Text('Become a Milk Donor', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white, width: 1.5),
                      minimumSize: const Size(0, 52),
                      padding: const EdgeInsets.symmetric(horizontal: 22),
                    ),
                    onPressed: onApplyRecipient,
                    icon: const Icon(Icons.favorite_outline),
                    label: const Text('Request Donor Milk', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ]),
              ]);
            // Rounded slideshow with a soft shadow; never overlaps the text.
            final slides = DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 28, offset: const Offset(0, 12)),
                ],
              ),
              child: const _DonationSlideshow(),
            );
            // Stacked below 900px (phones, portrait tablets).
            if (c.maxWidth < 900) {
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                text,
                SizedBox(height: compact ? 28 : 36),
                Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 680), child: slides)),
              ]);
            }
            // Wider screens give the slideshow more room.
            final wide = c.maxWidth >= 1150;
            return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Expanded(flex: wide ? 5 : 1, child: text),
              SizedBox(width: wide ? 56 : 36),
              Expanded(flex: wide ? 6 : 1, child: slides),
            ]);
          }),
        ),
      ),
    );
  }
}

/// Entry points for each kind of visitor.
class _EntryCards extends StatelessWidget {
  const _EntryCards({required this.onApplyDonor, required this.onApplyRecipient, required this.onLogin});
  final VoidCallback onApplyDonor;
  final VoidCallback onApplyRecipient;
  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    final cards = [
      (Icons.volunteer_activism_outlined, 'Milk donors', 'Fill in the donor application and questionnaire online, then sign it electronically.', 'Apply as a donor', onApplyDonor),
      (Icons.child_care_outlined, 'Families', 'Apply for donor milk for your child and upload the required documents.', 'Apply as a recipient', onApplyRecipient),
      (Icons.badge_outlined, 'Registered users and staff', 'Log in to see your application, donations, milk requests and notifications.', 'Log in', onLogin),
    ];
    return Container(
      color: MilkLinkColors.paleBlue.withValues(alpha: 0.5),
      padding: const EdgeInsets.symmetric(vertical: MilkLinkSpacing.xl, horizontal: MilkLinkSpacing.md),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxContent),
          child: _cardGrid([
            for (final (icon, title, text, cta, onTap) in cards)
              _HoverCard(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.all(MilkLinkSpacing.lg),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(icon, color: MilkLinkColors.primary, size: 32),
                    const SizedBox(height: 12),
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 6),
                    Text(text),
                    const SizedBox(height: 16),
                    TextButton.icon(onPressed: onTap, icon: const Icon(Icons.arrow_forward), label: Text(cta)),
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Card that lifts slightly under the mouse. Taps go to [onTap] when given.
class _HoverCard extends StatefulWidget {
  const _HoverCard({required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<_HoverCard> createState() => _HoverCardState();
}

class _HoverCardState extends State<_HoverCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        transform: Matrix4.translationValues(0, _hover ? -3 : 0, 0),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
          border: Border.all(color: _hover ? MilkLinkColors.primary.withValues(alpha: 0.35) : MilkLinkColors.cardBorder),
          boxShadow: [
            BoxShadow(
              color: MilkLinkColors.shadow.withValues(alpha: _hover ? 0.12 : 0.05),
              blurRadius: _hover ? 18 : 8,
              offset: Offset(0, _hover ? 8 : 3),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
            child: ClipRRect(borderRadius: BorderRadius.circular(MilkLinkRadii.lg), child: widget.child),
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({super.key, required this.title, required this.child, this.eyebrow, this.tinted = false});
  final String title;
  final String? eyebrow;
  final Widget child;
  final bool tinted;

  @override
  Widget build(BuildContext context) {
    final compact = Breakpoints.ofContext(context) == WindowClass.compact;
    return Container(
      color: tinted ? MilkLinkColors.paleBlue.withValues(alpha: 0.35) : Colors.white,
      padding: EdgeInsets.symmetric(vertical: compact ? MilkLinkSpacing.xl : 64, horizontal: MilkLinkSpacing.md),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxContent),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (eyebrow != null)
              Text(eyebrow!.toUpperCase(),
                  style: const TextStyle(color: MilkLinkColors.accent, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
            const SizedBox(height: 6),
            Text(title, style: Theme.of(context).textTheme.headlineMedium),
            Container(margin: const EdgeInsets.only(top: 8, bottom: 24), width: 56, height: 4, color: MilkLinkColors.accent),
            child,
          ]),
        ),
      ),
    );
  }
}

/// Plain text entered by admins: blank lines separate paragraphs, "- " starts a bullet.
class _TextBlock extends StatelessWidget {
  const _TextBlock(this.text, {this.style});
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final style = this.style ?? Theme.of(context).textTheme.bodyLarge;
    final paragraphs = text.trim().split(RegExp(r'\n\s*\n'));
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 820),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final p in paragraphs)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final line in p.split('\n'))
                line.trimLeft().startsWith('- ')
                    ? Padding(
                        padding: const EdgeInsets.only(left: 8, bottom: 4),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('•  ', style: style),
                          Expanded(child: SelectableText(line.trimLeft().substring(2), style: style)),
                        ]),
                      )
                    : SelectableText(line, style: style),
            ]),
          ),
      ]),
    );
  }
}

/// About text with Mission and Vision cards beside it on wide screens.
class _About extends StatelessWidget {
  const _About({required this.about, required this.mission, required this.vision});
  final String about;
  final String mission;
  final String vision;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget card(IconData icon, String title, String text) => Container(
          padding: const EdgeInsets.all(MilkLinkSpacing.lg),
          decoration: BoxDecoration(
            color: MilkLinkColors.paleBlue.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icon, color: MilkLinkColors.primary),
              const SizedBox(width: 10),
              Flexible(child: Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: MilkLinkColors.heading))),
            ]),
            const SizedBox(height: 8),
            _TextBlock(text, style: theme.textTheme.bodyMedium),
          ]),
        );
    final cards = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const _Photo(MilkLinkAssets.staffPath, caption: 'Our milk bank team', semantic: 'Pasig City Human Milk Bank staff'),
      if (mission.isNotEmpty || vision.isNotEmpty) const SizedBox(height: 16),
      if (mission.isNotEmpty) card(Icons.flag_outlined, 'Our mission', mission),
      if (mission.isNotEmpty && vision.isNotEmpty) const SizedBox(height: 16),
      if (vision.isNotEmpty) card(Icons.visibility_outlined, 'Our vision', vision),
    ]);
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 900) {
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_TextBlock(about), const SizedBox(height: 8), cards]);
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 3, child: _TextBlock(about)),
        const SizedBox(width: 40),
        Expanded(flex: 2, child: cards),
      ]);
    });
  }
}

/// Numbered steps for donors and for families, with the milk bank's own
/// eligibility and process text (System Settings) when it has entered it.
class _HowItWorks extends StatelessWidget {
  const _HowItWorks({required this.sections, required this.onApplyDonor, required this.onApplyRecipient});
  final Map<String, dynamic> sections;
  final VoidCallback onApplyDonor;
  final VoidCallback onApplyRecipient;

  static const _donorSteps = [
    ('Apply online', 'Fill in the donor application and screening questionnaire, then sign it electronically.'),
    ('Screening', 'Milk bank staff review your answers and contact you for any tests or documents needed.'),
    ('Approval', 'Once approved, you receive your MilkLink account and donor guidance.'),
    ('Donate', 'Express and store your milk as instructed, then bring it to the milk bank or a collection point.'),
    ('Track', 'Log in to follow your donations and receive updates.'),
  ];

  static const _familySteps = [
    ('Apply online', 'Submit the recipient application for your child.'),
    ('Upload documents', 'Attach the required documents, such as the doctor\'s prescription or referral.'),
    ('Assessment', 'Staff review the documents and assess how much milk your child needs.'),
    ('Milk request', 'An approved application becomes a milk request that the milk bank prepares.'),
    ('Receive milk', 'Collect the milk at the milk bank and sign for it on hand-over.'),
  ];

  String _s(String k) => '${sections[k] ?? ''}'.trim();

  Widget _track(BuildContext context, IconData icon, String title, List<(String, String)> steps, List<(String, String)> details,
      String cta, VoidCallback onTap) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(MilkLinkSpacing.lg),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
        border: Border.all(color: MilkLinkColors.cardBorder),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(backgroundColor: MilkLinkColors.paleBlue, foregroundColor: MilkLinkColors.primary, child: Icon(icon)),
          const SizedBox(width: 12),
          Expanded(child: Text(title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 20),
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: MilkLinkColors.primary, shape: BoxShape.circle),
                child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(steps[i].$1, style: theme.textTheme.titleSmall),
                  Text(steps[i].$2, style: theme.textTheme.bodyMedium),
                ]),
              ),
            ]),
          ),
        for (final (label, text) in details)
          Theme(
            data: theme.copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              title: Text(label, style: theme.textTheme.titleSmall?.copyWith(color: MilkLinkColors.primary)),
              children: [_TextBlock(text, style: theme.textTheme.bodyMedium)],
            ),
          ),
        const SizedBox(height: 8),
        FilledButton.icon(onPressed: onTap, icon: const Icon(Icons.open_in_new, size: 18), label: Text(cta)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final donor = _track(
      context,
      Icons.volunteer_activism_outlined,
      'For milk donors',
      _donorSteps,
      [
        if (_s('donationInfo').isNotEmpty) ('About milk donation', _s('donationInfo')),
        if (_s('donationProcess').isNotEmpty) ('Donation process details', _s('donationProcess')),
        if (_s('donorEligibility').isNotEmpty) ('Who can donate', _s('donorEligibility')),
      ],
      'Apply as a donor',
      onApplyDonor,
    );
    final family = _track(
      context,
      Icons.child_care_outlined,
      'For recipient families',
      _familySteps,
      [
        if (_s('recipientProcess').isNotEmpty) ('Application details', _s('recipientProcess')),
        if (_s('recipientEligibility').isNotEmpty) ('Who can apply', _s('recipientEligibility')),
      ],
      'Apply for donor milk',
      onApplyRecipient,
    );
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 860) return Column(children: [donor, const SizedBox(height: 16), family]);
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: donor),
        const SizedBox(width: 24),
        Expanded(child: family),
      ]);
    });
  }
}

class _EmptyNote extends StatelessWidget {
  const _EmptyNote(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
        border: Border.all(color: MilkLinkColors.cardBorder),
      ),
      child: Column(children: [
        Icon(icon, size: 36, color: MilkLinkColors.primary.withValues(alpha: 0.6)),
        const SizedBox(height: 8),
        Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
      ]),
    );
  }
}

/// Announcements, events (upcoming and past) and articles, each with its own
/// empty state. Only published, Public-audience items reach this page.
class _Updates extends StatefulWidget {
  const _Updates({required this.content, required this.failed});
  final Map<String, List<Map<String, dynamic>>> content;
  final Set<String> failed;

  @override
  State<_Updates> createState() => _UpdatesState();
}

class _UpdatesState extends State<_Updates> {
  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _group('announcements', 'announcements', 'Announcements', 'No announcements at the moment.'),
      const SizedBox(height: 48),
      _group('events', 'events', 'Events', 'No upcoming events right now. Please check back soon.'),
      const SizedBox(height: 48),
      _group('pastEvents', 'events', 'Our Milk Bank Activities', 'Activities will appear here after they take place.'),
      const SizedBox(height: 48),
      _group('articles', 'articles', 'Articles & News', 'No articles have been published yet.'),
    ]);
  }

  /// Heading with count and divider, then the cards or an empty or error note.
  Widget _group(String key, String type, String title, String empty, {Widget? lead}) {
    final items = widget.content[key];
    final Widget body;
    if (items == null) {
      body = widget.failed.contains(key)
          ? const _EmptyNote(Icons.cloud_off_outlined, 'This list could not be loaded. Please try again later.')
          : const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    } else if (items.isEmpty) {
      body = _EmptyNote(Icons.inbox_outlined, empty);
    } else {
      body = Wrap(spacing: 16, runSpacing: 16, children: [for (final i in items) _ContentCard(type: type, item: i)]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _GroupHeading(title, count: items?.length),
      const SizedBox(height: 16),
      if (lead != null) ...[lead, const SizedBox(height: 20)],
      body,
    ]);
  }
}

/// "Title (count) ———" heading, as in the reference design.
class _GroupHeading extends StatelessWidget {
  const _GroupHeading(this.title, {this.count});
  final String title;
  final int? count;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Flexible(
        child: Text(title,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700),
            overflow: TextOverflow.ellipsis),
      ),
      if (count != null && count! > 0) ...[
        const SizedBox(width: 10),
        Container(
          constraints: const BoxConstraints(minWidth: 26),
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: _actionBlue, borderRadius: BorderRadius.circular(13)),
          child: Text('$count', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
        ),
      ],
      const SizedBox(width: 16),
      const Expanded(child: Divider(color: MilkLinkColors.heading, thickness: 1, height: 1)),
    ]);
  }
}

/// Royal blue of the View buttons and count badges (was pink).
const _actionBlue = MilkLinkColors.primary;

/// Card size, the same for every card so rows line up.
const double _cardWidth = 300;
const double _cardHeight = 420;
const double _cardImageHeight = 170;

/// Outlined card: featured image, title, date, excerpt and a pink View button.
class _ContentCard extends StatelessWidget {
  const _ContentCard({required this.type, required this.item});
  final String type;
  final Map<String, dynamic> item;

  /// The cover, else the first gallery image.
  String? get _featured => coverUrl(item) ?? contentImages(item).map((i) => i.url).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final url = _featured;
    final placeholder = Center(
      child: Icon(switch (type) { 'events' => Icons.event_outlined, 'articles' => Icons.menu_book_outlined, _ => Icons.campaign_outlined },
          size: 44, color: Colors.white),
    );
    return LayoutBuilder(builder: (context, c) {
      // One card per row on narrow phones, otherwise the fixed reference width.
      final width = c.maxWidth < _cardWidth + 16 ? c.maxWidth : _cardWidth;
      return SizedBox(
        width: width,
        height: _cardHeight,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: MilkLinkColors.heading.withValues(alpha: 0.85)),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 8, offset: const Offset(0, 3))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                height: _cardImageHeight,
                width: double.infinity,
                color: MilkLinkColors.lightBlue,
                child: url == null
                    ? placeholder
                    : Image.network(url, fit: BoxFit.contain, semanticLabel: 'Featured image', errorBuilder: (_, __, ___) => placeholder),
              ),
            ),
            const SizedBox(height: 20),
            Text('${item['title']}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.primary, fontWeight: FontWeight.w700, fontSize: 18)),
            const SizedBox(height: 4),
            Text(_dateLine(type, item),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(fontStyle: FontStyle.italic)),
            const SizedBox(height: 12),
            Expanded(
              child: Text(contentSummary(item, max: 140), maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(height: 1.5)),
            ),
            Align(
              alignment: Alignment.bottomRight,
              child: FilledButton.icon(
                onPressed: () => showPublicContentDetails(context, type, item),
                style: FilledButton.styleFrom(
                  backgroundColor: _actionBlue,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  textStyle: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.6),
                ),
                icon: const Icon(Icons.visibility_outlined, size: 20),
                label: const Text('VIEW'),
              ),
            ),
          ]),
        ),
      );
    });
  }
}

/// "Published on …" for announcements and articles; the event date line for events.
String _dateLine(String type, Map<String, dynamic> item) =>
    type == 'events' ? eventWhen(item) : 'Published on ${formatDate(parseDate(item['publicationDate'] ?? item['createdAt']))}';

/// Full title, date, content and every image (cover first) in a carousel.
/// A Dialog, not an AlertDialog: the carousel must not be measured intrinsically.
Future<void> showPublicContentDetails(BuildContext context, String type, Map<String, dynamic> item) {
  return showDialog(context: context, builder: (_) => _PublicDetails(type: type, item: item));
}

class _PublicDetails extends StatelessWidget {
  const _PublicDetails({required this.type, required this.item});
  final String type;
  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cover = coverUrl(item);
    final urls = <String>{if (cover != null) cover, ...contentImages(item).map((i) => i.url)}.toList();
    final body = '${item['content'] ?? item['description'] ?? ''}'.trim();
    final summary = '${item['summary'] ?? ''}'.trim();
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 820, maxHeight: size.height * 0.9),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 8, 0),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('${item['title']}', style: theme.textTheme.headlineSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                ),
              ),
              IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
            ]),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(_dateLine(type, item), style: theme.textTheme.bodyMedium?.copyWith(fontStyle: FontStyle.italic)),
                if (type == 'events' && eventStatus(item) != 'Past')
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('${eventCapacity(item)} · Log in to register.', style: theme.textTheme.bodySmall),
                  ),
                const SizedBox(height: 16),
                if (urls.isNotEmpty) ...[_Carousel(urls), const SizedBox(height: 20)],
                if (summary.isNotEmpty) ...[
                  Text(summary, style: theme.textTheme.bodyLarge?.copyWith(fontStyle: FontStyle.italic)),
                  const SizedBox(height: 12),
                ],
                _TextBlock(body),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Image carousel: arrows, dots and a counter when there is more than one
/// image. Tapping an image opens it full size.
class _Carousel extends StatefulWidget {
  const _Carousel(this.urls);
  final List<String> urls;

  @override
  State<_Carousel> createState() => _CarouselState();
}

class _CarouselState extends State<_Carousel> {
  final _page = PageController();
  int _i = 0;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _go(int i) => _page.animateToPage(i % widget.urls.length, duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);

  @override
  Widget build(BuildContext context) {
    final many = widget.urls.length > 1;
    Widget arrow(IconData icon, String tip, VoidCallback onTap) => IconButton.filledTonal(
          tooltip: tip,
          onPressed: onTap,
          style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.85)),
          icon: Icon(icon),
        );
    return Column(children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 16 / 10,
          child: ColoredBox(
            color: MilkLinkColors.lightBlue,
            child: Stack(fit: StackFit.expand, children: [
              PageView.builder(
                controller: _page,
                itemCount: widget.urls.length,
                onPageChanged: (i) => setState(() => _i = i),
                itemBuilder: (context, i) => GestureDetector(
                  onTap: () => showImagePreview(context, widget.urls, index: i),
                  child: Image.network(
                    widget.urls[i],
                    fit: BoxFit.contain,
                    semanticLabel: 'Image ${i + 1} of ${widget.urls.length}',
                    errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image_outlined, size: 40)),
                  ),
                ),
              ),
              if (many) ...[
                Positioned(left: 8, top: 0, bottom: 0, child: Center(child: arrow(Icons.chevron_left, 'Previous image', () => _go(_i - 1)))),
                Positioned(right: 8, top: 0, bottom: 0, child: Center(child: arrow(Icons.chevron_right, 'Next image', () => _go(_i + 1)))),
                Positioned(
                  right: 10,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                    child: Text('${_i + 1} / ${widget.urls.length}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                  ),
                ),
              ],
            ]),
          ),
        ),
      ),
      if (many) ...[
        const SizedBox(height: 10),
        Wrap(spacing: 6, children: [
          for (var i = 0; i < widget.urls.length; i++)
            GestureDetector(
              onTap: () => _go(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: i == _i ? 20 : 8,
                height: 8,
                decoration: BoxDecoration(color: i == _i ? _actionBlue : MilkLinkColors.lightBlue, borderRadius: BorderRadius.circular(4)),
              ),
            ),
        ]),
      ],
    ]);
  }
}

/// Closing call to action for both kinds of applicant.
class _CallToAction extends StatelessWidget {
  const _CallToAction({required this.onApplyDonor, required this.onApplyRecipient});
  final VoidCallback onApplyDonor;
  final VoidCallback onApplyRecipient;

  @override
  Widget build(BuildContext context) {
    final compact = Breakpoints.ofContext(context) == WindowClass.compact;
    final theme = Theme.of(context);
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [MilkLinkColors.heading, MilkLinkColors.primary]),
      ),
      padding: EdgeInsets.symmetric(vertical: compact ? 40 : 56, horizontal: MilkLinkSpacing.md),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxContent),
          child: Column(children: [
            Text('Share the gift of breast milk',
                textAlign: TextAlign.center,
                style: (compact ? theme.textTheme.headlineSmall : theme.textTheme.headlineMedium)?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Text(
                'Your extra milk can help a premature or sick baby grow stronger. Families in need can apply for safe, screened donor milk.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(color: Colors.white),
              ),
            ),
            const SizedBox(height: 24),
            Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 12, children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: MilkLinkColors.heading,
                  minimumSize: const Size(0, 52),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                ),
                onPressed: onApplyDonor,
                icon: const Icon(Icons.volunteer_activism_outlined),
                label: const Text('Apply as a Milk Donor', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white, width: 1.5),
                  minimumSize: const Size(0, 52),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                ),
                onPressed: onApplyRecipient,
                icon: const Icon(Icons.favorite_outline),
                label: const Text('Apply to Receive Donor Milk', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Bundled photo at a fixed aspect ratio: covers its box without stretching,
/// rounded, with an optional caption on a dark fade for readability.
class _Photo extends StatelessWidget {
  const _Photo(this.path, {this.caption, this.semantic});
  final String path;
  final String? caption;
  final String? semantic;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(fit: StackFit.expand, children: [
          Image(
            image: MilkLinkAssets.image(path),
            fit: BoxFit.cover,
            semanticLabel: semantic,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, __, ___) => Container(
              color: MilkLinkColors.paleBlue,
              alignment: Alignment.center,
              child: const Icon(Icons.image_outlined, color: MilkLinkColors.primary, size: 40),
            ),
          ),
          if (caption != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 28, 16, 12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, MilkLinkColors.heading.withValues(alpha: 0.8)],
                  ),
                ),
                child: Text(caption!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Donation drive slideshow in the hero: one photo at a time,
/// auto-advancing, with arrows and dots. Hovering pauses playback.
class _DonationSlideshow extends StatefulWidget {
  const _DonationSlideshow();

  @override
  State<_DonationSlideshow> createState() => _DonationSlideshowState();
}

class _DonationSlideshowState extends State<_DonationSlideshow> {
  static const _interval = Duration(seconds: 5);
  static const _transition = Duration(milliseconds: 600);
  static const _captions = [
    'Donation drive with partner health centers',
    'Donors bringing expressed milk to the milk bank',
    'Milk collected for Pasig City infants',
    'Breastmilk Donation Drive at Pasig City General Hospital',
  ];

  final _pages = PageController();
  Timer? _timer;
  int _index = 0;
  bool _hover = false;

  int get _count => MilkLinkAssets.donationPaths.length;

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Decode every slide up front so transitions never flash empty.
    for (final p in MilkLinkAssets.donationPaths) {
      precacheImage(MilkLinkAssets.image(p), context, onError: (_, __) {});
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  /// Restarts the countdown, so a manual change gets a full interval.
  void _restart() {
    _timer?.cancel();
    if (_hover) return;
    _timer = Timer.periodic(_interval, (_) => _go(_index + 1));
  }

  void _go(int i, {bool manual = false}) {
    if (!mounted || !_pages.hasClients) return;
    final target = i % _count;
    _pages.animateToPage(target, duration: _transition, curve: Curves.easeInOutCubic);
    if (manual) _restart();
  }

  void _setHover(bool v) {
    _hover = v;
    v ? _timer?.cancel() : _restart();
  }

  Widget _arrow(IconData icon, String tip, VoidCallback onTap) => Material(
        color: Colors.white.withValues(alpha: 0.9),
        shape: const CircleBorder(),
        elevation: 2,
        child: IconButton(
          tooltip: tip,
          onPressed: onTap,
          icon: Icon(icon, color: MilkLinkColors.primary),
          constraints: const BoxConstraints.tightFor(width: 44, height: 44),
          padding: EdgeInsets.zero,
        ),
      );

  @override
  Widget build(BuildContext context) {
    const paths = MilkLinkAssets.donationPaths;
    return MouseRegion(
      onEnter: (_) => _setHover(true),
      onExit: (_) => _setHover(false),
      child: LayoutBuilder(builder: (context, c) {
        final narrow = c.maxWidth < 600;
        // Fixed ratio: the box never changes height between slides.
        return ClipRRect(
          borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
          child: AspectRatio(
            aspectRatio: narrow ? 4 / 3 : 16 / 9,
            child: Stack(fit: StackFit.expand, children: [
              ColoredBox(
                color: MilkLinkColors.paleBlue,
                child: PageView.builder(
                  controller: _pages,
                  itemCount: paths.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (_, i) => Semantics(
                    label: _captions[i % _captions.length],
                    image: true,
                    child: _Photo(paths[i], caption: _captions[i % _captions.length]),
                  ),
                ),
              ),
              Positioned(
                left: 12,
                top: 0,
                bottom: 0,
                child: Center(child: _arrow(Icons.chevron_left, 'Previous photo', () => _go(_index - 1 + _count, manual: true))),
              ),
              Positioned(
                right: 12,
                top: 0,
                bottom: 0,
                child: Center(child: _arrow(Icons.chevron_right, 'Next photo', () => _go(_index + 1, manual: true))),
              ),
              Positioned(
                top: 12,
                left: 0,
                right: 0,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (var i = 0; i < paths.length; i++)
                    Semantics(
                      button: true,
                      label: 'Show photo ${i + 1} of ${paths.length}',
                      child: InkWell(
                        onTap: () => _go(i, manual: true),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            width: i == _index ? 24 : 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: i == _index ? MilkLinkColors.primary : Colors.white.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(color: MilkLinkColors.primary.withValues(alpha: 0.6)),
                            ),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
            ]),
          ),
        );
      }),
    );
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
              title: Text('${faqs[i]['question']}', style: Theme.of(context).textTheme.titleSmall),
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
    final address = '${contact['address'] ?? ''}'.trim();
    final hours = '${contact['hours'] ?? ''}'.trim();
    final phone = '${contact['phone'] ?? ''}'.trim().isEmpty ? _officialPhone : '${contact['phone']}'.trim();
    final email = '${contact['email'] ?? ''}'.trim().isEmpty ? _officialEmail : '${contact['email']}'.trim();
    final telDigits = phone.replaceAll(RegExp(r'[^0-9+]'), '');

    final items = <(IconData, String, String, String?)>[
      if (address.isNotEmpty) (Icons.place_outlined, 'Address', address, null),
      (Icons.phone_outlined, 'Phone', phone, 'tel:$telDigits'),
      (Icons.email_outlined, 'Email', email, 'mailto:$email'),
      (Icons.facebook_outlined, 'Facebook Page', 'facebook.com/pcghhmb', _officialFacebookUrl),
      if (hours.isNotEmpty) (Icons.schedule_outlined, 'Office hours', hours, null),
    ];

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 32, runSpacing: 20, children: [
        for (final (icon, label, value, url) in items)
          SizedBox(
            width: 260,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, color: MilkLinkColors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: Theme.of(context).textTheme.titleSmall),
                  if (url != null)
                    InkWell(
                      onTap: () => openExternalUrl(url),
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          value,
                          style: const TextStyle(
                            color: MilkLinkColors.primary,
                            decoration: TextDecoration.underline,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    )
                  else
                    SelectableText(value),
                ]),
              ),
            ]),
          ),
      ]),
      const SizedBox(height: 24),
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: MilkLinkColors.paleBlue,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: MilkLinkColors.lightBlue),
        ),
        child: Wrap(
          spacing: 20,
          runSpacing: 16,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  'Need to reach the Pasig City General Hospital Human Milk Bank?',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Send a message to our staff on our official Facebook page for inquiries, donor coordination, or milk request follow-ups.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ]),
            ),
            FilledButton.icon(
              onPressed: () => openExternalUrl(_officialFacebookUrl),
              style: FilledButton.styleFrom(
                backgroundColor: MilkLinkColors.primary,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
              ),
              icon: const Icon(Icons.facebook),
              label: const Text('Message Us on Facebook', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    ]);
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.note,
    required this.contact,
    required this.links,
    required this.onLink,
    required this.onApplyDonor,
    required this.onApplyRecipient,
  });
  final String note;
  final Map<String, dynamic> contact;
  final List<PublicSection> links;
  final ValueChanged<PublicSection> onLink;
  final VoidCallback onApplyDonor;
  final VoidCallback onApplyRecipient;

  Future<void> _legal(BuildContext context, String title, String asset) async {
    String text;
    try {
      text = await rootBundle.loadString('packages/milklink_shared/contracts/legal/$asset');
    } catch (_) {
      text = 'This document could not be loaded.';
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(width: 720, child: SingleChildScrollView(child: SelectableText(text))),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const light = TextStyle(color: Colors.white70);
    const heading = TextStyle(color: Colors.white, fontWeight: FontWeight.w600);
    Widget link(String text, VoidCallback onTap) => InkWell(
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(text, style: light)),
        );
    final address = '${contact['address'] ?? ''}'.trim();
    final hours = '${contact['hours'] ?? ''}'.trim();
    final phone = '${contact['phone'] ?? ''}'.trim().isEmpty ? _officialPhone : '${contact['phone']}'.trim();
    final email = '${contact['email'] ?? ''}'.trim().isEmpty ? _officialEmail : '${contact['email']}'.trim();
    final telDigits = phone.replaceAll(RegExp(r'[^0-9+]'), '');

    final contactRows = <(IconData, String, String?)>[
      if (address.isNotEmpty) (Icons.place_outlined, address, null),
      (Icons.phone_outlined, phone, 'tel:$telDigits'),
      (Icons.email_outlined, email, 'mailto:$email'),
      (Icons.facebook_outlined, 'facebook.com/pcghhmb', _officialFacebookUrl),
      if (hours.isNotEmpty) (Icons.schedule_outlined, hours, null),
    ];
    return Container(
      color: MilkLinkColors.heading,
      padding: const EdgeInsets.symmetric(vertical: MilkLinkSpacing.xl, horizontal: MilkLinkSpacing.md),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxContent),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 48, runSpacing: 24, children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(MilkLinkRadii.sm)),
                      child: MilkLinkAssets.logo(height: 40),
                    ),
                    const SizedBox(width: 12),
                    const Text('MilkLink', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
                  ]),
                  const SizedBox(height: 12),
                  const Text('Pasig City Human Milk Bank', style: TextStyle(color: Colors.white)),
                  if (note.isNotEmpty) ...[const SizedBox(height: 8), Text(note, style: light)],
                ]),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Contact', style: heading),
                  const SizedBox(height: 8),
                  for (final (icon, value, url) in contactRows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Icon(icon, size: 18, color: Colors.white70),
                        const SizedBox(width: 8),
                        Flexible(
                          child: url != null
                              ? InkWell(
                                  onTap: () => openExternalUrl(url),
                                  child: Text(value, style: light.copyWith(decoration: TextDecoration.underline)),
                                )
                              : SelectableText(value, style: light),
                        ),
                      ]),
                    ),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Quick links', style: heading),
                const SizedBox(height: 8),
                for (final l in links) link(publicSectionLabels[l]!, () => onLink(l)),
              ]),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Apply', style: heading),
                const SizedBox(height: 8),
                link('Donor application', onApplyDonor),
                link('Recipient application', onApplyRecipient),
                const SizedBox(height: 16),
                const Text('Legal', style: heading),
                const SizedBox(height: 8),
                link('Privacy Notice', () => _legal(context, 'Privacy Notice', 'privacy.md')),
                link('Terms and Conditions', () => _legal(context, 'Terms and Conditions', 'terms.md')),
              ]),
            ]),
            const SizedBox(height: 24),
            const Divider(color: Colors.white24),
            const SizedBox(height: 8),
            Text('© ${DateTime.now().year} MilkLink. Personal data is handled under RA 10173, the Data Privacy Act of 2012.', style: light),
          ]),
        ),
      ),
    );
  }
}
