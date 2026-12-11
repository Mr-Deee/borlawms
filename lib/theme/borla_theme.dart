import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/services.dart';

/// Borla design tokens.
///
/// The palette is built around the things a waste crew actually handles:
/// deep forest (the trucks), leaf/lime (organics, "go"), a warm paper tone
/// (recycled cardboard) and a sodium-amber for alerts and rewards.
class BorlaColors {
  BorlaColors._();

  static const Color ink = Color(0xFF0B1F17); // near-black green
  static const Color forest = Color(0xFF0F3D2E);
  static const Color moss = Color(0xFF1F6B4A);
  static const Color brand = Color(0xFF169F00); // existing Borla green
  static const Color leaf = Color(0xFF5BC236);
  static const Color lime = Color(0xFFC6F36B);
  static const Color mint = Color(0xFFDDF0E0);
  static const Color paper = Color(0xFFF2EEE3); // khaki-paper background
  static const Color card = Color(0xFFFFFDF8);
  static const Color line = Color(0xFFE0D8C4);
  // Khaki family – workwear, canvas, the depot.
  static const Color khaki = Color(0xFFC9B98F);
  static const Color khakiLight = Color(0xFFE9E0C8);
  static const Color khakiDeep = Color(0xFF7D6E45);
  static const Color olive = Color(0xFF4E5B2F);
  static const Color slate = Color(0xFF55635B);
  static const Color amber = Color(0xFFF9B82C); // rewards / referral gold
  static const Color clay = Color(0xFFE4572E); // alerts
  static const Color sky = Color(0xFF2F80ED);

  // Waste-stream colours (used by the game, bins and recycling chips)
  static const Color plastic = Color(0xFF2F80ED);
  static const Color organic = Color(0xFF6BA539);
  static const Color paperStream = Color(0xFFC08A3E);
  static const Color metalGlass = Color(0xFF7A8C99);
  static const Color hazard = Color(0xFFE4572E);

  static const LinearGradient night = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF0B1F17), Color(0xFF0F3D2E), Color(0xFF14523B)],
  );

  static const LinearGradient canvas = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF7D6E45), Color(0xFFA8966A), Color(0xFFC9B98F)],
  );

  static const LinearGradient go = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [Color(0xFF169F00), Color(0xFF5BC236)],
  );
}

class BorlaText {
  BorlaText._();
  static const String display = 'Bricolage';
  static const String body = 'Manrope';

  static const TextStyle hero = TextStyle(
    fontFamily: display,
    fontWeight: FontWeight.w800,
    fontSize: 34,
    height: 1.02,
    letterSpacing: -0.8,
    color: BorlaColors.ink,
  );
  static const TextStyle h1 = TextStyle(
    fontFamily: display,
    fontWeight: FontWeight.w800,
    fontSize: 26,
    height: 1.1,
    letterSpacing: -0.5,
    color: BorlaColors.ink,
  );
  static const TextStyle h2 = TextStyle(
    fontFamily: display,
    fontWeight: FontWeight.w700,
    fontSize: 19,
    letterSpacing: -0.2,
    color: BorlaColors.ink,
  );
  static const TextStyle label = TextStyle(
    fontFamily: body,
    fontWeight: FontWeight.w700,
    fontSize: 11,
    letterSpacing: 1.2,
    color: BorlaColors.slate,
  );
  static const TextStyle bodyM = TextStyle(
    fontFamily: body,
    fontWeight: FontWeight.w500,
    fontSize: 14,
    height: 1.45,
    color: BorlaColors.ink,
  );
  static const TextStyle bodyS = TextStyle(
    fontFamily: body,
    fontWeight: FontWeight.w500,
    fontSize: 12.5,
    height: 1.4,
    color: BorlaColors.slate,
  );
  static const TextStyle money = TextStyle(
    fontFamily: display,
    fontWeight: FontWeight.w800,
    fontSize: 30,
    letterSpacing: -0.6,
    fontFeatures: [FontFeature.tabularFigures()],
    color: BorlaColors.ink,
  );
}

class BorlaTheme {
  BorlaTheme._();

  static ThemeData light() {
    final base = ThemeData(
      useMaterial3: true,
      fontFamily: BorlaText.body,
      colorScheme: ColorScheme.fromSeed(
        seedColor: BorlaColors.brand,
        primary: BorlaColors.forest,
        secondary: BorlaColors.leaf,
        tertiary: BorlaColors.amber,
        surface: BorlaColors.card,
        error: BorlaColors.clay,
      ),
      scaffoldBackgroundColor: BorlaColors.paper,
    );

    return base.copyWith(
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        foregroundColor: BorlaColors.ink,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        titleTextStyle: TextStyle(
          fontFamily: BorlaText.display,
          fontWeight: FontWeight.w800,
          fontSize: 22,
          letterSpacing: -0.4,
          color: BorlaColors.ink,
        ),
      ),
      cardTheme: CardThemeData(
        color: BorlaColors.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: BorlaColors.line),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        labelStyle: const TextStyle(color: BorlaColors.slate),
        hintStyle: TextStyle(color: BorlaColors.slate.withValues(alpha: 0.7)),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: BorlaColors.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: BorlaColors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: BorlaColors.moss, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: BorlaColors.clay),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: BorlaColors.forest,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18)),
          textStyle: const TextStyle(
              fontFamily: BorlaText.body,
              fontWeight: FontWeight.w800,
              fontSize: 15),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: BorlaColors.forest,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18)),
          textStyle: const TextStyle(
              fontFamily: BorlaText.body,
              fontWeight: FontWeight.w800,
              fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: BorlaColors.forest,
          minimumSize: const Size.fromHeight(52),
          side: const BorderSide(color: BorlaColors.line, width: 1.4),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18)),
          textStyle: const TextStyle(
              fontFamily: BorlaText.body,
              fontWeight: FontWeight.w700,
              fontSize: 14),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: Colors.white,
        selectedColor: BorlaColors.forest,
        side: const BorderSide(color: BorlaColors.line),
        labelStyle: const TextStyle(
            fontFamily: BorlaText.body,
            fontWeight: FontWeight.w700,
            color: BorlaColors.ink),
        shape: const StadiumBorder(),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: BorlaColors.ink,
        contentTextStyle: const TextStyle(
            fontFamily: BorlaText.body,
            fontWeight: FontWeight.w600,
            color: Colors.white),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: BorlaColors.ink,
        unselectedLabelColor: BorlaColors.slate,
        indicatorColor: BorlaColors.forest,
        labelStyle: TextStyle(
            fontFamily: BorlaText.body, fontWeight: FontWeight.w800),
      ),
      dividerTheme: const DividerThemeData(color: BorlaColors.line),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      }),
    );
  }
}

/// Formats a cedi amount the way Ghanaians write it.
String cedi(num? v, {bool decimals = true}) {
  final n = (v ?? 0).toDouble();
  return 'GH₵ ${decimals ? n.toStringAsFixed(2) : n.toStringAsFixed(0)}';
}
