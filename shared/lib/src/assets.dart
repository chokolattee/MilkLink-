import 'package:flutter/widgets.dart';

/// Brand assets bundled by the milklink_shared package.
class MilkLinkAssets {
  MilkLinkAssets._();

  static const String package = 'milklink_shared';
  static const String logoPath = 'assets/images/milklink_logo.jpg';
  static const String photoPath = 'assets/images/login.jpg';

  /// The bundled photo (also used on the login screen), for page banners.
  static ImageProvider photo() => const AssetImage(photoPath, package: package);

  /// The original MilkLink logo. Proportions are preserved with BoxFit.contain.
  static Widget logo({double? height}) => Image.asset(
        logoPath,
        package: package,
        height: height,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => SizedBox(
          height: height,
          child: const Center(child: Text('MilkLink')),
        ),
      );
}
