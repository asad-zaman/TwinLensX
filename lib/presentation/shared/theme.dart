import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// The colours of the logo. Left is blue and right is violet, there and all through the app.
const brandBlue = Color(0xFF0B6BFF), brandViolet = Color(0xFF9A1FF0);
const brandGradient = LinearGradient(colors: [Color(0xFF0A6CFF), Color(0xFF5A2BF0), Color(0xFFA51DF0)]);

/// The colour of a side, light enough to read on dark.
Color sideColor(BuildContext context, int side) => Theme.of(context).brightness == Brightness.dark
    ? (side == 0 ? const Color(0xFF6DB3FF) : const Color(0xFFD08BFF))
    : (side == 0 ? const Color(0xFF0B57E0) : const Color(0xFF8416D6));

/// What happened to a file or a procedure: a letter as git writes it, and a colour
/// strong enough for text.
Widget changeMark(BuildContext context, String? change) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final (letter, color) = switch (change) {
    'added' => ('A', dark ? const Color(0xFF66D17A) : const Color(0xFF1B7F3A)),
    'changed' => ('M', dark ? const Color(0xFFFFB04D) : const Color(0xFFA85800)),
    'removed' => ('D', dark ? const Color(0xFFFF7B72) : const Color(0xFFC62828)),
    'moved' => ('↕', sideColor(context, 1)),
    _ => ('', Colors.transparent),
  };
  return SizedBox(
      width: 20, child: Text(letter, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)));
}

/// Text that explains or details something else.
Color faintInk(BuildContext context) => Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.68);

ThemeData glassTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
          seedColor: brandBlue, brightness: brightness, dynamicSchemeVariant: DynamicSchemeVariant.fidelity)
      .copyWith(
          primary: dark ? const Color(0xFF8AB6FF) : const Color(0xFF1F4FE0),
          onPrimary: dark ? const Color(0xFF07123A) : Colors.white,
          secondary: dark ? const Color(0xFFD08BFF) : const Color(0xFF8416D6),
          // The navy of the letters in the name.
          onSurface: dark ? const Color(0xFFEBEDFC) : const Color(0xFF0B1533));
  final edge = BorderSide(color: Colors.white.withValues(alpha: dark ? 0.16 : 0.8));
  final panel = dark ? const Color(0xFF232650) : const Color(0xFFF7F8FF);
  const pill = StadiumBorder();
  return ThemeData(
    colorScheme: scheme,
    visualDensity: VisualDensity.compact,
    scaffoldBackgroundColor: Colors.transparent,
    dividerColor: scheme.onSurface.withValues(alpha: 0.12),
    appBarTheme: const AppBarTheme(
        toolbarHeight: 44, centerTitle: true, backgroundColor: Colors.transparent, scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent),
    dialogTheme: DialogThemeData(
        backgroundColor: panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: edge)),
    popupMenuTheme: PopupMenuThemeData(
        color: panel, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: edge)),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
            shape: pill,
            side: edge,
            backgroundColor: Colors.white.withValues(alpha: dark ? 0.08 : 0.55),
            foregroundColor: scheme.onSurface)),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: pill)),
  );
}

/// Soft colour behind everything, so the glass panels have something to blur.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    Widget glow(Alignment at, Color color) => Positioned.fill(
        child: DecoratedBox(
            decoration: BoxDecoration(
                gradient: RadialGradient(
                    center: at, radius: 0.9, colors: [color.withValues(alpha: dark ? 0.34 : 0.38), color.withValues(alpha: 0)]))));
    return ColoredBox(
      color: dark ? const Color(0xFF090A20) : const Color(0xFFEBEDFC),
      child: Stack(children: [
        glow(const Alignment(-1, -1), brandBlue),
        glow(const Alignment(1, -0.7), const Color(0xFFC02CFF)),
        glow(const Alignment(0.2, 1.3), const Color(0xFF5A2BF0)),
        Positioned.fill(child: child),
      ]),
    );
  }
}

/// What code and lists lie on. Opaque and without a hue of its own, so that a colour
/// means the same on both sides.
Color paneColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? const Color(0xFF111326) : const Color(0xFFFCFCFE);

/// A frosted panel. [solid] is a plain pane instead, for text that must stay sharp.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 18, this.padding = EdgeInsets.zero, this.solid = false, this.tint});
  final Widget child;
  final double radius;
  final EdgeInsets padding;
  final bool solid;

  /// Lights the glass from above in this colour. Such glass is clear, so it has
  /// no shadow: it would show through.
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = solid ? paneColor(context) : Colors.white.withValues(alpha: tint != null ? 0.03 : dark ? 0.08 : 0.5);
    final corners = BorderRadius.circular(radius);
    final panel = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
          borderRadius: corners, border: Border.all(
              color: tint?.withValues(alpha: 0.7) ?? Colors.white.withValues(alpha: dark ? 0.14 : 0.85))),
      child: Material(
          color: fill,
          child: Ink(
              decoration: tint == null
                  ? null
                  : BoxDecoration(
                      gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [tint!.withValues(alpha: 0.34), tint!.withValues(alpha: 0.08)])),
              padding: padding,
              child: child)),
    );
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: corners, boxShadow: [
        if (tint == null)
          BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.3 : 0.07), blurRadius: 14, blurStyle: BlurStyle.outer)
      ]),
      child: ClipRRect(
        borderRadius: corners,
        child: solid || tint != null
            ? panel
            : BackdropFilter(filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30), child: panel),
      ),
    );
  }
}
