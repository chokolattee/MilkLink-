import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../api/api_client.dart';
import '../auth/auth_controller.dart';
import '../auth/token_store.dart';
import '../rules/modules.dart';
import '../offline/offline_queue.dart';
import '../realtime/notification_center.dart';

/// Navigates within the MilkLink router (lets app shells avoid importing go_router).
void milkLinkGo(BuildContext context, String path) => GoRouter.of(context).go(path);

/// The URL of the page being shown (path and query), for apps without a direct go_router dependency.
Uri milkLinkCurrentUri(BuildContext context) => GoRouterState.of(context).uri;

const donationViewPermissions = ['collection.manage', 'storage.manage', 'laboratory.manage', 'donors.manage'];
const storageViewPermissions = ['storage.manage', 'inventory.manage', 'collection.manage', 'laboratory.manage', 'pasteurization.manage'];
const requestViewPermissions = ['requests.manage', 'inventory.manage', 'delivery.manage'];
const batchViewPermissions = ['pasteurization.manage', 'laboratory.manage', 'inventory.manage', 'storage.manage'];
// Staff with any of these see at least one report; the backend decides which.
const reportViewPermissions = [
  'donors.manage',
  'recipients.manage',
  'requests.manage',
  'collection.manage',
  'storage.manage',
  'laboratory.manage',
  'pasteurization.manage',
  'inventory.manage',
  'delivery.manage',
];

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
      if (location == '/login' || location == '/activate' || location == '/splash' || location.startsWith('/apply/')) {
        return '/app/home';
      }
      if (location.startsWith('/app/users') && !user.isAdmin) return '/app/home';
      if (location.startsWith('/app/accounts') && !user.can(['donors.manage', 'recipients.manage'])) return '/app/home';
      if (location.startsWith('/app/applications/donor') && !user.can(['donors.manage'])) return '/app/home';
      if (location.startsWith('/app/applications/recipient') && !user.can(['recipients.manage'])) return '/app/home';
      if (location.startsWith('/app/my-application') && !user.isDonor && !user.isRecipient) return '/app/home';
      if (location.startsWith('/app/my-donations') && !user.isDonor) return '/app/home';
      if (location.startsWith('/app/schedules') && !user.can(['collection.manage'])) return '/app/home';
      if (location.startsWith('/app/collections') && !user.can(['collection.manage'])) return '/app/home';
      if (location.startsWith('/app/donations') && !user.can(donationViewPermissions)) return '/app/home';
      if (location.startsWith('/app/content') && !user.can(['content.manage'])) return '/app/home';
      if (location.startsWith('/app/site-settings') && !user.isAdmin) return '/app/home';
      if (location.startsWith('/app/reports') && !user.can(reportViewPermissions)) return '/app/home';
      if (location.startsWith('/app/my-requests') && !user.isRecipient) return '/app/home';
      // Recipients may open their own request detail; the backend checks ownership.
      if (location == '/app/requests' && !user.can(requestViewPermissions)) return '/app/home';
      if (location.startsWith('/app/requests/') && !user.isRecipient && !user.can(requestViewPermissions)) return '/app/home';
      if (location == '/app/batches/new' && !user.can(['pasteurization.manage'])) return '/app/home';
      if (location.startsWith('/app/batches') && !user.can(batchViewPermissions)) return '/app/home';
      // Check storage-units before storage: both share the prefix.
      if (location.startsWith('/app/storage-units')) return user.isAdmin ? null : '/app/home';
      if (location.startsWith('/app/storage') && !user.can(storageViewPermissions)) return '/app/home';
      // Every other catalogued page follows its module rule. Request details are
      // excluded: recipients open their own, and the backend checks ownership.
      final module = Modules.forLocation(location);
      if (module != null && !location.startsWith('/app/requests/') && !module.visibleTo(user)) return '/app/home';
      return null;
  }
}

const _publicPaths = ['/', '/login', '/apply/donor', '/apply/recipient'];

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
        return _publicPaths.contains(fromPath) && fromPath != '/login' ? from : _landingWithLogin(from);
      }
      if (loc == '/login') return _landingWithLogin(from);
      if (_publicPaths.contains(loc)) return null;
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
}) {
  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: auth,
    redirect: (context, state) {
      // Website (has a public landing page): landing first, login as a modal.
      if (publicLanding != null || publicLandingWithAuth != null) return webRedirect(auth, state.uri);
      // Mobile: unchanged; signed-out users get the login screen.
      final target = authRedirect(auth, state.matchedLocation);
      // Without a public landing page (mobile), "/" goes straight to login or home.
      if (target == null && state.matchedLocation == '/' && publicLanding == null) {
        return auth.status == AuthStatus.signedIn ? '/app/home' : '/login';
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
      ShellRoute(
        builder: (context, state, child) => shellBuilder?.call(context, auth, state.matchedLocation, child) ?? Scaffold(body: child),
        routes: [
          for (final e in platformPages.entries)
            GoRoute(
              path: e.key,
              builder: (context, s) => KeyedSubtree(
                key: ValueKey(s.uri.toString()),
                child: e.value(context, auth, PageParams(path: s.pathParameters, query: s.uri.queryParameters)),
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
  const AppOverlayContext({required this.api, required this.location, required this.navigatorKey});
  final ApiClient api;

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
  });

  final PlatformPages platformPages;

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
          : (context, child) => ListenableBuilder(
                listenable: _router.routerDelegate,
                builder: (context, _) => widget.overlay!(
                  context,
                  AppOverlayContext(
                    api: _auth.api,
                    location: _router.routerDelegate.currentConfiguration.uri.path,
                    navigatorKey: _router.routerDelegate.navigatorKey,
                  ),
                  child ?? const SizedBox.shrink(),
                ),
              ),
    );
  }
}
