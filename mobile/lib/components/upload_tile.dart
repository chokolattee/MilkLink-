import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

/// A document slot in a mobile form: shows what is attached, lets the user
/// pick (PDF or image up to 10 MB, checked by the shared picker) or remove it.
/// The file is only uploaded when the form is submitted.
class UploadTile extends StatelessWidget {
  const UploadTile({
    super.key,
    required this.label,
    required this.file,
    required this.onChanged,
    this.helper,
    this.required = false,
    this.imageOnly = false,
    this.field = 'file',
    this.errorText,
  });

  final String label;
  final UploadFile? file;
  final ValueChanged<UploadFile?> onChanged;
  final String? helper;
  final bool required;

  /// Accept JPG, PNG or WEBP up to 5 MB instead of documents.
  final bool imageOnly;

  /// Multipart field name sent with the file.
  final String field;
  final String? errorText;

  String _size(int bytes) => bytes >= 1024 * 1024 ? '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB' : '${(bytes / 1024).ceil()} KB';

  Future<void> _pick(BuildContext context) async {
    final f = imageOnly ? await pickImage(context, field: field) : await pickDocument(context, field: field);
    if (f != null) onChanged(f);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = file;
    final borderColor = errorText != null ? MilkLinkColors.error : (f != null ? MilkLinkColors.success : MilkLinkColors.paleBlue);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Material(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MilkLinkRadii.md), side: BorderSide(color: borderColor, width: 1.5)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _pick(context),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(children: [
                  Icon(
                    f == null ? Icons.upload_file : (f.mimeType == 'application/pdf' ? Icons.picture_as_pdf_outlined : Icons.image_outlined),
                    color: f == null ? MilkLinkColors.primary : MilkLinkColors.success,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(required ? '$label *' : label, style: theme.textTheme.titleSmall),
                      Text(
                        f == null ? (helper ?? (imageOnly ? 'Tap to choose a JPG, PNG or WEBP image' : 'Tap to choose a PDF or photo')) : '${f.filename} Â· ${_size(f.bytes.length)}',
                        style: theme.textTheme.bodySmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ]),
                  ),
                  if (f != null)
                    IconButton(tooltip: 'Remove $label', icon: const Icon(Icons.close), onPressed: () => onChanged(null))
                  else
                    const Icon(Icons.add),
                ]),
              ),
            ),
          ),
        ),
        if (errorText != null)
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 4),
            child: Text(errorText!, style: theme.textTheme.bodySmall?.copyWith(color: MilkLinkColors.error)),
          ),
      ]),
    );
  }
}
