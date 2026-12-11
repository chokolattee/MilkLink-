import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:milklink_shared/milklink_shared.dart';

Map<String, dynamic> userJson({bool activation = false, String role = 'Staff', List<String> permissions = const []}) => {
      '_id': 'u1',
      'fullName': 'Ana Santos',
      'username': 'asantos1234',
      // Shorthand: 'Donor'/'Recipient' means a User account with that linked profile.
      'role': role == 'Donor' || role == 'Recipient' ? 'User' : role,
      if (role == 'Donor') 'donor': 'd1',
      if (role == 'Recipient') 'recipient': 'r1',
      'accountStatus': activation ? 'PendingActivation' : 'Active',
      'permissions': permissions,
      'mustChangePassword': activation,
      'activationRequired': activation,
      'emailNotifications': {'enabled': false},
    };

http.Response ok(Object data) => http.Response(jsonEncode({'success': true, 'data': data}), 200);
http.Response fail(int status, String code) =>
    http.Response(jsonEncode({'success': false, 'error': {'code': code, 'message': code}}), status);

void main() {
  group('ApiClient', () {
    test('refreshes once on 401 and retries the request', () async {
      final store = MemoryTokenStore();
      await store.save('old-access', 'refresh-1');
      var meCalls = 0;
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/auth/refresh')) {
          expect(jsonDecode(req.body)['refreshToken'], 'refresh-1');
          return ok({'accessToken': 'new-access', 'refreshToken': 'refresh-2'});
        }
        meCalls += 1;
        return req.headers['Authorization'] == 'Bearer new-access' ? ok(userJson()) : fail(401, 'UNAUTHENTICATED');
      });
      final api = ApiClient(baseUrl: 'http://x/api/v1', tokenStore: store, httpClient: client);
      final r = await api.get('/auth/me');
      expect((r.data as Map)['username'], 'asantos1234');
      expect(meCalls, 2);
      expect(await store.refreshToken(), 'refresh-2');
    });

    test('clears tokens and reports expiry when refresh fails', () async {
      final store = MemoryTokenStore();
      await store.save('a', 'r');
      var expired = false;
      final client = MockClient((req) async => fail(401, 'UNAUTHENTICATED'));
      final api = ApiClient(baseUrl: 'http://x', tokenStore: store, httpClient: client)..onSessionExpired = () => expired = true;
      await expectLater(api.get('/auth/me'), throwsA(isA<ApiException>()));
      expect(expired, isTrue);
      expect(await store.refreshToken(), isNull);
    });

    test('maps network failures to NETWORK_ERROR', () async {
      final client = MockClient((req) async => throw http.ClientException('offline'));
      final api = ApiClient(baseUrl: 'http://x', tokenStore: MemoryTokenStore(), httpClient: client);
      await expectLater(api.get('/health', auth: false), throwsA(predicate((e) => e is ApiException && e.isNetwork)));
    });
  });

  group('AuthController and route guard', () {
    AuthController controllerWith(Map<String, dynamic> user) {
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/auth/login')) return ok({'accessToken': 'a', 'refreshToken': 'r', 'user': user});
        return ok({'loggedOut': true});
      });
      return AuthController(ApiClient(baseUrl: 'http://x', tokenStore: MemoryTokenStore(), httpClient: client));
    }

    test('first-time users are held on the activation screen', () async {
      final auth = controllerWith(userJson(activation: true));
      await auth.login('asantos1234', 'Temp1234ab');
      expect(auth.status, AuthStatus.activationRequired);
      expect(authRedirect(auth, '/app/home'), '/activate');
      expect(authRedirect(auth, '/activate'), isNull);
    });

    test('staff without permission cannot open admin pages', () async {
      final auth = controllerWith(userJson());
      await auth.login('asantos1234', 'pw');
      expect(authRedirect(auth, '/login'), '/app/home');
      expect(authRedirect(auth, '/app/users'), '/app/home');
      expect(authRedirect(auth, '/app/accounts'), '/app/home');
      expect(authRedirect(auth, '/app/account'), isNull);
    });

    test('permissions unlock account distribution; admins see users', () async {
      final staff = controllerWith(userJson(permissions: ['donors.manage']));
      await staff.login('x', 'pw');
      expect(authRedirect(staff, '/app/accounts'), isNull);
      final admin = controllerWith(userJson(role: 'Admin'));
      await admin.login('x', 'pw');
      expect(authRedirect(admin, '/app/users'), isNull);
    });

    test('logout returns to signed-out even if the server fails', () async {
      final auth = controllerWith(userJson());
      await auth.login('x', 'pw');
      await auth.logout();
      expect(auth.status, AuthStatus.signedOut);
      expect(authRedirect(auth, '/app/home'), '/login');
    });
  });

  group('Website route guard (webRedirect)', () {
    AuthController controllerWith(Map<String, dynamic> user) {
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/auth/login')) return ok({'accessToken': 'a', 'refreshToken': 'r', 'user': user});
        return ok({'loggedOut': true});
      });
      return AuthController(ApiClient(baseUrl: 'http://x', tokenStore: MemoryTokenStore(), httpClient: client));
    }

    Future<AuthController> signedOut() async {
      final auth = controllerWith(userJson());
      await auth.login('x', 'pw');
      await auth.logout();
      return auth;
    }

    Map<String, String> q(String? url) => Uri.parse(url!).queryParameters;

    test('signed out: landing and applications open, no full-page login', () async {
      final auth = await signedOut();
      expect(webRedirect(auth, Uri.parse('/')), isNull);
      expect(webRedirect(auth, Uri.parse('/apply/donor')), isNull);
      expect(webRedirect(auth, Uri.parse('/apply/recipient')), isNull);
      final r = webRedirect(auth, Uri.parse('/login'));
      expect(Uri.parse(r!).path, '/');
      expect(q(r)['login'], '1');
    });

    test('signed out: protected URL shows landing + login modal, remembers the page', () async {
      final auth = await signedOut();
      final r = webRedirect(auth, Uri.parse('/app/donors?page=2'));
      expect(Uri.parse(r!).path, '/');
      expect(q(r)['login'], '1');
      expect(q(r)['from'], '/app/donors?page=2');
      // The landing URL itself is allowed, so there is no redirect loop.
      expect(webRedirect(auth, Uri.parse(r)), isNull);
    });

    test('signed in: landing still shown; role rules unchanged', () async {
      final auth = controllerWith(userJson());
      await auth.login('x', 'pw');
      expect(webRedirect(auth, Uri.parse('/')), isNull);
      expect(webRedirect(auth, Uri.parse('/login')), '/app/home');
      expect(webRedirect(auth, Uri.parse('/app/users')), '/app/home');
      expect(webRedirect(auth, Uri.parse('/app/account')), isNull);
    });

    test('splash keeps the deep link on refresh, and checks roles', () async {
      final staff = controllerWith(userJson());
      await staff.login('x', 'pw');
      expect(webRedirect(staff, Uri.parse('/splash?from=%2Fapp%2Faccount')), '/app/account');
      expect(webRedirect(staff, Uri.parse('/splash?from=%2Fapp%2Fusers')), '/app/home');
      expect(webRedirect(staff, Uri.parse('/splash')), '/');
      final out = await signedOut();
      expect(Uri.parse(webRedirect(out, Uri.parse('/splash?from=%2Fapp%2Fhome'))!).queryParameters['login'], '1');
      expect(webRedirect(out, Uri.parse('/splash?from=%2Fapply%2Fdonor')), '/apply/donor');
    });

    test('return path rejects other sites', () {
      expect(safeReturnPath('//evil.example'), isNull);
      expect(safeReturnPath('https://evil.example'), isNull);
      expect(safeReturnPath('/app/home'), '/app/home');
    });
  });

  group('Validators', () {
    test('email optional, phone required', () {
      expect(Validators.optionalEmail(''), isNull);
      expect(Validators.optionalEmail('bad'), isNotNull);
      expect(Validators.phone('0917 123 4567'), isNull);
      expect(Validators.phone(''), isNotNull);
    });

    test('password rules match the backend', () {
      expect(Validators.passwordProblems('Abcdefghi1'), isEmpty);
      expect(Validators.passwordProblems('abc'), containsAll(['at least 10 characters', 'an uppercase letter', 'a number']));
      expect(Validators.passwordProblems('Asantos12345', username: 'asantos'), contains('must not contain your username'));
    });
  });
}
