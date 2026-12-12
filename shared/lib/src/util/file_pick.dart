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

/// Lets the user pick several JPG, PNG or WEBP images (5 MB each), at most
/// [room]. Returns the accepted files and one message per rejected file.
Future<({List<UploadFile> files, List<String> messages})> pickImages({required int room, String field = 'files'}) async {
  final files = <UploadFile>[];
  final messages = <String>[];
  if (room <= 0) return (files: files, messages: ['No more images can be added.']);
  final result = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: imageMimeTypes.keys.toList());
  for (final f in result) {
    final mime = imageMimeTypes[(f.extension ?? '').toLowerCase()];
    if (mime == null) {
      messages.add('${f.name}: use a JPG, PNG or WEBP image.');
      continue;
    }
    final size = f.lengthSync() ?? await f.length() ?? 0;
    if (size > maxImageBytes) {
      messages.add('${f.name}: larger than 5 MB.');
      continue;
    }
    if (files.length >= room) {
      messages.add('${f.name}: skipped, the image limit is reached.');
      continue;
    }
    files.add(UploadFile(field: field, filename: f.name, bytes: await f.readAsBytes(), mimeType: mime));
  }
  return (files: files, messages: messages);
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
