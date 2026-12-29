import 'package:flutter/material.dart';

/// Colours of the editor: green for what people act on, sky blue for selection and quiet signals, stone for the rest.
abstract class Tone {
  static const leaf = Color(0xFF77BD0E);
  static const leafInk = Color(0xFF102000);
  static const leafText = Color(0xFF8FD12A);
  static const sky = Color(0xFF9CCBEA);
  static const skyBox = Color(0xFF1F4A66);

  /// Behind a selected row.
  static const chosen = Color(0xFF263B49);
  static const hover = Color(0x0FFFFFFF);
  static const line = Color(0xFF34383B);
  static const page = Color(0xFF131313);
  static const card = Color(0xFF1A1A1A);
  static const field = Color(0xFF242424);
  static const bar = Color(0xFF232323);
  static const ink = Color(0xFFE6E4E0);
  static const quiet = Color(0xFFA8A49C);

  /// Only for what is switched off and for marks nobody has to read: too weak for words.
  static const faint = Color(0xFF77736C);
  static const warn = Color(0xFFFFC166);
  static const bad = Color(0xFFFF8A7A);
}

/// Heights shared by all panels.
abstract class Dense {
  static const double row = 26;
  static const double header = 28;
  static const double gap = 5;
}

abstract class Type {
  static const body = TextStyle(fontSize: 12.5, color: Tone.ink, height: 1.25);
  static const label = TextStyle(fontSize: 12, color: Tone.quiet, height: 1.2);
  static const small = TextStyle(fontSize: 11, color: Tone.quiet, height: 1.25);
  static const strong = TextStyle(fontSize: 12.5, color: Tone.ink, fontWeight: FontWeight.w500);
  static const title = TextStyle(fontSize: 15, color: Tone.ink, fontWeight: FontWeight.w500);
}

ThemeData studioTheme() {
  const scheme = ColorScheme.dark(
    primary: Tone.leaf,
    onPrimary: Tone.leafInk,
    primaryContainer: Color(0xFF2B430C),
    onPrimaryContainer: Color(0xFFD5F0A8),
    secondary: Tone.sky,
    onSecondary: Color(0xFF0B2230),
    secondaryContainer: Tone.skyBox,
    onSecondaryContainer: Color(0xFFD8ECF8),
    surface: Tone.page,
    onSurface: Tone.ink,
    onSurfaceVariant: Tone.quiet,
    surfaceContainerLow: Tone.card,
    surfaceContainer: Tone.bar,
    surfaceContainerHigh: Tone.bar,
    surfaceContainerHighest: Color(0xFF2A2A2A),
    outline: Tone.line,
    outlineVariant: Color(0xFF2B2E30),
    error: Tone.bad,
  );
  const shape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(4)));
  final clear = OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: const BorderSide(color: Colors.transparent));
  const menu = MenuStyle(
    backgroundColor: WidgetStatePropertyAll(Tone.bar),
    surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
    padding: WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 4)),
    shape: WidgetStatePropertyAll(RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(5)), side: BorderSide(color: Tone.line))),
  );
  const button = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(0, 28)),
    padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
    textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500)),
    shape: WidgetStatePropertyAll(shape),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    iconSize: WidgetStatePropertyAll(16),
  );
  return ThemeData(
    fontFamily: 'Roboto',
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Tone.page,
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    splashFactory: NoSplash.splashFactory,
    hoverColor: Tone.hover,
    textTheme: const TextTheme(
      titleMedium: Type.title,
      titleLarge: Type.title,
      headlineSmall: Type.title,
      bodyLarge: Type.body,
      bodyMedium: Type.body,
      bodySmall: Type.small,
      labelLarge: Type.body,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      isDense: true,
      filled: true,
      fillColor: Tone.field,
      hoverColor: const Color(0xFF2A2A2A),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      border: clear,
      enabledBorder: clear,
      disabledBorder: clear,
      focusedBorder: clear.copyWith(borderSide: const BorderSide(color: Tone.sky)),
      errorBorder: clear.copyWith(borderSide: const BorderSide(color: Tone.bad)),
      focusedErrorBorder: clear.copyWith(borderSide: const BorderSide(color: Tone.bad)),
      hintStyle: const TextStyle(fontSize: 12.5, color: Tone.quiet, fontStyle: FontStyle.italic),
      labelStyle: Type.label,
      helperMaxLines: 3,
      errorMaxLines: 2,
      errorStyle: const TextStyle(fontSize: 11, color: Tone.bad),
      prefixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 20),
      suffixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 20),
    ),
    textButtonTheme: TextButtonThemeData(style: button.copyWith(foregroundColor: const WidgetStatePropertyAll(Tone.leafText))),
    filledButtonTheme: const FilledButtonThemeData(style: button),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: button.copyWith(
          foregroundColor: const WidgetStatePropertyAll(Tone.ink), side: const WidgetStatePropertyAll(BorderSide(color: Tone.line))),
    ),
    checkboxTheme: const CheckboxThemeData(
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap, visualDensity: VisualDensity(horizontal: -4, vertical: -4), side: BorderSide(color: Tone.quiet)),
    dividerTheme: const DividerThemeData(color: Tone.line, space: 1, thickness: 1),
    scrollbarTheme: const ScrollbarThemeData(thickness: WidgetStatePropertyAll(8), thumbColor: WidgetStatePropertyAll(Color(0x40FFFFFF))),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 500),
      constraints: const BoxConstraints(maxWidth: 340),
      textStyle: const TextStyle(fontSize: 12, color: Tone.ink),
      decoration: BoxDecoration(color: const Color(0xFF2E3133), borderRadius: BorderRadius.circular(4), border: Border.all(color: Tone.line)),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: Tone.card,
      titleTextStyle: Type.title,
      contentTextStyle: Type.body,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(8)), side: BorderSide(color: Tone.line)),
    ),
    menuTheme: const MenuThemeData(style: menu),
    menuBarTheme: const MenuBarThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(Colors.transparent),
        elevation: WidgetStatePropertyAll(0),
        padding: WidgetStatePropertyAll(EdgeInsets.zero),
      ),
    ),
    menuButtonTheme: const MenuButtonThemeData(
      style: ButtonStyle(
        // The same height with and without a menu beside it.
        minimumSize: WidgetStatePropertyAll(Size(0, 25)),
        maximumSize: WidgetStatePropertyAll(Size(double.infinity, 25)),
        visualDensity: VisualDensity.standard,
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
        textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12.5)),
        iconSize: WidgetStatePropertyAll(16),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Color(0xFF2E3133),
      contentTextStyle: Type.body,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(5)), side: BorderSide(color: Tone.line)),
    ),
  );
}

/// The line below the menu bar: sky over meadow, fading at the ends.
class HorizonLine extends StatelessWidget {
  const HorizonLine({super.key});

  static Widget _line(Color c, double height) => Container(
        height: height,
        decoration: BoxDecoration(gradient: LinearGradient(colors: [c.withAlpha(0), c, c, c.withAlpha(0)], stops: const [0, 0.12, 0.88, 1])),
      );

  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, children: [_line(const Color(0xFFA9D8F5), 1), _line(Tone.leaf, 2)]);
}
