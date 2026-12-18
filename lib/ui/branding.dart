import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

const cobalt = Color(0xff0738f9);
const night = Color(0xff0b1239);
const cream = Color(0xfffff8eb);
const ice = Color(0xffd9e9ff);
const violet = Color(0xffeadcff);
const plum = Color(0xff3a196e);
const gold = Color(0xffffe79b);
const rust = Color(0xff8a2b12);
const slate = Color(0xff596386);
const iris = Color(0xff4824b4);
const melon = Color(0xffffceb2);

TextStyle display(double size, [Color color = night]) => TextStyle(
  fontFamily: 'Codait Display',
  fontSize: size,
  fontWeight: FontWeight.w400,
  height: 1.1,
  letterSpacing: -size * .035,
  color: color,
);

ThemeData studioTheme() {
  const square = RoundedRectangleBorder();
  const scheme = ColorScheme.light(
    primary: cobalt,
    onPrimary: Colors.white,
    primaryContainer: ice,
    onPrimaryContainer: night,
    secondary: iris,
    onSecondary: Colors.white,
    secondaryContainer: violet,
    onSecondaryContainer: plum,
    tertiary: rust,
    tertiaryContainer: gold,
    onTertiaryContainer: night,
    error: rust,
    errorContainer: melon,
    onErrorContainer: rust,
    surface: Colors.white,
    onSurface: night,
    onSurfaceVariant: slate,
    surfaceContainer: cream,
    surfaceContainerLow: Colors.white,
    surfaceContainerHighest: ice,
    outline: slate,
    outlineVariant: Color(0xffd7ddea),
    inverseSurface: night,
    onInverseSurface: Colors.white,
    inversePrimary: gold,
    surfaceTint: Colors.transparent,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  return base.copyWith(
    scaffoldBackgroundColor: cream,
    textTheme: base.textTheme.copyWith(
      headlineSmall: display(30),
      headlineMedium: display(38),
      headlineLarge: display(46),
      titleLarge: display(25),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: night,
      titleTextStyle: display(26),
      centerTitle: false,
      scrolledUnderElevation: 0,
      elevation: 0,
    ),
    cardTheme: const CardThemeData(
      color: Colors.white,
      shape: square,
      elevation: 0,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: square,
      titleTextStyle: display(28),
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: Colors.white,
      shape: square,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      shape: square,
    ),
    listTileTheme: const ListTileThemeData(
      tileColor: Colors.white,
      iconColor: cobalt,
      textColor: night,
    ),
    dividerTheme: const DividerThemeData(
      color: Color(0xffd7ddea),
      thickness: 1,
    ),
    chipTheme: const ChipThemeData(
      backgroundColor: ice,
      selectedColor: gold,
      side: BorderSide.none,
      shape: StadiumBorder(),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: slate)),
      focusedBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: cobalt, width: 2),
      ),
      labelStyle: TextStyle(color: slate),
      floatingLabelStyle: TextStyle(color: cobalt),
      contentPadding: EdgeInsets.symmetric(vertical: 15, horizontal: 12),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: night,
      actionTextColor: gold,
    ),
  );
}

class CodaitLogo extends StatelessWidget {
  const CodaitLogo({super.key, this.size = 32, this.color = night});
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/branding/mark.svg',
    width: size,
    height: size,
    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    excludeFromSemantics: true,
  );
}

class CodaitWordmark extends StatelessWidget {
  const CodaitWordmark({super.key, this.color = night});
  final Color color;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      CodaitLogo(color: color),
      const SizedBox(width: 10),
      Text(
        'Codait One',
        style: TextStyle(
          color: color,
          fontSize: 22,
          letterSpacing: -.85,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}
