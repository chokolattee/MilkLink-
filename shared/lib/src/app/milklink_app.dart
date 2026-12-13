import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../api/api_client.dart';
import '../auth/app_user.dart';
import '../auth/auth_controller.dart';
import '../auth/token_store.dart';
import '../rules/modules.dart';
import '../offline/offline_queue.dart';
import '../realtime/notification_center.dart';
import 'record_links.dart';

/// Navigates within the MilkLink router (lets app shells avoid importing go_router).
void milkLinkGo(BuildContext context, String path) => GoRouter.of(context).go(path);

/// The URL of the page being shown (path and query), for apps without a direct go_router dependency.
Uri milkLinkCurrentUri(BuildContext context) => GoRouterState.of(context).uri;

/// Opens [path] on top of the current page. The page underneath keeps its
/// state (search, filters, page), so going back returns to it unchanged.
/// Completes when that page is closed.
Future<void> milkLinkPush(BuildContext context, String path) => GoRouter.of(context).push<void>(path);

/// Back from a pushed page: returns to the page underneath when there is one,
/// otherwise (direct link or browser refresh) opens [fallback].
void milkLinkBack(BuildContext context, String fallback) {
  final router = GoRouter.of(context);
  if (router.canPop()) {
    router.pop();
  } else {
    router.go(fallback);
  }
}

/// Whether [milkLinkBack] would return to a page underneath.
bool milkLinkCanPop(BuildContext context) => GoRouter.of(context).canPop();

// Content pages use the item's own opaque ref, so an unknown 22-character
// segment there is a ref, not a stale handle.
const _contentPrefixes = ['/app/news/', '/app/content/', '/news/'];

/// Rewrites a signed-in page URL so it holds no database id: every 24-hex
/// ObjectId path segment, and an ObjectId `?id=`, becomes a session handle
/// ([RecordLinks]). A record-page handle this session never issued (a link
/// copied from someone else, or from before sign-out) leads to the list page
/// above it. Returns null when the URL needs no change.
///
/// Hiding ids is not access control: the API checks every record request.
String? maskRecordIds(Uri uri) {
  final path = uri.path;
  if (!path.startsWith('/app/') && !path.startsWith('/news/')) return null;
  final links = RecordLinks.instance;
  final content = _contentPrefixes.any(path.startsWith);
  final segments = uri.pathSegments;
  final out = <String>[];
  var changed = false;
  for (final s in segments) {
    if (RecordLinks.objectId.hasMatch(s)) {
      out.add(links.handleFor(s));
      changed = true;
    } else if (!content && RecordLinks.handleFormat.hasMatch(s) && !links.isHandle(s)) {
      // Stale or foreign handle: open the list it belongs to instead.
      return '/${out.join('/')}';
    } else {
      out.add(s);
    }
  }
  final query = Map<String, String>.of(uri.queryParameters);
  final qid = query['id'];
  if (qid != null && RecordLinks.objectId.hasMatch(qid)) {
    query['id'] = links.handleFor(qid);
    changed = true;
  }
  if (!changed) return null;
  return Uri(path: '/${out.join('/')}', queryParameters: query.isEmpty ? null : query).toString();
}

/// Content types with a detail page.
const contentDetailTypes = {'announcements', 'articles', 'events'};

/// The URL segment for a content item: its opaque `ref` from the API, never
/// the database `_id`. Pass the item map; a bare string is used as given
/// (a ref already taken from a URL). The API resolves the ref and applies the
/// viewer's access rules, so a guessed or edited link is only ever a 404.
String contentUrlRef(Object item) {
  if (item is Map) return Uri.encodeComponent('${item['ref'] ?? item['_id']}');
  return Uri.encodeComponent('$item');
}

/// Full-page detail of a published announcement, article or event for a
/// signed-in reader (donor, recipient or staff account).
String contentDetailPath(String type, Object item) => '/app/news/$type/${contentUrlRef(item)}';

/// The same detail page for signed-out visitors of the public website.
String publicContentDetailPath(String type, Object item) => '/news/$type/${contentUrlRef(item)}';

/// Content Management's own detail page (drafts and archived items included).
String contentAdminDetailPath(String type, Object item) => '/app/content/$type/${contentUrlRef(item)}';

// Module access needed for each page group (see rules/permissions.dart).
// The backend checks the same grants on every API call.
const donationViewPermissions = ['donations'];
const storageViewPermissions = ['storage'];
// Milk Requests, Dispensing and Request History all open request records.
const requestViewPermissions = ['requests', 'dispensing', 'request-history'];
const batchViewPermissions = ['batches'];
const reportViewPermissions = ['reports'];

/// Where a signed-in user lands: the dashboard, or for a staff or admin account
/// without Dashboard access, the first page they may open (Account Settings is always open).
String landingPath(AppUser user) {
  if (Modules.home.visibleTo(user)) return Modules.home.path;
  for (final m in Modules.all) {
    if (m.platform == ModulePlatform.both || m.platform == ModulePlatform.website) {
      if (m.key != 'news' && m.key != 'account' && m.visibleTo(user)) return m.path;
    }
  }
  return Modules.account.path;
}

/// Route guard. Kept pure so it can be unit-tested.
String? authRedirect(AuthController auth, String location) {
  const publicPaths = ['/', '/login', '/apply/donor', '/apply/recipient'];
  switch (auth.status) {
    case AuthStatus.unknown:
      return location == '/splash' ? null : '/splash';
    case AuthStatus.signedOut:
      return publicPaths.contains(location) ? null : '/login';
    case AuthStatus.activationRequired:
      return location == '/activate' ? null : '/activate';
    case AuthStatus.signedIn:
      final user = auth.user!;
      // Pages a user may not open send them to their landing page, which is
      // always open to them (no redirect loop when the Dashboard is not assigned).
      final home = landingPath(user);
      final deny = location == home ? null : home;
      if (location == '/login' || location == '/activate' || location == '/splash' || location.startsWith('/apply/')) {
        return home;
      }
      if (location.startsWith('/app/users') && !user.hasModule('users')) return deny;
      if (location.startsWith('/app/accounts') && !user.hasModule('accounts')) return deny;
      if (location.startsWith('/app/applications/donor') && !user.hasModule('donor-applications')) return deny;
      if (location.startsWith('/app/applications/recipient') && !user.hasModule('recipient-applications')) return deny;
      if (location.startsWith('/app/my-application') && !user.isDonor && !user.isRecipient) return deny;
      if (location.startsWith('/app/my-donations') && !user.isDonor) return deny;
      if (location.startsWith('/app/schedules') && !user.hasModule('schedules')) return deny;
      if (location.startsWith('/app/collections') && !user.hasModule('schedules')) return deny;
      if (location.startsWith('/app/donations') && !user.can(donationViewPermissions)) return deny;
      if (location.startsWith('/app/content') && !user.hasModule('content')) return deny;
      if (location.startsWith('/app/site-settings') && !user.hasModule('site-settings')) return deny;
      if (location.startsWith('/app/reports') && !user.can(reportViewPermissions)) return deny;
      if (location.startsWith('/app/my-requests') && !user.isRecipient) return deny;
      // Recipients may open their own request detail; the backend checks ownership.
      if (location == '/app/requests' && !user.can(requestViewPermissions)) return deny;
      if (location.startsWith('/app/requests/') && !user.isRecipient && !user.can(requestViewPermissions)) return deny;
      if (location == '/app/batches/new' && !user.canDo('batches', 'create')) return deny;
      if (location.startsWith('/app/batches') && !user.can(batchViewPermissions)) return deny;
      // Check storage-units before storage: both share the prefix.
      if (location.startsWith('/app/storage-units')) return user.hasModule('storage') ? null : deny;
      if (location.startsWith('/app/storage') && !user.can(storageViewPermissions)) return deny;
      // Every other catalogued page follows its module rule. Request details are
      // excluded: recipients open their own, and the backend checks ownership.
      final module = Modules.forLocation(location);
      if (module != null && !location.startsWith('/app/requests/') && !module.visibleTo(user)) return deny;
      return null;
  }
}

const _publicPaths = ['/', '/login', '/apply/donor', '/apply/recipient'];

/// Public pages, including the public content detail pages (`/news/:type/:id`).
bool _isPublic(String path) => _publicPaths.contains(path) || path.startsWith('/news/');

/// Accepts only same-site paths ("/x"), never "//host" or full URLs.
String? safeReturnPath(String? from) {
  if (from == null || !from.startsWith('/') || from.startsWith('//') || from.startsWith('/splash')) return null;
  return from;
}

String _landingWithLogin(String? from) =>
    Uri(path: '/', queryParameters: {'login': '1', if (from != null && from != '/') 'from': from}).toString();

/// Website route guard. Kept pure so it can be unit-tested; mobile keeps [authRedirect].
/// - Signed out: public pages open normally; protected URLs (and `/login`) show the
///   landing page with the login modal (`/?login=1&from=...`), never a full-page login.
/// - Signed in: `/` still shows the landing page; every other rule is [authRedirect].
/// - The URL being opened survives the splash screen, so browser refresh keeps the page.
String? webRedirect(AuthController auth, Uri uri) {
  final loc = uri.path;
  final from = safeReturnPath(uri.queryParameters['from']);
  switch (auth.status) {
    case AuthStatus.unknown:
      if (loc == '/splash') return null;
      return Uri(path: '/splash', queryParameters: {'from': uri.toString()}).toString();
    case AuthStatus.signedOut:
      if (loc == '/splash') {
        if (from == null) return '/';
        final fromPath = Uri.parse(from).path;
        return _isPublic(fromPath) && fromPath != '/login' ? from : _landingWithLogin(from);
      }
      if (loc == '/login') return _landingWithLogin(from);
      if (_isPublic(loc)) return null;
      return _landingWithLogin(uri.toString());
    case AuthStatus.activationRequired:
      return authRedirect(auth, loc);
    case AuthStatus.signedIn:
      if (loc == '/') return null;
      if (loc == '/splash') {
        if (from == null) return '/';
        final fromPath = Uri.parse(from).path;
        if (fromPath == '/') return from;
        return authRedirect(auth, fromPath) ?? from;
      }
      return authRedirect(auth, loc);
  }
}

/// Builds the frame around signed-in pages. Each app supplies its own
/// (bottom navigation on mobile, sidebar portal on the website).
typedef PortalShellBuilder = Widget Function(BuildContext context, AuthController auth, String location, Widget child);

/// Path and query parameters of the page being opened.
class PageParams {
  const PageParams({this.path = const {}, this.query = const {}});

  /// Params as pages expect them: URL handles (see [RecordLinks]) turned back
  /// into the record ids the API takes. Unknown values pass through unchanged.
  factory PageParams.unmasked(Map<String, String> path, Map<String, String> query) {
    String un(String v) => RecordLinks.instance.idFor(v) ?? v;
    return PageParams(
      path: {for (final e in path.entries) e.key: un(e.value)},
      query: {for (final e in query.entries) e.key: e.key == 'id' ? un(e.value) : e.value},
    );
  }

  final Map<String, String> path;
  final Map<String, String> query;

  /// A path parameter, falling back to a query parameter of the same name.
  String? operator [](String key) => path[key] ?? query[key];
}

/// The platform's own pages, keyed by route path (path parameters such as
/// `/app/requests/:id` are allowed). Every signed-in page comes from here:
/// shared holds no portal screens. Access rules still come from [authRedirect].
/// Insertion order matters: declare fixed paths (for example
/// `/app/my-requests/history`) before `:id` patterns.
typedef PlatformPages = Map<String, Widget Function(BuildContext context, AuthController auth, PageParams params)>;

typedef EntryPageBuilder = Widget Function(BuildContext context, AuthController auth);

/// The pages outside the signed-in portal. Every app draws its own: shared
/// holds routing and access rules only, never screens.
class EntryPages {
  const EntryPages({
    required this.splash,
    required this.notFound,
    required this.login,
    required this.activation,
    required this.applyDonor,
    required this.applyRecipient,
  });

  final WidgetBuilder splash;

  /// A link to a page this platform does not have (for example an old notification).
  final WidgetBuilder notFound;
  final EntryPageBuilder login;
  final EntryPageBuilder activation;

  /// Public application forms. [onExit] returns to the landing or login page.
  final Widget Function(BuildContext context, ApiClient api, VoidCallback onExit) applyDonor;
  final Widget Function(BuildContext context, ApiClient api, VoidCallback onExit) applyRecipient;
}

GoRouter buildRouter(
  AuthController auth, {
  required EntryPages entryPages,
  Widget Function(BuildContext context)? publicLanding,
  Widget Function(BuildContext context, AuthController auth)? publicLandingWithAuth,
  PortalShellBuilder? shellBuilder,
  PlatformPages platformPages = const {},
  Widget Function(BuildContext context, AuthController auth, String type, String id)? publicContentPage,
}) {
  // Pushed detail pages (milkLinkPush) get their own URL, so the browser can
  // refresh or share them.
  GoRouter.optionURLReflectsImperativeAPIs = true;
  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: auth,
    redirect: (context, state) {
      // Database ids never stay in the address bar (see RecordLinks).
      final masked = maskRecordIds(state.uri);
      if (masked != null) return masked;
      // Website (has a public landing page): landing first, login as a modal.
      if (publicLanding != null || publicLandingWithAuth != null) return webRedirect(auth, state.uri);
      // Mobile: unchanged; signed-out users get the login screen.
      final target = authRedirect(auth, state.matchedLocation);
      // Without a public landing page (mobile), "/" goes straight to login or home.
      if (target == null && state.matchedLocation == '/' && publicLanding == null) {
        return auth.status == AuthStatus.signedIn ? landingPath(auth.user!) : '/login';
      }
      return target;
    },
    routes: [
      GoRoute(path: '/splash', builder: (context, _) => entryPages.splash(context)),
      GoRoute(
        path: '/',
        builder: (context, _) => publicLandingWithAuth?.call(context, auth) ?? publicLanding?.call(context) ?? entryPages.splash(context),
      ),
      GoRoute(path: '/login', builder: (context, _) => entryPages.login(context, auth)),
      GoRoute(path: '/activate', builder: (context, _) => entryPages.activation(context, auth)),
      GoRoute(path: '/apply/donor', builder: (context, _) => entryPages.applyDonor(context, auth.api, () => milkLinkGo(context, '/'))),
      GoRoute(path: '/apply/recipient', builder: (context, _) => entryPages.applyRecipient(context, auth.api, () => milkLinkGo(context, '/'))),
      // Public website: full-page announcement, article or event (published items only; the API filters).
      if (publicContentPage != null)
        GoRoute(
          path: '/news/:type/:id',
          builder: (context, s) => publicContentPage(context, auth, s.pathParameters['type']!, PageParams.unmasked(s.pathParameters, const {})['id']!),
        ),
      ShellRoute(
        builder: (context, state, child) => shellBuilder?.call(context, auth, state.matchedLocation, child) ?? Scaffold(body: child),
        routes: [
          for (final e in platformPages.entries)
            GoRoute(
              path: e.key,
              builder: (context, s) => KeyedSubtree(
                key: ValueKey(s.uri.toString()),
                child: e.value(context, auth, PageParams.unmasked(s.pathParameters, s.uri.queryParameters)),
              ),
            ),
        ],
      ),
    ],
    // A link to a page this platform does not have (for example an old
    // notification) lands here instead of a blank screen.
    errorBuilder: (context, state) => entryPages.notFound(context),
  );
}

/// What an app-wide overlay (such as the assistant button) may use.
class AppOverlayContext {
  const AppOverlayContext({required this.api, required this.location, required this.navigatorKey, this.user});
  final ApiClient api;

  /// Signed-in account, or null for visitors.
  final AppUser? user;

  /// The assistant is for visitors, donors and recipients only, never for
  /// Staff, Admin or SuperAdmin accounts (the chat API also refuses them).
  bool get assistantAllowed => !(user?.isStaffAccount ?? false);

  /// Current route path, e.g. "/" or "/app/home".
  final String location;

  /// The router's root navigator, for pushing full-screen pages from the overlay.
  final GlobalKey<NavigatorState> navigatorKey;
}

/// Wraps every page; used to float widgets above all routes.
typedef AppOverlayBuilder = Widget Function(BuildContext context, AppOverlayContext info, Widget child);

/// The complete MilkLink app, shared by the mobile and website entry points.
class MilkLinkApp extends StatefulWidget {
  const MilkLinkApp({
    super.key,
    required this.apiBaseUrl,
    required this.title,
    required this.theme,
    required this.entryPages,
    this.publicLanding,
    this.publicLandingWithAuth,
    this.tokenStore,
    this.push,
    this.shellBuilder,
    this.platformPages = const {},
    this.overlay,
    this.publicContentPage,
  });

  final PlatformPages platformPages;

  /// Public website detail page for `/news/:type/:id` (signed-out visitors).
  final Widget Function(BuildContext context, AuthController auth, String type, String id)? publicContentPage;

  /// Optional layer above every page (the MilkLink assistant button).
  final AppOverlayBuilder? overlay;

  /// The platform's own portal frame.
  final PortalShellBuilder? shellBuilder;

  /// The platform's own theme (component styling); brand colours and type come from shared.
  final ThemeData theme;

  /// The platform's own splash, login, activation, not-found and application pages.
  final EntryPages entryPages;

  final String apiBaseUrl;
  final String title;
  final Widget Function(BuildContext context)? publicLanding;
  final Widget Function(BuildContext context, AuthController auth)? publicLandingWithAuth;
  final TokenStore? tokenStore;

  /// Optional push notifications (the mobile app passes its FCM integration).
  final PushIntegration? push;

  @override
  State<MilkLinkApp> createState() => _MilkLinkAppState();
}

class _MilkLinkAppState extends State<MilkLinkApp> {
  late final AuthController _auth;
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    final api = ApiClient(baseUrl: widget.apiBaseUrl, tokenStore: widget.tokenStore ?? SecureTokenStore());
    _auth = AuthController(api)
      ..notifications = NotificationCenter(api)
      ..offline = OfflineQueue(api);
    final push = widget.push;
    if (push != null) _auth.beforeLogout.add(() => push.detach(api));
    _auth.addListener(_onAuthChanged);
    _router = buildRouter(
      _auth,
      entryPages: widget.entryPages,
      publicLanding: widget.publicLanding,
      publicLandingWithAuth: widget.publicLandingWithAuth,
      shellBuilder: widget.shellBuilder,
      platformPages: widget.platformPages,
      publicContentPage: widget.publicContentPage,
    );
    _auth.bootstrap();
  }

  String? _attachedUser;

  /// Starts live notifications, the offline queue and push for the signed-in user; stops them on sign-out.
  void _onAuthChanged() {
    final user = _auth.status == AuthStatus.signedIn ? _auth.user : null;
    if (user?.id == _attachedUser) return;
    _auth.notifications!.stop();
    _auth.offline!.detach();
    _attachedUser = user?.id;
    if (user == null) return;
    _auth.notifications!.start();
    _auth.offline!.attach(user.id);
    widget.push?.attach(_auth.api).catchError((Object _) {});
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    _auth.notifications?.dispose();
    _auth.offline?.dispose();
    _router.dispose();
    _auth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: widget.title,
      debugShowCheckedModeBanner: false,
      theme: widget.theme,
      routerConfig: _router,
      builder: widget.overlay == null
          ? null
          : (context, child) => widget.overlay!(
                context,
                AppOverlayContext(
                  api: _auth.api,
                  user: _auth.user,
                  location: _router.routerDelegate.currentConfiguration.uri.path,
                  navigatorKey: _router.routerDelegate.navigatorKey,
                ),
                child ?? const SizedBox.shrink(),
              ),
    );
  }
}
