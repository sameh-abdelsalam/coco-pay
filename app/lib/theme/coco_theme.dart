import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The look of the CoCo Orders intro site (owner, 2027-01-01): near-black page with a lime glow, dark
/// surfaces, lime accents with dark text on them.
abstract final class CocoColors {
  static const page = Color(0xFF0C0C0C);
  static const surface = Color(0xFF161616);
  static const surface2 = Color(0xFF242424);
  static const border = Color(0x1FFFFFFF);
  static const borderStrong = Color(0x38FFFFFF);
  static const text = Color(0xFFF2F2F2);
  static const text2 = Color(0xFFBDBDBD);
  static const muted = Color(0xFF8A8A8A);
  static const brand = Color(0xFFC6F432);
  static const brandLight = Color(0x29C6F432);
  static const brandLightText = brand;

  /// Text and icons on a filled lime, red or blue.
  static const onBrand = page;
  static const danger = Color(0xFFFB7185);
  static const dangerLight = Color(0x24FB7185);
  static const warning = Color(0xFFFBBF24);
  static const warningLight = Color(0x24FBBF24);
  static const warningBorder = Color(0x66FBBF24);
  static const info = Color(0xFF60A5FA);
}

/// The page background: the site's lime glow from the top corner.
const cocoGlow = BoxDecoration(
  gradient: RadialGradient(center: Alignment(0.7, -1.2), radius: 1.2, colors: [Color(0xFF333D14), CocoColors.page], stops: [0, 0.7]),
);

/// Radius tokens, every corner 7 like the site (owner, 2026-12-14).
abstract final class CocoRadius {
  static const surface = 7.0;
  static const container = 7.0;
  static const control = 7.0;
  static const icon = 7.0;
  static const badge = 7.0;
}

/// Motion tokens (the dashboard's MOTION SYSTEM): only opacity and transform move.
abstract final class CocoMotion {
  static const fast = Duration(milliseconds: 160);
  static const base = Duration(milliseconds: 240);
  static const slow = Duration(milliseconds: 320);
  static const curve = Curves.easeOutCubic;
}

/// The one font, Thmanyah Sans: Regular 400 for text, Medium 500 for titles and buttons.
const cocoFont = 'Thmanyah Sans';
const cocoFontFallback = <String>[];

ThemeData cocoTheme() {
  final control = BorderRadius.circular(CocoRadius.control);
  OutlineInputBorder outline(Color c, [double w = 1]) =>
      OutlineInputBorder(borderRadius: control, borderSide: BorderSide(color: c, width: w));
  return ThemeData(
    useMaterial3: true,
    fontFamily: cocoFont,
    fontFamilyFallback: cocoFontFallback,
    scaffoldBackgroundColor: Colors.transparent, // cocoGlow is behind every page
    colorScheme: ColorScheme.fromSeed(
      seedColor: CocoColors.brand,
      brightness: Brightness.dark,
      onPrimary: CocoColors.onBrand,
      primary: CocoColors.brand,
      surface: CocoColors.surface,
      onSurface: CocoColors.text,
      error: CocoColors.danger,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: CocoColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      hintStyle: const TextStyle(color: CocoColors.muted, fontSize: 14),
      errorStyle: const TextStyle(color: CocoColors.danger, fontSize: 12),
      border: outline(CocoColors.border),
      enabledBorder: outline(CocoColors.border),
      focusedBorder: outline(CocoColors.brand, 1.5),
      errorBorder: outline(CocoColors.danger),
      focusedErrorBorder: outline(CocoColors.danger, 1.5),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: CocoColors.brand,
        foregroundColor: CocoColors.onBrand,
        disabledBackgroundColor: CocoColors.brand.withOpacity(0.6),
        disabledForegroundColor: CocoColors.onBrand,
        minimumSize: const Size.fromHeight(50),
        shape: RoundedRectangleBorder(borderRadius: control),
        textStyle: const TextStyle(fontFamily: cocoFont, fontFamilyFallback: cocoFontFallback, fontSize: 16, fontWeight: FontWeight.w500),
      ),
    ),
    appBarTheme: const AppBarTheme(systemOverlayStyle: SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.light)),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: CocoColors.surface,
      modalBarrierColor: Color(0xB3000000),
      showDragHandle: false,
    ),
  );
}

/// A dark card with a thin border, like the site's.
class CocoCard extends StatelessWidget {
  const CocoCard({super.key, required this.child, this.padding = const EdgeInsets.all(18)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: CocoColors.surface,
          borderRadius: BorderRadius.circular(CocoRadius.surface),
          border: Border.all(color: CocoColors.border),
        ),
        child: child,
      );
}
