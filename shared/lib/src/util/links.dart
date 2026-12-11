import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../util/common.dart';

/// Opens a short-lived signed link returned by the backend (`{ url }`), for
/// example `GET /files/:id/access` or an application's `/pdf?download=true`.
/// Sensitive files are never cached or linked directly; each open asks the
/// backend again, which checks the user's access.
Future<void> openSignedLink(BuildContext context, Future<dynamic> Function() fetch) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final data = await fetch();
    final url = data is Map ? data['url']?.toString() : null;
    if (url == null || url.isEmpty) throw StateError('No link');
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e is StateError ? 'The file is not available yet.' : errorText(e))));
  }
}

/// Opens [url] outside the app (browser or viewer).
Future<void> openExternalUrl(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
