import '../api/api_client.dart';

/// Profile QR codes. The code holds only "milklink:profile:<token>": a random
/// token, never a name, id, phone number, address or medical data. Staff
/// resolve it through an authenticated, permission-checked request.

/// The signed-in donor's or recipient's QR payload. The code is permanent:
/// it is never replaced, and the image is always redrawn from the same token.
Future<String> fetchMyProfileQr(ApiClient api) async {
  final r = await api.get('/profile-qr/me');
  return '${(r.data as Map)['payload']}';
}

/// Staff view of a donor's permanent QR code (needs donors:view). Every donor
/// profile has one, with or without an account.
Future<String> fetchDonorProfileQr(ApiClient api, String donorId) async {
  final r = await api.get('/profile-qr/donors/$donorId');
  return '${(r.data as Map)['payload']}';
}

/// Donor ID card: permanent QR payload plus the masked card face
/// ({donorCode, maskedName, displayName?, photo?}). No personal details.
Future<Map<String, dynamic>> fetchDonorIdCard(ApiClient api, String donorId) async {
  final r = await api.get('/profile-qr/donors/$donorId');
  return Map<String, dynamic>.from(r.data as Map);
}

/// "View Personal Information": the donor's permitted personal details. Sent as
/// a POST so nothing personal appears in a URL or browser history; the server
/// checks donors:view and audits every request. Keep the result in memory only.
Future<Map<String, dynamic>> fetchDonorPersonalInfo(ApiClient api, String donorId) async {
  final r = await api.post('/profile-qr/donors/$donorId/personal-info');
  return Map<String, dynamic>.from(r.data as Map);
}

/// Staff view of a recipient's permanent QR code (needs recipients:view). A 404
/// means the recipient has no MilkLink account and so no code.
Future<String> fetchRecipientProfileQr(ApiClient api, String recipientId) async {
  final r = await api.get('/profile-qr/recipients/$recipientId');
  return '${(r.data as Map)['payload']}';
}

/// Staff scan: the profile summary the server allows this user to see.
/// A 404 means unknown code or no permission (the server does not say which).
Future<Map<String, dynamic>> resolveProfileQr(ApiClient api, String payload) async {
  final r = await api.post('/profile-qr/resolve', body: {'payload': payload.trim()});
  return Map<String, dynamic>.from(r.data as Map);
}

/// Milk batch QR codes hold only "milklink:batch:<token>": a random token set
/// when the batch is created and kept for its whole lifecycle.

/// QR payload of one batch, for its details page and printed label.
Future<Map<String, dynamic>> fetchBatchQr(ApiClient api, String batchId) async {
  final r = await api.get('/batches/$batchId/qr');
  return Map<String, dynamic>.from(r.data as Map);
}

/// Staff scan: the batch summary (needs batches:view). 404 for unknown codes.
Future<Map<String, dynamic>> resolveBatchQr(ApiClient api, String payload) async {
  final r = await api.post('/batches/qr/resolve', body: {'payload': payload.trim()});
  return Map<String, dynamic>.from(r.data as Map);
}

/// Donation QR codes hold only "milklink:donation:<token>": a random token set
/// when the donation is recorded and never changed.
Future<Map<String, dynamic>> fetchDonationQr(ApiClient api, String donationId) async {
  final r = await api.get('/donations/$donationId/qr');
  return Map<String, dynamic>.from(r.data as Map);
}

/// Staff scan: the donation summary (needs donations:view). 404 for unknown codes.
Future<Map<String, dynamic>> resolveDonationQr(ApiClient api, String payload) async {
  final r = await api.post('/donations/qr/resolve', body: {'payload': payload.trim()});
  return Map<String, dynamic>.from(r.data as Map);
}
