import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// House Styles palette: warm ivory paper, near-black ink and a bronze accent.
const paper = Color(0xFFF5F2EC);
const ink = Color(0xFF191816);
const accent = Color(0xFF9A7B4F);
const accentLight = Color(0xFFD2B88E);
const secondary = Color(0xFF6F6A62);
const hairline = Color(0xFFE2DCD2);

/// Serif display type for titles. The font is variable, so the weight is set
/// on its `wght` axis rather than through [FontWeight].
TextStyle display(
  double size, {
  double weight = 500,
  Color color = ink,
  double height = 1.08,
}) => TextStyle(
  fontFamily: 'Cormorant Garamond',
  fontSize: size,
  height: height,
  color: color,
  letterSpacing: -0.2,
  fontVariations: [FontVariation('wght', weight)],
);

/// Small spaced capitals that label a section or a card.
TextStyle overline({Color color = secondary}) => TextStyle(
  fontSize: 11,
  height: 1.2,
  letterSpacing: 1.8,
  fontWeight: FontWeight.w600,
  color: color,
);

ThemeData houseTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    surface: paper,
    brightness: Brightness.light,
  ).copyWith(primary: ink, onPrimary: paper, secondary: accent);
  final fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: const BorderSide(color: hairline),
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Instrument Sans',
    colorScheme: scheme,
    scaffoldBackgroundColor: paper,
    appBarTheme: AppBarTheme(
      systemOverlayStyle: SystemUiOverlayStyle.dark,
      backgroundColor: Colors.transparent,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: display(26, weight: 600),
    ),
    textTheme: const TextTheme(
      bodyMedium: TextStyle(color: ink),
      bodySmall: TextStyle(color: secondary),
    ),
    dividerTheme: const DividerThemeData(color: hairline, thickness: .6),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ink,
        foregroundColor: paper,
        disabledBackgroundColor: hairline,
        minimumSize: const Size(64, 52),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: .3,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        side: const BorderSide(color: ink, width: .8),
        minimumSize: const Size(64, 48),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: accent,
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(
        borderSide: const BorderSide(color: ink),
      ),
      labelStyle: const TextStyle(color: secondary),
    ),
    searchBarTheme: SearchBarThemeData(
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: const WidgetStatePropertyAll(Colors.white),
      side: const WidgetStatePropertyAll(BorderSide(color: hairline)),
      hintStyle: const WidgetStatePropertyAll(
        TextStyle(color: secondary, fontSize: 16),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(color: ink, fontSize: 16),
      ),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: paper,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      titleTextStyle: display(28, weight: 600),
      contentTextStyle: const TextStyle(color: secondary, fontSize: 15),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: ink,
      contentTextStyle: const TextStyle(color: paper),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: accent,
      linearTrackColor: hairline,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: paper,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: paper,
      showDragHandle: true,
      modalBarrierColor: Color(0x80000000),
    ),
  );
}
