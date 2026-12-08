import 'dart:async';
import 'dart:convert';

import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../auth/token_store.dart';

/// A file in memory, ready for multipart upload.
class UploadFile {
  UploadFile({required this.field, required this.filename, required this.bytes, required this.mimeType});
  final String field;
  final String filename;
  final Uint8List bytes;
  final String mimeType;
}

/// Random UUID v4 for Idempotency-Key headers.
String uuidV4() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Error returned by the MilkLink API (see shared/contracts/api-response.md).
class ApiException implements Exception {
  ApiException(this.status, this.code, this.message, [this.details]);

  final int status;
  final String code;
  final String message;
  final dynamic details;

  bool get isNetwork => code == 'NETWORK_ERROR';

  /// Field-level messages from VALIDATION_ERROR responses, keyed by field path.
  Map<String, String> get fieldErrors {
    final out = <String, String>{};
    if (details is List) {
      for (final d in details as List) {
        if (d is Map && d['field'] != null) out[d['field'].toString()] = d['message']?.toString() ?? '';
      }
    }
    return out;
  }

  @override
  String toString() => message;
}

class ApiResult {
  ApiResult(this.data, this.meta);
  final dynamic data;
  final Map<String, dynamic>? meta;
}

/// JSON client with bearer auth and a single automatic token refresh on 401.
class ApiClient {
  ApiClient({required this.baseUrl, required this.tokenStore, http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final String baseUrl;
  final TokenStore tokenStore;
  final http.Client _http;

  /// Called when the session cannot be refreshed; the app returns to login.
  void Function()? onSessionExpired;

  Future<bool>? _refreshing;
  static const _timeout = Duration(seconds: 30);

  Future<ApiResult> get(String path, {Map<String, String?>? query, bool auth = true, Map<String, String>? headers}) =>
      _send('GET', path, query: query, auth: auth, extraHeaders: headers);
  Future<ApiResult> post(String path, {Object? body, bool auth = true, Map<String, String>? headers}) =>
      _send('POST', path, body: body, auth: auth, extraHeaders: headers);

  /// multipart/form-data upload. The request is rebuilt on retry, so it is safe after a token refresh.
  Future<ApiResult> multipart(String path,
          {required Map<String, String> fields, List<UploadFile> files = const [], bool auth = true, Map<String, String>? headers}) =>
      _send('POST', path, auth: auth, extraHeaders: headers, multipartFields: fields, multipartFiles: files);
  Future<ApiResult> patch(String path, {Object? body}) => _send('PATCH', path, body: body);
  Future<ApiResult> put(String path, {Object? body}) => _send('PUT', path, body: body);
  Future<ApiResult> delete(String path) => _send('DELETE', path);

  Uri _uri(String path, Map<String, String?>? query) {
    final clean = <String, String>{};
    query?.forEach((k, v) {
      if (v != null && v.isNotEmpty) clean[k] = v;
    });
    final uri = Uri.parse('$baseUrl$path');
    return clean.isEmpty ? uri : uri.replace(queryParameters: clean);
  }

  Future<ApiResult> _send(String method, String path,
      {Object? body,
      Map<String, String?>? query,
      bool auth = true,
      bool retry = true,
      Map<String, String>? extraHeaders,
      Map<String, String>? multipartFields,
      List<UploadFile> multipartFiles = const []}) async {
    final headers = <String, String>{'Accept': 'application/json', ...?extraHeaders};
    if (body != null) headers['Content-Type'] = 'application/json';
    if (auth) {
      final token = await tokenStore.accessToken();
      if (token != null) headers['Authorization'] = 'Bearer $token';
    }

    final http.BaseRequest request;
    if (multipartFields != null) {
      request = http.MultipartRequest(method, _uri(path, query))
        ..headers.addAll(headers)
        ..fields.addAll(multipartFields)
        ..files.addAll(multipartFiles.map((f) => http.MultipartFile.fromBytes(f.field, f.bytes,
            filename: f.filename, contentType: MediaType.parse(f.mimeType))));
    } else {
      final r = http.Request(method, _uri(path, query))..headers.addAll(headers);
      if (body != null) r.body = jsonEncode(body);
      request = r;
    }

    http.Response res;
    try {
      final timeout = multipartFields != null ? const Duration(minutes: 3) : _timeout;
      res = await http.Response.fromStream(await _http.send(request).timeout(timeout));
    } on TimeoutException {
      throw ApiException(0, 'NETWORK_ERROR', 'The server took too long to respond. Check your connection and try again.');
    } catch (_) {
      throw ApiException(0, 'NETWORK_ERROR', 'Cannot reach the MilkLink server. Check your connection and try again.');
    }

    Map<String, dynamic> decoded;
    try {
      decoded = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw ApiException(res.statusCode, 'INTERNAL_ERROR', 'Unexpected server response (${res.statusCode}).');
    }

    if (decoded['success'] == true) {
      return ApiResult(decoded['data'], decoded['meta'] as Map<String, dynamic>?);
    }

    final err = (decoded['error'] as Map?) ?? const {};
    final exception = ApiException(
      res.statusCode,
      err['code']?.toString() ?? 'INTERNAL_ERROR',
      err['message']?.toString() ?? 'Request failed',
      err['details'],
    );

    if (res.statusCode == 401 && auth && exception.code == 'UNAUTHENTICATED') {
      if (retry && await _refresh()) {
        return _send(method, path,
            body: body,
            query: query,
            auth: auth,
            retry: false,
            extraHeaders: extraHeaders,
            multipartFields: multipartFields,
            multipartFiles: multipartFiles);
      }
      await tokenStore.clear();
      onSessionExpired?.call();
    }
    throw exception;
  }

  /// One refresh at a time; concurrent 401s wait for the same attempt.
  Future<bool> _refresh() {
    return _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);
  }

  Future<bool> _doRefresh() async {
    final refreshToken = await tokenStore.refreshToken();
    if (refreshToken == null) return false;
    try {
      final result = await _send('POST', '/auth/refresh', body: {'refreshToken': refreshToken}, auth: false, retry: false);
      final data = result.data as Map<String, dynamic>;
      await tokenStore.save(data['accessToken'] as String, data['refreshToken'] as String);
      return true;
    } on ApiException catch (e) {
      // Keep tokens on network errors so the user is not logged out while offline.
      if (!e.isNetwork) await tokenStore.clear();
      return false;
    }
  }
}
