import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../forms/application_models.dart';
import '../forms/contract.dart';
import '../forms/strings.dart';


/// Document types MilkLink accepts for uploads (the backend checks again).
const documentMimeTypes = {'pdf': 'application/pdf', 'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp'};
const maxDocumentBytes = 10 * 1024 * 1024;

/// Lets the user pick one PDF or image up to 10 MB. Returns null when cancelled
/// or when the file is not allowed (a message is shown).
Future<UploadFile?> pickDocument(BuildContext context, {String field = 'file'}) async {
  final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: documentMimeTypes.keys.toList());
  if (f == null) return null;
  final mime = documentMimeTypes[(f.extension ?? '').toLowerCase()];
  final size = f.lengthSync() ?? await f.length() ?? 0;
  if (!context.mounted) return null;
  if (mime == null || size > maxDocumentBytes) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Use a PDF, JPG, PNG or WEBP file up to 10 MB.')));
    return null;
  }
  return UploadFile(field: field, filename: f.name, bytes: await f.readAsBytes(), mimeType: mime);
}

/// Image types accepted for cover images.
const imageMimeTypes = {'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp'};
const maxImageBytes = 5 * 1024 * 1024;

/// Lets the user pick one JPG, PNG or WEBP image up to 5 MB. Returns null when
/// cancelled or when the file is not allowed (a message is shown).
Future<UploadFile?> pickImage(BuildContext context, {String field = 'file'}) async {
  final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: imageMimeTypes.keys.toList());
  if (f == null) return null;
  final mime = imageMimeTypes[(f.extension ?? '').toLowerCase()];
  final size = f.lengthSync() ?? await f.length() ?? 0;
  if (!context.mounted) return null;
  if (mime == null || size > maxImageBytes) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Use a JPG, PNG or WEBP image up to 5 MB.')));
    return null;
  }
  return UploadFile(field: field, filename: f.name, bytes: await f.readAsBytes(), mimeType: mime);
}

/// Picks up to [room] application documents (PDF or image, 10 MB each).
/// Returns the accepted files and a bilingual message for each rejected one.
Future<({List<PickedDoc> docs, List<String> messages})> pickApplicationDocuments({required int room, required Lang lang}) async {
  final docs = <PickedDoc>[];
  final messages = <String>[];
  if (room <= 0) return (docs: docs, messages: [S.t('maxFiles', lang)]);
  // file_picker 13: static API, bytes are read on demand.
  final result = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: applicationDocMimeTypes.keys.toList());
  for (final f in result) {
    final mime = applicationDocMimeTypes[(f.extension ?? '').toLowerCase()];
    if (mime == null) {
      messages.add(S.t('fileType', lang));
      continue;
    }
    final size = f.lengthSync() ?? await f.length() ?? 0;
    if (size > applicationDocMaxBytes) {
      messages.add('${f.name}: ${S.t('fileTooLarge', lang)}');
      continue;
    }
    if (docs.length >= room) break;
    docs.add(PickedDoc(f.name, await f.readAsBytes(), mime));
  }
  return (docs: docs, messages: messages);
}
