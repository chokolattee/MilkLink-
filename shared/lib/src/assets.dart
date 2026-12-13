import 'package:flutter/widgets.dart';

/// Brand assets bundled by the milklink_shared package.
class MilkLinkAssets {
  MilkLinkAssets._();

  static const String package = 'milklink_shared';
  static const String logoPath = 'assets/images/milklink_logo.jpg';
  static const String photoPath = 'assets/images/login.jpg';

  /// Square icon-only mark (white background), for narrow headers.
  static const String markPath = 'assets/images/milklink_mobile_logo.jpg.png';

  /// Milk bank team photo.
  static const String staffPath = 'assets/images/staff.jpg';

  /// Donation drive photos, all 16:9 landscape.
  static const List<String> donationPaths = [
    'assets/images/donations/1.jpg',
    'assets/images/donations/2.jpg',
    'assets/images/donations/3.jpg',
    'assets/images/donations/4.jpg',
  ];

  /// Any bundled image by its asset path.
  static ImageProvider image(String path) => AssetImage(path, package: package);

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
