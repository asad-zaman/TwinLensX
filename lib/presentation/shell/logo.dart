import 'package:material_ui/material_ui.dart';

/// The logo above the start screen. Its pictures, and the app icons, are made
/// from tool/logo.webp and tool/name.webp by tool/make_icons_test.dart.
class Logo extends StatelessWidget {
  const Logo({super.key});
  static const pictures = ['assets/logo.png', 'assets/name.png', 'assets/name_dark.png'];

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      label: 'TwinLensX',
      image: true,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Image.asset('assets/logo.png', height: 104, filterQuality: FilterQuality.medium),
        const SizedBox(height: 14),
        Image.asset(dark ? 'assets/name_dark.png' : 'assets/name.png', height: 36, filterQuality: FilterQuality.medium),
      ]),
    );
  }
}
