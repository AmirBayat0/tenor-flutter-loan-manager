// =============================================================================
//  TENOR — a quiet ledger for money you lend
// =============================================================================
//
//  A complete personal loan management application in one Dart file:
//  screens, widgets, models, storage, state, painters and business rules.
//
//  DEPENDENCIES (pubspec.yaml → dependencies)
//
//    material_ui         Flutter's Material library (first-party package)
//    shared_preferences  preferences: theme, currency, onboarding, reminders
//    sqflite             SQLite store for loans, repayments and activity
//    path_provider       where CSV exports and backups are written
//    share_plus          hands exported files to the system share sheet
//
//    flutter pub add material_ui shared_preferences sqflite path_provider share_plus
//
//  Also required in pubspec.yaml:   flutter:  uses-material-design: true
//
//  Written against Flutter 3.50 / Dart 3.14, where Material lives in
//  package:material_ui. On Flutter older than 3.47 replace that one import
//  with `package:flutter/material.dart` and drop material_ui from pubspec.
//
//  HOW MONEY IS HANDLED
//    Amounts are integers of hundredths; interest rates are integer basis
//    points. No balance in this file is computed with floating point.
//
//  REMINDERS
//    Reminders are in-app only (bell count, Overview notice, Deadlines
//    screen). No operating-system notification is scheduled or sent, and the
//    interface says so wherever reminders are configured.
//
//  CONTENTS
//    01  Entry point                   11  Loan list
//    02  Configuration                 12  Loan details
//    03  Theme and typography          13  Loan form
//    04  Formatting utilities          14  Repayments and settlement
//    05  Data models                   15  Activity
//    06  Storage and files             16  Reminders
//    07  Application state             17  Settings and data management
//    08  App root, splash, onboarding  18  Shared components
//    09  Navigation shell              19  Custom painters
//    10  Overview
// =============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

// =============================================================================
// 01  ENTRY POINT
// =============================================================================

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TenorApp());
}

// =============================================================================
// 02  CONFIGURATION
// =============================================================================

abstract final class AppInfo {
  static const String name = 'Tenor';
  static const String tagline = 'Lending, kept in order';
  static const String version = '1.0.0';
  static const String loanPrefix = 'TN';
  static const String backupFormat = 'tenor.backup';
  static const int backupSchema = 1;
  static const String databaseFile = 'tenor_ledger.db';

  /// 999,999,999,999.99 — keeps every intermediate product inside 64 bits.
  static const int maxAmountMinor = 99999999999999;
  static const int maxRateBps = 10000;
  static const double gutter = 24;
  static const double contentMaxWidth = 640;
}

abstract final class Motion {
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration base = Duration(milliseconds: 260);
  static const Duration slow = Duration(milliseconds: 520);
  static const Curve curve = Curves.easeOutCubic;

  /// Collapses a duration to zero when the platform asks for reduced motion.
  static Duration of(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}

// =============================================================================
// 03  THEME AND TYPOGRAPHY
// =============================================================================

@immutable
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.paper,
    required this.surface,
    required this.wash,
    required this.ink,
    required this.inkMuted,
    required this.inkFaint,
    required this.accent,
    required this.onAccent,
    required this.sage,
    required this.rule,
    required this.ruleStrong,
    required this.alert,
    required this.alertInk,
  });

  final Color paper;
  final Color surface;
  final Color wash;
  final Color ink;
  final Color inkMuted;
  final Color inkFaint;
  final Color accent;
  final Color onAccent;
  final Color sage;
  final Color rule;
  final Color ruleStrong;
  final Color alert;
  final Color alertInk;

  static const Palette light = Palette(
    paper: Color(0xFFF5F3ED),
    surface: Color(0xFFFBFAF6),
    wash: Color(0xFFEEEBE3),
    ink: Color(0xFF242923),
    inkMuted: Color(0xFF5E625A),
    inkFaint: Color(0xFF85877F),
    accent: Color(0xFF314B3A),
    onAccent: Color(0xFFF5F3ED),
    sage: Color(0xFF8A9B86),
    rule: Color(0xFFE3E0D7),
    ruleStrong: Color(0xFFCBC7BB),
    alert: Color(0xFFB9684E),
    alertInk: Color(0xFF9A4F38),
  );

  static const Palette dark = Palette(
    paper: Color(0xFF171D19),
    surface: Color(0xFF222B24),
    wash: Color(0xFF1D2520),
    ink: Color(0xFFEAECE5),
    inkMuted: Color(0xFFA8AEA4),
    inkFaint: Color(0xFF7B847C),
    accent: Color(0xFF91AA94),
    onAccent: Color(0xFF171D19),
    sage: Color(0xFF5F7363),
    rule: Color(0xFF374139),
    ruleStrong: Color(0xFF4A564C),
    alert: Color(0xFFC97F65),
    alertInk: Color(0xFFDD9B83),
  );

  @override
  Palette copyWith() => this;

  @override
  Palette lerp(ThemeExtension<Palette>? other, double t) {
    if (other is! Palette) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t) ?? b;
    return Palette(
      paper: mix(paper, other.paper),
      surface: mix(surface, other.surface),
      wash: mix(wash, other.wash),
      ink: mix(ink, other.ink),
      inkMuted: mix(inkMuted, other.inkMuted),
      inkFaint: mix(inkFaint, other.inkFaint),
      accent: mix(accent, other.accent),
      onAccent: mix(onAccent, other.onAccent),
      sage: mix(sage, other.sage),
      rule: mix(rule, other.rule),
      ruleStrong: mix(ruleStrong, other.ruleStrong),
      alert: mix(alert, other.alert),
      alertInk: mix(alertInk, other.alertInk),
    );
  }
}

/// The type scale. A serif carries names, headings and headline figures; the
/// platform sans carries everything that has to be scanned quickly.
class Typo {
  const Typo(this.p);

  final Palette p;

  static const String serif = 'Georgia';
  static const List<String> serifFallback = <String>[
    'Noto Serif',
    'serif',
    'Times New Roman',
  ];
  static const List<FontFeature> tabular = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  /// The platform's own text face (Roboto on Android, San Francisco on iOS),
  /// named explicitly so that styles handed to buttons and fields, which do
  /// not inherit from the theme, still resolve to it.
  static final TextStyle _platform =
      Typography.material2021(platform: defaultTargetPlatform)
          .black
          .bodyMedium ??
      const TextStyle();

  TextStyle _sans(
    double size, {
    required double height,
    double spacing = 0,
    FontWeight weight = FontWeight.w400,
    Color? color,
  }) => TextStyle(
    fontFamily: _platform.fontFamily,
    fontFamilyFallback: _platform.fontFamilyFallback,
    fontSize: size,
    height: height,
    letterSpacing: spacing,
    fontWeight: weight,
    color: color,
    decoration: TextDecoration.none,
  );

  TextStyle _serif(double size, {double height = 1.2, double spacing = -0.2}) =>
      TextStyle(
        fontFamily: serif,
        fontFamilyFallback: serifFallback,
        fontSize: size,
        height: height,
        letterSpacing: spacing,
        fontWeight: FontWeight.w400,
        color: p.ink,
      );

  TextStyle get hero =>
      _serif(40, height: 1.08, spacing: -0.9).copyWith(fontFeatures: tabular);
  TextStyle get title => _serif(30, height: 1.12, spacing: -0.5);
  TextStyle get heading => _serif(21, height: 1.2, spacing: -0.2);
  TextStyle get name => _serif(17.5, height: 1.25, spacing: -0.1);
  TextStyle get figureSerif =>
      _serif(20, height: 1.2, spacing: -0.3).copyWith(fontFeatures: tabular);

  TextStyle get body => _sans(15, height: 1.45, spacing: 0.05, color: p.ink);
  TextStyle get bodyStrong => body.copyWith(fontWeight: FontWeight.w600);
  TextStyle get secondary =>
      _sans(13.5, height: 1.4, spacing: 0.05, color: p.inkMuted);
  TextStyle get caption =>
      _sans(12.5, height: 1.35, spacing: 0.1, color: p.inkMuted);
  TextStyle get overline => _sans(
    11,
    height: 1.3,
    spacing: 1.3,
    weight: FontWeight.w600,
    color: p.inkMuted,
  );
  TextStyle get figure => _sans(
    15.5,
    height: 1.3,
    weight: FontWeight.w600,
    color: p.ink,
  ).copyWith(fontFeatures: tabular);
  TextStyle get button =>
      _sans(15, height: 1.2, spacing: 0.2, weight: FontWeight.w600);
}

extension TenorContext on BuildContext {
  Palette get pal => Theme.of(this).extension<Palette>() ?? Palette.light;
  Typo get typo => Typo(pal);
  AppController get app => AppScope.of(this);
  bool get reduceMotion => MediaQuery.disableAnimationsOf(this);
}

abstract final class AppTheme {
  static const BorderRadius radius = BorderRadius.all(Radius.circular(2));
  static const RoundedRectangleBorder shape = RoundedRectangleBorder(
    borderRadius: radius,
  );

  static ThemeData build(Brightness brightness) {
    final Palette p = brightness == Brightness.light
        ? Palette.light
        : Palette.dark;
    final Typo t = Typo(p);
    final ColorScheme scheme = ColorScheme(
      brightness: brightness,
      primary: p.accent,
      onPrimary: p.onAccent,
      primaryContainer: p.wash,
      onPrimaryContainer: p.ink,
      secondary: p.sage,
      onSecondary: p.paper,
      secondaryContainer: p.wash,
      onSecondaryContainer: p.ink,
      tertiary: p.alert,
      onTertiary: p.paper,
      error: p.alertInk,
      onError: p.paper,
      surface: p.paper,
      onSurface: p.ink,
      onSurfaceVariant: p.inkMuted,
      surfaceContainerLowest: p.surface,
      surfaceContainerLow: p.surface,
      surfaceContainer: p.surface,
      surfaceContainerHigh: p.surface,
      surfaceContainerHighest: p.wash,
      outline: p.inkFaint,
      outlineVariant: p.rule,
      inverseSurface: p.ink,
      onInverseSurface: p.paper,
      inversePrimary: p.sage,
      surfaceTint: Colors.transparent,
      shadow: Colors.black,
      scrim: Colors.black,
    );

    final ThemeData base = ThemeData(
      colorScheme: scheme,
      brightness: brightness,
    );
    final SystemUiOverlayStyle overlay =
        (brightness == Brightness.light
                ? SystemUiOverlayStyle.dark
                : SystemUiOverlayStyle.light)
            .copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: p.paper,
              systemNavigationBarIconBrightness: brightness == Brightness.light
                  ? Brightness.dark
                  : Brightness.light,
            );

    WidgetStateProperty<Color?> states({
      required Color normal,
      Color? disabled,
      Color? selected,
    }) => WidgetStateProperty.resolveWith((Set<WidgetState> s) {
      if (s.contains(WidgetState.disabled)) return disabled ?? normal;
      if (s.contains(WidgetState.selected)) return selected ?? normal;
      return normal;
    });

    return base.copyWith(
      extensions: <ThemeExtension<dynamic>>[p],
      scaffoldBackgroundColor: p.paper,
      canvasColor: p.paper,
      dividerColor: p.rule,
      splashFactory: InkRipple.splashFactory,
      splashColor: p.accent.withValues(alpha: 0.08),
      highlightColor: p.accent.withValues(alpha: 0.05),
      hoverColor: p.accent.withValues(alpha: 0.04),
      focusColor: p.accent.withValues(alpha: 0.10),
      textTheme: base.textTheme.apply(bodyColor: p.ink, displayColor: p.ink),
      iconTheme: IconThemeData(color: p.ink, size: 22),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: QuietPageTransitionsBuilder(),
          TargetPlatform.fuchsia: QuietPageTransitionsBuilder(),
          TargetPlatform.linux: QuietPageTransitionsBuilder(),
          TargetPlatform.windows: QuietPageTransitionsBuilder(),
          TargetPlatform.macOS: QuietPageTransitionsBuilder(),
          // iOS is left out on purpose: it falls back to the Cupertino
          // transition, which keeps the edge-swipe back gesture.
        },
      ),
      appBarTheme: AppBarThemeData(
        backgroundColor: p.paper,
        foregroundColor: p.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 4,
        systemOverlayStyle: overlay,
        titleTextStyle: t.overline.copyWith(fontSize: 12, color: p.inkMuted),
        shape: Border(bottom: BorderSide(color: p.rule)),
      ),
      dividerTheme: DividerThemeData(color: p.rule, thickness: 1, space: 1),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          backgroundColor: states(normal: p.accent, disabled: p.rule),
          foregroundColor: states(normal: p.onAccent, disabled: p.inkFaint),
          minimumSize: const WidgetStatePropertyAll<Size>(Size(64, 52)),
          padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
            EdgeInsets.symmetric(horizontal: 22, vertical: 12),
          ),
          shape: const WidgetStatePropertyAll<OutlinedBorder>(shape),
          textStyle: WidgetStatePropertyAll<TextStyle>(t.button),
          elevation: const WidgetStatePropertyAll<double>(0),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          foregroundColor: states(normal: p.ink, disabled: p.inkFaint),
          side: WidgetStateProperty.resolveWith(
            (Set<WidgetState> s) => BorderSide(
              color: s.contains(WidgetState.disabled) ? p.rule : p.ink,
            ),
          ),
          minimumSize: const WidgetStatePropertyAll<Size>(Size(64, 52)),
          padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
            EdgeInsets.symmetric(horizontal: 22, vertical: 12),
          ),
          shape: const WidgetStatePropertyAll<OutlinedBorder>(shape),
          textStyle: WidgetStatePropertyAll<TextStyle>(t.button),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          foregroundColor: states(normal: p.accent, disabled: p.inkFaint),
          minimumSize: const WidgetStatePropertyAll<Size>(Size(48, 48)),
          padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
            EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
          shape: const WidgetStatePropertyAll<OutlinedBorder>(shape),
          textStyle: WidgetStatePropertyAll<TextStyle>(
            t.button.copyWith(fontSize: 14),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          foregroundColor: states(normal: p.ink, disabled: p.inkFaint),
          minimumSize: const WidgetStatePropertyAll<Size>(Size(48, 48)),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: p.accent,
        foregroundColor: p.onAccent,
        elevation: 3,
        focusElevation: 3,
        hoverElevation: 4,
        highlightElevation: 1,
        shape: shape,
        extendedTextStyle: t.button,
        extendedPadding: const EdgeInsetsDirectional.only(start: 16, end: 20),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: false,
        isDense: false,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        contentPadding: const EdgeInsets.only(top: 10, bottom: 12),
        labelStyle: t.body.copyWith(color: p.inkMuted, letterSpacing: 0.3),
        floatingLabelStyle: WidgetStateTextStyle.resolveWith(
          (Set<WidgetState> s) => t.body.copyWith(
            letterSpacing: 0.3,
            color: s.contains(WidgetState.error)
                ? p.alertInk
                : s.contains(WidgetState.focused)
                ? p.accent
                : p.inkMuted,
          ),
        ),
        hintStyle: t.body.copyWith(color: p.inkFaint),
        helperStyle: t.caption,
        helperMaxLines: 3,
        errorStyle: t.caption.copyWith(color: p.alertInk),
        errorMaxLines: 3,
        prefixStyle: t.body.copyWith(color: p.inkMuted),
        suffixStyle: t.body.copyWith(color: p.inkMuted),
        iconColor: p.inkMuted,
        prefixIconColor: p.inkMuted,
        suffixIconColor: p.inkMuted,
        border: UnderlineInputBorder(
          borderSide: BorderSide(color: p.ruleStrong),
        ),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: p.ruleStrong),
        ),
        focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: p.accent, width: 1.5),
        ),
        errorBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: p.alertInk),
        ),
        focusedErrorBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: p.alertInk, width: 1.5),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: p.accent,
        selectionColor: p.sage.withValues(alpha: 0.35),
        selectionHandleColor: p.accent,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        modalBackgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        modalBarrierColor: const Color(0xFF0E120F).withValues(alpha: 0.5),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(6)),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(4)),
          side: BorderSide(color: p.rule),
        ),
        titleTextStyle: t.heading,
        contentTextStyle: t.body.copyWith(color: p.inkMuted),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(4)),
          side: BorderSide(color: p.rule),
        ),
        headerBackgroundColor: p.surface,
        headerForegroundColor: p.ink,
        headerHeadlineStyle: t.title.copyWith(fontSize: 26),
        headerHelpStyle: t.overline,
        dividerColor: p.rule,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.ink,
        contentTextStyle: t.body.copyWith(color: p.paper, fontSize: 14),
        actionTextColor: brightness == Brightness.light
            ? Palette.dark.accent
            : Palette.light.accent,
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: shape,
        insetPadding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: states(
          normal: p.inkFaint,
          selected: p.onAccent,
          disabled: p.ruleStrong,
        ),
        trackColor: states(
          normal: p.paper,
          selected: p.accent,
          disabled: p.rule,
        ),
        trackOutlineColor: states(
          normal: p.inkFaint,
          selected: p.accent,
          disabled: p.rule,
        ),
        trackOutlineWidth: const WidgetStatePropertyAll<double>(1),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: AppInfo.gutter),
        titleTextStyle: t.body,
        subtitleTextStyle: t.secondary,
        iconColor: p.inkMuted,
        minVerticalPadding: 12,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: p.ink, borderRadius: radius),
        textStyle: t.caption.copyWith(color: p.paper),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll<Color>(
          p.inkFaint.withValues(alpha: 0.45),
        ),
        thickness: const WidgetStatePropertyAll<double>(3),
      ),
    );
  }
}

/// A short fade with a slight rise. iOS keeps its native swipe-back transition.
class QuietPageTransitionsBuilder extends PageTransitionsBuilder {
  const QuietPageTransitionsBuilder();

  static final Animatable<double> _fade = CurveTween(
    curve: Curves.easeOutCubic,
  );
  static final Animatable<Offset> _rise = Tween<Offset>(
    begin: const Offset(0, 0.035),
    end: Offset.zero,
  ).chain(CurveTween(curve: Curves.easeOutCubic));
  static final Animatable<double> _recede = Tween<double>(
    begin: 1,
    end: 0.6,
  ).chain(CurveTween(curve: Curves.easeOut));

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return FadeTransition(
      opacity: secondaryAnimation.drive(_recede),
      child: FadeTransition(
        opacity: animation.drive(_fade),
        child: SlideTransition(position: animation.drive(_rise), child: child),
      ),
    );
  }
}

// =============================================================================
// 04  FORMATTING UTILITIES
// =============================================================================

enum AppCurrency {
  usd('USD', 'US Dollar', r'$', 2, true),
  eur('EUR', 'Euro', '€', 2, true),
  gbp('GBP', 'Pound Sterling', '£', 2, true),
  irr('IRR', 'Iranian Rial', 'IRR', 0, false);

  const AppCurrency(
    this.code,
    this.label,
    this.symbol,
    this.decimals,
    this.tight,
  );

  final String code;
  final String label;
  final String symbol;

  /// Decimal places offered when typing an amount in this currency.
  final int decimals;

  /// Whether the symbol sits directly against the figure.
  final bool tight;
}

enum DateStyle {
  dayMonthYear('Day Month Year'),
  monthDayYear('Month Day, Year'),
  numericDmy('DD/MM/YYYY'),
  numericMdy('MM/DD/YYYY'),
  iso('YYYY-MM-DD');

  const DateStyle(this.label);
  final String label;
}

/// Integer money arithmetic. One unit is one hundredth of the currency.
abstract final class Money {
  static String _group(String digits) {
    final out = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
      out.write(digits[i]);
    }
    return out.toString();
  }

  /// `$1,250.00`, `€40.50`, `IRR 1,250,000`. Never drops a non-zero fraction.
  static String format(int minor, AppCurrency currency, {bool symbol = true}) {
    final abs = minor.abs();
    final frac = abs % 100;
    final whole = _group((abs ~/ 100).toString());
    final number = (currency.decimals > 0 || frac != 0)
        ? '$whole.${frac.toString().padLeft(2, '0')}'
        : whole;
    final body = !symbol
        ? number
        : currency.tight
        ? '${currency.symbol}$number'
        : '${currency.symbol}\u00A0$number';
    return minor < 0 ? '\u2212$body' : body;
  }

  /// Machine-readable decimal for CSV and for pre-filling inputs: `1250.50`.
  static String plain(int minor, {bool trimZeroFraction = false}) {
    final abs = minor.abs();
    final frac = abs % 100;
    final sign = minor < 0 ? '-' : '';
    if (trimZeroFraction && frac == 0) return '$sign${abs ~/ 100}';
    return '$sign${abs ~/ 100}.${frac.toString().padLeft(2, '0')}';
  }

  /// Converts Persian and Arabic-Indic digits and separators to ASCII.
  static String normalizeDigits(String input) {
    final out = StringBuffer();
    for (final rune in input.runes) {
      if (rune >= 0x06F0 && rune <= 0x06F9) {
        out.writeCharCode(0x30 + rune - 0x06F0);
      } else if (rune >= 0x0660 && rune <= 0x0669) {
        out.writeCharCode(0x30 + rune - 0x0660);
      } else if (rune == 0x066B) {
        out.write('.');
      } else if (rune == 0x066C) {
        out.write(',');
      } else {
        out.writeCharCode(rune);
      }
    }
    return out.toString();
  }

  static final RegExp _decimal = RegExp(r'^\d{1,12}(\.\d{0,2})?$');

  /// Parses typed text to minor units without passing through a double.
  /// Returns null when the text is not a plain non-negative decimal.
  static int? parse(String input) {
    var text = normalizeDigits(input)
        .trim()
        .replaceAll(RegExp(r'[\s\u00A0]'), '');
    if (text.isEmpty) return null;
    if (text.contains(',') && !text.contains('.')) {
      // A lone comma followed by one or two digits is a decimal comma.
      final decimalComma = RegExp(r'^\d+,\d{1,2}$');
      text = decimalComma.hasMatch(text)
          ? text.replaceFirst(',', '.')
          : text.replaceAll(',', '');
    } else {
      text = text.replaceAll(',', '');
    }
    if (!_decimal.hasMatch(text)) return null;
    final parts = text.split('.');
    final whole = int.parse(parts[0]);
    final frac = parts.length > 1 ? parts[1].padRight(2, '0') : '00';
    return whole * 100 + int.parse(frac);
  }

  /// Flat interest on a principal, rounded half-up to the nearest minor unit.
  static int interest(int principalMinor, int rateBps) =>
      (principalMinor * rateBps + 5000) ~/ 10000;

  /// `4%`, `3.5%`, `2.25%`.
  static String rate(int bps) {
    final whole = bps ~/ 100;
    final frac = bps % 100;
    if (frac == 0) return '$whole%';
    final digits = frac.toString().padLeft(2, '0');
    return '$whole.${digits.endsWith('0') ? digits[0] : digits}%';
  }

  static String ratePlain(int bps) => rate(bps).replaceAll('%', '');

  static int? parseRate(String input) {
    final text = normalizeDigits(input).trim().replaceAll(',', '.');
    if (!RegExp(r'^\d{1,3}(\.\d{0,2})?$').hasMatch(text)) return null;
    final parts = text.split('.');
    final frac = parts.length > 1 ? parts[1].padRight(2, '0') : '00';
    return int.parse(parts[0]) * 100 + int.parse(frac);
  }
}

abstract final class Dates {
  static const List<String> months = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  static const List<String> weekdays = <String>[
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Whole calendar days from [a] to [b], immune to daylight-saving shifts.
  static int daysBetween(DateTime a, DateTime b) => DateTime.utc(
    b.year,
    b.month,
    b.day,
  ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';

  static DateTime? parseIso(Object? value) {
    if (value is! String) return null;
    final parsed = DateTime.tryParse(value);
    return parsed == null ? null : dateOnly(parsed);
  }

  static DateTime? parseStamp(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;

  static String monthShort(int month) => months[month - 1].substring(0, 3);

  static String format(DateTime d, DateStyle style) => switch (style) {
    DateStyle.dayMonthYear => '${d.day} ${monthShort(d.month)} ${d.year}',
    DateStyle.monthDayYear => '${monthShort(d.month)} ${d.day}, ${d.year}',
    DateStyle.numericDmy => '${_two(d.day)}/${_two(d.month)}/${d.year}',
    DateStyle.numericMdy => '${_two(d.month)}/${_two(d.day)}/${d.year}',
    DateStyle.iso => iso(d),
  };

  static String long(DateTime d) =>
      '${weekdays[d.weekday - 1]}, ${d.day} ${months[d.month - 1]}';

  static String time(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

  static String fileStamp(DateTime d) =>
      '${d.year}${_two(d.month)}${_two(d.day)}-${_two(d.hour)}${_two(d.minute)}${_two(d.second)}';

  /// Puts a calendar date on the clock time of [clock] so that entries recorded
  /// on the same day keep the order in which they were made.
  static DateTime onDay(DateTime day, DateTime clock) => DateTime(
    day.year,
    day.month,
    day.day,
    clock.hour,
    clock.minute,
    clock.second,
    clock.millisecond,
  );

  static DateTime addMonths(DateTime d, int count) {
    final total = d.month - 1 + count;
    final year = d.year + total ~/ 12;
    final month = total % 12 + 1;
    final lastDay = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, math.min(d.day, lastDay));
  }

  /// `Due today`, `Due in 5 days`, `12 days late`.
  static String dueLabel(int daysToDue) {
    if (daysToDue == 0) return 'Due today';
    if (daysToDue == 1) return 'Due tomorrow';
    if (daysToDue > 1) return 'Due in $daysToDue days';
    if (daysToDue == -1) return '1 day late';
    return '${-daysToDue} days late';
  }
}

String plural(int count, String one, [String? many]) =>
    '$count ${count == 1 ? one : (many ?? '${one}s')}';

T enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final value in values) {
    if (value.name == name) return value;
  }
  return fallback;
}

/// Keeps amount fields to digits and one decimal separator while typing.
class AmountInputFormatter extends TextInputFormatter {
  const AmountInputFormatter({
    required this.decimals,
    this.maxWholeDigits = 12,
  });

  final int decimals;
  final int maxWholeDigits;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = Money.normalizeDigits(newValue.text).replaceAll(',', '.');
    if (text.isEmpty) return newValue.copyWith(text: '');
    // A figure that already carries a fraction (entered under a currency with
    // decimals) stays editable after switching to one without.
    final places = decimals > 0
        ? decimals
        : (oldValue.text.contains('.') ? 2 : 0);
    final pattern = places > 0
        ? RegExp('^\\d{0,$maxWholeDigits}(\\.\\d{0,$places})?\$')
        : RegExp('^\\d{0,$maxWholeDigits}\$');
    if (!pattern.hasMatch(text)) return oldValue;
    return text == newValue.text
        ? newValue
        : TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(
              offset: math
                  .min(newValue.selection.end, text.length)
                  .clamp(0, text.length),
            ),
          );
  }
}

// =============================================================================
// 05  DATA MODELS
// =============================================================================

/// What the lender chose for the loan. Overdue and settled are derived.
enum LoanStage {
  pending('Pending', 'Agreed, money not handed over yet'),
  active('Active', 'Money has been lent');

  const LoanStage(this.label, this.hint);
  final String label;
  final String hint;
}

enum LoanStatus {
  pending('Pending'),
  active('Active'),
  overdue('Overdue'),
  settled('Settled');

  const LoanStatus(this.label);
  final String label;
}

enum PaymentMethod {
  cash('Cash'),
  bankTransfer('Bank transfer'),
  card('Card'),
  mobileWallet('Mobile wallet'),
  cheque('Cheque'),
  other('Other');

  const PaymentMethod(this.label);
  final String label;
}

enum ActivityType {
  loanCreated('Loan recorded'),
  loanUpdated('Loan updated'),
  repayment('Repayment received'),
  repaymentAmended('Repayment amended'),
  repaymentRemoved('Repayment removed'),
  loanSettled('Loan settled'),
  loanReopened('Loan reopened'),
  loanDeleted('Loan deleted');

  const ActivityType(this.label);
  final String label;
}

enum LoanFilter {
  all('All'),
  active('Active'),
  pending('Pending'),
  overdue('Overdue'),
  settled('Settled');

  const LoanFilter(this.label);
  final String label;

  bool matches(LoanStatus status) => switch (this) {
    LoanFilter.all => true,
    LoanFilter.active => status == LoanStatus.active,
    LoanFilter.pending => status == LoanStatus.pending,
    LoanFilter.overdue => status == LoanStatus.overdue,
    LoanFilter.settled => status == LoanStatus.settled,
  };
}

enum LoanSort {
  newest('Newest', 'Most recently issued first'),
  oldest('Oldest', 'Earliest issued first'),
  highestAmount('Highest amount', 'Largest principal first'),
  lowestAmount('Lowest amount', 'Smallest principal first'),
  nearestDue('Nearest due date', 'Open loans by due date, soonest first'),
  highestOutstanding('Highest outstanding', 'Largest remaining balance first');

  const LoanSort(this.label, this.hint);
  final String label;
  final String hint;
}

enum ActivityFilter {
  all('All'),
  repayments('Repayments'),
  newLoans('New loans'),
  updates('Updates'),
  settlements('Settlements'),
  removals('Removals');

  const ActivityFilter(this.label);
  final String label;

  bool matches(ActivityType type) => switch (this) {
    ActivityFilter.all => true,
    ActivityFilter.repayments => type == ActivityType.repayment,
    ActivityFilter.newLoans => type == ActivityType.loanCreated,
    ActivityFilter.updates =>
      type == ActivityType.loanUpdated ||
          type == ActivityType.repaymentAmended ||
          type == ActivityType.loanReopened,
    ActivityFilter.settlements => type == ActivityType.loanSettled,
    ActivityFilter.removals =>
      type == ActivityType.loanDeleted || type == ActivityType.repaymentRemoved,
  };
}

enum ListDensity {
  comfortable('Comfortable'),
  compact('Compact');

  const ListDensity(this.label);
  final String label;
}

enum Urgency { overdue, today, soon, later }

/// A business-rule or storage failure with a message fit to show the user.
class LedgerException implements Exception {
  const LedgerException(this.message);
  final String message;

  @override
  String toString() => message;
}

String _text(Object? value) => value is String ? value : '';
int _int(Object? value, [int fallback = 0]) =>
    value is int ? value : (value is num ? value.toInt() : fallback);
int? _intOrNull(Object? value) =>
    value is int ? value : (value is num ? value.toInt() : null);

@immutable
class Loan {
  const Loan({
    required this.id,
    required this.borrower,
    required this.purpose,
    required this.principal,
    required this.rateBps,
    required this.issuedOn,
    required this.dueOn,
    required this.description,
    required this.notes,
    required this.stage,
    required this.waived,
    required this.closedAt,
    required this.createdAt,
    required this.updatedAt,
    required this.sample,
  });

  final String id;
  final String borrower;
  final String purpose;
  final int principal;
  final int rateBps;
  final DateTime issuedOn;
  final DateTime dueOn;
  final String description;
  final String notes;
  final LoanStage stage;

  /// Balance written off when the lender closed the loan without full payment.
  final int waived;
  final DateTime? closedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool sample;

  int get interest => Money.interest(principal, rateBps);
  int get total => principal + interest;

  Loan copyWith({
    String? borrower,
    String? purpose,
    int? principal,
    int? rateBps,
    DateTime? issuedOn,
    DateTime? dueOn,
    String? description,
    String? notes,
    LoanStage? stage,
    int? waived,
    DateTime? closedAt,
    bool clearClosedAt = false,
    DateTime? updatedAt,
  }) => Loan(
    id: id,
    borrower: borrower ?? this.borrower,
    purpose: purpose ?? this.purpose,
    principal: principal ?? this.principal,
    rateBps: rateBps ?? this.rateBps,
    issuedOn: issuedOn ?? this.issuedOn,
    dueOn: dueOn ?? this.dueOn,
    description: description ?? this.description,
    notes: notes ?? this.notes,
    stage: stage ?? this.stage,
    waived: waived ?? this.waived,
    closedAt: clearClosedAt ? null : (closedAt ?? this.closedAt),
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    sample: sample,
  );

  Map<String, Object?> toMap() => <String, Object?>{
    'id': id,
    'borrower': borrower,
    'purpose': purpose,
    'principal': principal,
    'rate_bps': rateBps,
    'issued_on': Dates.iso(issuedOn),
    'due_on': Dates.iso(dueOn),
    'description': description,
    'notes': notes,
    'stage': stage.name,
    'waived': waived,
    'closed_at': closedAt?.toIso8601String(),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'sample': sample ? 1 : 0,
  };

  /// Returns null when the row cannot describe a valid loan.
  static Loan? fromMap(Map<String, Object?> m) {
    final id = _text(m['id']).trim();
    final issued = Dates.parseIso(m['issued_on']);
    final due = Dates.parseIso(m['due_on']);
    final principal = _int(m['principal'], -1);
    final rate = _int(m['rate_bps'], -1);
    if (id.isEmpty || issued == null || due == null) return null;
    if (principal <= 0 || principal > AppInfo.maxAmountMinor) return null;
    if (rate < 0 || rate > AppInfo.maxRateBps) return null;
    final created = Dates.parseStamp(m['created_at']) ?? issued;
    return Loan(
      id: id,
      borrower: _text(m['borrower']).trim().isEmpty
          ? 'Unnamed borrower'
          : _text(m['borrower']),
      purpose: _text(m['purpose']),
      principal: principal,
      rateBps: rate,
      issuedOn: issued,
      dueOn: due.isBefore(issued) ? issued : due,
      description: _text(m['description']),
      notes: _text(m['notes']),
      stage: enumByName(LoanStage.values, m['stage'], LoanStage.active),
      waived: math.max(0, _int(m['waived'])),
      closedAt: Dates.parseStamp(m['closed_at']),
      createdAt: created,
      updatedAt: Dates.parseStamp(m['updated_at']) ?? created,
      sample: _int(m['sample']) == 1,
    );
  }
}

@immutable
class Repayment {
  const Repayment({
    required this.id,
    required this.loanId,
    required this.amount,
    required this.paidOn,
    required this.method,
    required this.reference,
    required this.notes,
    required this.createdAt,
  });

  final String id;
  final String loanId;
  final int amount;
  final DateTime paidOn;
  final PaymentMethod method;
  final String reference;
  final String notes;
  final DateTime createdAt;

  Repayment copyWith({
    int? amount,
    DateTime? paidOn,
    PaymentMethod? method,
    String? reference,
    String? notes,
  }) => Repayment(
    id: id,
    loanId: loanId,
    amount: amount ?? this.amount,
    paidOn: paidOn ?? this.paidOn,
    method: method ?? this.method,
    reference: reference ?? this.reference,
    notes: notes ?? this.notes,
    createdAt: createdAt,
  );

  Map<String, Object?> toMap() => <String, Object?>{
    'id': id,
    'loan_id': loanId,
    'amount': amount,
    'paid_on': Dates.iso(paidOn),
    'method': method.name,
    'reference': reference,
    'notes': notes,
    'created_at': createdAt.toIso8601String(),
  };

  static Repayment? fromMap(Map<String, Object?> m) {
    final id = _text(m['id']).trim();
    final loanId = _text(m['loan_id']).trim();
    final paid = Dates.parseIso(m['paid_on']);
    final amount = _int(m['amount'], -1);
    if (id.isEmpty || loanId.isEmpty || paid == null || amount <= 0) {
      return null;
    }
    return Repayment(
      id: id,
      loanId: loanId,
      amount: amount,
      paidOn: paid,
      method: enumByName(
        PaymentMethod.values,
        m['method'],
        PaymentMethod.other,
      ),
      reference: _text(m['reference']),
      notes: _text(m['notes']),
      createdAt: Dates.parseStamp(m['created_at']) ?? paid,
    );
  }
}

/// One line of the activity ledger. Entries outlive the records they describe:
/// when a loan or repayment is removed its entries are kept and marked void.
@immutable
class ActivityEvent {
  const ActivityEvent({
    required this.id,
    required this.type,
    required this.loanId,
    required this.borrower,
    required this.amount,
    required this.previousAmount,
    required this.note,
    required this.at,
    required this.repaymentId,
    required this.voided,
    required this.sample,
  });

  final String id;
  final ActivityType type;
  final String loanId;
  final String borrower;
  final int? amount;
  final int? previousAmount;
  final String note;
  final DateTime at;
  final String? repaymentId;
  final bool voided;
  final bool sample;

  ActivityEvent copyWith({
    String? borrower,
    int? amount,
    String? note,
    DateTime? at,
    bool? voided,
  }) => ActivityEvent(
    id: id,
    type: type,
    loanId: loanId,
    borrower: borrower ?? this.borrower,
    amount: amount ?? this.amount,
    previousAmount: previousAmount,
    note: note ?? this.note,
    at: at ?? this.at,
    repaymentId: repaymentId,
    voided: voided ?? this.voided,
    sample: sample,
  );

  Map<String, Object?> toMap() => <String, Object?>{
    'id': id,
    'type': type.name,
    'loan_id': loanId,
    'borrower': borrower,
    'amount': amount,
    'previous_amount': previousAmount,
    'note': note,
    'at': at.toIso8601String(),
    'repayment_id': repaymentId,
    'voided': voided ? 1 : 0,
    'sample': sample ? 1 : 0,
  };

  static ActivityEvent? fromMap(Map<String, Object?> m) {
    final id = _text(m['id']).trim();
    final at = Dates.parseStamp(m['at']);
    final typeName = m['type'];
    if (id.isEmpty || at == null) return null;
    if (!ActivityType.values.any((t) => t.name == typeName)) return null;
    final repaymentId = _text(m['repayment_id']);
    return ActivityEvent(
      id: id,
      type: enumByName(ActivityType.values, typeName, ActivityType.loanUpdated),
      loanId: _text(m['loan_id']),
      borrower: _text(m['borrower']),
      amount: _intOrNull(m['amount']),
      previousAmount: _intOrNull(m['previous_amount']),
      note: _text(m['note']),
      at: at,
      repaymentId: repaymentId.isEmpty ? null : repaymentId,
      voided: _int(m['voided']) == 1,
      sample: _int(m['sample']) == 1,
    );
  }
}

/// A loan together with everything derived from its repayments.
@immutable
class LoanSnapshot {
  const LoanSnapshot({
    required this.loan,
    required this.repayments,
    required this.repaid,
    required this.status,
    required this.daysToDue,
  });

  final Loan loan;

  /// Newest first.
  final List<Repayment> repayments;
  final int repaid;
  final LoanStatus status;

  /// Negative once the due date has passed.
  final int daysToDue;

  String get id => loan.id;
  int get interest => loan.interest;
  int get total => loan.total;
  int get waived => loan.waived;
  int get outstanding => math.max(0, total - repaid - waived);
  bool get isOpen =>
      status == LoanStatus.active || status == LoanStatus.overdue;
  bool get isWrittenOff => status == LoanStatus.settled && waived > 0;

  double get progress => total <= 0 ? 0 : (repaid / total).clamp(0.0, 1.0);

  /// Floors, so 100% is only ever shown for a loan repaid in full.
  int get percent => total <= 0 ? 0 : (repaid * 100 ~/ total).clamp(0, 100);

  Urgency urgency(int leadDays) {
    if (daysToDue < 0) return Urgency.overdue;
    if (daysToDue == 0) return Urgency.today;
    return daysToDue <= leadDays ? Urgency.soon : Urgency.later;
  }
}

/// Totals across the ledger. Pending loans are excluded until money moves.
@immutable
class Portfolio {
  const Portfolio({
    this.lent = 0,
    this.interest = 0,
    this.received = 0,
    this.outstanding = 0,
    this.writtenOff = 0,
    this.active = 0,
    this.overdue = 0,
    this.settled = 0,
    this.pending = 0,
  });

  final int lent;
  final int interest;
  final int received;
  final int outstanding;
  final int writtenOff;
  final int active;
  final int overdue;
  final int settled;
  final int pending;

  int get repayable => lent + interest;
  int get open => active + overdue;
  int get totalLoans => active + overdue + settled + pending;
  double get progress =>
      repayable <= 0 ? 0 : (received / repayable).clamp(0.0, 1.0);
  int get percent =>
      repayable <= 0 ? 0 : (received * 100 ~/ repayable).clamp(0, 100);
}

@immutable
class LoanDraft {
  const LoanDraft({
    required this.borrower,
    required this.purpose,
    required this.principal,
    required this.rateBps,
    required this.issuedOn,
    required this.dueOn,
    required this.stage,
    this.description = '',
    this.notes = '',
  });

  final String borrower;
  final String purpose;
  final int principal;
  final int rateBps;
  final DateTime issuedOn;
  final DateTime dueOn;
  final LoanStage stage;
  final String description;
  final String notes;
}

@immutable
class RepaymentDraft {
  const RepaymentDraft({
    required this.amount,
    required this.paidOn,
    required this.method,
    this.reference = '',
    this.notes = '',
  });

  final int amount;
  final DateTime paidOn;
  final PaymentMethod method;
  final String reference;
  final String notes;
}

/// The whole ledger as plain lists: what a store loads and a backup carries.
@immutable
class LedgerData {
  const LedgerData({
    this.loans = const <Loan>[],
    this.repayments = const <Repayment>[],
    this.events = const <ActivityEvent>[],
    this.meta = const <String, String>{},
  });

  final List<Loan> loans;
  final List<Repayment> repayments;
  final List<ActivityEvent> events;
  final Map<String, String> meta;

  LedgerData applying(LedgerChange c) {
    final loanMap = <String, Loan>{for (final l in loans) l.id: l};
    final repaymentMap = <String, Repayment>{
      for (final r in repayments) r.id: r,
    };
    final eventMap = <String, ActivityEvent>{for (final e in events) e.id: e};
    c.removeRepayments.forEach(repaymentMap.remove);
    c.removeEvents.forEach(eventMap.remove);
    for (final id in c.removeLoans) {
      loanMap.remove(id);
      repaymentMap.removeWhere((_, r) => r.loanId == id);
    }
    for (final l in c.putLoans) {
      loanMap[l.id] = l;
    }
    for (final r in c.putRepayments) {
      repaymentMap[r.id] = r;
    }
    for (final e in c.putEvents) {
      eventMap[e.id] = e;
    }
    return LedgerData(
      loans: List<Loan>.unmodifiable(loanMap.values),
      repayments: List<Repayment>.unmodifiable(repaymentMap.values),
      events: List<ActivityEvent>.unmodifiable(eventMap.values),
      meta: Map<String, String>.unmodifiable(<String, String>{
        ...meta,
        ...c.meta,
      }),
    );
  }
}

/// A set of writes that a store must apply atomically.
@immutable
class LedgerChange {
  const LedgerChange({
    this.putLoans = const <Loan>[],
    this.removeLoans = const <String>[],
    this.putRepayments = const <Repayment>[],
    this.removeRepayments = const <String>[],
    this.putEvents = const <ActivityEvent>[],
    this.removeEvents = const <String>[],
    this.meta = const <String, String>{},
  });

  final List<Loan> putLoans;
  final List<String> removeLoans;
  final List<Repayment> putRepayments;
  final List<String> removeRepayments;
  final List<ActivityEvent> putEvents;
  final List<String> removeEvents;
  final Map<String, String> meta;

  bool get isEmpty =>
      putLoans.isEmpty &&
      removeLoans.isEmpty &&
      putRepayments.isEmpty &&
      removeRepayments.isEmpty &&
      putEvents.isEmpty &&
      removeEvents.isEmpty &&
      meta.isEmpty;
}

@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.currency = AppCurrency.usd,
    this.density = ListDensity.comfortable,
    this.dateStyle = DateStyle.dayMonthYear,
    this.onboardingDone = false,
    this.remindersOn = true,
    this.leadDays = 7,
    this.remindOverdue = true,
    this.confirmRepaymentRemoval = true,
    this.reviewRepayment = false,
    this.confirmDiscard = true,
    this.loanSort = LoanSort.newest,
    this.reminderDismissedOn = '',
  });

  final ThemeMode themeMode;
  final AppCurrency currency;
  final ListDensity density;
  final DateStyle dateStyle;
  final bool onboardingDone;
  final bool remindersOn;
  final int leadDays;
  final bool remindOverdue;
  final bool confirmRepaymentRemoval;
  final bool reviewRepayment;
  final bool confirmDiscard;
  final LoanSort loanSort;

  /// ISO date on which the Overview reminder notice was last dismissed.
  final String reminderDismissedOn;

  static const List<int> leadDayChoices = <int>[1, 3, 7, 14, 30];

  AppSettings copyWith({
    ThemeMode? themeMode,
    AppCurrency? currency,
    ListDensity? density,
    DateStyle? dateStyle,
    bool? onboardingDone,
    bool? remindersOn,
    int? leadDays,
    bool? remindOverdue,
    bool? confirmRepaymentRemoval,
    bool? reviewRepayment,
    bool? confirmDiscard,
    LoanSort? loanSort,
    String? reminderDismissedOn,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    currency: currency ?? this.currency,
    density: density ?? this.density,
    dateStyle: dateStyle ?? this.dateStyle,
    onboardingDone: onboardingDone ?? this.onboardingDone,
    remindersOn: remindersOn ?? this.remindersOn,
    leadDays: leadDays ?? this.leadDays,
    remindOverdue: remindOverdue ?? this.remindOverdue,
    confirmRepaymentRemoval:
        confirmRepaymentRemoval ?? this.confirmRepaymentRemoval,
    reviewRepayment: reviewRepayment ?? this.reviewRepayment,
    confirmDiscard: confirmDiscard ?? this.confirmDiscard,
    loanSort: loanSort ?? this.loanSort,
    reminderDismissedOn: reminderDismissedOn ?? this.reminderDismissedOn,
  );

  static AppSettings read(SharedPreferences p) {
    const d = AppSettings();
    final lead = p.getInt('reminders.leadDays') ?? d.leadDays;
    return AppSettings(
      themeMode: enumByName(
        ThemeMode.values,
        p.getString('appearance.theme'),
        d.themeMode,
      ),
      currency: enumByName(
        AppCurrency.values,
        p.getString('currency'),
        d.currency,
      ),
      density: enumByName(
        ListDensity.values,
        p.getString('list.density'),
        d.density,
      ),
      dateStyle: enumByName(
        DateStyle.values,
        p.getString('date.style'),
        d.dateStyle,
      ),
      onboardingDone: p.getBool('onboarding.done') ?? d.onboardingDone,
      remindersOn: p.getBool('reminders.on') ?? d.remindersOn,
      leadDays: leadDayChoices.contains(lead) ? lead : d.leadDays,
      remindOverdue: p.getBool('reminders.overdue') ?? d.remindOverdue,
      confirmRepaymentRemoval:
          p.getBool('confirm.repaymentRemoval') ?? d.confirmRepaymentRemoval,
      reviewRepayment:
          p.getBool('confirm.reviewRepayment') ?? d.reviewRepayment,
      confirmDiscard: p.getBool('confirm.discard') ?? d.confirmDiscard,
      loanSort: enumByName(
        LoanSort.values,
        p.getString('loans.sort'),
        d.loanSort,
      ),
      reminderDismissedOn: p.getString('reminders.dismissedOn') ?? '',
    );
  }

  Future<void> write(SharedPreferences p) async {
    await Future.wait(<Future<bool>>[
      p.setString('appearance.theme', themeMode.name),
      p.setString('currency', currency.name),
      p.setString('list.density', density.name),
      p.setString('date.style', dateStyle.name),
      p.setBool('onboarding.done', onboardingDone),
      p.setBool('reminders.on', remindersOn),
      p.setInt('reminders.leadDays', leadDays),
      p.setBool('reminders.overdue', remindOverdue),
      p.setBool('confirm.repaymentRemoval', confirmRepaymentRemoval),
      p.setBool('confirm.reviewRepayment', reviewRepayment),
      p.setBool('confirm.discard', confirmDiscard),
      p.setString('loans.sort', loanSort.name),
      p.setString('reminders.dismissedOn', reminderDismissedOn),
    ]);
  }
}

// =============================================================================
// 06  STORAGE AND FILES
// =============================================================================

/// Where the ledger lives. Every write goes through [apply] so that a loan,
/// its repayments and its activity entries change together or not at all.
abstract class LedgerStore {
  bool get isPersistent;
  Future<void> open();
  Future<LedgerData> load();
  Future<void> apply(LedgerChange change);
  Future<void> replaceAll(LedgerData data);
  Future<void> close();
}

class SqliteLedgerStore implements LedgerStore {
  SqliteLedgerStore({this.path});

  /// Overrides the database location; used by tests.
  final String? path;
  Database? _db;

  static const int _schemaVersion = 1;
  static const List<String> _schema = <String>[
    '''CREATE TABLE loans(
         id TEXT PRIMARY KEY, borrower TEXT NOT NULL, purpose TEXT NOT NULL,
         principal INTEGER NOT NULL, rate_bps INTEGER NOT NULL,
         issued_on TEXT NOT NULL, due_on TEXT NOT NULL,
         description TEXT NOT NULL, notes TEXT NOT NULL, stage TEXT NOT NULL,
         waived INTEGER NOT NULL, closed_at TEXT, created_at TEXT NOT NULL,
         updated_at TEXT NOT NULL, sample INTEGER NOT NULL)''',
    '''CREATE TABLE repayments(
         id TEXT PRIMARY KEY, loan_id TEXT NOT NULL, amount INTEGER NOT NULL,
         paid_on TEXT NOT NULL, method TEXT NOT NULL, reference TEXT NOT NULL,
         notes TEXT NOT NULL, created_at TEXT NOT NULL)''',
    'CREATE INDEX repayments_by_loan ON repayments(loan_id)',
    '''CREATE TABLE events(
         id TEXT PRIMARY KEY, type TEXT NOT NULL, loan_id TEXT NOT NULL,
         borrower TEXT NOT NULL, amount INTEGER, previous_amount INTEGER,
         note TEXT NOT NULL, at TEXT NOT NULL, repayment_id TEXT,
         voided INTEGER NOT NULL, sample INTEGER NOT NULL)''',
    'CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT NOT NULL)',
  ];

  @override
  bool get isPersistent => true;

  Database get _database {
    final db = _db;
    if (db == null) throw StateError('The ledger database is not open.');
    return db;
  }

  @override
  Future<void> open() async {
    final location =
        path ?? '${await getDatabasesPath()}/${AppInfo.databaseFile}';
    _db = await openDatabase(
      location,
      version: _schemaVersion,
      onCreate: (Database db, int version) async {
        for (final statement in _schema) {
          await db.execute(statement);
        }
      },
    );
  }

  @override
  Future<LedgerData> load() async {
    final db = _database;
    List<T> rows<T>(
      List<Map<String, Object?>> raw,
      T? Function(Map<String, Object?>) parse,
    ) {
      final out = <T>[];
      for (final row in raw) {
        try {
          final value = parse(row);
          if (value != null) out.add(value);
        } catch (_) {
          // A damaged row is skipped rather than taking the ledger down.
        }
      }
      return out;
    }

    final meta = <String, String>{};
    for (final row in await db.query('meta')) {
      final key = row['k'];
      final value = row['v'];
      if (key is String && value is String) meta[key] = value;
    }
    return LedgerData(
      loans: rows(await db.query('loans'), Loan.fromMap),
      repayments: rows(await db.query('repayments'), Repayment.fromMap),
      events: rows(await db.query('events'), ActivityEvent.fromMap),
      meta: meta,
    );
  }

  /// Update-then-insert. `INSERT OR REPLACE` is avoided on purpose: it deletes
  /// the old row first, which is not how a financial record should be edited.
  static Future<void> _upsert(
    Transaction txn,
    String table,
    Map<String, Object?> row,
  ) async {
    final changed = await txn.update(
      table,
      row,
      where: 'id = ?',
      whereArgs: <Object?>[row['id']],
    );
    if (changed == 0) await txn.insert(table, row);
  }

  @override
  Future<void> apply(LedgerChange c) async {
    await _database.transaction((Transaction txn) async {
      for (final id in c.removeRepayments) {
        await txn.delete(
          'repayments',
          where: 'id = ?',
          whereArgs: <Object?>[id],
        );
      }
      for (final id in c.removeEvents) {
        await txn.delete('events', where: 'id = ?', whereArgs: <Object?>[id]);
      }
      for (final id in c.removeLoans) {
        await txn.delete(
          'repayments',
          where: 'loan_id = ?',
          whereArgs: <Object?>[id],
        );
        await txn.delete('loans', where: 'id = ?', whereArgs: <Object?>[id]);
      }
      for (final loan in c.putLoans) {
        await _upsert(txn, 'loans', loan.toMap());
      }
      for (final repayment in c.putRepayments) {
        await _upsert(txn, 'repayments', repayment.toMap());
      }
      for (final event in c.putEvents) {
        await _upsert(txn, 'events', event.toMap());
      }
      for (final entry in c.meta.entries) {
        final row = <String, Object?>{'k': entry.key, 'v': entry.value};
        final changed = await txn.update(
          'meta',
          row,
          where: 'k = ?',
          whereArgs: <Object?>[entry.key],
        );
        if (changed == 0) await txn.insert('meta', row);
      }
    });
  }

  @override
  Future<void> replaceAll(LedgerData data) async {
    await _database.transaction((Transaction txn) async {
      final batch = txn.batch();
      for (final table in <String>['repayments', 'events', 'loans', 'meta']) {
        batch.delete(table);
      }
      for (final loan in data.loans) {
        batch.insert('loans', loan.toMap());
      }
      for (final repayment in data.repayments) {
        batch.insert('repayments', repayment.toMap());
      }
      for (final event in data.events) {
        batch.insert('events', event.toMap());
      }
      for (final entry in data.meta.entries) {
        batch.insert('meta', <String, Object?>{
          'k': entry.key,
          'v': entry.value,
        });
      }
      await batch.commit(noResult: true);
    });
  }

  @override
  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}

/// Used when SQLite cannot be opened, so the app stays usable for the session.
class MemoryLedgerStore implements LedgerStore {
  MemoryLedgerStore([this._data = const LedgerData()]);

  LedgerData _data;

  @override
  bool get isPersistent => false;

  @override
  Future<void> open() async {}

  @override
  Future<LedgerData> load() async => _data;

  @override
  Future<void> apply(LedgerChange change) async =>
      _data = _data.applying(change);

  @override
  Future<void> replaceAll(LedgerData data) async => _data = data;

  @override
  Future<void> close() async {}
}

@immutable
class StoredFile {
  const StoredFile({
    required this.path,
    required this.name,
    required this.modified,
    required this.bytes,
  });

  final String path;
  final String name;
  final DateTime modified;
  final int bytes;
}

/// Writes exports and backups into the app's documents folder and hands them
/// to the system share sheet.
class FileService {
  const FileService({this.root});

  /// Overrides the base folder; used by tests.
  final Directory? root;

  static const String exportsFolder = 'exports';
  static const String backupsFolder = 'backups';

  Future<Directory> _folder(String name) async {
    final base = root ?? await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}$name');
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  Future<StoredFile> write(String folder, String name, String contents) async {
    final dir = await _folder(folder);
    final file = File('${dir.path}${Platform.pathSeparator}$name');
    await file.writeAsString(contents, flush: true);
    return StoredFile(
      path: file.path,
      name: name,
      modified: await file.lastModified(),
      bytes: await file.length(),
    );
  }

  /// Newest first.
  Future<List<StoredFile>> list(
    String folder, {
    required String extension,
  }) async {
    final dir = await _folder(folder);
    final out = <StoredFile>[];
    await for (final entity in dir.list()) {
      if (entity is! File || !entity.path.toLowerCase().endsWith(extension)) {
        continue;
      }
      final stat = await entity.stat();
      out.add(
        StoredFile(
          path: entity.path,
          name: entity.uri.pathSegments.isEmpty
              ? entity.path
              : entity.uri.pathSegments.last,
          modified: stat.modified,
          bytes: stat.size,
        ),
      );
    }
    out.sort((a, b) => b.modified.compareTo(a.modified));
    return out;
  }

  Future<String> read(String path) => File(path).readAsString();

  Future<void> delete(String path) async {
    final file = File(path);
    if (file.existsSync()) await file.delete();
  }

  /// Returns false when the share sheet is not available on this device.
  Future<bool> share(
    List<StoredFile> items, {
    required String subject,
    required String mimeType,
    Rect? origin,
  }) async {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[
          for (final f in items)
            XFile(f.path, mimeType: mimeType, name: f.name),
        ],
        subject: subject,
        sharePositionOrigin: origin,
      ),
    );
    return result.status != ShareResultStatus.unavailable;
  }
}

@immutable
class CsvExport {
  const CsvExport({
    required this.loansCsv,
    required this.repaymentsCsv,
    required this.loanRows,
    required this.repaymentRows,
  });

  final String loansCsv;
  final String repaymentsCsv;
  final int loanRows;
  final int repaymentRows;

  String get combined => '$loansCsv\r\n$repaymentsCsv';
}

abstract final class CsvCodec {
  static const String _eol = '\r\n';

  /// Free text is quoted when needed and defused so a spreadsheet will not
  /// run it as a formula.
  static String text(String value) {
    var s = value;
    if (s.isNotEmpty && '=+-@\t\r'.contains(s[0])) s = "'$s";
    return RegExp('[",\r\n]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
  }

  static CsvExport build(List<LoanSnapshot> loans, AppCurrency currency) {
    final ordered = <LoanSnapshot>[...loans]
      ..sort((a, b) => a.id.compareTo(b.id));
    final l = StringBuffer()
      ..write(
        'loan_id,borrower,purpose,status,currency,principal,interest_rate_percent,'
        'interest,total_repayable,repaid,written_off,outstanding,issue_date,due_date,'
        'repayments,description,notes,created_at,updated_at',
      )
      ..write(_eol);
    final r = StringBuffer()
      ..write(
        'repayment_id,loan_id,borrower,payment_date,amount,currency,method,'
        'reference,notes,recorded_at',
      )
      ..write(_eol);
    var repaymentRows = 0;
    for (final s in ordered) {
      final loan = s.loan;
      l
        ..writeAll(<String>[
          text(loan.id),
          text(loan.borrower),
          text(loan.purpose),
          s.status.label,
          currency.code,
          Money.plain(loan.principal),
          Money.ratePlain(loan.rateBps),
          Money.plain(s.interest),
          Money.plain(s.total),
          Money.plain(s.repaid),
          Money.plain(s.status == LoanStatus.settled ? s.waived : 0),
          Money.plain(s.status == LoanStatus.pending ? 0 : s.outstanding),
          Dates.iso(loan.issuedOn),
          Dates.iso(loan.dueOn),
          '${s.repayments.length}',
          text(loan.description),
          text(loan.notes),
          loan.createdAt.toIso8601String(),
          loan.updatedAt.toIso8601String(),
        ], ',')
        ..write(_eol);
      for (final p in s.repayments.reversed) {
        repaymentRows++;
        r
          ..writeAll(<String>[
            text(p.id),
            text(loan.id),
            text(loan.borrower),
            Dates.iso(p.paidOn),
            Money.plain(p.amount),
            currency.code,
            p.method.label,
            text(p.reference),
            text(p.notes),
            p.createdAt.toIso8601String(),
          ], ',')
          ..write(_eol);
      }
    }
    return CsvExport(
      loansCsv: l.toString(),
      repaymentsCsv: r.toString(),
      loanRows: ordered.length,
      repaymentRows: repaymentRows,
    );
  }
}

@immutable
class BackupBundle {
  const BackupBundle({
    required this.data,
    required this.exportedAt,
    required this.currency,
  });

  final LedgerData data;
  final DateTime? exportedAt;
  final AppCurrency? currency;
}

abstract final class BackupCodec {
  static String encode(LedgerData data, AppSettings settings, DateTime now) =>
      const JsonEncoder.withIndent('  ').convert(<String, Object?>{
        'format': AppInfo.backupFormat,
        'schema': AppInfo.backupSchema,
        'app_version': AppInfo.version,
        'exported_at': now.toIso8601String(),
        'currency': settings.currency.code,
        'loans': <Object?>[for (final l in data.loans) l.toMap()],
        'repayments': <Object?>[for (final r in data.repayments) r.toMap()],
        'events': <Object?>[for (final e in data.events) e.toMap()],
        'meta': data.meta,
      });

  static Map<String, Object?>? _row(Object? value) => value is Map
      ? value.map((Object? k, Object? v) => MapEntry<String, Object?>('$k', v))
      : null;

  /// Throws a [FormatException] whose message can be shown as-is.
  static BackupBundle decode(String raw) {
    Object? root;
    try {
      root = jsonDecode(raw.trim().replaceFirst('\uFEFF', ''));
    } catch (_) {
      throw const FormatException(
        'This is not a Tenor backup. The text could not be read.',
      );
    }
    final doc = _row(root);
    if (doc == null || doc['format'] != AppInfo.backupFormat) {
      throw const FormatException('This file was not created by Tenor.');
    }
    if (_int(doc['schema']) > AppInfo.backupSchema) {
      throw const FormatException(
        'This backup was made by a newer version of Tenor and cannot be read here.',
      );
    }
    final rawLoans = doc['loans'];
    final rawRepayments = doc['repayments'];
    if (rawLoans is! List || rawRepayments is! List) {
      throw const FormatException(
        'The backup is incomplete: its records are missing.',
      );
    }

    final loans = <String, Loan>{};
    for (var i = 0; i < rawLoans.length; i++) {
      final row = _row(rawLoans[i]);
      final loan = row == null ? null : Loan.fromMap(row);
      if (loan == null) {
        throw FormatException(
          'Loan ${i + 1} in the backup is damaged. Nothing was restored.',
        );
      }
      if (loans.containsKey(loan.id)) {
        throw FormatException(
          'The backup lists loan ${loan.id} twice. Nothing was restored.',
        );
      }
      loans[loan.id] = loan;
    }

    final repayments = <String, Repayment>{};
    final paid = <String, int>{};
    for (var i = 0; i < rawRepayments.length; i++) {
      final row = _row(rawRepayments[i]);
      final repayment = row == null ? null : Repayment.fromMap(row);
      if (repayment == null || repayments.containsKey(repayment.id)) {
        throw FormatException(
          'Repayment ${i + 1} in the backup is damaged. Nothing was restored.',
        );
      }
      final loan = loans[repayment.loanId];
      if (loan == null) {
        throw FormatException(
          'Repayment ${repayment.id} refers to a loan that is not in the backup.',
        );
      }
      final sum = (paid[loan.id] ?? 0) + repayment.amount;
      if (sum > loan.total || loan.stage == LoanStage.pending) {
        throw FormatException(
          'Repayments for ${loan.id} do not add up. Nothing was restored.',
        );
      }
      paid[loan.id] = sum;
      repayments[repayment.id] = repayment;
    }

    final events = <String, ActivityEvent>{};
    final rawEvents = doc['events'];
    if (rawEvents is List) {
      for (final item in rawEvents) {
        final row = _row(item);
        final event = row == null ? null : ActivityEvent.fromMap(row);
        if (event != null) events[event.id] = event;
      }
    }

    final meta = <String, String>{};
    final rawMeta = doc['meta'];
    if (rawMeta is Map) {
      rawMeta.forEach((Object? k, Object? v) {
        if (k is String && v is String) meta[k] = v;
      });
    }

    AppCurrency? currency;
    for (final c in AppCurrency.values) {
      if (c.code == doc['currency']) currency = c;
    }
    return BackupBundle(
      data: LedgerData(
        loans: loans.values.toList(),
        repayments: repayments.values.toList(),
        events: events.values.toList(),
        meta: meta,
      ),
      exportedAt: Dates.parseStamp(doc['exported_at']),
      currency: currency,
    );
  }
}

// =============================================================================
// 07  APPLICATION STATE
// =============================================================================

class AppScope extends InheritedNotifier<AppController> {
  const AppScope({
    super.key,
    required AppController controller,
    required super.child,
  }) : super(notifier: controller);

  /// Subscribes the caller to every change in the controller.
  static AppController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope is missing above this widget.');
    return scope!.notifier!;
  }
}

@immutable
class ActivityTotals {
  const ActivityTotals({
    required this.received,
    required this.lent,
    required this.entries,
  });

  final int received;
  final int lent;
  final int entries;
}

/// A working copy of the ledger. Business operations edit it freely; [build]
/// then reports exactly what has to be written.
class _Tx {
  _Tx(LedgerData d, this.now)
    : loans = <String, Loan>{for (final l in d.loans) l.id: l},
      repayments = <String, Repayment>{for (final r in d.repayments) r.id: r},
      events = <String, ActivityEvent>{for (final e in d.events) e.id: e},
      meta = <String, String>{...d.meta};

  final DateTime now;
  final Map<String, Loan> loans;
  final Map<String, Repayment> repayments;
  final Map<String, ActivityEvent> events;
  final Map<String, String> meta;

  final Set<String> _putLoans = <String>{};
  final Set<String> _delLoans = <String>{};
  final Set<String> _putRepayments = <String>{};
  final Set<String> _delRepayments = <String>{};
  final Set<String> _putEvents = <String>{};
  final Set<String> _delEvents = <String>{};
  final Set<String> _metaKeys = <String>{};

  int _next(String key) {
    final value = (int.tryParse(meta[key] ?? '') ?? 0) + 1;
    meta[key] = '$value';
    _metaKeys.add(key);
    return value;
  }

  String newLoanId() {
    String id;
    do {
      id =
          '${AppInfo.loanPrefix}-${_next('seq.loan').toString().padLeft(4, '0')}';
    } while (loans.containsKey(id));
    return id;
  }

  String newRepaymentId() {
    String id;
    do {
      id = 'RP-${_next('seq.repayment').toString().padLeft(6, '0')}';
    } while (repayments.containsKey(id));
    return id;
  }

  String _newEventId() {
    String id;
    do {
      id = 'EV-${_next('seq.event').toString().padLeft(7, '0')}';
    } while (events.containsKey(id));
    return id;
  }

  void putLoan(Loan loan) {
    loans[loan.id] = loan;
    _putLoans.add(loan.id);
    _delLoans.remove(loan.id);
  }

  void putRepayment(Repayment repayment) {
    repayments[repayment.id] = repayment;
    _putRepayments.add(repayment.id);
    _delRepayments.remove(repayment.id);
  }

  void removeRepayment(String id) {
    repayments.remove(id);
    _putRepayments.remove(id);
    _delRepayments.add(id);
  }

  void removeLoan(String id) {
    loans.remove(id);
    _putLoans.remove(id);
    _delLoans.add(id);
    final owned = <String>[
      for (final r in repayments.values)
        if (r.loanId == id) r.id,
    ];
    owned.forEach(removeRepayment);
  }

  void putEvent(ActivityEvent event) {
    events[event.id] = event;
    _putEvents.add(event.id);
    _delEvents.remove(event.id);
  }

  void removeEvent(String id) {
    events.remove(id);
    _putEvents.remove(id);
    _delEvents.add(id);
  }

  ActivityEvent log(
    ActivityType type,
    Loan loan, {
    int? amount,
    int? previous,
    String note = '',
    DateTime? at,
    String? repaymentId,
  }) {
    final event = ActivityEvent(
      id: _newEventId(),
      type: type,
      loanId: loan.id,
      borrower: loan.borrower,
      amount: amount,
      previousAmount: previous,
      note: note,
      at: at ?? now,
      repaymentId: repaymentId,
      voided: false,
      sample: loan.sample,
    );
    putEvent(event);
    return event;
  }

  Iterable<Repayment> repaymentsOf(String loanId) =>
      repayments.values.where((Repayment r) => r.loanId == loanId);

  int repaidOf(String loanId) =>
      repaymentsOf(loanId)
          .fold<int>(0, (int sum, Repayment r) => sum + r.amount);

  Iterable<ActivityEvent> eventsOf(String loanId) =>
      events.values.where((ActivityEvent e) => e.loanId == loanId).toList();

  /// Brings a loan's closed state in line with its balance: a loan with
  /// nothing left to pay is settled, and one with a balance is open again.
  void reconcile(String loanId, {DateTime? at}) {
    var loan = loans[loanId];
    if (loan == null) return;
    final stamp = at ?? now;
    if (loan.stage == LoanStage.pending) {
      if (loan.closedAt != null || loan.waived != 0) {
        putLoan(loan.copyWith(waived: 0, clearClosedAt: true));
      }
      return;
    }
    final unpaid = loan.total - repaidOf(loanId);
    final waived = math.min(loan.waived, math.max(0, unpaid));
    final remaining = unpaid - waived;
    if (loan.closedAt != null && remaining > 0) {
      loan = loan.copyWith(waived: 0, clearClosedAt: true, updatedAt: now);
      putLoan(loan);
      log(ActivityType.loanReopened, loan, amount: unpaid, at: stamp);
    } else if (loan.closedAt == null && remaining <= 0) {
      loan = loan.copyWith(waived: waived, closedAt: stamp, updatedAt: now);
      putLoan(loan);
      log(
        ActivityType.loanSettled,
        loan,
        previous: waived > 0 ? waived : null,
        at: stamp,
      );
    } else if (waived != loan.waived) {
      putLoan(loan.copyWith(waived: waived));
    }
  }

  LedgerChange build() => LedgerChange(
    putLoans: <Loan>[for (final id in _putLoans) loans[id]!],
    removeLoans: _delLoans.toList(),
    putRepayments: <Repayment>[
      for (final id in _putRepayments) repayments[id]!,
    ],
    removeRepayments: _delRepayments.toList(),
    putEvents: <ActivityEvent>[for (final id in _putEvents) events[id]!],
    removeEvents: _delEvents.toList(),
    meta: <String, String>{for (final key in _metaKeys) key: meta[key]!},
  );
}

/// The single source of truth for the interface. Owns settings, the ledger,
/// every derived figure and every operation that changes them.
class AppController extends ChangeNotifier {
  AppController({
    LedgerStore? store,
    FileService? files,
    DateTime Function()? clock,
  }) : _store = store ?? SqliteLedgerStore(),
       files = files ?? const FileService(),
       _clock = clock ?? DateTime.now;

  LedgerStore _store;
  final FileService files;
  final DateTime Function() _clock;

  SharedPreferences? _prefs;
  final Completer<void> _ready = Completer<void>();
  Future<void> _queue = Future<void>.value();
  bool _disposed = false;

  AppSettings _settings = const AppSettings();
  LedgerData _data = const LedgerData();
  List<LoanSnapshot> _loans = const <LoanSnapshot>[];
  Map<String, LoanSnapshot> _byId = const <String, LoanSnapshot>{};
  Map<String, Repayment> _repaymentsById = const <String, Repayment>{};
  List<ActivityEvent> _events = const <ActivityEvent>[];
  Portfolio _portfolio = const Portfolio();
  late DateTime _today = Dates.dateOnly(_clock());

  int _tab = 0;
  LoanFilter _loanFilter = LoanFilter.all;

  /// Set when SQLite could not be opened and records are held in memory only.
  String? storageNotice;

  /// Set when preferences could not be read or written.
  String? preferencesNotice;

  // ---- Read access ---------------------------------------------------------

  Future<void> get whenReady => _ready.future;
  bool get isReady => _ready.isCompleted;
  AppSettings get settings => _settings;
  AppCurrency get currency => _settings.currency;
  Portfolio get portfolio => _portfolio;
  DateTime get today => _today;
  DateTime get now => _clock();
  bool get storageIsPersistent => _store.isPersistent;
  int get tab => _tab;
  LoanFilter get loanFilter => _loanFilter;

  /// Newest first by issue date.
  List<LoanSnapshot> get loans => _loans;
  bool get hasLoans => _loans.isNotEmpty;
  bool get hasSampleData => _data.loans.any((Loan l) => l.sample);
  int get repaymentCount => _data.repayments.length;
  int get eventCount => _data.events.length;

  LoanSnapshot? loan(String id) => _byId[id];
  Repayment? repayment(String? id) => id == null ? null : _repaymentsById[id];

  String money(int minor, {bool symbol = true}) =>
      Money.format(minor, currency, symbol: symbol);
  String date(DateTime d) => Dates.format(d, _settings.dateStyle);

  // ---- Start-up ------------------------------------------------------------

  Future<void>? _starting;

  /// Loads preferences, then the ledger. Safe to call more than once.
  Future<void> init() => _starting ??= _start();

  Future<void> _start() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      _settings = AppSettings.read(prefs);
    } catch (error) {
      preferencesNotice =
          'Preferences could not be read, so defaults are in use.';
    }
    _notify();
    try {
      await _store.open();
      _data = _sanitize(await _store.load());
    } catch (error) {
      debugPrint('Tenor: falling back to in-memory storage ($error)');
      _store = MemoryLedgerStore();
      _data = const LedgerData();
      storageNotice =
          'Device storage could not be opened. Anything you record now '
          'is kept only until the app closes.';
    }
    _recompute();
    if (!_ready.isCompleted) _ready.complete();
    _notify();
  }

  /// Drops repayments whose loan no longer exists.
  static LedgerData _sanitize(LedgerData d) {
    final ids = <String>{for (final l in d.loans) l.id};
    if (d.repayments.every((Repayment r) => ids.contains(r.loanId))) return d;
    return LedgerData(
      loans: d.loans,
      repayments: d.repayments
          .where((Repayment r) => ids.contains(r.loanId))
          .toList(),
      events: d.events,
      meta: d.meta,
    );
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_store.close().catchError((Object _) {}));
    super.dispose();
  }

  /// Call when the app returns to the foreground: statuses depend on the date.
  void refreshClock() {
    if (Dates.dateOnly(_clock()) == _today) return;
    _recompute();
    _notify();
  }

  void _recompute() {
    _today = Dates.dateOnly(_clock());
    final byLoan = <String, List<Repayment>>{};
    for (final r in _data.repayments) {
      (byLoan[r.loanId] ??= <Repayment>[]).add(r);
    }
    var lent = 0, interest = 0, received = 0, outstanding = 0, writtenOff = 0;
    var active = 0, overdue = 0, settled = 0, pending = 0;
    final list = <LoanSnapshot>[];
    for (final loan in _data.loans) {
      final repayments = (byLoan[loan.id] ?? <Repayment>[])
        ..sort((Repayment a, Repayment b) {
          final byDay = b.paidOn.compareTo(a.paidOn);
          return byDay != 0 ? byDay : b.id.compareTo(a.id);
        });
      final repaid = repayments.fold<int>(
        0,
        (int sum, Repayment r) => sum + r.amount,
      );
      final remaining = math.max(0, loan.total - repaid - loan.waived);
      final days = Dates.daysBetween(_today, loan.dueOn);
      final status = loan.stage == LoanStage.pending
          ? LoanStatus.pending
          : remaining == 0
          ? LoanStatus.settled
          : days < 0
          ? LoanStatus.overdue
          : LoanStatus.active;
      list.add(
        LoanSnapshot(
          loan: loan,
          repayments: List<Repayment>.unmodifiable(repayments),
          repaid: repaid,
          status: status,
          daysToDue: days,
        ),
      );
      switch (status) {
        case LoanStatus.pending:
          pending++;
          continue;
        case LoanStatus.active:
          active++;
        case LoanStatus.overdue:
          overdue++;
        case LoanStatus.settled:
          settled++;
          writtenOff += loan.waived;
      }
      lent += loan.principal;
      interest += loan.interest;
      received += repaid;
      outstanding += remaining;
    }
    list.sort(_compare(LoanSort.newest));
    _loans = List<LoanSnapshot>.unmodifiable(list);
    _byId = <String, LoanSnapshot>{for (final s in list) s.id: s};
    _repaymentsById = <String, Repayment>{
      for (final r in _data.repayments) r.id: r,
    };
    _events = <ActivityEvent>[..._data.events]
      ..sort((ActivityEvent a, ActivityEvent b) {
        final byTime = b.at.compareTo(a.at);
        return byTime != 0 ? byTime : b.id.compareTo(a.id);
      });
    _portfolio = Portfolio(
      lent: lent,
      interest: interest,
      received: received,
      outstanding: outstanding,
      writtenOff: writtenOff,
      active: active,
      overdue: overdue,
      settled: settled,
      pending: pending,
    );
  }

  // ---- Queries -------------------------------------------------------------

  static Comparator<LoanSnapshot> _compare(LoanSort sort) {
    int tie(LoanSnapshot a, LoanSnapshot b) =>
        b.loan.createdAt.compareTo(a.loan.createdAt) != 0
        ? b.loan.createdAt.compareTo(a.loan.createdAt)
        : b.id.compareTo(a.id);
    int then(int primary, LoanSnapshot a, LoanSnapshot b) =>
        primary != 0 ? primary : tie(a, b);
    return switch (sort) {
      LoanSort.newest => (a, b) => then(
        b.loan.issuedOn.compareTo(a.loan.issuedOn),
        a,
        b,
      ),
      LoanSort.oldest => (a, b) => then(
        a.loan.issuedOn.compareTo(b.loan.issuedOn),
        b,
        a,
      ),
      LoanSort.highestAmount => (a, b) => then(
        b.loan.principal.compareTo(a.loan.principal),
        a,
        b,
      ),
      LoanSort.lowestAmount => (a, b) => then(
        a.loan.principal.compareTo(b.loan.principal),
        a,
        b,
      ),
      LoanSort.highestOutstanding => (a, b) {
        final ao = a.status == LoanStatus.pending ? 0 : a.outstanding;
        final bo = b.status == LoanStatus.pending ? 0 : b.outstanding;
        return then(bo.compareTo(ao), a, b);
      },
      LoanSort.nearestDue => (a, b) {
        final aSettled = a.status == LoanStatus.settled;
        final bSettled = b.status == LoanStatus.settled;
        if (aSettled != bSettled) return aSettled ? 1 : -1;
        final byDue = a.loan.dueOn.compareTo(b.loan.dueOn);
        return then(aSettled ? -byDue : byDue, a, b);
      },
    };
  }

  static bool _loanMatches(LoanSnapshot s, String needle) =>
      needle.isEmpty ||
      s.loan.borrower.toLowerCase().contains(needle) ||
      s.id.toLowerCase().contains(needle) ||
      s.loan.purpose.toLowerCase().contains(needle);

  List<LoanSnapshot> queryLoans({
    String query = '',
    LoanFilter filter = LoanFilter.all,
    LoanSort? sort,
  }) {
    final needle = query.trim().toLowerCase();
    return _loans
        .where(
          (LoanSnapshot s) =>
              filter.matches(s.status) && _loanMatches(s, needle),
        )
        .toList()
      ..sort(_compare(sort ?? _settings.loanSort));
  }

  Map<LoanFilter, int> loanCounts(String query) {
    final needle = query.trim().toLowerCase();
    final matched = _loans
        .where((LoanSnapshot s) => _loanMatches(s, needle))
        .toList();
    return <LoanFilter, int>{
      for (final f in LoanFilter.values)
        f: matched.where((LoanSnapshot s) => f.matches(s.status)).length,
    };
  }

  /// Most recently created or changed loans.
  List<LoanSnapshot> recentLoans([int limit = 4]) {
    final sorted = <LoanSnapshot>[..._loans]
      ..sort(
        (LoanSnapshot a, LoanSnapshot b) =>
            b.loan.updatedAt.compareTo(a.loan.updatedAt),
      );
    return sorted.take(limit).toList();
  }

  /// Open loans, most pressing first.
  List<LoanSnapshot> get deadlines =>
      _loans.where((LoanSnapshot s) => s.isOpen).toList()
        ..sort((LoanSnapshot a, LoanSnapshot b) {
          final byDue = a.daysToDue.compareTo(b.daysToDue);
          return byDue != 0 ? byDue : b.outstanding.compareTo(a.outstanding);
        });

  /// Loans the in-app reminders currently point at, per the user's settings.
  List<LoanSnapshot> get reminders {
    if (!_settings.remindersOn) return const <LoanSnapshot>[];
    return deadlines.where((LoanSnapshot s) {
      final urgency = s.urgency(_settings.leadDays);
      return urgency == Urgency.today ||
          urgency == Urgency.soon ||
          (urgency == Urgency.overdue && _settings.remindOverdue);
    }).toList();
  }

  bool get reminderNoticeVisible =>
      reminders.isNotEmpty &&
      _settings.reminderDismissedOn != Dates.iso(_today);

  List<ActivityEvent> queryEvents({
    String query = '',
    ActivityFilter filter = ActivityFilter.all,
  }) {
    final needle = query.trim().toLowerCase();
    return _events.where((ActivityEvent e) {
      if (!filter.matches(e.type)) return false;
      if (needle.isEmpty) return true;
      final payment = repayment(e.repaymentId);
      return e.borrower.toLowerCase().contains(needle) ||
          e.loanId.toLowerCase().contains(needle) ||
          e.type.label.toLowerCase().contains(needle) ||
          e.note.toLowerCase().contains(needle) ||
          (payment != null && payment.reference.toLowerCase().contains(needle));
    }).toList();
  }

  /// Sums that agree with the live ledger: void entries and loans that are
  /// still pending do not count.
  ActivityTotals totalsFor(List<ActivityEvent> entries) {
    var received = 0, lent = 0;
    for (final e in entries) {
      if (e.voided) continue;
      if (e.type == ActivityType.repayment) {
        received += e.amount ?? 0;
      } else if (e.type == ActivityType.loanCreated) {
        final current = _byId[e.loanId];
        if (current != null && current.status != LoanStatus.pending) {
          lent += e.amount ?? 0;
        }
      }
    }
    return ActivityTotals(
      received: received,
      lent: lent,
      entries: entries.length,
    );
  }

  // ---- Interface state -----------------------------------------------------

  void goToTab(int index) {
    if (index == _tab) return;
    _tab = index;
    _notify();
  }

  void setLoanFilter(LoanFilter filter) {
    if (filter == _loanFilter) return;
    _loanFilter = filter;
    _notify();
  }

  void showLoans(LoanFilter filter) {
    _loanFilter = filter;
    _tab = 1;
    _notify();
  }

  // ---- Settings ------------------------------------------------------------

  Future<void> updateSettings(AppSettings next) async {
    _settings = next;
    _notify();
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      await next.write(prefs);
    } catch (error) {
      preferencesNotice = 'Preferences could not be saved on this device.';
      _notify();
    }
  }

  Future<void> completeOnboarding() =>
      updateSettings(_settings.copyWith(onboardingDone: true));

  Future<void> dismissReminderNotice() => updateSettings(
    _settings.copyWith(reminderDismissedOn: Dates.iso(_today)),
  );

  // ---- Ledger operations ---------------------------------------------------

  /// Runs operations one at a time so two taps can never interleave writes.
  Future<T> _serial<T>(Future<T> Function() operation) {
    final previous = _queue;
    final done = Completer<void>();
    _queue = done.future;
    return previous.then((_) => operation()).whenComplete(done.complete);
  }

  Future<T> _mutate<T>(T Function(_Tx tx) body) => _serial(() async {
    final tx = _Tx(_data, _clock());
    final result = body(tx);
    final change = tx.build();
    if (!change.isEmpty) await _commit(change);
    return result;
  });

  Future<void> _commit(LedgerChange change) async {
    try {
      await _store.apply(change);
    } catch (error) {
      debugPrint('Tenor: write failed ($error)');
      throw const LedgerException(
        'Could not save to device storage. Nothing was changed — please try again.',
      );
    }
    _data = _data.applying(change);
    _recompute();
    _notify();
  }

  Future<void> _replaceAll(LedgerData data) => _serial(() async {
    try {
      await _store.replaceAll(data);
    } catch (error) {
      debugPrint('Tenor: replace failed ($error)');
      throw const LedgerException(
        'Could not write to device storage. Nothing was changed.',
      );
    }
    _data = data;
    _recompute();
    _notify();
  });

  static LoanDraft _checked(LoanDraft d) {
    final borrower = d.borrower.trim();
    if (borrower.isEmpty) {
      throw const LedgerException("Enter the borrower's name.");
    }
    if (d.principal <= 0) {
      throw const LedgerException('The loan amount must be greater than zero.');
    }
    if (d.principal > AppInfo.maxAmountMinor) {
      throw const LedgerException(
        'That amount is larger than Tenor can record.',
      );
    }
    if (d.rateBps < 0 || d.rateBps > AppInfo.maxRateBps) {
      throw const LedgerException(
        'The interest rate must be between 0% and 100%.',
      );
    }
    final issued = Dates.dateOnly(d.issuedOn);
    final due = Dates.dateOnly(d.dueOn);
    if (due.isBefore(issued)) {
      throw const LedgerException(
        'The due date cannot be before the issue date.',
      );
    }
    return LoanDraft(
      borrower: borrower,
      purpose: d.purpose.trim(),
      principal: d.principal,
      rateBps: d.rateBps,
      issuedOn: issued,
      dueOn: due,
      stage: d.stage,
      description: d.description.trim(),
      notes: d.notes.trim(),
    );
  }

  DateTime _effective(DateTime day, DateTime clock) =>
      day.isAfter(Dates.dateOnly(clock)) ? clock : Dates.onDay(day, clock);

  Future<Loan> addLoan(LoanDraft draft) {
    final d = _checked(draft);
    return _mutate((_Tx tx) {
      final loan = Loan(
        id: tx.newLoanId(),
        borrower: d.borrower,
        purpose: d.purpose,
        principal: d.principal,
        rateBps: d.rateBps,
        issuedOn: d.issuedOn,
        dueOn: d.dueOn,
        description: d.description,
        notes: d.notes,
        stage: d.stage,
        waived: 0,
        closedAt: null,
        createdAt: tx.now,
        updatedAt: tx.now,
        sample: false,
      );
      tx.putLoan(loan);
      tx.log(
        ActivityType.loanCreated,
        loan,
        amount: loan.principal,
        at: _effective(loan.issuedOn, tx.now),
        note: loan.stage == LoanStage.pending ? 'Recorded as pending' : '',
      );
      return loan;
    });
  }

  /// Changes the terms of a loan. Repayments are never touched; the edit is
  /// refused if it would contradict them.
  Future<void> updateLoan(String id, LoanDraft draft) {
    final d = _checked(draft);
    return _mutate((_Tx tx) {
      final old = tx.loans[id];
      if (old == null) {
        throw const LedgerException('This loan no longer exists.');
      }
      final history = tx.repaymentsOf(id).toList();
      final repaid = tx.repaidOf(id);
      final total = d.principal + Money.interest(d.principal, d.rateBps);
      if (total < repaid) {
        throw LedgerException(
          'The total repayable cannot be less than the '
          '${money(repaid)} already repaid.',
        );
      }
      if (history.isNotEmpty) {
        if (d.stage == LoanStage.pending) {
          throw const LedgerException(
            'A loan with repayments cannot be set back to pending.',
          );
        }
        final first = history
            .map((Repayment r) => r.paidOn)
            .reduce((DateTime a, DateTime b) => a.isBefore(b) ? a : b);
        if (d.issuedOn.isAfter(first)) {
          throw LedgerException(
            'The issue date cannot be after the first repayment on ${date(first)}.',
          );
        }
      }

      final changes = <String>[
        if (old.borrower != d.borrower) 'borrower',
        if (old.purpose != d.purpose) 'purpose',
        if (old.principal != d.principal) 'amount',
        if (old.rateBps != d.rateBps) 'interest rate',
        if (old.issuedOn != d.issuedOn) 'issue date',
        if (old.dueOn != d.dueOn) 'due date',
        if (old.stage != d.stage) 'status',
        if (old.description != d.description) 'description',
        if (old.notes != d.notes) 'notes',
      ];
      if (changes.isEmpty) return;

      final loan = old.copyWith(
        borrower: d.borrower,
        purpose: d.purpose,
        principal: d.principal,
        rateBps: d.rateBps,
        issuedOn: d.issuedOn,
        dueOn: d.dueOn,
        description: d.description,
        notes: d.notes,
        stage: d.stage,
        updatedAt: tx.now,
      );
      tx.putLoan(loan);
      for (final e in tx.eventsOf(id)) {
        final isOrigin = e.type == ActivityType.loanCreated;
        final moved = isOrigin && old.issuedOn != d.issuedOn;
        if (e.borrower == d.borrower &&
            !(isOrigin && old.principal != d.principal) &&
            !moved) {
          continue;
        }
        tx.putEvent(
          e.copyWith(
            borrower: d.borrower,
            amount: isOrigin ? d.principal : null,
            at: moved ? _effective(d.issuedOn, e.at) : null,
          ),
        );
      }
      final label = changes.join(', ');
      tx.log(
        ActivityType.loanUpdated,
        loan,
        amount: old.principal != d.principal ? d.principal : null,
        previous: old.principal != d.principal ? old.principal : null,
        note: 'Changed $label',
      );
      tx.reconcile(id);
    });
  }

  /// Removes a loan with its repayments. Its activity entries are kept, marked
  /// void, so the history still explains what happened.
  Future<void> deleteLoan(String id) => _mutate((_Tx tx) {
    final loan = tx.loans[id];
    if (loan == null) {
      throw const LedgerException('This loan was already deleted.');
    }
    final count = tx.repaymentsOf(id).length;
    final repaid = tx.repaidOf(id);
    for (final e in tx.eventsOf(id)) {
      if (!e.voided) tx.putEvent(e.copyWith(voided: true));
    }
    tx.removeLoan(id);
    tx.log(
      ActivityType.loanDeleted,
      loan,
      amount: loan.principal,
      previous: count > 0 ? repaid : null,
      note: count == 0
          ? 'No repayments were recorded'
          : '${plural(count, 'repayment')} removed with it',
    );
  });

  /// Pending → active: the money has been handed over.
  Future<void> activateLoan(String id) => _mutate((_Tx tx) {
    final loan = tx.loans[id];
    if (loan == null) {
      throw const LedgerException('This loan no longer exists.');
    }
    if (loan.stage == LoanStage.active) return;
    final next = loan.copyWith(stage: LoanStage.active, updatedAt: tx.now);
    tx.putLoan(next);
    tx.log(
      ActivityType.loanUpdated,
      next,
      note: 'Marked as active — funds handed over',
    );
  });

  /// Closes a loan without receiving the remaining balance.
  Future<void> writeOffLoan(String id) => _mutate((_Tx tx) {
    final loan = tx.loans[id];
    if (loan == null) {
      throw const LedgerException('This loan no longer exists.');
    }
    if (loan.stage == LoanStage.pending) {
      throw const LedgerException(
        'A pending loan has no balance to write off.',
      );
    }
    final remaining = loan.total - tx.repaidOf(id) - loan.waived;
    if (remaining <= 0) return;
    final next = loan.copyWith(
      waived: loan.waived + remaining,
      updatedAt: tx.now,
    );
    tx.putLoan(next);
    tx.reconcile(id);
  });

  /// Reverses a write-off so the balance is owed again.
  Future<void> reopenLoan(String id) => _mutate((_Tx tx) {
    final loan = tx.loans[id];
    if (loan == null) {
      throw const LedgerException('This loan no longer exists.');
    }
    if (loan.closedAt == null || loan.waived <= 0) return;
    final next = loan.copyWith(
      waived: 0,
      clearClosedAt: true,
      updatedAt: tx.now,
    );
    tx.putLoan(next);
    tx.log(ActivityType.loanReopened, next, amount: loan.waived);
  });

  void _checkRepayment(
    _Tx tx,
    Loan loan,
    RepaymentDraft d, {
    Repayment? editing,
  }) {
    if (loan.stage == LoanStage.pending) {
      throw const LedgerException(
        'Mark this loan as active before recording repayments.',
      );
    }
    if (d.amount <= 0) {
      throw const LedgerException('The repayment must be greater than zero.');
    }
    final others = tx.repaidOf(loan.id) - (editing?.amount ?? 0);
    final room = loan.total - others - loan.waived;
    if (room <= 0) {
      throw const LedgerException('This loan has no remaining balance.');
    }
    if (d.amount > room) {
      throw LedgerException(
        'The repayment cannot exceed the remaining balance of ${money(room)}.',
      );
    }
    final day = Dates.dateOnly(d.paidOn);
    if (day.isAfter(Dates.dateOnly(tx.now))) {
      throw const LedgerException('The payment date cannot be in the future.');
    }
    if (day.isBefore(loan.issuedOn)) {
      throw LedgerException(
        'The payment date cannot be before the loan was issued on ${date(loan.issuedOn)}.',
      );
    }
  }

  static String _paymentNote(PaymentMethod method, String reference) =>
      reference.isEmpty ? method.label : '${method.label} · $reference';

  /// Records one repayment as its own transaction. Returns true when it
  /// settled the loan.
  Future<bool> addRepayment(String loanId, RepaymentDraft d) => _mutate((
    _Tx tx,
  ) {
    final loan = tx.loans[loanId];
    if (loan == null) {
      throw const LedgerException('This loan no longer exists.');
    }
    _checkRepayment(tx, loan, d);
    final day = Dates.dateOnly(d.paidOn);
    final reference = d.reference.trim();
    final twin = tx
        .repaymentsOf(loanId)
        .any(
          (Repayment r) =>
              r.amount == d.amount &&
              r.paidOn == day &&
              r.method == d.method &&
              r.reference == reference &&
              tx.now.difference(r.createdAt).abs() < const Duration(seconds: 3),
        );
    if (twin) {
      throw const LedgerException('This repayment was recorded a moment ago.');
    }

    final repayment = Repayment(
      id: tx.newRepaymentId(),
      loanId: loanId,
      amount: d.amount,
      paidOn: day,
      method: d.method,
      reference: reference,
      notes: d.notes.trim(),
      createdAt: tx.now,
    );
    tx.putRepayment(repayment);
    final touched = loan.copyWith(updatedAt: tx.now);
    tx.putLoan(touched);
    final at = Dates.onDay(day, tx.now);
    tx.log(
      ActivityType.repayment,
      touched,
      amount: d.amount,
      at: at,
      repaymentId: repayment.id,
      note: _paymentNote(d.method, reference),
    );
    tx.reconcile(loanId, at: at.add(const Duration(milliseconds: 1)));
    return tx.loans[loanId]?.closedAt != null;
  });

  Future<void> updateRepayment(String repaymentId, RepaymentDraft d) => _mutate(
    (_Tx tx) {
      final old = tx.repayments[repaymentId];
      final loan = old == null ? null : tx.loans[old.loanId];
      if (old == null || loan == null) {
        throw const LedgerException('This repayment no longer exists.');
      }
      _checkRepayment(tx, loan, d, editing: old);
      final next = old.copyWith(
        amount: d.amount,
        paidOn: Dates.dateOnly(d.paidOn),
        method: d.method,
        reference: d.reference.trim(),
        notes: d.notes.trim(),
      );
      final changes = <String>[
        if (old.amount != next.amount) 'amount',
        if (old.paidOn != next.paidOn) 'date',
        if (old.method != next.method) 'method',
        if (old.reference != next.reference) 'reference',
        if (old.notes != next.notes) 'notes',
      ];
      if (changes.isEmpty) return;
      tx.putRepayment(next);
      final touched = loan.copyWith(updatedAt: tx.now);
      tx.putLoan(touched);
      for (final e in tx.eventsOf(loan.id)) {
        if (e.type == ActivityType.repayment && e.repaymentId == repaymentId) {
          tx.putEvent(
            e.copyWith(
              amount: next.amount,
              at: old.paidOn != next.paidOn
                  ? Dates.onDay(next.paidOn, e.at)
                  : null,
              note: _paymentNote(next.method, next.reference),
            ),
          );
        }
      }
      tx.log(
        ActivityType.repaymentAmended,
        touched,
        amount: next.amount,
        previous: old.amount != next.amount ? old.amount : null,
        repaymentId: repaymentId,
        note: 'Changed ${changes.join(', ')}',
      );
      tx.reconcile(loan.id);
    },
  );

  Future<void> deleteRepayment(String repaymentId) => _mutate((_Tx tx) {
    final old = tx.repayments[repaymentId];
    final loan = old == null ? null : tx.loans[old.loanId];
    if (old == null || loan == null) {
      throw const LedgerException('This repayment was already removed.');
    }
    tx.removeRepayment(repaymentId);
    final touched = loan.copyWith(updatedAt: tx.now);
    tx.putLoan(touched);
    for (final e in tx.eventsOf(loan.id)) {
      if (e.type == ActivityType.repayment &&
          e.repaymentId == repaymentId &&
          !e.voided) {
        tx.putEvent(e.copyWith(voided: true));
      }
    }
    tx.log(
      ActivityType.repaymentRemoved,
      touched,
      amount: old.amount,
      repaymentId: repaymentId,
      note:
          'Paid ${date(old.paidOn)} · ${_paymentNote(old.method, old.reference)}',
    );
    tx.reconcile(loan.id);
  });

  // ---- Sample data ---------------------------------------------------------

  static void _dropSamples(_Tx tx) {
    final sampleIds = <String>{
      for (final l in tx.loans.values)
        if (l.sample) l.id,
    };
    final staleEvents = <String>[
      for (final e in tx.events.values)
        if (e.sample || sampleIds.contains(e.loanId)) e.id,
    ];
    staleEvents.forEach(tx.removeEvent);
    sampleIds.forEach(tx.removeLoan);
  }

  Future<void> removeSampleData() => _mutate(_dropSamples);

  /// Adds the demonstration ledger, replacing any earlier copy of it. Records
  /// the user created are left exactly as they are.
  Future<void> loadSampleData() => _mutate((_Tx tx) {
    _dropSamples(tx);
    final today = Dates.dateOnly(tx.now);
    DateTime day(int offset, [int hour = 10]) =>
        DateTime(today.year, today.month, today.day + offset, hour, 15);

    for (final s in _samples) {
      final issued = Dates.dateOnly(day(s.issuedOffset));
      final created = s.issuedOffset > 0 ? day(-2) : day(s.issuedOffset);
      var loan = Loan(
        id: tx.newLoanId(),
        borrower: s.borrower,
        purpose: s.purpose,
        principal: s.principal,
        rateBps: s.rateBps,
        issuedOn: issued,
        dueOn: Dates.dateOnly(day(s.dueOffset)),
        description: s.description,
        notes: s.notes,
        stage: s.stage,
        waived: 0,
        closedAt: null,
        createdAt: created,
        updatedAt: created,
        sample: true,
      );
      tx.putLoan(loan);
      tx.log(
        ActivityType.loanCreated,
        loan,
        amount: loan.principal,
        at: created,
        note: loan.stage == LoanStage.pending ? 'Recorded as pending' : '',
      );
      var last = created;
      for (final (
            int offset,
            int amount,
            PaymentMethod method,
            String reference,
          )
          in s.payments) {
        final at = day(offset, 14);
        final repayment = Repayment(
          id: tx.newRepaymentId(),
          loanId: loan.id,
          amount: amount,
          paidOn: Dates.dateOnly(at),
          method: method,
          reference: reference,
          notes: '',
          createdAt: at,
        );
        tx.putRepayment(repayment);
        tx.log(
          ActivityType.repayment,
          loan,
          amount: amount,
          at: at,
          repaymentId: repayment.id,
          note: _paymentNote(method, reference),
        );
        last = at;
      }
      final writeOff = s.writeOffOffset;
      if (writeOff != null) {
        last = day(writeOff, 9);
        loan = loan.copyWith(waived: loan.total - tx.repaidOf(loan.id));
      }
      tx.putLoan(loan.copyWith(updatedAt: last));
      tx.reconcile(loan.id, at: last.add(const Duration(minutes: 1)));
      final settled = tx.loans[loan.id];
      if (settled != null) tx.putLoan(settled.copyWith(updatedAt: last));
    }
  });

  // ---- Data management -----------------------------------------------------

  /// Removes every loan, repayment and activity entry. Preferences are kept.
  Future<void> clearAllData() => _replaceAll(const LedgerData());

  CsvExport buildCsv() => CsvCodec.build(_loans, currency);

  /// Writes the two CSV files. Throws if the device will not accept them.
  Future<List<StoredFile>> writeCsvFiles(CsvExport export) async {
    final stamp = Dates.fileStamp(_clock());
    return <StoredFile>[
      await files.write(
        FileService.exportsFolder,
        'tenor-loans-$stamp.csv',
        '\uFEFF${export.loansCsv}',
      ),
      await files.write(
        FileService.exportsFolder,
        'tenor-repayments-$stamp.csv',
        '\uFEFF${export.repaymentsCsv}',
      ),
    ];
  }

  String buildBackup() => BackupCodec.encode(_data, _settings, _clock());

  Future<StoredFile> writeBackup() => files.write(
    FileService.backupsFolder,
    'tenor-backup-${Dates.fileStamp(_clock())}.json',
    buildBackup(),
  );

  /// Replaces the ledger with a decoded backup, recomputing every closed
  /// state from the restored repayments rather than trusting the file.
  Future<void> restoreBackup(BackupBundle bundle) async {
    final tx = _Tx(bundle.data, _clock());
    for (final id in tx.loans.keys.toList()) {
      final loan = tx.loans[id]!;
      final unpaid = loan.total - tx.repaidOf(id);
      if (loan.stage == LoanStage.pending) {
        tx.loans[id] = loan.copyWith(waived: 0, clearClosedAt: true);
      } else if (unpaid - math.min(loan.waived, unpaid) > 0) {
        tx.loans[id] = loan.copyWith(waived: 0, clearClosedAt: true);
      } else {
        tx.loans[id] = loan.copyWith(
          waived: math.min(loan.waived, unpaid),
          closedAt: loan.closedAt ?? loan.updatedAt,
        );
      }
    }
    await _replaceAll(
      LedgerData(
        loans: tx.loans.values.toList(),
        repayments: tx.repayments.values.toList(),
        events: tx.events.values.toList(),
        meta: tx.meta,
      ),
    );
    final restoredCurrency = bundle.currency;
    if (restoredCurrency != null && restoredCurrency != currency) {
      await updateSettings(_settings.copyWith(currency: restoredCurrency));
    }
  }
}

class _Sample {
  const _Sample(
    this.borrower,
    this.purpose,
    this.principal,
    this.rateBps,
    this.issuedOffset,
    this.dueOffset, {
    this.stage = LoanStage.active,
    this.description = '',
    this.notes = '',
    this.payments = const <(int, int, PaymentMethod, String)>[],
    this.writeOffOffset,
  });

  final String borrower;
  final String purpose;
  final int principal;
  final int rateBps;

  /// Days relative to today.
  final int issuedOffset;
  final int dueOffset;
  final LoanStage stage;
  final String description;
  final String notes;
  final List<(int, int, PaymentMethod, String)> payments;
  final int? writeOffOffset;
}

const List<_Sample> _samples = <_Sample>[
  _Sample(
    'Maya Okafor',
    'Studio deposit',
    240000,
    0,
    -70,
    20,
    description: 'Deposit for the shared studio on Calder Street.',
    notes: 'Pays on the first weekend of each month.',
    payments: <(int, int, PaymentMethod, String)>[
      (-45, 40000, PaymentMethod.bankTransfer, 'REF 20418'),
      (-21, 40000, PaymentMethod.bankTransfer, 'REF 20977'),
      (-4, 40000, PaymentMethod.cash, ''),
    ],
  ),
  _Sample(
    'Daniel Reyes',
    'Car repair',
    125000,
    400,
    -95,
    -9,
    description: 'Gearbox replacement after the breakdown.',
    notes: 'Asked for two more weeks. Follow up on Friday.',
    payments: <(int, int, PaymentMethod, String)>[
      (-60, 30000, PaymentMethod.cash, ''),
      (-30, 20000, PaymentMethod.mobileWallet, 'MW-7731'),
    ],
  ),
  _Sample(
    'Priya Nair',
    'Course fees',
    300000,
    350,
    -40,
    5,
    description: 'Second-term tuition for the design programme.',
    payments: <(int, int, PaymentMethod, String)>[
      (-12, 120000, PaymentMethod.bankTransfer, 'REF 31102'),
    ],
  ),
  _Sample(
    'Tom Whitlock',
    'Moving costs',
    60000,
    0,
    -120,
    -30,
    notes: 'Paid back early.',
    payments: <(int, int, PaymentMethod, String)>[
      (-80, 30000, PaymentMethod.cash, ''),
      (-35, 30000, PaymentMethod.bankTransfer, 'REF 18840'),
    ],
  ),
  _Sample(
    'Elena Sokolova',
    'Laptop',
    98050,
    0,
    -15,
    0,
    description: 'Replacement laptop for freelance work.',
    payments: <(int, int, PaymentMethod, String)>[
      (-6, 30000, PaymentMethod.card, 'CARD 4402'),
    ],
  ),
  _Sample(
    'Jonas Becker',
    'Wedding travel',
    180000,
    200,
    3,
    120,
    stage: LoanStage.pending,
    notes: 'Agreed by phone. Transfer once flights are booked.',
  ),
  _Sample(
    'Amara Diallo',
    'Bike purchase',
    45000,
    0,
    -200,
    -100,
    notes: 'Agreed to call the last part even.',
    payments: <(int, int, PaymentMethod, String)>[
      (-150, 20000, PaymentMethod.cash, ''),
      (-110, 15000, PaymentMethod.cash, ''),
    ],
    writeOffOffset: -90,
  ),
];

// =============================================================================
// 08  APP ROOT, SPLASH, ONBOARDING
// =============================================================================

class TenorApp extends StatefulWidget {
  const TenorApp({super.key, this.controller});

  /// Supply a controller to drive the app from tests; otherwise one is created
  /// against device storage.
  final AppController? controller;

  @override
  State<TenorApp> createState() => _TenorAppState();
}

class _TenorAppState extends State<TenorApp> with WidgetsBindingObserver {
  late final AppController _controller = widget.controller ?? AppController();
  static final ThemeData _light = AppTheme.build(Brightness.light);
  static final ThemeData _dark = AppTheme.build(Brightness.dark);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_controller.init());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _controller.refreshClock();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      controller: _controller,
      child: ListenableBuilder(
        listenable: _controller,
        builder: (BuildContext context, Widget? _) => MaterialApp(
          title: AppInfo.name,
          debugShowCheckedModeBanner: false,
          theme: _light,
          darkTheme: _dark,
          themeMode: _controller.settings.themeMode,
          themeAnimationDuration: const Duration(milliseconds: 320),
          themeAnimationCurve: Curves.easeInOutCubic,
          builder: (BuildContext context, Widget? child) {
            final light = Theme.of(context).brightness == Brightness.light;
            final overlay =
                (light ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light)
                    .copyWith(
                      statusBarColor: Colors.transparent,
                      systemNavigationBarColor: context.pal.paper,
                      systemNavigationBarIconBrightness: light
                          ? Brightness.dark
                          : Brightness.light,
                    );
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: overlay,
              child: MediaQuery.withClampedTextScaling(
                minScaleFactor: 0.85,
                maxScaleFactor: 1.5,
                child: child ?? const SizedBox.shrink(),
              ),
            );
          },
          home: const RootFlow(),
        ),
      ),
    );
  }
}

enum _RootStage { splash, onboarding, home }

/// Splash → onboarding (first run only) → the app.
class RootFlow extends StatefulWidget {
  const RootFlow({super.key});

  @override
  State<RootFlow> createState() => _RootFlowState();
}

class _RootFlowState extends State<RootFlow> {
  _RootStage _stage = _RootStage.splash;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final Widget child = switch (_stage) {
      _RootStage.splash => SplashScreen(
        onFinished: () => setState(() {
          _stage = app.settings.onboardingDone
              ? _RootStage.home
              : _RootStage.onboarding;
        }),
      ),
      _RootStage.onboarding => OnboardingScreen(
        onDone: () {
          unawaited(app.completeOnboarding());
          setState(() => _stage = _RootStage.home);
        },
      ),
      _RootStage.home => const HomeShell(),
    };
    return AnimatedSwitcher(
      duration: Motion.of(context, Motion.slow),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: KeyedSubtree(key: ValueKey<_RootStage>(_stage), child: child),
    );
  }
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onFinished});

  final VoidCallback onFinished;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final ready = context.app.whenReady;
    // The mark draws over the first 70%; the rest is a short hold. With reduced
    // motion the finished mark is shown at once and only the hold remains.
    _c.duration = Duration(milliseconds: reduce ? 700 : 1900);
    if (reduce) _c.value = 0.72;
    unawaited(_run(ready));
  }

  Future<void> _run(Future<void> ready) async {
    try {
      await _c.forward().orCancel;
    } on TickerCanceled {
      return;
    }
    await ready;
    if (mounted) widget.onFinished();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    return Scaffold(
      body: Semantics(
        label: '${AppInfo.name}. ${AppInfo.tagline}.',
        child: ExcludeSemantics(
          child: AnimatedBuilder(
            animation: _c,
            builder: (BuildContext context, Widget? _) {
              double span(double from, double to) => Curves.easeOutCubic
                  .transform(((_c.value - from) / (to - from)).clamp(0.0, 1.0));
              final word = span(0.34, 0.62);
              final line = span(0.44, 0.72);
              return Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  CustomPaint(
                    painter: SplashBackdropPainter(
                      color: p.rule,
                      progress: span(0, 0.7),
                    ),
                  ),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        SizedBox.square(
                          dimension: 76,
                          child: CustomPaint(
                            painter: LogoPainter(
                              color: p.accent,
                              progress: span(0, 0.5),
                            ),
                          ),
                        ),
                        const SizedBox(height: 26),
                        Opacity(
                          opacity: word,
                          child: Transform.translate(
                            offset: Offset(0, 6 * (1 - word)),
                            child: Text(
                              AppInfo.name,
                              style: t.title.copyWith(
                                fontSize: 36,
                                letterSpacing: 5 - 4.4 * word,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: 132 * line,
                          child: Divider(color: p.ruleStrong),
                        ),
                        const SizedBox(height: 14),
                        Opacity(
                          opacity: line,
                          child: Text(
                            AppInfo.tagline.toUpperCase(),
                            style: t.overline,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

@immutable
class _Slide {
  const _Slide(this.kicker, this.title, this.body);

  final String kicker;
  final String title;
  final String body;
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.onDone,
    this.replay = false,
  });

  final VoidCallback onDone;

  /// True when opened again from Settings rather than on first launch.
  final bool replay;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with SingleTickerProviderStateMixin {
  static const List<_Slide> _slides = <_Slide>[
    _Slide(
      'Borrowers and records',
      'Organize your lending',
      'Give every loan its own entry — who borrowed, what for, how much and on what '
          'terms — in one ordered ledger instead of scattered notes.',
    ),
    _Slide(
      'Repayments and balances',
      'Follow every repayment',
      'Record each payment as it arrives. Tenor keeps the running balance, so you '
          'always know what has come back and what is still owed.',
    ),
    _Slide(
      'Due dates',
      'Stay ahead of deadlines',
      'See what falls due today, what is coming up and what has slipped past its '
          'date — while there is still time for an easy conversation.',
    ),
  ];

  final PageController _pages = PageController();
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  double _page = 0;

  int get _index => _page.round().clamp(0, _slides.length - 1);
  bool get _isLast => _index == _slides.length - 1;

  @override
  void initState() {
    super.initState();
    _pages.addListener(() {
      final page = _pages.hasClients ? (_pages.page ?? 0) : 0.0;
      if (page != _page) setState(() => _page = page);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_intro.status == AnimationStatus.dismissed) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _intro.value = 1;
      } else {
        _intro.forward();
      }
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    _intro.dispose();
    super.dispose();
  }

  void _go(int index) {
    if (context.reduceMotion) {
      _pages.jumpToPage(index);
    } else {
      _pages.animateToPage(
        index,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppInfo.contentMaxWidth,
            ),
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    AppInfo.gutter,
                    8,
                    12,
                    0,
                  ),
                  child: Row(
                    children: <Widget>[
                      const Wordmark(),
                      const Spacer(),
                      AnimatedOpacity(
                        opacity: _isLast && !widget.replay ? 0 : 1,
                        duration: Motion.of(context, Motion.fast),
                        child: IgnorePointer(
                          ignoring: _isLast && !widget.replay,
                          child: TextButton(
                            onPressed: widget.onDone,
                            style: TextButton.styleFrom(
                              foregroundColor: p.inkMuted,
                            ),
                            child: Text(widget.replay ? 'Close' : 'Skip'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: PageView.builder(
                    controller: _pages,
                    itemCount: _slides.length,
                    itemBuilder: (BuildContext context, int i) {
                      final visible = (1 - (_page - i).abs()).clamp(0.0, 1.0);
                      return AnimatedBuilder(
                        animation: _intro,
                        builder: (BuildContext context, Widget? _) =>
                            _OnboardingPage(
                              index: i,
                              slide: _slides[i],
                              reveal: i == 0
                                  ? math.min(visible, _intro.value)
                                  : visible,
                            ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    AppInfo.gutter,
                    8,
                    AppInfo.gutter,
                    20,
                  ),
                  child: Row(
                    children: <Widget>[
                      Semantics(
                        label: 'Step ${_index + 1} of ${_slides.length}',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            for (var i = 0; i < _slides.length; i++)
                              Builder(
                                builder: (BuildContext context) {
                                  final on = (1 - (_page - i).abs()).clamp(
                                    0.0,
                                    1.0,
                                  );
                                  return Container(
                                    width: 10 + 20 * on,
                                    height: 2,
                                    margin: const EdgeInsetsDirectional.only(
                                      end: 6,
                                    ),
                                    color: Color.lerp(
                                      p.ruleStrong,
                                      p.accent,
                                      on,
                                    ),
                                  );
                                },
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          // Scales the pair down rather than overflow when
                          // the text size is set very large.
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                AnimatedOpacity(
                                  opacity: _index > 0 ? 1 : 0,
                                  duration: Motion.of(context, Motion.fast),
                                  child: IgnorePointer(
                                    ignoring: _index == 0,
                                    child: ExcludeSemantics(
                                      excluding: _index == 0,
                                      child: TextButton(
                                        onPressed: () => _go(_index - 1),
                                        style: TextButton.styleFrom(
                                          foregroundColor: p.ink,
                                        ),
                                        child: const Text('Back'),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                AnimatedSize(
                                  duration: Motion.of(context, Motion.base),
                                  curve: Motion.curve,
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: FilledButton(
                                    onPressed: _isLast
                                        ? widget.onDone
                                        : () => _go(_index + 1),
                                    child: Text(
                                      _isLast
                                          ? (widget.replay
                                                ? 'Done'
                                                : 'Get started')
                                          : 'Next',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OnboardingPage extends StatelessWidget {
  const _OnboardingPage({
    required this.index,
    required this.slide,
    required this.reveal,
  });

  final int index;
  final _Slide slide;
  final double reveal;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    final eased = Curves.easeOutCubic.transform(reveal);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) =>
          SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 190),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(28, 12, 28, 8),
                          child: ExcludeSemantics(
                            child: CustomPaint(
                              painter: OnboardingPainter(
                                index: index,
                                t: reveal,
                                palette: p,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        28,
                        16,
                        28,
                        20,
                      ),
                      child: Opacity(
                        opacity: eased,
                        child: Transform.translate(
                          offset: Offset(0, 10 * (1 - eased)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '0${index + 1}  —  ${slide.kicker.toUpperCase()}',
                                style: t.overline,
                              ),
                              const SizedBox(height: 14),
                              Semantics(
                                header: true,
                                child: Text(slide.title, style: t.title),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                slide.body,
                                style: t.body.copyWith(
                                  color: p.inkMuted,
                                  height: 1.55,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
    );
  }
}

// =============================================================================
// 09  NAVIGATION SHELL
// =============================================================================

/// Route helpers, so every entry point opens a screen the same way.
abstract final class Go {
  static Future<void> loan(BuildContext context, String loanId) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LoanDetailScreen(loanId: loanId),
        ),
      );

  /// Opens the loan form. Completes with the saved loan's id, or null.
  static Future<String?> loanForm(BuildContext context, {String? loanId}) {
    // A lingering notice would sit over the form's Save button.
    ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
    return Navigator.of(context).push(
      MaterialPageRoute<String>(
        fullscreenDialog: true,
        builder: (_) => LoanFormScreen(loanId: loanId),
      ),
    );
  }

  /// Creates a loan and offers to open it. The navigator and messenger are
  /// taken up front: the widget that asked may be gone by the time the form
  /// closes (an empty state is replaced as soon as the first loan exists).
  static Future<void> newLoan(BuildContext context) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final id = await loanForm(context);
    if (id == null) return;
    Notice.showOn(
      messenger,
      'Loan $id recorded',
      success: true,
      actionLabel: 'View',
      onAction: () => navigator.push(
        MaterialPageRoute<void>(builder: (_) => LoanDetailScreen(loanId: id)),
      ),
    );
  }

  static Future<void> reminders(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const RemindersScreen()));

  static Future<void> page(BuildContext context, Widget screen) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen));
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  Timer? _clock;
  AppController? _app;

  @override
  void initState() {
    super.initState();
    // Statuses depend on today's date; notice midnight while the app is open.
    _clock = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _app?.refreshClock(),
    );
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = _app = context.app;
    final showFab = app.hasLoans && app.tab <= 1;
    return PopScope(
      canPop: app.tab == 0,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) app.goToTab(0);
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: _TabStack(
            index: app.tab,
            children: const <Widget>[
              OverviewScreen(),
              LoansScreen(),
              ActivityScreen(),
              SettingsScreen(),
            ],
          ),
        ),
        floatingActionButton: ExcludeSemantics(
          excluding: !showFab,
          child: IgnorePointer(
            ignoring: !showFab,
            child: AnimatedScale(
              scale: showFab ? 1 : 0,
              duration: Motion.of(context, Motion.base),
              curve: Motion.curve,
              child: FloatingActionButton.extended(
                heroTag: null,
                onPressed: () => Go.newLoan(context),
                icon: const Icon(Icons.add, size: 20),
                label: const Text('New loan'),
              ),
            ),
          ),
        ),
        bottomNavigationBar: TenorNavBar(
          index: app.tab,
          onSelected: app.goToTab,
        ),
      ),
    );
  }
}

/// Keeps every tab alive and cross-fades when the selection changes.
class _TabStack extends StatefulWidget {
  const _TabStack({required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<_TabStack> createState() => _TabStackState();
}

class _TabStackState extends State<_TabStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    value: 1,
  );

  @override
  void didUpdateWidget(_TabStack old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index && !MediaQuery.disableAnimationsOf(context)) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (BuildContext context, Widget? child) {
        final v = Curves.easeOutCubic.transform(_c.value);
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, 8 * (1 - v)),
            child: child,
          ),
        );
      },
      child: IndexedStack(
        index: widget.index,
        children: <Widget>[
          for (var i = 0; i < widget.children.length; i++)
            // Hidden tabs neither tick animations nor take focus.
            TickerMode(
              enabled: i == widget.index,
              child: ExcludeFocus(
                excluding: i != widget.index,
                child: widget.children[i],
              ),
            ),
        ],
      ),
    );
  }
}

/// A typographic navigation bar: four words and one rule that slides to the
/// current section.
class TenorNavBar extends StatelessWidget {
  const TenorNavBar({super.key, required this.index, required this.onSelected});

  final int index;
  final ValueChanged<int> onSelected;

  static const List<String> labels = <String>[
    'Overview',
    'Loans',
    'Activity',
    'Settings',
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.paper,
        border: Border(top: BorderSide(color: p.rule)),
      ),
      child: SafeArea(
        top: false,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.2,
          child: SizedBox(
            height: 60,
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints box) {
                final slot = box.maxWidth / labels.length;
                const mark = 28.0;
                return Stack(
                  children: <Widget>[
                    AnimatedPositionedDirectional(
                      duration: Motion.of(context, Motion.base),
                      curve: Curves.easeInOutCubic,
                      top: 0,
                      start: slot * index + (slot - mark) / 2,
                      width: mark,
                      height: 2,
                      child: ColoredBox(color: p.accent),
                    ),
                    Row(
                      children: <Widget>[
                        for (var i = 0; i < labels.length; i++)
                          Expanded(
                            child: Semantics(
                              button: true,
                              container: true,
                              onTap: () => onSelected(i),
                              selected: i == index,
                              label:
                                  '${labels[i]}, tab ${i + 1} of ${labels.length}',
                              excludeSemantics: true,
                              child: InkWell(
                                onTap: () {
                                  if (i != index) {
                                    HapticFeedback.selectionClick();
                                  }
                                  onSelected(i);
                                },
                                child: Center(
                                  child: AnimatedDefaultTextStyle(
                                    duration: Motion.of(context, Motion.fast),
                                    style: t.body.copyWith(
                                      fontSize: 13.5,
                                      height: 1.2,
                                      letterSpacing: 0.25,
                                      fontWeight: i == index
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: i == index ? p.ink : p.inkMuted,
                                    ),
                                    child: Text(
                                      labels[i],
                                      maxLines: 1,
                                      softWrap: false,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// 10  OVERVIEW
// =============================================================================

class OverviewScreen extends StatelessWidget {
  const OverviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final pf = app.portfolio;
    final lead = app.settings.leadDays;
    final due = app.deadlines
        .where((LoanSnapshot s) => s.urgency(lead) != Urgency.later)
        .toList();
    final recent = app.recentLoans();

    return ContentFrame(
      child: AnimatedSwitcher(
        duration: Motion.of(context, Motion.base),
        child: !app.hasLoans
            ? _OverviewEmpty(key: const ValueKey<String>('empty'), app: app)
            : ListView(
                key: const ValueKey<String>('ledger'),
                padding: const EdgeInsets.only(bottom: 112),
                children: <Widget>[
                  ScreenHeader(
                    overline: Dates.long(app.today),
                    title: 'Overview',
                    trailing: const ReminderBell(),
                  ),
                  if (app.storageNotice != null)
                    NoticeStrip(message: app.storageNotice!, alert: true),
                  AnimatedSize(
                    duration: Motion.of(context, Motion.base),
                    curve: Motion.curve,
                    alignment: Alignment.topCenter,
                    child: app.reminderNoticeVisible
                        ? const _ReminderNotice()
                        : const SizedBox(width: double.infinity),
                  ),
                  Entrance(order: 0, child: _Position(pf: pf)),
                  Entrance(order: 1, child: _Counts(pf: pf)),
                  Entrance(
                    order: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        SectionHeader(
                          'Upcoming deadlines',
                          actionLabel: 'All deadlines',
                          onAction: () => Go.reminders(context),
                        ),
                        if (due.isEmpty)
                          InlineEmpty(
                            glyph: EmptyGlyph.calendar,
                            title: pf.open == 0
                                ? 'No open loans'
                                : 'Nothing due in the next ${plural(lead, 'day')}',
                            message: pf.open == 0
                                ? 'Deadlines appear here once a loan is active.'
                                : 'Every open loan is comfortably inside its term.',
                            actionLabel: pf.open == 0
                                ? 'Add a loan'
                                : 'See all deadlines',
                            onAction: () => pf.open == 0
                                ? Go.newLoan(context)
                                : Go.reminders(context),
                          )
                        else
                          for (final s in due.take(4)) DeadlineRow(snapshot: s),
                        if (due.length > 4)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              start: 12,
                              top: 4,
                            ),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton(
                                onPressed: () => Go.reminders(context),
                                child: Text('${due.length - 4} more'),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Entrance(
                    order: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        SectionHeader(
                          'Recent loans',
                          actionLabel: 'All loans',
                          onAction: () => app.showLoans(LoanFilter.all),
                        ),
                        for (final s in recent)
                          LoanRow(
                            key: ValueKey<String>('recent-${s.id}'),
                            snapshot: s,
                            density: ListDensity.compact,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _OverviewEmpty extends StatelessWidget {
  const _OverviewEmpty({super.key, required this.app});

  final AppController app;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 40),
      children: <Widget>[
        ScreenHeader(overline: Dates.long(app.today), title: 'Overview'),
        if (app.storageNotice != null)
          NoticeStrip(message: app.storageNotice!, alert: true),
        const SizedBox(height: 36),
        EmptyState(
          glyph: EmptyGlyph.ledger,
          title: 'Your ledger is empty',
          message:
              'Record the first loan you have made and Tenor will keep its balance, '
              'repayments and due date in order from here.',
          actionLabel: 'Add your first loan',
          onAction: () => Go.newLoan(context),
          secondaryLabel: 'Explore with sample records',
          onSecondary: () => runGuarded(
            context,
            app.loadSampleData,
            success: 'Sample records added',
          ),
        ),
      ],
    );
  }
}

class _Position extends StatelessWidget {
  const _Position({required this.pf});

  final Portfolio pf;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.pal;
    final t = context.typo;
    final summary = pf.open == 0
        ? (pf.pending > 0
              ? 'Nothing is owed yet — ${plural(pf.pending, 'loan')} pending'
              : 'Nothing is owed to you right now')
        : 'Owed to you across ${plural(pf.open, 'open loan')}';
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppInfo.gutter,
        28,
        AppInfo.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Overline('Outstanding balance'),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: AnimatedAmount(value: pf.outstanding, style: t.hero),
          ),
          const SizedBox(height: 6),
          Text(summary, style: t.secondary),
          const SizedBox(height: 24),
          BalanceBar(
            repaid: pf.received,
            remaining: pf.outstanding,
            writtenOff: pf.writtenOff,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 18,
            runSpacing: 6,
            children: <Widget>[
              LegendItem(kind: BarPart.repaid, label: 'Repaid ${pf.percent}%'),
              const LegendItem(kind: BarPart.remaining, label: 'Remaining'),
              if (pf.writtenOff > 0)
                const LegendItem(
                  kind: BarPart.writtenOff,
                  label: 'Written off',
                ),
            ],
          ),
          const SizedBox(height: 24),
          Divider(color: p.rule),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: FigureCell(
                    label: 'Total lent',
                    value: pf.lent,
                    caption: pf.interest > 0
                        ? 'plus ${app.money(pf.interest)} interest'
                        : 'Principal, no interest',
                  ),
                ),
                VerticalDivider(color: p.rule, width: 1),
                Expanded(
                  child: FigureCell(
                    label: 'Total received',
                    value: pf.received,
                    caption: 'of ${app.money(pf.repayable)} repayable',
                    inset: true,
                  ),
                ),
              ],
            ),
          ),
          Divider(color: p.rule),
        ],
      ),
    );
  }
}

class _Counts extends StatelessWidget {
  const _Counts({required this.pf});

  final Portfolio pf;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.pal;
    final cells = <(int, String, LoanFilter, Color)>[
      (pf.active, 'Active', LoanFilter.active, p.ink),
      (
        pf.overdue,
        'Overdue',
        LoanFilter.overdue,
        pf.overdue > 0 ? p.alertInk : p.ink,
      ),
      (pf.settled, 'Settled', LoanFilter.settled, p.ink),
      if (pf.pending > 0) (pf.pending, 'Pending', LoanFilter.pending, p.ink),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppInfo.gutter),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.rule)),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (var i = 0; i < cells.length; i++) ...<Widget>[
                if (i > 0) VerticalDivider(color: p.rule, width: 1),
                Expanded(
                  child: _CountCell(
                    count: cells[i].$1,
                    label: cells[i].$2,
                    color: cells[i].$4,
                    first: i == 0,
                    onTap: () => app.showLoans(cells[i].$3),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CountCell extends StatelessWidget {
  const _CountCell({
    required this.count,
    required this.label,
    required this.color,
    required this.first,
    required this.onTap,
  });

  final int count;
  final String label;
  final Color color;
  final bool first;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.typo;
    return Semantics(
      button: true,
      container: true,
      onTap: onTap,
      label: '${plural(count, '${label.toLowerCase()} loan')}. Show in Loans.',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(first ? 0 : 14, 14, 4, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AnimatedSwitcher(
                duration: Motion.of(context, Motion.base),
                transitionBuilder: (Widget child, Animation<double> a) =>
                    FadeTransition(
                      opacity: a,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.25),
                          end: Offset.zero,
                        ).animate(a),
                        child: child,
                      ),
                    ),
                child: Text(
                  '$count',
                  key: ValueKey<int>(count),
                  style: t.figureSerif.copyWith(fontSize: 26, color: color),
                ),
              ),
              const SizedBox(height: 2),
              Overline(label, color: color == context.pal.ink ? null : color),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReminderNotice extends StatelessWidget {
  const _ReminderNotice();

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.pal;
    final t = context.typo;
    final lead = app.settings.leadDays;
    final items = app.reminders;
    int count(Urgency u) =>
        items.where((LoanSnapshot s) => s.urgency(lead) == u).length;
    final overdue = count(Urgency.overdue);
    final today = count(Urgency.today);
    final soon = count(Urgency.soon);
    final parts = <String>[
      if (overdue > 0) '$overdue overdue',
      if (today > 0) '$today due today',
      if (soon > 0) '$soon due soon',
    ];
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppInfo.gutter,
        20,
        AppInfo.gutter,
        0,
      ),
      child: Semantics(
        container: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: p.wash,
            border: BorderDirectional(
              start: BorderSide(
                color: overdue > 0 ? p.alert : p.accent,
                width: 2,
              ),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Semantics(
                  button: true,
                  container: true,
                  onTap: () => Go.reminders(context),
                  label:
                      'In-app reminder: ${parts.join(', ')}. Review deadlines.',
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: () => Go.reminders(context),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        14,
                        12,
                        4,
                        12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(parts.join(' · '), style: t.bodyStrong),
                          const SizedBox(height: 2),
                          Text.rich(
                            TextSpan(
                              text: 'In-app reminder  ·  ',
                              children: <InlineSpan>[
                                TextSpan(
                                  text: 'Review',
                                  style: TextStyle(
                                    color: p.accent,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            style: t.caption,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Dismiss until tomorrow',
                onPressed: app.dismissReminderNotice,
                icon: Icon(Icons.close, size: 18, color: p.inkMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the reminders list. Shows how many loans need attention.
class ReminderBell extends StatelessWidget {
  const ReminderBell({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.pal;
    final count = app.reminders.length;
    final on = app.settings.remindersOn;
    return Semantics(
      button: true,
      container: true,
      onTap: () => Go.reminders(context),
      label: !on
          ? 'Deadlines. In-app reminders are off.'
          : count == 0
          ? 'Reminders. Nothing needs attention.'
          : 'Reminders. ${plural(count, 'loan')} need attention.',
      excludeSemantics: true,
      child: IconButton(
        tooltip: 'Reminders',
        onPressed: () => Go.reminders(context),
        icon: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Icon(
              on
                  ? Icons.notifications_none_outlined
                  : Icons.notifications_off_outlined,
              color: on ? p.ink : p.inkFaint,
            ),
            if (count > 0)
              PositionedDirectional(
                top: -4,
                end: -6,
                child: Container(
                  constraints: const BoxConstraints(
                    minWidth: 16,
                    minHeight: 16,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color:
                        app.reminders.any((LoanSnapshot s) => s.daysToDue < 0)
                        ? p.alert
                        : p.accent,
                    borderRadius: AppTheme.radius,
                  ),
                  child: Text(
                    count > 9 ? '9+' : '$count',
                    style: TextStyle(
                      fontSize: 10,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                      color: p.paper,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One deadline: the date, who owes, how much, and how pressing it is.
class DeadlineRow extends StatelessWidget {
  const DeadlineRow({super.key, required this.snapshot});

  final LoanSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.pal;
    final t = context.typo;
    final s = snapshot;
    final urgency = s.urgency(app.settings.leadDays);
    final purpose = s.loan.purpose.isEmpty ? '' : ' · ${s.loan.purpose}';
    return Semantics(
      button: true,
      container: true,
      onTap: () => Go.loan(context, s.id),
      label:
          '${s.loan.borrower}, ${app.money(s.outstanding)} outstanding, '
          '${Dates.dueLabel(s.daysToDue)}, due ${app.date(s.loan.dueOn)}',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => Go.loan(context, s.id),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(
                width: 2,
                color: switch (urgency) {
                  Urgency.overdue => p.alert,
                  Urgency.today => p.accent,
                  _ => Colors.transparent,
                },
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              AppInfo.gutter - 2,
              13,
              AppInfo.gutter,
              0,
            ),
            child: Column(
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SizedBox(
                      width: 46,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '${s.loan.dueOn.day}',
                            style: t.figureSerif.copyWith(
                              fontSize: 22,
                              height: 1.1,
                            ),
                          ),
                          Overline(Dates.monthShort(s.loan.dueOn.month)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            s.loan.borrower,
                            style: t.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${s.id}$purpose',
                            style: t.caption,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    EndFigure(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          Text(app.money(s.outstanding), style: t.figure),
                          const SizedBox(height: 3),
                          UrgencyLabel(snapshot: s, urgency: urgency),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 13),
                Divider(color: p.rule),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// `9 days late`, `Due today`, `Due in 5 days` — each with its own weight.
class UrgencyLabel extends StatelessWidget {
  const UrgencyLabel({
    super.key,
    required this.snapshot,
    required this.urgency,
  });

  final LoanSnapshot snapshot;
  final Urgency urgency;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    final (Color color, FontWeight weight) = switch (urgency) {
      Urgency.overdue => (p.alertInk, FontWeight.w700),
      Urgency.today => (p.accent, FontWeight.w700),
      Urgency.soon => (p.ink, FontWeight.w500),
      Urgency.later => (p.inkMuted, FontWeight.w400),
    };
    return Text(
      Dates.dueLabel(snapshot.daysToDue),
      style: t.caption.copyWith(color: color, fontWeight: weight),
    );
  }
}

// =============================================================================
// 11  LOAN LIST
// =============================================================================

class LoansScreen extends StatefulWidget {
  const LoansScreen({super.key});

  @override
  State<LoansScreen> createState() => _LoansScreenState();
}

class _LoansScreenState extends State<LoansScreen> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clear(AppController app) {
    _search.clear();
    setState(() => _query = '');
    app.setLoanFilter(LoanFilter.all);
  }

  Future<void> _pickSort(AppController app) async {
    final picked = await showOptionSheet<LoanSort>(
      context,
      title: 'Sort loans',
      options: <SheetOption<LoanSort>>[
        for (final s in LoanSort.values)
          SheetOption<LoanSort>(s, s.label, s.hint),
      ],
      selected: app.settings.loanSort,
    );
    if (picked != null) {
      await app.updateSettings(app.settings.copyWith(loanSort: picked));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final t = context.typo;
    final filter = app.loanFilter;
    final counts = app.loanCounts(_query);
    final results = app.queryLoans(query: _query, filter: filter);
    final total = app.loans.length;
    final narrowed = _query.trim().isNotEmpty || filter != LoanFilter.all;

    return ContentFrame(
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ScreenHeader(
                  overline: total == 0
                      ? 'Nothing on record'
                      : '${plural(total, 'loan')} on record',
                  title: 'Loans',
                ),
                if (app.hasLoans) ...<Widget>[
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      AppInfo.gutter,
                      18,
                      AppInfo.gutter,
                      0,
                    ),
                    child: SearchField(
                      controller: _search,
                      hint: 'Search name, loan ID or purpose',
                      onChanged: (String v) => setState(() => _query = v),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilterBar<LoanFilter>(
                    values: LoanFilter.values,
                    selected: filter,
                    labelOf: (LoanFilter f) => f.label,
                    countOf: (LoanFilter f) => counts[f] ?? 0,
                    onSelected: app.setLoanFilter,
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      AppInfo.gutter,
                      6,
                      12,
                      0,
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            narrowed
                                ? '${results.length} of $total shown'
                                : 'Showing all',
                            style: t.caption,
                          ),
                        ),
                        Semantics(
                          button: true,
                          container: true,
                          onTap: () => _pickSort(app),
                          label:
                              'Sort order: ${app.settings.loanSort.label}. Change.',
                          excludeSemantics: true,
                          child: TextButton.icon(
                            onPressed: () => _pickSort(app),
                            icon: const Icon(Icons.swap_vert, size: 18),
                            label: Text(app.settings.loanSort.label),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(
                    indent: AppInfo.gutter,
                    endIndent: AppInfo.gutter,
                  ),
                ],
              ],
            ),
          ),
          if (!app.hasLoans)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                glyph: EmptyGlyph.ledger,
                title: 'No loans yet',
                message:
                    'Each loan you add gets its own entry here, with its balance, '
                    'dates and repayment progress.',
                actionLabel: 'Add your first loan',
                onAction: () => Go.newLoan(context),
              ),
            )
          else if (results.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                key: ValueKey<String>('none-$filter-${_query.isEmpty}'),
                glyph: EmptyGlyph.search,
                title: _query.trim().isEmpty
                    ? 'No ${filter.label.toLowerCase()} loans'
                    : 'Nothing matches “${_query.trim()}”',
                message: _query.trim().isEmpty
                    ? 'No loan currently has this status.'
                    : 'Search looks at borrower names, loan IDs and purposes'
                          '${filter == LoanFilter.all ? '.' : ', within ${filter.label.toLowerCase()} loans.'}',
                actionLabel: _query.trim().isEmpty
                    ? 'Show all loans'
                    : 'Clear search and filter',
                onAction: () => _clear(app),
              ),
            )
          else
            SliverList.builder(
              itemCount: results.length,
              itemBuilder: (BuildContext context, int i) => Entrance(
                key: ValueKey<String>(results[i].id),
                order: math.min(i, 6),
                child: LoanRow(
                  snapshot: results[i],
                  density: app.settings.density,
                ),
              ),
            ),
          const SliverPadding(padding: EdgeInsets.only(bottom: 112)),
        ],
      ),
    );
  }
}

/// One ledger entry. The rule beneath it is inked as far as the loan is repaid.
class LoanRow extends StatelessWidget {
  const LoanRow({super.key, required this.snapshot, required this.density});

  final LoanSnapshot snapshot;
  final ListDensity density;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.pal;
    final t = context.typo;
    final s = snapshot;
    final loan = s.loan;
    final compact = density == ListDensity.compact;
    final pending = s.status == LoanStatus.pending;
    final outstanding = pending ? '—' : app.money(s.outstanding);
    final idLine = loan.purpose.isEmpty ? s.id : '${s.id} · ${loan.purpose}';
    final dates = '${app.date(loan.issuedOn)} – ${app.date(loan.dueOn)}';

    final Widget body = compact
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Expanded(
                    child: Text(
                      loan.borrower,
                      style: t.name.copyWith(fontSize: 16.5),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 12),
                  EndFigure(child: Text(outstanding, style: t.figure)),
                ],
              ),
              const SizedBox(height: 2),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      idLine,
                      style: t.caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 12),
                  EndFigure(
                    fraction: 0.56,
                    child: Text(
                      'lent ${app.money(loan.principal)} at ${Money.rate(loan.rateBps)}',
                      style: t.caption,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 2,
                children: <Widget>[
                  StatusMark(s.status),
                  Text('$dates   ·   ${s.percent}%', style: t.caption),
                ],
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Text(
                      loan.borrower,
                      style: t.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: StatusMark(s.status),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                idLine,
                style: t.secondary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 28,
                runSpacing: 10,
                children: <Widget>[
                  Datum(label: 'Outstanding', value: outstanding, strong: true),
                  Datum(label: 'Principal', value: app.money(loan.principal)),
                  Datum(label: 'Interest', value: Money.rate(loan.rateBps)),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                runSpacing: 2,
                children: <Widget>[
                  Text(dates, style: t.caption),
                  Text(
                    pending ? 'Not lent yet' : '${s.percent}% repaid',
                    style: t.caption.copyWith(
                      color: p.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          );

    return Semantics(
      button: true,
      container: true,
      onTap: () => Go.loan(context, s.id),
      label:
          '${loan.borrower}, loan ${s.id}, ${s.status.label}. '
          '${pending ? 'Not lent yet' : '${app.money(s.outstanding)} outstanding'}, '
          'principal ${app.money(loan.principal)} at ${Money.rate(loan.rateBps)} interest. '
          'Issued ${app.date(loan.issuedOn)}, due ${app.date(loan.dueOn)}. ${s.percent} percent repaid.',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => Go.loan(context, s.id),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            AppInfo.gutter,
            compact ? 12 : 18,
            AppInfo.gutter,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              body,
              SizedBox(height: compact ? 11 : 17),
              LedgerRule(
                progress: s.progress,
                quiet: s.status == LoanStatus.settled,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// 12  LOAN DETAILS
// =============================================================================

class LoanDetailScreen extends StatelessWidget {
  const LoanDetailScreen({super.key, required this.loanId});

  final String loanId;

  Future<void> _edit(BuildContext context) async {
    final id = await Go.loanForm(context, loanId: loanId);
    if (id != null && context.mounted) Notice.success(context, 'Loan updated');
  }

  Future<void> _delete(BuildContext context, LoanSnapshot s) async {
    final app = context.app;
    final count = s.repayments.length;
    final ok = await confirm(
      context,
      title: 'Delete loan ${s.id}?',
      message:
          'The loan to ${s.loan.borrower}'
          '${count == 0 ? '' : ' and its ${plural(count, 'repayment')} (${app.money(s.repaid)} received)'}'
          ' will be removed from your totals. Activity keeps the entries, marked as deleted. '
          'This cannot be undone.',
      confirmLabel: 'Delete loan',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await app.deleteLoan(loanId);
      navigator.pop();
      Notice.showOn(messenger, 'Loan ${s.id} deleted', success: true);
    } on LedgerException catch (e) {
      Notice.showOn(messenger, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = app.loan(loanId);
    if (s == null) {
      return Scaffold(
        appBar: AppBar(title: Text('LOAN $loanId')),
        body: EmptyState(
          glyph: EmptyGlyph.ledger,
          title: 'This loan is no longer here',
          message: 'It has been deleted. Its entries remain in Activity, marked as deleted.',
          actionLabel: 'Go back',
          onAction: () => Navigator.of(context).maybePop(),
        ),
      );
    }
    final p = context.pal;
    final t = context.typo;
    final loan = s.loan;
    final pending = s.status == LoanStatus.pending;
    final closedAt = loan.closedAt;

    // Balance left after each repayment, working forward from the first.
    final after = <String, int>{};
    var running = s.total;
    for (final r in s.repayments.reversed) {
      running -= r.amount;
      after[r.id] = math.max(0, running);
    }

    final statusLine = switch (s.status) {
      LoanStatus.pending => 'Pending — not handed over yet',
      LoanStatus.active => 'Active',
      LoanStatus.overdue => 'Overdue',
      LoanStatus.settled =>
        closedAt == null
            ? 'Settled'
            : 'Settled on ${app.date(closedAt)} — '
                  '${s.waived > 0 ? '${app.money(s.waived)} written off' : 'repaid in full'}',
    };

    return Scaffold(
      appBar: AppBar(
        title: Text('LOAN ${s.id}'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Edit loan',
            onPressed: () => _edit(context),
            icon: const Icon(Icons.edit_outlined, size: 21),
          ),
          IconButton(
            tooltip: 'Delete loan',
            onPressed: () => _delete(context, s),
            icon: const Icon(Icons.delete_outline, size: 22),
          ),
          const SizedBox(width: 6),
        ],
      ),
      bottomNavigationBar: _LoanActions(snapshot: s),
      body: ContentFrame(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 36),
          children: <Widget>[
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                AppInfo.gutter,
                22,
                AppInfo.gutter,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      StatusMark(s.status),
                      const Spacer(),
                      if (s.isOpen)
                        UrgencyLabel(
                          snapshot: s,
                          urgency: s.urgency(app.settings.leadDays),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Semantics(
                    header: true,
                    child: Text(loan.borrower, style: t.title),
                  ),
                  if (loan.purpose.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      loan.purpose,
                      style: t.body.copyWith(color: p.inkMuted),
                    ),
                  ],
                  const SizedBox(height: 28),
                  Overline(pending ? 'Agreed to lend' : 'Remaining balance'),
                  const SizedBox(height: 8),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: AnimatedAmount(
                      value: pending ? s.total : s.outstanding,
                      style: t.hero,
                    ),
                  ),
                  const SizedBox(height: 20),
                  BalanceBar(
                    repaid: s.repaid,
                    remaining: s.outstanding,
                    writtenOff: s.status == LoanStatus.settled ? s.waived : 0,
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 12,
                      runSpacing: 2,
                      children: <Widget>[
                        Text('${s.percent}% repaid', style: t.bodyStrong),
                        Text(
                          '${app.money(s.repaid)} of ${app.money(s.total)}',
                          style: t.secondary,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 26),
                  Divider(color: p.ruleStrong),
                  DefinitionRow('Loan ID', s.id),
                  DefinitionRow('Borrower', loan.borrower),
                  DefinitionRow('Original amount', app.money(loan.principal)),
                  DefinitionRow(
                    'Interest',
                    loan.rateBps == 0
                        ? 'None'
                        : '${Money.rate(loan.rateBps)} flat · ${app.money(s.interest)}',
                  ),
                  DefinitionRow('Total repayable', app.money(s.total)),
                  DefinitionRow('Amount repaid', app.money(s.repaid)),
                  if (s.status == LoanStatus.settled && s.waived > 0)
                    DefinitionRow('Written off', app.money(s.waived)),
                  DefinitionRow(
                    'Remaining balance',
                    pending ? '—' : app.money(s.outstanding),
                    strong: true,
                  ),
                  DefinitionRow('Repaid', '${s.percent}%'),
                  DefinitionRow('Issue date', app.date(loan.issuedOn)),
                  DefinitionRow(
                    'Due date',
                    app.date(loan.dueOn),
                    detail: s.isOpen ? Dates.dueLabel(s.daysToDue) : null,
                    alert: s.status == LoanStatus.overdue,
                  ),
                  DefinitionRow(
                    'Status',
                    statusLine,
                    alert: s.status == LoanStatus.overdue,
                  ),
                  const SizedBox(height: 22),
                  const Overline('Description'),
                  const SizedBox(height: 6),
                  Text(
                    loan.description.isEmpty
                        ? 'No description'
                        : loan.description,
                    style: t.body.copyWith(
                      color: loan.description.isEmpty ? p.inkFaint : p.ink,
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Overline('Notes'),
                  const SizedBox(height: 6),
                  Text(
                    loan.notes.isEmpty ? 'No notes' : loan.notes,
                    style: t.body.copyWith(
                      color: loan.notes.isEmpty ? p.inkFaint : p.ink,
                    ),
                  ),
                ],
              ),
            ),
            SectionHeader('Repayment history', count: s.repayments.length),
            if (s.repayments.isEmpty)
              InlineEmpty(
                glyph: EmptyGlyph.receipt,
                title: 'No repayments yet',
                message: pending
                    ? 'Repayments can be recorded once the loan is marked as active.'
                    : 'Each payment you record is listed here with the balance it left.',
                actionLabel: pending
                    ? 'Mark as active'
                    : s.isOpen
                    ? 'Record the first repayment'
                    : null,
                onAction: () => pending
                    ? runGuarded(
                        context,
                        () => app.activateLoan(loanId),
                        success: 'Loan is now active',
                      )
                    : showRepaymentSheet(context, loanId: loanId),
              )
            else ...<Widget>[
              for (final r in s.repayments)
                _RepaymentRow(
                  key: ValueKey<String>(r.id),
                  repayment: r,
                  balanceAfter: after[r.id] ?? 0,
                  daysLate: math.max(
                    0,
                    Dates.daysBetween(loan.dueOn, r.paidOn),
                  ),
                ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  AppInfo.gutter,
                  12,
                  AppInfo.gutter,
                  0,
                ),
                child: Text(
                  'Select a repayment to amend or remove it.',
                  style: t.caption,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RepaymentRow extends StatelessWidget {
  const _RepaymentRow({
    super.key,
    required this.repayment,
    required this.balanceAfter,
    required this.daysLate,
  });

  final Repayment repayment;
  final int balanceAfter;

  /// Days after the due date that this payment was made; zero if on time.
  final int daysLate;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.pal;
    final t = context.typo;
    final r = repayment;
    final how = r.reference.isEmpty
        ? r.method.label
        : '${r.method.label} · ${r.reference}';
    return Semantics(
      button: true,
      container: true,
      onTap: () => showRepaymentOptions(context, repaymentId: r.id),
      label:
          'Repayment of ${app.money(r.amount)} on ${app.date(r.paidOn)}, $how. '
          '${daysLate > 0 ? 'Paid ${plural(daysLate, 'day')} late. ' : ''}'
          'Balance afterwards ${app.money(balanceAfter)}. Opens options.',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => showRepaymentOptions(context, repaymentId: r.id),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            AppInfo.gutter,
            13,
            AppInfo.gutter,
            0,
          ),
          child: Column(
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          app.date(r.paidOn),
                          style: t.body.copyWith(fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          how,
                          style: t.caption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (daysLate > 0)
                          Text(
                            'Paid ${plural(daysLate, 'day')} after the due date',
                            style: t.caption.copyWith(color: p.alertInk),
                          ),
                        if (r.notes.isNotEmpty)
                          Text(
                            r.notes,
                            style: t.caption,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  EndFigure(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Text(
                          '+${app.money(r.amount)}',
                          style: t.figure.copyWith(color: p.accent),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Balance ${app.money(balanceAfter)}',
                          style: t.caption,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 13),
              Divider(color: p.rule),
            ],
          ),
        ),
      ),
    );
  }
}

/// The primary action for a loan depends on where it stands.
class _LoanActions extends StatelessWidget {
  const _LoanActions({required this.snapshot});

  final LoanSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.pal;
    final s = snapshot;
    final List<Widget> buttons;
    switch (s.status) {
      case LoanStatus.pending:
        buttons = <Widget>[
          Expanded(
            child: FilledButton(
              onPressed: () => runGuarded(
                context,
                () => app.activateLoan(s.id),
                success: 'Loan is now active',
              ),
              child: const Text('Mark as active'),
            ),
          ),
        ];
      case LoanStatus.active || LoanStatus.overdue:
        buttons = <Widget>[
          Semantics(
            button: true,
            container: true,
            onTap: () => showSettleSheet(context, loanId: s.id),
            label: 'Mark as settled',
            excludeSemantics: true,
            child: OutlinedButton(
              onPressed: () => showSettleSheet(context, loanId: s.id),
              child: Text(
                MediaQuery.sizeOf(context).width < 380
                    ? 'Settle'
                    : 'Mark as settled',
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              onPressed: () => showRepaymentSheet(context, loanId: s.id),
              child: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Record repayment'),
              ),
            ),
          ),
        ];
      case LoanStatus.settled:
        if (s.waived <= 0) return const SizedBox.shrink();
        buttons = <Widget>[
          Expanded(
            child: OutlinedButton(
              onPressed: () async {
                final ok = await confirm(
                  context,
                  title: 'Reopen this loan?',
                  message:
                      'The ${app.money(s.waived)} that was written off will be owed again '
                      'and the loan will return to your open loans.',
                  confirmLabel: 'Reopen loan',
                );
                if (ok && context.mounted) {
                  await runGuarded(
                    context,
                    () => app.reopenLoan(s.id),
                    success: 'Loan reopened',
                  );
                }
              },
              child: const Text('Reopen loan'),
            ),
          ),
        ];
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.paper,
        border: Border(top: BorderSide(color: p.rule)),
      ),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppInfo.contentMaxWidth,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppInfo.gutter,
                12,
                AppInfo.gutter,
                12,
              ),
              child: Row(children: buttons),
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// 13  LOAN FORM
// =============================================================================

class LoanFormScreen extends StatefulWidget {
  const LoanFormScreen({super.key, this.loanId});

  /// Null to create a loan; otherwise the loan being edited.
  final String? loanId;

  @override
  State<LoanFormScreen> createState() => _LoanFormScreenState();
}

class _LoanFormScreenState extends State<LoanFormScreen> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  final TextEditingController _borrower = TextEditingController();
  final TextEditingController _purpose = TextEditingController();
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _rate = TextEditingController(text: '0');
  final TextEditingController _description = TextEditingController();
  final TextEditingController _notes = TextEditingController();

  late DateTime _issued;
  late DateTime _due;
  LoanStage _stage = LoanStage.active;

  bool _loaded = false;
  bool _missing = false;
  bool _dirty = false;
  bool _submitted = false;
  bool _saving = false;
  String? _error;

  // Facts about the loan being edited that constrain what may change.
  int _alreadyRepaid = 0;
  DateTime? _firstRepayment;
  LoanStatus? _currentStatus;

  bool get _editing => widget.loanId != null;
  bool get _hasRepayments => _firstRepayment != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final app = context.app;
    _issued = app.today;
    _due = Dates.addMonths(app.today, 1);
    final id = widget.loanId;
    if (id == null) return;
    final s = app.loan(id);
    if (s == null) {
      _missing = true;
      return;
    }
    final loan = s.loan;
    _borrower.text = loan.borrower;
    _purpose.text = loan.purpose;
    _amount.text = Money.plain(loan.principal, trimZeroFraction: true);
    _rate.text = Money.ratePlain(loan.rateBps);
    _description.text = loan.description;
    _notes.text = loan.notes;
    _issued = loan.issuedOn;
    _due = loan.dueOn;
    _stage = loan.stage;
    _alreadyRepaid = s.repaid;
    _currentStatus = s.status;
    if (s.repayments.isNotEmpty) _firstRepayment = s.repayments.last.paidOn;
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[
      _borrower,
      _purpose,
      _amount,
      _rate,
      _description,
      _notes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  int? get _principal => Money.parse(_amount.text);
  int? get _rateBps => Money.parseRate(_rate.text);

  String? get _issueError {
    final first = _firstRepayment;
    if (first != null && _issued.isAfter(first)) {
      return 'The issue date cannot be after the first repayment on ${context.app.date(first)}.';
    }
    return null;
  }

  /// True while anything on the form would stop it being saved.
  bool get _hasProblems =>
      _borrower.text.trim().isEmpty ||
      _purpose.text.trim().isEmpty ||
      _validateAmount(_amount.text) != null ||
      _validateRate(_rate.text) != null ||
      _dueError != null ||
      _issueError != null;

  String? get _dueError => _due.isBefore(_issued)
      ? 'The due date cannot be before the issue date.'
      : null;

  String? _validateAmount(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return 'Enter the amount lent.';
    final minor = Money.parse(text);
    if (minor == null) return 'Enter a number such as 1500 or 1500.50.';
    if (minor <= 0) return 'The amount must be greater than zero.';
    if (minor > AppInfo.maxAmountMinor) {
      return 'That amount is larger than Tenor can record.';
    }
    final rate = _rateBps;
    if (rate != null && rate <= AppInfo.maxRateBps) {
      final total = minor + Money.interest(minor, rate);
      if (total < _alreadyRepaid) {
        return 'The total repayable cannot be less than the '
            '${context.app.money(_alreadyRepaid)} already repaid.';
      }
    }
    return null;
  }

  String? _validateRate(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return 'Enter a rate, or 0 for no interest.';
    final bps = Money.parseRate(text);
    if (bps == null) return 'Enter a percentage such as 5 or 2.5.';
    if (bps > AppInfo.maxRateBps) return 'The rate must be between 0 and 100.';
    return null;
  }

  Future<void> _pick({required bool issue}) async {
    final picked = await pickDate(
      context,
      initial: issue ? _issued : _due,
      help: issue ? 'ISSUE DATE' : 'DUE DATE',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dirty = true;
      if (issue) {
        _issued = picked;
      } else {
        _due = picked;
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final app = context.app;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitted = true;
      _error = null;
    });
    final fieldsValid = _form.currentState?.validate() ?? false;
    final principal = _principal;
    final rate = _rateBps;
    if (!fieldsValid ||
        _dueError != null ||
        _issueError != null ||
        principal == null ||
        rate == null) {
      // The summary beside the buttons is derived from the fields in build.
      return;
    }
    final draft = LoanDraft(
      borrower: _borrower.text,
      purpose: _purpose.text,
      principal: principal,
      rateBps: rate,
      issuedOn: _issued,
      dueOn: _due,
      stage: _stage,
      description: _description.text,
      notes: _notes.text,
    );
    setState(() => _saving = true);
    try {
      final id = widget.loanId;
      final String savedId;
      if (id == null) {
        savedId = (await app.addLoan(draft)).id;
      } else {
        await app.updateLoan(id, draft);
        savedId = id;
      }
      if (!mounted) return;
      HapticFeedback.lightImpact();
      Navigator.of(context).pop(savedId);
    } on LedgerException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _attemptClose() async {
    final navigator = Navigator.of(context);
    final ok = await confirm(
      context,
      title: 'Discard changes?',
      message: _editing
          ? 'Your edits to this loan have not been saved.'
          : 'This loan has not been saved yet.',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep editing',
      destructive: true,
    );
    if (ok) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.pal;
    final t = context.typo;
    final currency = app.currency;

    if (_missing) {
      return Scaffold(
        appBar: AppBar(title: const Text('EDIT LOAN')),
        body: EmptyState(
          glyph: EmptyGlyph.ledger,
          title: 'This loan is no longer here',
          message: 'It was deleted before it could be edited.',
          actionLabel: 'Go back',
          onAction: () => Navigator.of(context).pop(),
        ),
      );
    }

    final principal = _principal;
    final rate = _rateBps;
    final previewReady =
        principal != null &&
        principal > 0 &&
        rate != null &&
        rate <= AppInfo.maxRateBps;
    final interest = previewReady ? Money.interest(principal, rate) : 0;
    final guard = _dirty && app.settings.confirmDiscard && !_saving;

    final summary =
        _error ??
        (_submitted && _hasProblems
            ? 'Some details above need attention before this can be saved.'
            : null);

    // Kept inside the body so it rides above the keyboard.
    final Widget actions = DecoratedBox(
      decoration: BoxDecoration(
        color: p.paper,
        border: Border(top: BorderSide(color: p.rule)),
      ),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppInfo.contentMaxWidth,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                AppInfo.gutter,
                12,
                AppInfo.gutter,
                12,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  // Stays beside the buttons, so the reason a save was
                  // refused is visible wherever the form is scrolled to.
                  AnimatedSize(
                    duration: Motion.of(context, Motion.base),
                    curve: Motion.curve,
                    alignment: Alignment.topCenter,
                    child: summary == null
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: ErrorLine(summary),
                          ),
                  ),
                  Row(
                    children: <Widget>[
                      OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => Navigator.of(context).maybePop(),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: _saving ? null : _save,
                          child: Text(
                            _saving
                                ? 'Saving…'
                                : (_editing ? 'Save changes' : 'Save loan'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return PopScope(
      canPop: !guard,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) unawaited(_attemptClose());
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Cancel',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close),
          ),
          title: Text(_editing ? 'EDIT ${widget.loanId}' : 'NEW LOAN'),
        ),
        body: Column(
          children: <Widget>[
            Expanded(
              child: ContentFrame(
                child: Form(
                  key: _form,
                  autovalidateMode: _submitted
                      ? AutovalidateMode.onUserInteraction
                      : AutovalidateMode.disabled,
                  onChanged: () {
                    // Rebuild for the live total and mark the form as edited.
                    setState(() => _dirty = true);
                  },
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(
                      AppInfo.gutter,
                      22,
                      AppInfo.gutter,
                      40,
                    ),
                    children: <Widget>[
                      Semantics(
                        header: true,
                        child: Text(
                          _editing ? 'Edit loan' : 'Record a loan',
                          style: t.title,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _editing
                            ? 'Repayments already recorded stay exactly as they are.'
                            : 'Amounts are in ${currency.label} (${currency.code}).',
                        style: t.secondary,
                      ),
                      const FormSection('Borrower'),
                      TextFormField(
                        controller: _borrower,
                        autofocus: !_editing,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        keyboardType: TextInputType.name,
                        maxLength: 80,
                        decoration: const InputDecoration(
                          labelText: 'Borrower name',
                          counterText: '',
                        ),
                        validator: (String? v) => (v ?? '').trim().isEmpty
                            ? "Enter the borrower's name."
                            : null,
                      ),
                      const SizedBox(height: 18),
                      TextFormField(
                        controller: _purpose,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.next,
                        maxLength: 80,
                        decoration: const InputDecoration(
                          labelText: 'Loan purpose',
                          hintText: 'What the money is for',
                          counterText: '',
                        ),
                        validator: (String? v) => (v ?? '').trim().isEmpty
                            ? 'Say briefly what the loan is for.'
                            : null,
                      ),
                      const FormSection('Terms'),
                      TextFormField(
                        controller: _amount,
                        keyboardType: TextInputType.numberWithOptions(
                          decimal: currency.decimals > 0,
                        ),
                        textInputAction: TextInputAction.next,
                        inputFormatters: <TextInputFormatter>[
                          AmountInputFormatter(decimals: currency.decimals),
                        ],
                        style: t.figureSerif,
                        decoration: InputDecoration(
                          labelText: 'Principal amount',
                          prefixText: '${currency.symbol} ',
                          hintText: currency.decimals > 0 ? '0.00' : '0',
                          hintStyle: t.figureSerif.copyWith(color: p.inkFaint),
                        ),
                        validator: _validateAmount,
                      ),
                      const SizedBox(height: 18),
                      TextFormField(
                        controller: _rate,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.done,
                        inputFormatters: const <TextInputFormatter>[
                          AmountInputFormatter(decimals: 2, maxWholeDigits: 3),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Interest rate',
                          suffixText: '%',
                          helperText: 'A flat rate charged once on the principal. Enter 0 for none.',
                        ),
                        validator: _validateRate,
                      ),
                      AnimatedSize(
                        duration: Motion.of(context, Motion.base),
                        curve: Motion.curve,
                        alignment: Alignment.topCenter,
                        child: !previewReady
                            ? const SizedBox(width: double.infinity)
                            : Container(
                                width: double.infinity,
                                margin: const EdgeInsets.only(top: 18),
                                padding: const EdgeInsetsDirectional.fromSTEB(
                                  14,
                                  12,
                                  14,
                                  12,
                                ),
                                decoration: BoxDecoration(
                                  color: p.wash,
                                  border: BorderDirectional(
                                    start: BorderSide(
                                      color: p.accent,
                                      width: 2,
                                    ),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    const Overline('Total repayable'),
                                    const SizedBox(height: 4),
                                    Text(
                                      app.money(principal + interest),
                                      style: t.figureSerif,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      interest == 0
                                          ? 'The principal only — no interest.'
                                          : '${app.money(principal)} principal + ${app.money(interest)} interest',
                                      style: t.caption,
                                    ),
                                  ],
                                ),
                              ),
                      ),
                      const FormSection('Dates'),
                      DateField(
                        label: 'Issue date',
                        value: app.date(_issued),
                        error: _issueError,
                        onTap: () => _pick(issue: true),
                      ),
                      const SizedBox(height: 18),
                      DateField(
                        label: 'Due date',
                        value: app.date(_due),
                        error: _dueError,
                        helper: _dueError == null
                            ? '${plural(Dates.daysBetween(_issued, _due), 'day')} after the issue date'
                            : null,
                        onTap: () => _pick(issue: false),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 4,
                        children: <Widget>[
                          for (final (String label, int months)
                              in const <(String, int)>[
                                ('1 month', 1),
                                ('3 months', 3),
                                ('6 months', 6),
                                ('1 year', 12),
                              ])
                            Semantics(
                              button: true,
                              container: true,
                              onTap: () => setState(() {
                                _dirty = true;
                                _due = Dates.addMonths(_issued, months);
                              }),
                              label: 'Set due date $label after the issue date',
                              excludeSemantics: true,
                              child: TextButton(
                                onPressed: () => setState(() {
                                  _dirty = true;
                                  _due = Dates.addMonths(_issued, months);
                                }),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  textStyle: t.caption.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                child: Text(label),
                              ),
                            ),
                        ],
                      ),
                      const FormSection('Status'),
                      ChoiceBar<LoanStage>(
                        semanticLabel: 'Loan status',
                        values: LoanStage.values,
                        selected: _stage,
                        labelOf: (LoanStage s) => s.label,
                        disabled: _hasRepayments
                            ? const <LoanStage>{LoanStage.pending}
                            : const <LoanStage>{},
                        onSelected: (LoanStage s) => setState(() {
                          _dirty = true;
                          _stage = s;
                        }),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _hasRepayments
                            ? 'This loan has repayments, so it stays active. Overdue and settled are '
                                  'worked out from the due date and the balance.'
                            : '${_stage.hint}. Overdue and settled are worked out from the due date '
                                  'and the balance.',
                        style: t.caption,
                      ),
                      if (_currentStatus == LoanStatus.settled) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          'This loan is settled. Raising the amount or rate will reopen it with the '
                          'difference outstanding.',
                          style: t.caption.copyWith(color: p.ink),
                        ),
                      ],
                      const FormSection('Details', trailing: 'Optional'),
                      TextFormField(
                        controller: _description,
                        textCapitalization: TextCapitalization.sentences,
                        minLines: 1,
                        maxLines: 4,
                        maxLength: 400,
                        decoration: const InputDecoration(
                          labelText: 'Description',
                          hintText: 'Context for this loan',
                          counterText: '',
                        ),
                      ),
                      const SizedBox(height: 18),
                      TextFormField(
                        controller: _notes,
                        textCapitalization: TextCapitalization.sentences,
                        minLines: 1,
                        maxLines: 4,
                        maxLength: 400,
                        decoration: const InputDecoration(
                          labelText: 'Notes',
                          hintText: 'Anything to remember',
                          counterText: '',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions,
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 14  REPAYMENTS AND SETTLEMENT
// =============================================================================

/// Opens the repayment form for a new repayment, or to amend an existing one.
Future<void> showRepaymentSheet(
  BuildContext context, {
  required String loanId,
  String? repaymentId,
  bool fullBalance = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final message = await showTenorSheet<String>(
    context,
    builder: (_) => RepaymentSheet(
      loanId: loanId,
      repaymentId: repaymentId,
      fullBalance: fullBalance,
    ),
  );
  if (message != null) Notice.showOn(messenger, message, success: true);
}

class RepaymentSheet extends StatefulWidget {
  const RepaymentSheet({
    super.key,
    required this.loanId,
    this.repaymentId,
    this.fullBalance = false,
  });

  final String loanId;
  final String? repaymentId;

  /// Pre-fills the whole remaining balance, for settling in one payment.
  final bool fullBalance;

  @override
  State<RepaymentSheet> createState() => _RepaymentSheetState();
}

class _RepaymentSheetState extends State<RepaymentSheet> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _reference = TextEditingController();
  final TextEditingController _notes = TextEditingController();
  late DateTime _paidOn;
  PaymentMethod _method = PaymentMethod.cash;
  bool _loaded = false;
  bool _submitted = false;
  bool _saving = false;
  String? _error;

  /// The amount of the repayment being amended, which is added back to the
  /// balance when working out how much may be entered.
  int _editingAmount = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final app = context.app;
    _paidOn = app.today;
    final existing = app.repayment(widget.repaymentId);
    if (existing != null) {
      _editingAmount = existing.amount;
      _amount.text = Money.plain(existing.amount, trimZeroFraction: true);
      _reference.text = existing.reference;
      _notes.text = existing.notes;
      _paidOn = existing.paidOn;
      _method = existing.method;
    } else if (widget.fullBalance) {
      final s = app.loan(widget.loanId);
      if (s != null) {
        _amount.text = Money.plain(s.outstanding, trimZeroFraction: true);
      }
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _notes.dispose();
    super.dispose();
  }

  String? _validateAmount(String? value, int room) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return 'Enter the amount received.';
    final minor = Money.parse(text);
    if (minor == null) return 'Enter a number such as 250 or 250.75.';
    if (minor <= 0) return 'The repayment must be greater than zero.';
    if (minor > room) {
      return 'This is more than the remaining balance of ${context.app.money(room)}.';
    }
    return null;
  }

  Future<void> _save(LoanSnapshot s, int room) async {
    if (_saving) return;
    final app = context.app;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (!(_form.currentState?.validate() ?? false)) return;
    final amount = Money.parse(_amount.text);
    if (amount == null) return;
    final draft = RepaymentDraft(
      amount: amount,
      paidOn: _paidOn,
      method: _method,
      reference: _reference.text,
      notes: _notes.text,
    );
    final editingId = widget.repaymentId;

    if (app.settings.reviewRepayment) {
      final ok = await confirm(
        context,
        title: editingId == null
            ? 'Record this repayment?'
            : 'Save these changes?',
        message:
            '${app.money(amount)} from ${s.loan.borrower} on ${app.date(_paidOn)}, '
            '${_method.label.toLowerCase()}.\n\n'
            '${amount == room ? 'This settles the loan.' : 'Balance afterwards: ${app.money(room - amount)}.'}',
        confirmLabel: editingId == null ? 'Record' : 'Save',
        cancelLabel: 'Review',
      );
      if (!ok || !mounted) return;
    }

    setState(() => _saving = true);
    try {
      String message;
      if (editingId == null) {
        final settled = await app.addRepayment(widget.loanId, draft);
        message = settled
            ? 'Loan ${s.id} settled — repaid in full'
            : '${app.money(amount)} recorded from ${s.loan.borrower}';
      } else {
        await app.updateRepayment(editingId, draft);
        message = 'Repayment updated';
      }
      if (!mounted) return;
      HapticFeedback.lightImpact();
      Navigator.of(context).pop(message);
    } on LedgerException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.pal;
    final t = context.typo;
    final s = app.loan(widget.loanId);
    final editing = widget.repaymentId != null;
    final gone =
        s == null ||
        (editing && app.repayment(widget.repaymentId) == null && !_saving);
    if (gone) {
      return SheetFrame(
        title: editing ? 'Repayment not found' : 'Loan not found',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'This record was removed while the form was open.',
              style: t.body,
            ),
            const SizedBox(height: 20),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    }

    final currency = app.currency;
    final room = s.outstanding + _editingAmount;
    final typed = Money.parse(_amount.text);
    final String afterLine;
    if (typed == null || typed <= 0) {
      afterLine = 'Remaining balance ${app.money(room)}';
    } else if (typed > room) {
      afterLine = 'More than the ${app.money(room)} remaining';
    } else if (typed == room) {
      afterLine = 'This settles the loan in full';
    } else {
      afterLine = 'Balance afterwards ${app.money(room - typed)}';
    }

    return SheetFrame(
      title: editing ? 'Amend repayment' : 'Record repayment',
      subtitle: '${s.loan.borrower} · ${s.id}',
      child: Form(
        key: _form,
        autovalidateMode: _submitted
            ? AutovalidateMode.onUserInteraction
            : AutovalidateMode.disabled,
        onChanged: () => setState(() {}),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: TextFormField(
                    controller: _amount,
                    autofocus: !editing && !widget.fullBalance,
                    keyboardType: TextInputType.numberWithOptions(
                      decimal: currency.decimals > 0,
                    ),
                    textInputAction: TextInputAction.done,
                    inputFormatters: <TextInputFormatter>[
                      AmountInputFormatter(decimals: currency.decimals),
                    ],
                    style: t.figureSerif.copyWith(fontSize: 24),
                    decoration: InputDecoration(
                      labelText: 'Amount received',
                      prefixText: '${currency.symbol} ',
                      hintText: currency.decimals > 0 ? '0.00' : '0',
                      hintStyle: t.figureSerif.copyWith(
                        fontSize: 24,
                        color: p.inkFaint,
                      ),
                      helperText: afterLine,
                    ),
                    validator: (String? v) => _validateAmount(v, room),
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: TextButton(
                    onPressed: () => setState(() {
                      _amount.text = Money.plain(room, trimZeroFraction: true);
                    }),
                    child: const Text('Full balance'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            DateField(
              label: 'Payment date',
              value: app.date(_paidOn),
              onTap: () async {
                final picked = await pickDate(
                  context,
                  initial: _paidOn,
                  first: s.loan.issuedOn,
                  last: app.today,
                  help: 'PAYMENT DATE',
                );
                if (picked != null && mounted) setState(() => _paidOn = picked);
              },
            ),
            const SizedBox(height: 20),
            const Overline('Payment method'),
            const SizedBox(height: 6),
            Semantics(
              container: true,
              label: 'Payment method',
              child: Wrap(
                spacing: 8,
                children: <Widget>[
                  for (final m in PaymentMethod.values)
                    FilterTab(
                      label: m.label,
                      selected: m == _method,
                      onTap: () => setState(() => _method = m),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            TextFormField(
              controller: _reference,
              textInputAction: TextInputAction.next,
              maxLength: 60,
              decoration: const InputDecoration(
                labelText: 'Transaction reference',
                hintText: 'Optional',
                counterText: '',
              ),
            ),
            const SizedBox(height: 18),
            TextFormField(
              controller: _notes,
              textCapitalization: TextCapitalization.sentences,
              minLines: 1,
              maxLines: 3,
              maxLength: 240,
              decoration: const InputDecoration(
                labelText: 'Notes',
                hintText: 'Optional',
                counterText: '',
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 18),
              ErrorLine(_error!),
            ],
            const SizedBox(height: 24),
            Row(
              children: <Widget>[
                OutlinedButton(
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _saving ? null : () => _save(s, room),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _saving
                            ? 'Saving…'
                            : (editing ? 'Save changes' : 'Record repayment'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (app.storageNotice != null) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                'Temporary storage: this will be lost when the app closes.',
                style: t.caption.copyWith(color: p.alertInk),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

enum _RepaymentChoice { amend, remove }

/// Shows one repayment in full, with the actions that can be taken on it.
Future<void> showRepaymentOptions(
  BuildContext context, {
  required String repaymentId,
}) async {
  final app = context.app;
  final choice = await showTenorSheet<_RepaymentChoice>(
    context,
    builder: (BuildContext context) {
      final app = context.app;
      final t = context.typo;
      final r = app.repayment(repaymentId);
      if (r == null) {
        return SheetFrame(
          title: 'Repayment removed',
          child: Text(
            'This repayment is no longer in the ledger.',
            style: t.body,
          ),
        );
      }
      return SheetFrame(
        title: 'Repayment',
        subtitle:
            '${app.loan(r.loanId)?.loan.borrower ?? 'Unknown borrower'} · ${r.loanId}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(app.money(r.amount), style: t.hero.copyWith(fontSize: 32)),
            const SizedBox(height: 14),
            Divider(color: context.pal.ruleStrong),
            DefinitionRow('Payment date', app.date(r.paidOn)),
            DefinitionRow('Method', r.method.label),
            DefinitionRow('Reference', r.reference.isEmpty ? '—' : r.reference),
            DefinitionRow('Notes', r.notes.isEmpty ? '—' : r.notes),
            DefinitionRow(
              'Recorded',
              '${app.date(r.createdAt)}, ${Dates.time(r.createdAt)}',
            ),
            DefinitionRow('Transaction ID', r.id),
            const SizedBox(height: 22),
            OutlinedButton(
              onPressed: () =>
                  Navigator.of(context).pop(_RepaymentChoice.amend),
              child: const Text('Amend repayment'),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () =>
                  Navigator.of(context).pop(_RepaymentChoice.remove),
              style: TextButton.styleFrom(
                foregroundColor: context.pal.alertInk,
              ),
              child: const Text('Remove repayment'),
            ),
          ],
        ),
      );
    },
  );
  if (choice == null || !context.mounted) return;
  final r = app.repayment(repaymentId);
  if (r == null) {
    Notice.error(context, 'This repayment was already removed.');
    return;
  }
  switch (choice) {
    case _RepaymentChoice.amend:
      await showRepaymentSheet(context, loanId: r.loanId, repaymentId: r.id);
    case _RepaymentChoice.remove:
      if (app.settings.confirmRepaymentRemoval) {
        final s = app.loan(r.loanId);
        final ok = await confirm(
          context,
          title: 'Remove this repayment?',
          message:
              'The ${app.money(r.amount)} received on ${app.date(r.paidOn)} will no longer count'
              '${s == null ? '.' : ', and the balance will rise to ${app.money(s.outstanding + r.amount + s.waived)}.'}',
          confirmLabel: 'Remove',
          destructive: true,
        );
        if (!ok || !context.mounted) return;
      }
      await runGuarded(
        context,
        () => app.deleteRepayment(r.id),
        success: 'Repayment removed',
      );
  }
}

enum _SettleChoice { payInFull, writeOff }

/// Settling means the balance reaches zero: either it is paid, or forgiven.
Future<void> showSettleSheet(
  BuildContext context, {
  required String loanId,
}) async {
  final app = context.app;
  final choice = await showTenorSheet<_SettleChoice>(
    context,
    builder: (BuildContext context) {
      final app = context.app;
      final t = context.typo;
      final s = app.loan(loanId);
      if (s == null || !s.isOpen) {
        return SheetFrame(
          title: 'Nothing to settle',
          child: Text('This loan has no open balance.', style: t.body),
        );
      }
      return SheetFrame(
        title: 'Mark as settled',
        subtitle: '${s.loan.borrower} still owes ${app.money(s.outstanding)}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ActionTile(
              title: 'The balance was paid',
              message:
                  'Record a final repayment of ${app.money(s.outstanding)}. '
                  'The loan settles as soon as it is saved.',
              onTap: () => Navigator.of(context).pop(_SettleChoice.payInFull),
            ),
            ActionTile(
              title: 'Write off the balance',
              message:
                  'Close the loan without receiving the remaining ${app.money(s.outstanding)}. '
                  'It can be reopened later.',
              onTap: () => Navigator.of(context).pop(_SettleChoice.writeOff),
            ),
          ],
        ),
      );
    },
  );
  if (choice == null || !context.mounted) return;
  final s = app.loan(loanId);
  if (s == null) return;
  switch (choice) {
    case _SettleChoice.payInFull:
      await showRepaymentSheet(context, loanId: loanId, fullBalance: true);
    case _SettleChoice.writeOff:
      final ok = await confirm(
        context,
        title: 'Write off ${app.money(s.outstanding)}?',
        message:
            'Loan ${s.id} will be settled and ${app.money(s.outstanding)} recorded as written off. '
            'No repayment is created.',
        confirmLabel: 'Write off',
        destructive: true,
      );
      if (!ok || !context.mounted) return;
      await runGuarded(
        context,
        () => app.writeOffLoan(loanId),
        success:
            'Loan ${s.id} settled — ${app.money(s.outstanding)} written off',
      );
  }
}

// =============================================================================
// 15  ACTIVITY
// =============================================================================

/// How an activity entry reads in a list and in its detail sheet.
abstract final class ActivityText {
  static String detail(ActivityEvent e, AppController app) {
    final previous = e.previousAmount;
    final amount = e.amount;
    return switch (e.type) {
      ActivityType.loanCreated => e.note.isEmpty ? 'Principal lent' : e.note,
      ActivityType.loanUpdated =>
        previous == null ? e.note : '${e.note} · was ${app.money(previous)}',
      ActivityType.repayment => e.note,
      ActivityType.repaymentAmended =>
        previous == null ? e.note : '${e.note} · was ${app.money(previous)}',
      ActivityType.repaymentRemoved => e.note,
      ActivityType.loanSettled =>
        previous == null
            ? 'Repaid in full'
            : '${app.money(previous)} written off',
      ActivityType.loanReopened =>
        amount == null
            ? 'Balance outstanding again'
            : '${app.money(amount)} outstanding again',
      ActivityType.loanDeleted => e.note,
    };
  }

  /// The figure shown at the end of a row; empty when the entry has none.
  static String amount(ActivityEvent e, AppController app) {
    final amount = e.amount;
    if (amount == null) return '';
    return switch (e.type) {
      ActivityType.repayment => '+${app.money(amount)}',
      ActivityType.repaymentRemoved => '\u2212${app.money(amount)}',
      ActivityType.loanReopened || ActivityType.loanSettled => '',
      _ => app.money(amount),
    };
  }

  static String day(DateTime d, AppController app) {
    final diff = Dates.daysBetween(d, app.today);
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    if (diff == -1) return 'Tomorrow';
    return d.year == app.today.year
        ? Dates.long(d)
        : '${Dates.long(d)} ${d.year}';
  }
}

class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key});

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  final TextEditingController _search = TextEditingController();
  String _query = '';
  ActivityFilter _filter = ActivityFilter.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.pal;
    final all = app.eventCount;
    final events = app.queryEvents(query: _query, filter: _filter);
    final totals = app.totalsFor(events);
    final narrowed = _query.trim().isNotEmpty || _filter != ActivityFilter.all;

    // Flatten into day headings followed by that day's entries.
    final items = <Object>[];
    final received = <DateTime, int>{};
    DateTime? current;
    for (final e in events) {
      final day = Dates.dateOnly(e.at);
      if (day != current) {
        current = day;
        items.add(day);
      }
      if (e.type == ActivityType.repayment && !e.voided) {
        received[day] = (received[day] ?? 0) + (e.amount ?? 0);
      }
      items.add(e);
    }

    return ContentFrame(
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ScreenHeader(
                  overline: all == 0
                      ? 'Nothing logged'
                      : '${plural(all, 'entry', 'entries')} logged',
                  title: 'Activity',
                ),
                if (all > 0) ...<Widget>[
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      AppInfo.gutter,
                      22,
                      AppInfo.gutter,
                      0,
                    ),
                    child: Column(
                      children: <Widget>[
                        Divider(color: p.rule),
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              Expanded(
                                child: FigureCell(
                                  label: 'Received',
                                  value: totals.received,
                                  caption: narrowed
                                      ? 'Repayments in this view'
                                      : 'All repayments',
                                ),
                              ),
                              VerticalDivider(color: p.rule, width: 1),
                              Expanded(
                                child: FigureCell(
                                  label: 'Lent',
                                  value: totals.lent,
                                  caption: narrowed
                                      ? 'Loans in this view'
                                      : 'All loans handed over',
                                  inset: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Divider(color: p.rule),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      AppInfo.gutter,
                      14,
                      AppInfo.gutter,
                      0,
                    ),
                    child: SearchField(
                      controller: _search,
                      hint: 'Search borrower, loan ID or reference',
                      onChanged: (String v) => setState(() => _query = v),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilterBar<ActivityFilter>(
                    values: ActivityFilter.values,
                    selected: _filter,
                    labelOf: (ActivityFilter f) => f.label,
                    onSelected: (ActivityFilter f) =>
                        setState(() => _filter = f),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      AppInfo.gutter,
                      12,
                      AppInfo.gutter,
                      0,
                    ),
                    child: Text(
                      narrowed
                          ? '${plural(totals.entries, 'entry', 'entries')} of $all shown'
                          : 'Newest first',
                      style: context.typo.caption,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (all == 0)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                glyph: EmptyGlyph.receipt,
                title: 'No activity yet',
                message:
                    'Every loan, repayment, change and settlement is logged here '
                    'automatically as it happens.',
                actionLabel: 'Add a loan',
                onAction: () => Go.newLoan(context),
              ),
            )
          else if (events.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                key: ValueKey<String>('none-$_filter-${_query.isEmpty}'),
                glyph: EmptyGlyph.search,
                title: 'No entries match',
                message: _query.trim().isEmpty
                    ? 'Nothing of this kind has been logged yet.'
                    : 'Nothing in the log matches “${_query.trim()}”.',
                actionLabel: 'Show all activity',
                onAction: () {
                  _search.clear();
                  setState(() {
                    _query = '';
                    _filter = ActivityFilter.all;
                  });
                },
              ),
            )
          else
            SliverList.builder(
              itemCount: items.length,
              itemBuilder: (BuildContext context, int i) {
                final item = items[i];
                if (item is DateTime) {
                  return _DayHeading(day: item, received: received[item] ?? 0);
                }
                final e = item as ActivityEvent;
                return Entrance(
                  key: ValueKey<String>(e.id),
                  order: math.min(i, 6),
                  child: _ActivityRow(event: e),
                );
              },
            ),
          const SliverPadding(padding: EdgeInsets.only(bottom: 48)),
        ],
      ),
    );
  }
}

class _DayHeading extends StatelessWidget {
  const _DayHeading({required this.day, required this.received});

  final DateTime day;
  final int received;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.pal;
    final t = context.typo;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppInfo.gutter,
        26,
        AppInfo.gutter,
        0,
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Semantics(
                  header: true,
                  child: Overline(ActivityText.day(day, app), color: p.ink),
                ),
              ),
              if (received > 0)
                Text(
                  '+${app.money(received)} received',
                  style: t.caption.copyWith(color: p.accent),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Divider(color: p.ruleStrong),
        ],
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.event});

  final ActivityEvent event;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.pal;
    final t = context.typo;
    final e = event;
    final amount = ActivityText.amount(e, app);
    final detail = ActivityText.detail(e, app);
    final income = e.type == ActivityType.repayment && !e.voided;
    return Semantics(
      button: true,
      container: true,
      onTap: () => showActivityDetail(context, e),
      label:
          '${e.type.label}, ${e.borrower}, loan ${e.loanId}. '
          '${amount.isEmpty ? '' : '$amount. '}$detail. '
          '${e.voided ? 'Record deleted, not counted. ' : ''}Opens details.',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => showActivityDetail(context, e),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            AppInfo.gutter,
            12,
            AppInfo.gutter,
            0,
          ),
          child: Column(
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Overline(e.type.label, color: income ? p.accent : null),
                        const SizedBox(height: 4),
                        Text(
                          e.borrower.isEmpty ? 'Unknown borrower' : e.borrower,
                          style: t.name.copyWith(fontSize: 16.5),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 1),
                        Text(
                          detail.isEmpty ? e.loanId : '${e.loanId} · $detail',
                          style: t.caption,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  EndFigure(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        if (amount.isNotEmpty)
                          Text(
                            amount,
                            style: t.figure.copyWith(
                              color: e.voided
                                  ? p.inkFaint
                                  : (income ? p.accent : p.ink),
                              decoration: e.voided
                                  ? TextDecoration.lineThrough
                                  : null,
                              decorationColor: p.inkFaint,
                            ),
                          ),
                        const SizedBox(height: 3),
                        Text(
                          e.voided ? 'Record deleted' : Dates.time(e.at),
                          style: t.caption,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Divider(color: p.rule),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showActivityDetail(BuildContext context, ActivityEvent e) async {
  final open = await showTenorSheet<bool>(
    context,
    builder: (BuildContext context) {
      final app = context.app;
      final p = context.pal;
      final t = context.typo;
      final amount = e.amount;
      final previous = e.previousAmount;
      final payment = app.repayment(e.repaymentId);
      final loanExists = app.loan(e.loanId) != null;
      final detail = ActivityText.detail(e, app);
      return SheetFrame(
        title: e.type.label,
        subtitle: e.borrower.isEmpty ? e.loanId : '${e.borrower} · ${e.loanId}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Divider(color: p.ruleStrong),
            DefinitionRow('Date', '${app.date(e.at)}, ${Dates.time(e.at)}'),
            if (amount != null)
              DefinitionRow(
                switch (e.type) {
                  ActivityType.loanCreated ||
                  ActivityType.loanDeleted => 'Principal',
                  ActivityType.loanUpdated => 'New principal',
                  ActivityType.loanReopened => 'Outstanding again',
                  _ => 'Amount',
                },
                app.money(amount),
                strong: true,
              ),
            if (previous != null)
              DefinitionRow(switch (e.type) {
                ActivityType.loanSettled => 'Written off',
                ActivityType.loanDeleted => 'Repayments removed',
                _ => 'Previously',
              }, app.money(previous)),
            if (payment != null) ...<Widget>[
              DefinitionRow('Method', payment.method.label),
              if (payment.reference.isNotEmpty)
                DefinitionRow('Reference', payment.reference),
              if (payment.notes.isNotEmpty)
                DefinitionRow('Notes', payment.notes),
            ],
            if (detail.isNotEmpty) DefinitionRow('Detail', detail),
            DefinitionRow(
              'In totals',
              e.voided
                  ? 'No — the record it describes was deleted'
                  : switch (e.type) {
                      ActivityType.repayment => 'Yes — counted as received',
                      ActivityType.loanCreated =>
                        'Yes — counted once the loan is active',
                      _ => 'Not a money movement',
                    },
            ),
            const SizedBox(height: 22),
            if (loanExists)
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text('Open loan ${e.loanId}'),
              )
            else
              Text(
                'Loan ${e.loanId} has been deleted, so it can no longer be opened.',
                style: t.caption,
              ),
          ],
        ),
      );
    },
  );
  if (open == true && context.mounted) await Go.loan(context, e.loanId);
}

// =============================================================================
// 16  REMINDERS
// =============================================================================

/// Every open loan in order of urgency. These are in-app reminders: nothing
/// here schedules or sends an operating-system notification.
class RemindersScreen extends StatelessWidget {
  const RemindersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.pal;
    final t = context.typo;
    final lead = app.settings.leadDays;
    final open = app.deadlines;
    List<LoanSnapshot> of(Urgency u) =>
        open.where((LoanSnapshot s) => s.urgency(lead) == u).toList();
    final groups = <(String, List<LoanSnapshot>)>[
      ('Overdue', of(Urgency.overdue)),
      ('Due today', of(Urgency.today)),
      ('Due within ${plural(lead, 'day')}', of(Urgency.soon)),
      ('Later', of(Urgency.later)),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('DEADLINES')),
      body: ContentFrame(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 40),
          children: <Widget>[
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                AppInfo.gutter,
                22,
                AppInfo.gutter,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Semantics(
                    header: true,
                    child: Text('Deadlines', style: t.title),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    open.isEmpty
                        ? 'No loan is waiting on a due date.'
                        : '${plural(open.length, 'open loan')}, most pressing first.',
                    style: t.secondary,
                  ),
                ],
              ),
            ),
            if (open.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 28),
                child: EmptyState(
                  glyph: EmptyGlyph.calendar,
                  title: 'No deadlines to watch',
                  message:
                      'Active loans appear here with the days left until they fall due, '
                      'and move to the top once they are late.',
                  actionLabel: 'Add a loan',
                  onAction: () => Go.newLoan(context),
                ),
              )
            else
              for (final (String title, List<LoanSnapshot> items) in groups)
                if (items.isNotEmpty) ...<Widget>[
                  SectionHeader(title, count: items.length),
                  for (final s in items)
                    DeadlineRow(key: ValueKey<String>(s.id), snapshot: s),
                ],
            const SectionHeader('Reminder preferences'),
            const ReminderPreferences(),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                AppInfo.gutter,
                14,
                AppInfo.gutter,
                0,
              ),
              child: Text(
                'Reminders appear inside Tenor: a count on the bell and a notice on Overview. '
                'Tenor does not schedule or send system notifications, so nothing will alert '
                'you while the app is closed.',
                style: t.caption.copyWith(color: p.inkMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The reminder controls, shared by Settings and the Deadlines screen.
class ReminderPreferences extends StatelessWidget {
  const ReminderPreferences({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = app.settings;
    return Column(
      children: <Widget>[
        SwitchRow(
          title: 'In-app reminders',
          subtitle: 'A count on the bell and a notice on Overview',
          value: s.remindersOn,
          onChanged: (bool v) => app.updateSettings(
            s.copyWith(remindersOn: v, reminderDismissedOn: ''),
          ),
        ),
        SettingRow(
          title: 'Remind me',
          value: '${plural(s.leadDays, 'day')} before',
          enabled: s.remindersOn,
          onTap: () async {
            final picked = await showOptionSheet<int>(
              context,
              title: 'Remind me before a due date',
              options: <SheetOption<int>>[
                for (final d in AppSettings.leadDayChoices)
                  SheetOption<int>(
                    d,
                    '${plural(d, 'day')} before',
                    d == 1 ? 'The day before only' : null,
                  ),
              ],
              selected: s.leadDays,
              footnote: 'This also sets what counts as “due soon” throughout the app.',
            );
            if (picked != null) {
              await app.updateSettings(
                app.settings.copyWith(
                  leadDays: picked,
                  reminderDismissedOn: '',
                ),
              );
            }
          },
        ),
        SwitchRow(
          title: 'Include overdue loans',
          subtitle: 'Keep reminding until a late loan is settled',
          value: s.remindOverdue,
          enabled: s.remindersOn,
          onChanged: (bool v) => app.updateSettings(
            s.copyWith(remindOverdue: v, reminderDismissedOn: ''),
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// 17  SETTINGS AND DATA MANAGEMENT
// =============================================================================

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static Rect? _originOf(BuildContext context) {
    final box = context.findRenderObject();
    return box is RenderBox && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
  }

  Future<void> _pickCurrency(BuildContext context, AppController app) async {
    final picked = await showOptionSheet<AppCurrency>(
      context,
      title: 'Display currency',
      options: <SheetOption<AppCurrency>>[
        for (final c in AppCurrency.values)
          SheetOption<AppCurrency>(
            c,
            '${c.label} (${c.code})',
            'Shown as ${Money.format(125050, c)}',
          ),
      ],
      selected: app.currency,
      footnote:
          'This changes how amounts are labelled. No exchange rate is applied: '
          '1,250.50 stays 1,250.50 in whichever currency you choose.',
    );
    if (picked != null) {
      await app.updateSettings(app.settings.copyWith(currency: picked));
    }
  }

  Future<void> _pickDateStyle(BuildContext context, AppController app) async {
    final picked = await showOptionSheet<DateStyle>(
      context,
      title: 'Date format',
      options: <SheetOption<DateStyle>>[
        for (final d in DateStyle.values)
          SheetOption<DateStyle>(d, Dates.format(app.today, d), d.label),
      ],
      selected: app.settings.dateStyle,
    );
    if (picked != null) {
      await app.updateSettings(app.settings.copyWith(dateStyle: picked));
    }
  }

  Future<void> _exportCsv(BuildContext context, AppController app) async {
    final export = app.buildCsv();
    if (export.loanRows == 0) {
      Notice.info(context, 'There are no loans to export yet.');
      return;
    }
    List<StoredFile> files = const <StoredFile>[];
    try {
      files = await app.writeCsvFiles(export);
    } catch (error) {
      debugPrint('Tenor: CSV files could not be written ($error)');
    }
    if (!context.mounted) return;
    await showTenorSheet<void>(
      context,
      builder: (_) => _FilesSheet(
        title: 'CSV export',
        summary:
            '${plural(export.loanRows, 'loan')} and ${plural(export.repaymentRows, 'repayment')}, '
            'amounts in ${app.currency.code}.',
        files: files,
        text: export.combined,
        mimeType: 'text/csv',
        shareSubject: 'Tenor loan records (CSV)',
        copyLabel: 'Copy CSV text',
        copied: 'CSV text copied to the clipboard',
      ),
    );
  }

  Future<void> _backup(BuildContext context, AppController app) async {
    final text = app.buildBackup();
    List<StoredFile> files = const <StoredFile>[];
    try {
      files = <StoredFile>[await app.writeBackup()];
    } catch (error) {
      debugPrint('Tenor: backup file could not be written ($error)');
    }
    if (!context.mounted) return;
    await showTenorSheet<void>(
      context,
      builder: (_) => _FilesSheet(
        title: 'Backup',
        summary:
            '${plural(app.loans.length, 'loan')}, ${plural(app.repaymentCount, 'repayment')} and '
            '${plural(app.eventCount, 'activity entry', 'activity entries')}.',
        files: files,
        text: text,
        mimeType: 'application/json',
        shareSubject: 'Tenor backup',
        copyLabel: 'Copy backup text',
        copied: 'Backup text copied to the clipboard',
        footnote:
            'Keep a copy somewhere other than this device. To restore, choose the file '
            'under Restore from backup, or paste the backup text there.',
      ),
    );
  }

  Future<void> _samples(BuildContext context, AppController app) async {
    if (app.hasSampleData) {
      final ok = await confirm(
        context,
        title: 'Reset sample records?',
        message:
            'The sample loans return to their original state, undoing any changes made to '
            'them. Loans you added yourself are not touched.',
        confirmLabel: 'Reset samples',
      );
      if (!ok || !context.mounted) return;
      await runGuarded(
        context,
        app.loadSampleData,
        success: 'Sample records reset',
      );
    } else {
      await runGuarded(
        context,
        app.loadSampleData,
        success: 'Sample records added',
      );
    }
  }

  Future<void> _removeSamples(BuildContext context, AppController app) async {
    final ok = await confirm(
      context,
      title: 'Remove sample records?',
      message:
          'The sample loans, their repayments and their activity entries will be deleted. '
          'Loans you added yourself are not touched.',
      confirmLabel: 'Remove samples',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await runGuarded(
      context,
      app.removeSampleData,
      success: 'Sample records removed',
    );
  }

  Future<void> _clear(BuildContext context, AppController app) async {
    if (!app.hasLoans && app.eventCount == 0) {
      Notice.info(context, 'There is no data to clear.');
      return;
    }
    final ok = await confirm(
      context,
      title: 'Clear all data?',
      message:
          '${plural(app.loans.length, 'loan')}, ${plural(app.repaymentCount, 'repayment')} and the '
          'whole activity log will be permanently deleted from this device. Your preferences '
          'are kept.\n\nThis cannot be undone — make a backup first if you may need these records.',
      confirmLabel: 'Clear everything',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await runGuarded(context, app.clearAllData, success: 'All data cleared');
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = app.settings;
    final t = context.typo;
    final p = context.pal;

    Widget note(String text) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppInfo.gutter,
        10,
        AppInfo.gutter,
        0,
      ),
      child: Text(text, style: t.caption),
    );

    return ContentFrame(
      child: ListView(
        padding: const EdgeInsets.only(bottom: 56),
        children: <Widget>[
          const ScreenHeader(
            overline: '${AppInfo.name} ${AppInfo.version}',
            title: 'Settings',
          ),
          if (app.storageNotice != null)
            NoticeStrip(message: app.storageNotice!, alert: true),
          if (app.preferencesNotice != null)
            NoticeStrip(message: app.preferencesNotice!, alert: true),

          const SettingsSection('Appearance'),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppInfo.gutter,
              16,
              AppInfo.gutter,
              0,
            ),
            child: ChoiceBar<ThemeMode>(
              semanticLabel: 'Theme',
              values: const <ThemeMode>[
                ThemeMode.system,
                ThemeMode.light,
                ThemeMode.dark,
              ],
              selected: s.themeMode,
              labelOf: (ThemeMode m) => switch (m) {
                ThemeMode.system => 'System',
                ThemeMode.light => 'Light',
                ThemeMode.dark => 'Dark',
              },
              onSelected: (ThemeMode m) =>
                  app.updateSettings(s.copyWith(themeMode: m)),
            ),
          ),
          note(
            s.themeMode == ThemeMode.system
                ? 'Follows the light or dark setting of this device.'
                : 'Stays ${s.themeMode == ThemeMode.light ? 'light' : 'dark'} whatever the device setting.',
          ),

          const SettingsSection('Currency'),
          SettingRow(
            title: 'Display currency',
            value: '${app.currency.label} (${app.currency.code})',
            onTap: () => _pickCurrency(context, app),
          ),
          note(
            'Changes the label on amounts only. Figures are never converted.',
          ),

          const SettingsSection('Reminders'),
          const ReminderPreferences(),
          note(
            'Reminders are shown inside Tenor only. No system notifications are sent.',
          ),

          const SettingsSection('Lists and dates'),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppInfo.gutter,
              16,
              AppInfo.gutter,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('List density', style: t.body),
                const SizedBox(height: 10),
                ChoiceBar<ListDensity>(
                  semanticLabel: 'List density',
                  values: ListDensity.values,
                  selected: s.density,
                  labelOf: (ListDensity d) => d.label,
                  onSelected: (ListDensity d) =>
                      app.updateSettings(s.copyWith(density: d)),
                ),
              ],
            ),
          ),
          note(
            s.density == ListDensity.compact
                ? 'Loans take three tight lines each, so more fit on screen.'
                : 'Loans are set out with labelled figures and room to read.',
          ),
          const SizedBox(height: 8),
          SettingRow(
            title: 'Date format',
            value: Dates.format(app.today, s.dateStyle),
            onTap: () => _pickDateStyle(context, app),
          ),

          const SettingsSection('Confirmations'),
          SwitchRow(
            title: 'Review repayments before saving',
            subtitle:
                'Show the amount and resulting balance for one last check',
            value: s.reviewRepayment,
            onChanged: (bool v) =>
                app.updateSettings(s.copyWith(reviewRepayment: v)),
          ),
          SwitchRow(
            title: 'Confirm before removing a repayment',
            value: s.confirmRepaymentRemoval,
            onChanged: (bool v) =>
                app.updateSettings(s.copyWith(confirmRepaymentRemoval: v)),
          ),
          SwitchRow(
            title: 'Warn before discarding unsaved changes',
            value: s.confirmDiscard,
            onChanged: (bool v) =>
                app.updateSettings(s.copyWith(confirmDiscard: v)),
          ),
          note(
            'Deleting a loan, writing off a balance and clearing data always ask first.',
          ),

          const SettingsSection('Data'),
          Builder(
            builder: (BuildContext context) => SettingRow(
              title: 'Export to CSV',
              subtitle: 'Loans and repayments as two spreadsheet files',
              onTap: () => _exportCsv(context, app),
            ),
          ),
          SettingRow(
            title: 'Back up',
            subtitle: 'Save every record to one file',
            onTap: () => _backup(context, app),
          ),
          SettingRow(
            title: 'Restore from backup',
            subtitle: 'Replace what is here with a saved backup',
            onTap: () => Go.page(context, const RestoreScreen()),
          ),
          SettingRow(
            title: app.hasSampleData
                ? 'Reset sample records'
                : 'Load sample records',
            subtitle: app.hasSampleData
                ? 'Put the demonstration loans back as they were'
                : 'Add seven demonstration loans to explore with',
            onTap: () => _samples(context, app),
          ),
          if (app.hasSampleData)
            SettingRow(
              title: 'Remove sample records',
              subtitle: 'Delete the demonstration loans only',
              onTap: () => _removeSamples(context, app),
            ),
          SettingRow(
            title: 'Clear all data',
            subtitle: 'Delete every loan, repayment and activity entry',
            destructive: true,
            onTap: () => _clear(context, app),
          ),
          note(
            app.storageIsPersistent
                ? 'Records are stored on this device in a SQLite database. Preferences are stored '
                      'separately and survive clearing data.'
                : 'Records are in temporary storage for this session only.',
          ),

          const SettingsSection('About'),
          SettingRow(
            title: 'About ${AppInfo.name}',
            value: 'Version ${AppInfo.version}',
            onTap: () => Go.page(context, const AboutScreen()),
          ),
          SettingRow(
            title: 'Privacy',
            subtitle: 'What is stored and where it goes',
            onTap: () => Go.page(context, const AboutScreen(privacy: true)),
          ),
          SettingRow(
            title: 'Replay the introduction',
            subtitle: 'See the three opening screens again',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (BuildContext route) => OnboardingScreen(
                  replay: true,
                  onDone: () => Navigator.of(route).pop(),
                ),
              ),
            ),
          ),
          const SizedBox(height: 36),
          Center(
            child: Opacity(opacity: 0.7, child: Wordmark(color: p.inkMuted)),
          ),
        ],
      ),
    );
  }
}

/// Result of an export or backup: where the files went, and ways to take the
/// data elsewhere. Says plainly when files could not be written.
class _FilesSheet extends StatefulWidget {
  const _FilesSheet({
    required this.title,
    required this.summary,
    required this.files,
    required this.text,
    required this.mimeType,
    required this.shareSubject,
    required this.copyLabel,
    required this.copied,
    this.footnote,
  });

  final String title;
  final String summary;
  final List<StoredFile> files;
  final String text;
  final String mimeType;
  final String shareSubject;
  final String copyLabel;
  final String copied;
  final String? footnote;

  @override
  State<_FilesSheet> createState() => _FilesSheetState();
}

class _FilesSheetState extends State<_FilesSheet> {
  bool _sharing = false;
  String? _message;
  bool _failed = false;

  static String _size(int bytes) =>
      bytes < 1024 ? '$bytes bytes' : '${(bytes / 1024).toStringAsFixed(1)} KB';

  Future<void> _share(BuildContext anchor) async {
    if (_sharing) return;
    final app = context.app;
    setState(() => _sharing = true);
    var ok = false;
    try {
      ok = await app.files.share(
        widget.files,
        subject: widget.shareSubject,
        mimeType: widget.mimeType,
        origin: SettingsScreen._originOf(anchor),
      );
    } catch (error) {
      debugPrint('Tenor: share failed ($error)');
    }
    if (!mounted) return;
    setState(() {
      _sharing = false;
      _failed = !ok;
      _message = ok ? null : 'Sharing is not available here. The files are still saved on this device.';
    });
  }

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.text));
      if (!mounted) return;
      setState(() {
        _failed = false;
        _message = widget.copied;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _message = 'The clipboard could not be reached.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    final saved = widget.files.isNotEmpty;
    return SheetFrame(
      title: saved ? '${widget.title} saved' : widget.title,
      subtitle: widget.summary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (saved) ...<Widget>[
            Overline(
              widget.files.length == 1
                  ? 'File on this device'
                  : 'Files on this device',
            ),
            const SizedBox(height: 8),
            Divider(color: p.rule),
            for (final f in widget.files)
              DefinitionRow(_size(f.bytes), f.name, breakAnywhere: true),
            const SizedBox(height: 6),
            Text(
              "Saved in Tenor's documents folder. Use Share to send a copy to Files, email "
              'or another app.',
              style: t.caption,
            ),
          ] else
            ErrorLine(
              'A file could not be written on this device, so nothing was saved. '
              'You can still copy the ${widget.title.toLowerCase()} as text.',
            ),
          if (widget.footnote != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(widget.footnote!, style: t.caption),
          ],
          const SizedBox(height: 22),
          if (saved) ...<Widget>[
            Builder(
              builder: (BuildContext anchor) => FilledButton(
                onPressed: _sharing ? null : () => _share(anchor),
                child: Text(
                  _sharing
                      ? 'Opening…'
                      : (widget.files.length == 1
                            ? 'Share file'
                            : 'Share files'),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton(onPressed: _copy, child: Text(widget.copyLabel)),
          AnimatedSize(
            duration: Motion.of(context, Motion.base),
            alignment: Alignment.topCenter,
            child: _message == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: _failed
                        ? ErrorLine(_message!)
                        : Semantics(
                            liveRegion: true,
                            child: Row(
                              children: <Widget>[
                                AnimatedCheck(color: p.accent),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _message!,
                                    style: t.secondary.copyWith(color: p.ink),
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Restores from a backup file saved on this device, or from pasted text.
class RestoreScreen extends StatefulWidget {
  const RestoreScreen({super.key});

  @override
  State<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends State<RestoreScreen> {
  final TextEditingController _text = TextEditingController();
  List<StoredFile>? _files;
  bool _filesUnavailable = false;
  bool _busy = false;
  String? _error;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_loadFiles());
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _loadFiles() async {
    final app = context.app;
    try {
      final files = await app.files.list(
        FileService.backupsFolder,
        extension: '.json',
      );
      if (mounted) setState(() => _files = files);
    } catch (_) {
      if (mounted) {
        setState(() {
          _files = const <StoredFile>[];
          _filesUnavailable = true;
        });
      }
    }
  }

  Future<void> _fromFile(StoredFile file) async {
    final app = context.app;
    String raw;
    try {
      raw = await app.files.read(file.path);
    } catch (_) {
      if (mounted) setState(() => _error = 'That file could not be read.');
      return;
    }
    await _restore(raw);
  }

  Future<void> _paste() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text ?? '';
      if (!mounted) return;
      if (text.trim().isEmpty) {
        setState(() => _error = 'The clipboard has no text to paste.');
      } else {
        setState(() {
          _text.text = text;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'The clipboard could not be read.');
    }
  }

  Future<void> _restore(String raw) async {
    if (_busy) return;
    final app = context.app;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _error = null);
    final BackupBundle bundle;
    try {
      bundle = BackupCodec.decode(raw);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    final made = bundle.exportedAt;
    final incoming = bundle.data;
    final ok = await confirm(
      context,
      title: 'Restore this backup?',
      message:
          '${made == null ? 'This backup' : 'This backup from ${app.date(made)}, ${Dates.time(made)},'} '
          'holds ${plural(incoming.loans.length, 'loan')} and '
          '${plural(incoming.repayments.length, 'repayment')}'
          '${bundle.currency == null ? '' : ' in ${bundle.currency!.code}'}.\n\n'
          '${app.hasLoans ? 'It will replace the ${plural(app.loans.length, 'loan')} and '
                    '${plural(app.repaymentCount, 'repayment')} currently in Tenor. ' : ''}'
          'This cannot be undone.',
      confirmLabel: 'Restore',
      destructive: app.hasLoans,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await app.restoreBackup(bundle);
      navigator.pop();
      Notice.showOn(
        messenger,
        'Backup restored — ${plural(incoming.loans.length, 'loan')}',
        success: true,
      );
    } on LedgerException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.pal;
    final t = context.typo;
    final files = _files;
    return Scaffold(
      appBar: AppBar(title: const Text('RESTORE')),
      body: ContentFrame(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.only(bottom: 40),
          children: <Widget>[
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                AppInfo.gutter,
                22,
                AppInfo.gutter,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Semantics(
                    header: true,
                    child: Text('Restore from backup', style: t.title),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Restoring replaces every loan, repayment and activity entry with the '
                    'contents of the backup. You will be asked to confirm first.',
                    style: t.secondary,
                  ),
                  AnimatedSize(
                    duration: Motion.of(context, Motion.base),
                    alignment: Alignment.topCenter,
                    child: _error == null
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(top: 18),
                            child: ErrorLine(_error!),
                          ),
                  ),
                ],
              ),
            ),
            const SectionHeader('Backups on this device'),
            if (files == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppInfo.gutter,
                  16,
                  AppInfo.gutter,
                  0,
                ),
                child: Text('Looking for backups…', style: t.secondary),
              )
            else if (files.isEmpty)
              InlineEmpty(
                glyph: EmptyGlyph.receipt,
                title: _filesUnavailable
                    ? 'Files are not available here'
                    : 'No backups saved yet',
                message: _filesUnavailable
                    ? 'This device did not allow Tenor to read its backup folder. Paste the backup '
                          'text below instead.'
                    : 'Backups made with Back up in Settings are listed here. A backup from '
                          'another device can be pasted below.',
              )
            else
              for (final f in files)
                SettingRow(
                  key: ValueKey<String>(f.path),
                  title: '${app.date(f.modified)}, ${Dates.time(f.modified)}',
                  subtitle: '${f.name} · ${_FilesSheetState._size(f.bytes)}',
                  enabled: !_busy,
                  onTap: () => _fromFile(f),
                ),
            const SectionHeader('From backup text'),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppInfo.gutter,
                16,
                AppInfo.gutter,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  TextField(
                    controller: _text,
                    minLines: 3,
                    maxLines: 6,
                    style: t.caption.copyWith(
                      color: p.ink,
                      fontFamily: 'monospace',
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Backup text',
                      hintText: 'Paste the contents of a Tenor backup file',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: <Widget>[
                      OutlinedButton(
                        onPressed: _busy ? null : _paste,
                        child: const Text('Paste'),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: _busy || _text.text.trim().isEmpty
                              ? null
                              : () => _restore(_text.text),
                          child: Text(
                            _busy ? 'Restoring…' : 'Check and restore',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key, this.privacy = false});

  /// Shows the privacy statement instead of the general description.
  final bool privacy;

  static const List<(String, String)> _about = <(String, String)>[
    (
      'What it is',
      'Tenor is a private ledger for money you lend to people you know. It keeps each loan, '
          'every repayment against it, and the dates that matter, and works out the balances '
          'for you.',
    ),
    (
      'How figures are worked out',
      'Interest is a flat rate applied once to the principal, rounded to the nearest hundredth. '
          'The balance of a loan is the principal plus that interest, less every repayment '
          'recorded and anything written off. Amounts are stored as whole hundredths, so sums '
          'are exact.',
    ),
    (
      'Statuses',
      'A pending loan has been agreed but not handed over and is left out of your totals. An '
          'active loan becomes overdue the day after its due date, and settled the moment its '
          'balance reaches zero.',
    ),
    (
      'Currency',
      'The currency setting labels your amounts. Tenor does not know exchange rates and never '
          'converts a figure.',
    ),
  ];

  static const List<(String, String)> _privacy = <(String, String)>[
    (
      'Your records stay on this device',
      'Loans, repayments and the activity log are kept in a database inside the app. '
          'Preferences are kept in the device’s app settings store. There is no account and '
          'no server.',
    ),
    (
      'Nothing is sent anywhere',
      'Tenor makes no network requests. It contains no analytics, advertising or tracking, and '
          'it does not read your contacts, location or anything else on the device.',
    ),
    (
      'Exports and backups',
      'A CSV export or backup is written to the app’s documents folder. It leaves the device '
          'only if you choose Share or copy the text yourself. Backups are plain text and are '
          'not encrypted, so store them somewhere you trust.',
    ),
    (
      'Reminders',
      'Reminders are shown inside the app only. Tenor does not ask for notification permission '
          'and does not send system notifications.',
    ),
    (
      'Removing your data',
      'Clear all data in Settings deletes every record. Uninstalling the app removes '
          'everything it has stored, including saved exports and backups.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    final sections = privacy ? _privacy : _about;
    return Scaffold(
      appBar: AppBar(title: Text(privacy ? 'PRIVACY' : 'ABOUT')),
      body: ContentFrame(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppInfo.gutter,
            28,
            AppInfo.gutter,
            48,
          ),
          children: <Widget>[
            if (!privacy) ...<Widget>[
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: SizedBox.square(
                  dimension: 52,
                  child: ExcludeSemantics(
                    child: CustomPaint(
                      painter: LogoPainter(color: p.accent, progress: 1),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              Semantics(
                header: true,
                child: Text(
                  AppInfo.name,
                  style: t.title.copyWith(fontSize: 34),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${AppInfo.tagline}.',
                style: t.body.copyWith(color: p.inkMuted),
              ),
              const SizedBox(height: 18),
              Divider(color: p.ruleStrong),
              const DefinitionRow('Application', AppInfo.name),
              const DefinitionRow('Version', AppInfo.version),
              const DefinitionRow('Storage', 'On this device only'),
            ] else ...<Widget>[
              Semantics(header: true, child: Text('Privacy', style: t.title)),
              const SizedBox(height: 6),
              Text(
                'In short: what you record here stays here.',
                style: t.body.copyWith(color: p.inkMuted),
              ),
            ],
            for (final (String heading, String body) in sections) ...<Widget>[
              const SizedBox(height: 28),
              Semantics(header: true, child: Text(heading, style: t.heading)),
              const SizedBox(height: 8),
              Text(body, style: t.body.copyWith(height: 1.6)),
            ],
            if (!privacy) ...<Widget>[
              const SizedBox(height: 28),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: () =>
                      Go.page(context, const AboutScreen(privacy: true)),
                  child: const Text('Read the privacy statement'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 18  SHARED COMPONENTS
// =============================================================================

// ---- Layout ----------------------------------------------------------------

/// Centres content and caps its measure on tablets and landscape phones.
class ContentFrame extends StatelessWidget {
  const ContentFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: AppInfo.contentMaxWidth),
      child: child,
    ),
  );
}

class Overline extends StatelessWidget {
  const Overline(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    semanticsLabel: text,
    style: context.typo.overline.copyWith(color: color),
  );
}

class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tone = color ?? context.pal.accent;
    return Semantics(
      label: AppInfo.name,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox.square(
            dimension: 18,
            child: CustomPaint(painter: LogoPainter(color: tone, progress: 1)),
          ),
          const SizedBox(width: 9),
          Text(
            AppInfo.name,
            style: context.typo.heading.copyWith(
              fontSize: 19,
              letterSpacing: 0.4,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// The heading of a top-level section: a small line of context over the name.
class ScreenHeader extends StatelessWidget {
  const ScreenHeader({
    super.key,
    required this.overline,
    required this.title,
    this.trailing,
  });

  final String overline;
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(AppInfo.gutter, 22, 10, 0),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Overline(overline),
              const SizedBox(height: 6),
              Semantics(
                header: true,
                child: Text(title, style: context.typo.title),
              ),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(
    this.title, {
    super.key,
    this.actionLabel,
    this.onAction,
    this.count,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    final label = actionLabel;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(AppInfo.gutter, 30, 0, 0),
      child: Column(
        children: <Widget>[
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text.rich(
                      TextSpan(
                        text: title,
                        children: <InlineSpan>[
                          if (count != null)
                            TextSpan(
                              text: '   $count',
                              style: t.secondary.copyWith(
                                fontFeatures: Typo.tabular,
                              ),
                            ),
                        ],
                      ),
                      style: t.heading,
                    ),
                  ),
                ),
                if (label != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 12),
                    child: TextButton(onPressed: onAction, child: Text(label)),
                  ),
              ],
            ),
          ),
          Divider(color: p.ruleStrong, endIndent: AppInfo.gutter),
        ],
      ),
    );
  }
}

class SettingsSection extends StatelessWidget {
  const SettingsSection(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(
      AppInfo.gutter,
      40,
      AppInfo.gutter,
      0,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(title, style: context.typo.heading),
        ),
        const SizedBox(height: 10),
        Divider(color: context.pal.ruleStrong),
      ],
    ),
  );
}

class FormSection extends StatelessWidget {
  const FormSection(this.title, {super.key, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 38, bottom: 18),
    child: Row(
      children: <Widget>[
        Expanded(
          child: Semantics(
            header: true,
            child: Overline(title, color: context.pal.accent),
          ),
        ),
        if (trailing != null) Text(trailing!, style: context.typo.caption),
      ],
    ),
  );
}

// ---- Figures ---------------------------------------------------------------

/// A money figure that counts to its new value when the ledger changes.
class AnimatedAmount extends StatefulWidget {
  const AnimatedAmount({super.key, required this.value, required this.style});

  final int value;
  final TextStyle style;

  @override
  State<AnimatedAmount> createState() => _AnimatedAmountState();
}

class _AnimatedAmountState extends State<AnimatedAmount>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  );
  late int _from = widget.value;
  bool _started = false;

  int get _shown {
    final t = Curves.easeOutCubic.transform(_c.value);
    return _c.isCompleted
        ? widget.value
        : _from + ((widget.value - _from) * t).round();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context) || widget.value == 0) {
      _c.value = 1;
    } else {
      // First appearance: settle up from 80% rather than spin from zero.
      _from = widget.value - widget.value ~/ 5;
      _c.forward();
    }
  }

  @override
  void didUpdateWidget(AnimatedAmount old) {
    super.didUpdateWidget(old);
    if (old.value == widget.value) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
      return;
    }
    final t = Curves.easeOutCubic.transform(_c.value);
    _from = _c.isCompleted
        ? old.value
        : _from + ((old.value - _from) * t).round();
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return Semantics(
      label: app.money(widget.value),
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _c,
        builder: (BuildContext context, Widget? _) => Text(
          app.money(_shown),
          style: widget.style,
          maxLines: 1,
          softWrap: false,
        ),
      ),
    );
  }
}

/// A labelled headline figure with one line of context beneath it.
class FigureCell extends StatelessWidget {
  const FigureCell({
    super.key,
    required this.label,
    required this.value,
    required this.caption,
    this.inset = false,
  });

  final String label;
  final int value;
  final String caption;
  final bool inset;

  @override
  Widget build(BuildContext context) {
    final t = context.typo;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        inset ? 16 : 0,
        14,
        inset ? 0 : 12,
        14,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Overline(label),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: AnimatedAmount(value: value, style: t.figureSerif),
          ),
          const SizedBox(height: 3),
          Text(caption, style: t.caption),
        ],
      ),
    );
  }
}

/// Holds a trailing figure to a share of the row and scales it down rather
/// than let a very large amount push the row past the edge of the screen.
class EndFigure extends StatelessWidget {
  const EndFigure({super.key, required this.child, this.fraction = 0.5});

  final Widget child;
  final double fraction;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth:
          math.min(MediaQuery.sizeOf(context).width, AppInfo.contentMaxWidth) *
          fraction,
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerEnd,
      child: child,
    ),
  );
}

class Datum extends StatelessWidget {
  const Datum({
    super.key,
    required this.label,
    required this.value,
    this.strong = false,
  });

  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final t = context.typo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Overline(label),
        const SizedBox(height: 3),
        Text(
          value,
          style: t.figure.copyWith(
            fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

/// One line of a definition table: a quiet label and its value.
class DefinitionRow extends StatelessWidget {
  const DefinitionRow(
    this.label,
    this.value, {
    super.key,
    this.detail,
    this.alert = false,
    this.strong = false,
    this.breakAnywhere = false,
  });

  final String label;
  final String value;
  final String? detail;
  final bool alert;
  final bool strong;

  /// For file names and other unbroken strings.
  final bool breakAnywhere;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    final color = alert ? p.alertInk : p.ink;
    return MergeSemantics(
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 96,
                    maxWidth: 140,
                  ),
                  child: Text(label, style: t.secondary),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      Text(
                        breakAnywhere ? value.split('').join('\u200B') : value,
                        textAlign: TextAlign.end,
                        style: (strong ? t.bodyStrong : t.body).copyWith(
                          color: color,
                          fontFeatures: Typo.tabular,
                          height: 1.35,
                        ),
                      ),
                      if (detail != null)
                        Text(
                          detail!,
                          textAlign: TextAlign.end,
                          style: t.caption.copyWith(
                            color: alert ? p.alertInk : p.inkMuted,
                            fontWeight: alert
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(color: p.rule),
        ],
      ),
    );
  }
}

/// A square mark and a word. Terracotta is reserved for overdue.
class StatusMark extends StatelessWidget {
  const StatusMark(this.status, {super.key});

  final LoanStatus status;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final (Color fill, Color border, Color text) = switch (status) {
      LoanStatus.active => (p.accent, p.accent, p.accent),
      LoanStatus.overdue => (p.alert, p.alert, p.alertInk),
      LoanStatus.pending => (Colors.transparent, p.inkMuted, p.inkMuted),
      LoanStatus.settled => (p.sage, p.sage, p.inkMuted),
    };
    return Semantics(
      label: 'Status: ${status.label}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: fill,
              border: Border.all(color: border, width: 1.2),
            ),
          ),
          const SizedBox(width: 7),
          Overline(status.label, color: text),
        ],
      ),
    );
  }
}

/// The rule under a ledger entry, inked as far as the loan has been repaid.
class LedgerRule extends StatelessWidget {
  const LedgerRule({super.key, required this.progress, this.quiet = false});

  final double progress;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: progress.clamp(0.0, 1.0)),
      duration: Motion.of(context, const Duration(milliseconds: 700)),
      curve: Motion.curve,
      builder: (BuildContext context, double value, Widget? _) => CustomPaint(
        size: const Size(double.infinity, 3),
        painter: _RulePainter(
          value: value,
          track: p.rule,
          fill: quiet ? p.sage : p.accent,
          rtl: Directionality.of(context) == TextDirection.rtl,
        ),
      ),
    );
  }
}

enum BarPart { repaid, remaining, writtenOff }

/// Repaid against remaining, drawn to scale. Solid ink is money returned;
/// hatching is money still out; an empty outline is money written off.
class BalanceBar extends StatelessWidget {
  const BalanceBar({
    super.key,
    required this.repaid,
    required this.remaining,
    this.writtenOff = 0,
  });

  final int repaid;
  final int remaining;
  final int writtenOff;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.pal;
    final total = repaid + remaining + writtenOff;
    final repaidShare = total <= 0 ? 0.0 : repaid / total;
    final writtenShare = total <= 0 ? 0.0 : writtenOff / total;
    return Semantics(
      label: total <= 0
          ? 'No balance to show'
          : '${app.money(repaid)} repaid, ${app.money(remaining)} remaining'
                '${writtenOff > 0 ? ', ${app.money(writtenOff)} written off' : ''}',
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: repaidShare),
        duration: Motion.of(context, const Duration(milliseconds: 800)),
        curve: Motion.curve,
        builder: (BuildContext context, double value, Widget? _) => CustomPaint(
          size: const Size(double.infinity, 16),
          painter: _BalanceBarPainter(
            repaid: value,
            writtenOff: writtenShare,
            empty: total <= 0,
            palette: p,
            rtl: Directionality.of(context) == TextDirection.rtl,
          ),
        ),
      ),
    );
  }
}

class LegendItem extends StatelessWidget {
  const LegendItem({super.key, required this.kind, required this.label});

  final BarPart kind;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      CustomPaint(
        size: const Size(14, 9),
        painter: _BalanceBarPainter(
          repaid: kind == BarPart.repaid ? 1 : 0,
          writtenOff: kind == BarPart.writtenOff ? 1 : 0,
          empty: false,
          palette: context.pal,
          rtl: false,
        ),
      ),
      const SizedBox(width: 7),
      Text(label, style: context.typo.caption),
    ],
  );
}

// ---- Motion ----------------------------------------------------------------

/// Fades a child in with a small rise, once, optionally after its siblings.
class Entrance extends StatefulWidget {
  const Entrance({super.key, required this.child, this.order = 0});

  final Widget child;
  final int order;

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance>
    with SingleTickerProviderStateMixin {
  static const int _stagger = 45;
  static const int _span = 320;
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _span + widget.order * _stagger),
  );
  late final Animation<double> _a = CurvedAnimation(
    parent: _c,
    curve: Interval(
      widget.order * _stagger / (_span + widget.order * _stagger),
      1,
      curve: Curves.easeOutCubic,
    ),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _a,
    child: AnimatedBuilder(
      animation: _a,
      builder: (BuildContext context, Widget? child) => Transform.translate(
        offset: Offset(0, 10 * (1 - _a.value)),
        child: child,
      ),
      child: widget.child,
    ),
  );
}

/// A tick that draws itself; used for success feedback.
class AnimatedCheck extends StatelessWidget {
  const AnimatedCheck({super.key, required this.color, this.size = 18});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: 0, end: 1),
    duration: Motion.of(context, const Duration(milliseconds: 460)),
    curve: Curves.easeOutCubic,
    builder: (BuildContext context, double value, Widget? _) => CustomPaint(
      size: Size.square(size),
      painter: _CheckPainter(t: value, color: color),
    ),
  );
}

// ---- Empty states and notices ----------------------------------------------

enum EmptyGlyph { ledger, search, calendar, receipt }

/// A full empty state: what this place is for, and the next step.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.glyph,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  });

  final EmptyGlyph glyph;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    return Entrance(
      child: Align(
        alignment: const AlignmentDirectional(-1, -0.35),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppInfo.gutter + 4,
            24,
            AppInfo.gutter + 4,
            32,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ExcludeSemantics(
                  child: CustomPaint(
                    size: const Size(64, 64),
                    painter: EmptyGlyphPainter(
                      glyph: glyph,
                      line: p.sage,
                      accent: p.accent,
                      faint: p.ruleStrong,
                    ),
                  ),
                ),
                const SizedBox(height: 26),
                Semantics(
                  header: true,
                  child: Text(title, style: t.heading.copyWith(fontSize: 24)),
                ),
                const SizedBox(height: 10),
                Text(
                  message,
                  style: t.body.copyWith(color: p.inkMuted, height: 1.55),
                ),
                if (actionLabel != null) ...<Widget>[
                  const SizedBox(height: 26),
                  FilledButton(onPressed: onAction, child: Text(actionLabel!)),
                ],
                if (secondaryLabel != null) ...<Widget>[
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: onSecondary,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsetsDirectional.only(end: 12),
                    ),
                    child: Text(secondaryLabel!),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// An empty state sized to sit inside a section of a longer screen.
class InlineEmpty extends StatelessWidget {
  const InlineEmpty({
    super.key,
    required this.glyph,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final EmptyGlyph glyph;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    return Entrance(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppInfo.gutter,
          20,
          AppInfo.gutter,
          4,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ExcludeSemantics(
              child: CustomPaint(
                size: const Size(40, 40),
                painter: EmptyGlyphPainter(
                  glyph: glyph,
                  line: p.sage,
                  accent: p.accent,
                  faint: p.ruleStrong,
                ),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title, style: t.bodyStrong),
                  const SizedBox(height: 3),
                  Text(message, style: t.secondary),
                  if (actionLabel != null)
                    TextButton(
                      onPressed: onAction,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsetsDirectional.only(end: 12),
                      ),
                      child: Text(actionLabel!),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A standing notice set into the page, for conditions rather than events.
class NoticeStrip extends StatelessWidget {
  const NoticeStrip({super.key, required this.message, this.alert = false});

  final String message;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppInfo.gutter,
        18,
        AppInfo.gutter,
        0,
      ),
      child: Semantics(
        liveRegion: true,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: p.wash,
            border: BorderDirectional(
              start: BorderSide(color: alert ? p.alert : p.accent, width: 2),
            ),
          ),
          child: Text(
            message,
            style: context.typo.secondary.copyWith(color: p.ink),
          ),
        ),
      ),
    );
  }
}

class ErrorLine extends StatelessWidget {
  const ErrorLine(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(Icons.error_outline, size: 18, color: p.alertInk),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: context.typo.secondary.copyWith(color: p.alertInk),
            ),
          ),
        ],
      ),
    );
  }
}

/// Brief feedback after an action. Success draws a tick; errors stay longer.
abstract final class Notice {
  static void success(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) => showOn(
    ScaffoldMessenger.of(context),
    message,
    success: true,
    actionLabel: actionLabel,
    onAction: onAction,
  );

  static void error(BuildContext context, String message) =>
      showOn(ScaffoldMessenger.of(context), message, error: true);

  static void info(BuildContext context, String message) =>
      showOn(ScaffoldMessenger.of(context), message);

  static void showOn(
    ScaffoldMessengerState messenger,
    String message, {
    bool success = false,
    bool error = false,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: Duration(
            seconds: error ? 6 : (actionLabel != null ? 5 : 3),
          ),
          content: Builder(
            builder: (BuildContext context) {
              final tone =
                  Theme.of(context).snackBarTheme.actionTextColor ??
                  context.pal.paper;
              return Row(
                children: <Widget>[
                  if (success) ...<Widget>[
                    AnimatedCheck(color: tone),
                    const SizedBox(width: 10),
                  ],
                  if (error) ...<Widget>[
                    Icon(
                      Icons.error_outline,
                      size: 18,
                      color: context.pal.paper,
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(child: Text(message)),
                ],
              );
            },
          ),
          action: actionLabel == null || onAction == null
              ? null
              : SnackBarAction(label: actionLabel, onPressed: onAction),
        ),
      );
  }
}

/// Asks before something consequential. Resolves false if dismissed.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (BuildContext context) {
      final p = context.pal;
      return AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actionsOverflowButtonSpacing: 4,
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            style: TextButton.styleFrom(foregroundColor: p.ink),
            child: Text(cancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: destructive ? p.alertInk : p.accent,
              foregroundColor: destructive ? p.paper : p.onAccent,
              minimumSize: const Size(64, 44),
            ),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

/// Runs a ledger operation and reports the outcome. Returns whether it worked.
Future<bool> runGuarded(
  BuildContext context,
  Future<void> Function() operation, {
  String? success,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await operation();
    if (success != null) Notice.showOn(messenger, success, success: true);
    return true;
  } on LedgerException catch (e) {
    Notice.showOn(messenger, e.message, error: true);
    return false;
  } catch (error) {
    debugPrint('Tenor: operation failed ($error)');
    Notice.showOn(
      messenger,
      'Something went wrong. Nothing was changed.',
      error: true,
    );
    return false;
  }
}

// ---- Sheets ----------------------------------------------------------------

Future<T?> showTenorSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: builder,
);

/// The common frame of a bottom sheet: grip, title, close, scrolling body that
/// stays clear of the keyboard.
class SheetFrame extends StatelessWidget {
  const SheetFrame({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppInfo.contentMaxWidth),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 32,
                  height: 3,
                  margin: const EdgeInsets.only(top: 10),
                  color: p.ruleStrong,
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  AppInfo.gutter,
                  10,
                  8,
                  0,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Semantics(
                              header: true,
                              child: Text(
                                title,
                                style: t.heading.copyWith(fontSize: 23),
                              ),
                            ),
                            if (subtitle != null) ...<Widget>[
                              const SizedBox(height: 3),
                              Text(subtitle!, style: t.secondary),
                            ],
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(Icons.close, size: 20, color: p.inkMuted),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    AppInfo.gutter,
                    18,
                    AppInfo.gutter,
                    22 + media.padding.bottom,
                  ),
                  child: child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

@immutable
class SheetOption<T> {
  const SheetOption(this.value, this.label, [this.hint]);

  final T value;
  final String label;
  final String? hint;
}

/// A single-choice list in a sheet. Resolves with the chosen value, or null.
Future<T?> showOptionSheet<T>(
  BuildContext context, {
  required String title,
  required List<SheetOption<T>> options,
  required T selected,
  String? footnote,
}) => showTenorSheet<T>(
  context,
  builder: (BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    return SheetFrame(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Divider(color: p.ruleStrong),
          for (final o in options)
            Semantics(
              button: true,
              container: true,
              onTap: () => Navigator.of(context).pop(o.value),
              selected: o.value == selected,
              inMutuallyExclusiveGroup: true,
              label: o.hint == null ? o.label : '${o.label}. ${o.hint}',
              excludeSemantics: true,
              child: InkWell(
                onTap: () => Navigator.of(context).pop(o.value),
                child: Column(
                  children: <Widget>[
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 56),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: <Widget>[
                                  Text(
                                    o.label,
                                    style: o.value == selected
                                        ? t.bodyStrong
                                        : t.body,
                                  ),
                                  if (o.hint != null)
                                    Text(o.hint!, style: t.caption),
                                ],
                              ),
                            ),
                            if (o.value == selected)
                              Icon(Icons.check, size: 20, color: p.accent),
                          ],
                        ),
                      ),
                    ),
                    Divider(color: p.rule),
                  ],
                ),
              ),
            ),
          if (footnote != null) ...<Widget>[
            const SizedBox(height: 14),
            Text(footnote, style: t.caption),
          ],
        ],
      ),
    );
  },
);

class ActionTile extends StatelessWidget {
  const ActionTile({
    super.key,
    required this.title,
    required this.message,
    required this.onTap,
  });

  final String title;
  final String message;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    return Semantics(
      button: true,
      container: true,
      child: InkWell(
        onTap: onTap,
        child: Column(
          children: <Widget>[
            Divider(color: p.rule),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(title, style: t.name),
                        const SizedBox(height: 4),
                        Text(message, style: t.secondary),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Icon(Icons.arrow_forward, size: 18, color: p.inkMuted),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---- Controls --------------------------------------------------------------

class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? _) => TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        autocorrect: false,
        decoration: InputDecoration(
          hintText: hint,
          contentPadding: const EdgeInsets.symmetric(vertical: 13),
          prefixIcon: Padding(
            padding: const EdgeInsetsDirectional.only(end: 10),
            child: Icon(Icons.search, size: 20, color: p.inkMuted),
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 30,
            minHeight: 44,
          ),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                  icon: Icon(Icons.close, size: 18, color: p.inkMuted),
                ),
        ),
      ),
    );
  }
}

/// A squared filter chip. The selected one is filled with ink, not colour.
class FilterTab extends StatelessWidget {
  const FilterTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    return Semantics(
      button: true,
      container: true,
      onTap: onTap,
      selected: selected,
      label: count == null ? label : '$label, $count',
      excludeSemantics: true,
      child: InkWell(
        onTap: () {
          if (!selected) HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: AppTheme.radius,
        // The outline is 40 high; the padding brings the touch target to 48.
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: AnimatedContainer(
            duration: Motion.of(context, Motion.fast),
            constraints: const BoxConstraints(minHeight: 40, minWidth: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: selected ? p.ink : p.ink.withValues(alpha: 0),
              border: Border.all(color: selected ? p.ink : p.ruleStrong),
              borderRadius: AppTheme.radius,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  label,
                  style: t.body.copyWith(
                    fontSize: 13.5,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    color: selected ? p.paper : p.ink,
                  ),
                ),
                if (count != null) ...<Widget>[
                  const SizedBox(width: 7),
                  Text(
                    '$count',
                    style: t.caption.copyWith(
                      height: 1.2,
                      fontFeatures: Typo.tabular,
                      color: selected
                          ? p.paper.withValues(alpha: 0.72)
                          : p.inkMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class FilterBar<T> extends StatelessWidget {
  const FilterBar({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
    this.countOf,
  });

  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final int Function(T)? countOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: AppInfo.gutter),
    child: Row(
      children: <Widget>[
        for (final v in values)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: FilterTab(
              label: labelOf(v),
              count: countOf?.call(v),
              selected: v == selected,
              onTap: () => onSelected(v),
            ),
          ),
      ],
    ),
  );
}

/// A segmented choice between a few options that are all visible at once.
class ChoiceBar<T> extends StatelessWidget {
  const ChoiceBar({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
    required this.semanticLabel,
    this.disabled = const <Never>{},
  });

  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onSelected;
  final String semanticLabel;
  final Set<T> disabled;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    return Semantics(
      container: true,
      label: semanticLabel,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: p.ruleStrong),
          borderRadius: AppTheme.radius,
        ),
        child: Row(
          children: <Widget>[
            for (var i = 0; i < values.length; i++)
              Expanded(
                child: Builder(
                  builder: (BuildContext context) {
                    final v = values[i];
                    final on = v == selected;
                    final off = disabled.contains(v);
                    return Semantics(
                      button: true,
                      container: true,
                      onTap: off ? null : () => onSelected(v),
                      selected: on,
                      enabled: !off,
                      inMutuallyExclusiveGroup: true,
                      label: labelOf(v),
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: off
                            ? null
                            : () {
                                if (!on) HapticFeedback.selectionClick();
                                onSelected(v);
                              },
                        child: AnimatedContainer(
                          duration: Motion.of(context, Motion.fast),
                          height: 48,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(
                            color: on ? p.ink : p.ink.withValues(alpha: 0),
                            border: BorderDirectional(
                              start: i == 0
                                  ? BorderSide.none
                                  : BorderSide(color: p.ruleStrong),
                            ),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              labelOf(v),
                              maxLines: 1,
                              style: t.body.copyWith(
                                fontSize: 14,
                                height: 1.2,
                                fontWeight: FontWeight.w600,
                                color: on
                                    ? p.paper
                                    : (off ? p.inkFaint : p.ink),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A read-only field that opens a date picker.
class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.error,
    this.helper,
  });

  final String label;
  final String value;
  final VoidCallback onTap;
  final String? error;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Semantics(
      button: true,
      container: true,
      onTap: onTap,
      label: '$label, $value. ${error ?? ''} Opens a date picker.',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            errorText: error,
            helperText: helper,
            suffixIcon: Icon(
              Icons.calendar_today_outlined,
              size: 18,
              color: p.inkMuted,
            ),
            suffixIconConstraints: const BoxConstraints(
              minWidth: 32,
              minHeight: 44,
            ),
          ),
          child: Text(
            value,
            style: context.typo.body.copyWith(fontFeatures: Typo.tabular),
          ),
        ),
      ),
    );
  }
}

Future<DateTime?> pickDate(
  BuildContext context, {
  required DateTime initial,
  DateTime? first,
  DateTime? last,
  String? help,
}) async {
  final from = first ?? DateTime(2000);
  final to = last ?? DateTime(2100, 12, 31);
  final start = initial.isBefore(from)
      ? from
      : (initial.isAfter(to) ? to : initial);
  final picked = await showDatePicker(
    context: context,
    initialDate: start,
    firstDate: from,
    lastDate: to.isBefore(from) ? from : to,
    helpText: help,
  );
  return picked == null ? null : Dates.dateOnly(picked);
}

class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.value,
    this.enabled = true,
    this.destructive = false,
  });

  final String title;
  final String? subtitle;
  final String? value;
  final VoidCallback onTap;
  final bool enabled;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    final tone = !enabled ? p.inkFaint : (destructive ? p.alertInk : p.ink);
    return Semantics(
      button: true,
      container: true,
      enabled: enabled,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppInfo.gutter),
          child: Column(
            children: <Widget>[
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 60),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(title, style: t.body.copyWith(color: tone)),
                            if (subtitle != null) ...<Widget>[
                              const SizedBox(height: 2),
                              Text(
                                subtitle!,
                                style: t.caption.copyWith(
                                  color: enabled ? null : p.inkFaint,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (value != null) ...<Widget>[
                        const SizedBox(width: 12),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth:
                                math.min(
                                  MediaQuery.sizeOf(context).width,
                                  AppInfo.contentMaxWidth,
                                ) *
                                0.46,
                          ),
                          child: Text(
                            value!,
                            textAlign: TextAlign.end,
                            style: t.secondary.copyWith(
                              color: enabled ? null : p.inkFaint,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 6),
                      Icon(
                        Directionality.of(context) == TextDirection.rtl
                            ? Icons.chevron_left
                            : Icons.chevron_right,
                        size: 20,
                        color: enabled ? p.inkFaint : p.rule,
                      ),
                    ],
                  ),
                ),
              ),
              Divider(color: p.rule),
            ],
          ),
        ),
      ),
    );
  }
}

class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.enabled = true,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final t = context.typo;
    return Column(
      children: <Widget>[
        SwitchListTile(
          value: value,
          onChanged: enabled ? onChanged : null,
          title: Text(
            title,
            style: t.body.copyWith(color: enabled ? p.ink : p.inkFaint),
          ),
          subtitle: subtitle == null
              ? null
              : Text(
                  subtitle!,
                  style: t.caption.copyWith(color: enabled ? null : p.inkFaint),
                ),
          contentPadding: const EdgeInsetsDirectional.only(
            start: AppInfo.gutter,
            end: AppInfo.gutter - 6,
          ),
        ),
        Divider(
          color: p.rule,
          indent: AppInfo.gutter,
          endIndent: AppInfo.gutter,
        ),
      ],
    );
  }
}

// =============================================================================
// 19  CUSTOM PAINTERS
// =============================================================================

/// Diagonal hatching clipped to [rect]: the app's texture for "still out".
void _hatch(Canvas canvas, Rect rect, Paint paint, {double gap = 5}) {
  canvas.save();
  canvas.clipRect(rect);
  for (var x = rect.left - rect.height; x < rect.right; x += gap) {
    canvas.drawLine(
      Offset(x, rect.bottom),
      Offset(x + rect.height, rect.top),
      paint,
    );
  }
  canvas.restore();
}

/// Draws the first [fraction] of a path's length.
Path _partial(Path source, double fraction) {
  final out = Path();
  if (fraction <= 0) return out;
  for (final metric in source.computeMetrics()) {
    out.addPath(
      metric.extractPath(0, metric.length * fraction.clamp(0.0, 1.0)),
      Offset.zero,
    );
  }
  return out;
}

double _span(double t, double from, double to) =>
    Curves.easeOutCubic.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

/// The Tenor mark: a ring that has nearly come full circle, and the last
/// payment about to close it.
class LogoPainter extends CustomPainter {
  const LogoPainter({required this.color, required this.progress});

  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final stroke = radius * 0.21;
    final ring = radius - stroke / 2;
    const gapCentre = -math.pi / 3;
    const gap = math.pi * 0.42;
    final sweep =
        (2 * math.pi - gap) *
        Curves.easeInOutCubic.transform((progress / 0.78).clamp(0.0, 1.0));
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: ring),
      gapCentre + gap / 2,
      sweep,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    final dot = _span(progress, 0.68, 1);
    if (dot > 0) {
      canvas.drawCircle(
        center + Offset(math.cos(gapCentre), math.sin(gapCentre)) * ring,
        stroke * 0.62 * dot,
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(LogoPainter old) =>
      old.color != color || old.progress != progress;
}

/// Hairline rings that open out behind the mark on the splash screen.
class SplashBackdropPainter extends CustomPainter {
  const SplashBackdropPainter({required this.color, required this.progress});

  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2 - 34);
    final unit = size.shortestSide;
    const radii = <double>[0.34, 0.52, 0.74, 1.0];
    for (var i = 0; i < radii.length; i++) {
      final appear = _span(progress, i * 0.16, 0.52 + i * 0.16);
      if (appear <= 0) continue;
      canvas.drawCircle(
        center,
        unit * radii[i] * (0.94 + 0.06 * appear),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = color.withValues(alpha: color.a * appear * (1 - i * 0.18)),
      );
    }
  }

  @override
  bool shouldRepaint(SplashBackdropPainter old) =>
      old.color != color || old.progress != progress;
}

/// The three onboarding plates, drawn rather than illustrated: a stack of
/// ledger cards, a balance stepping down, and a month with its dates marked.
class OnboardingPainter extends CustomPainter {
  const OnboardingPainter({
    required this.index,
    required this.t,
    required this.palette,
  });

  final int index;
  final double t;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(math.min(size.width, size.height), 340.0);
    final origin = Offset((size.width - side) / 2, (size.height - side) / 2);
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.scale(side / 100);
    switch (index) {
      case 0:
        _cards(canvas);
      case 1:
        _steps(canvas);
      default:
        _month(canvas);
    }
    canvas.restore();
  }

  Paint _line(Color color, [double width = 0.5]) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width;

  Paint _fill(Color color) => Paint()..color = color;

  void _cards(Canvas canvas) {
    final p = palette;
    final fan = _span(t, 0, 0.7);
    final ink = _span(t, 0.3, 1);
    final tabs = <Color>[p.rule, p.sage, p.accent];
    late Rect front;
    for (var i = 0; i < 3; i++) {
      final back = 2 - i;
      final card = Rect.fromLTWH(
        11 + back * 8.0 * fan,
        34 - back * 9.0 * fan,
        66,
        44,
      );
      final tab = Rect.fromLTWH(
        card.left + 5 + back * 3.0,
        card.top - 4.6,
        17,
        4.6,
      );
      canvas.drawRect(
        tab,
        _fill(tabs[i].withValues(alpha: tabs[i].a * (i == 2 ? 1 : fan))),
      );
      canvas.drawRect(card, _fill(p.surface));
      canvas.drawRect(
        card,
        _line(i == 2 ? p.ink : p.ruleStrong, i == 2 ? 0.55 : 0.45),
      );
      if (i == 2) front = card;
    }
    // The front card: a borrower, an amount, and three ruled entries.
    canvas.drawCircle(
      front.topLeft + const Offset(10, 11.5),
      4.4 * ink,
      _fill(p.accent),
    );
    canvas.drawLine(
      front.topLeft + const Offset(18.5, 9.6),
      front.topLeft + Offset(18.5 + 23 * ink, 9.6),
      _line(p.ink, 1.5),
    );
    canvas.drawLine(
      front.topLeft + const Offset(18.5, 14.2),
      front.topLeft + Offset(18.5 + 14 * ink, 14.2),
      _line(p.sage, 1.0),
    );
    canvas.drawLine(
      front.topRight + const Offset(-6, 11.6),
      front.topRight + Offset(-6 - 11 * ink, 11.6),
      _line(p.ink, 1.5),
    );
    const fills = <double>[0.62, 0.3, 0.0];
    for (var row = 0; row < 3; row++) {
      final y = front.top + 24.5 + row * 6.4;
      final left = front.left + 6;
      final right = front.right - 6;
      canvas.drawLine(Offset(left, y), Offset(right, y), _line(p.rule, 0.5));
      final reach = fills[row] * _span(t, 0.45 + row * 0.1, 1);
      if (reach > 0) {
        canvas.drawLine(
          Offset(left, y),
          Offset(left + (right - left) * reach, y),
          _line(p.accent, 1.0),
        );
      }
    }
  }

  void _steps(Canvas canvas) {
    final p = palette;
    const left = 12.0, right = 88.0, top = 16.0, bottom = 82.0;
    const xs = <double>[0, 0.2, 0.4, 0.6, 0.8, 1];
    const levels = <double>[1, 0.8, 0.62, 0.38, 0.2];
    double x(int i) => left + (right - left) * xs[i];
    double y(int i) => bottom - (bottom - top) * levels[i];

    final stair = Path()..moveTo(x(0), y(0));
    for (var i = 0; i < levels.length; i++) {
      stair.lineTo(x(i + 1), y(i));
      if (i + 1 < levels.length) stair.lineTo(x(i + 1), y(i + 1));
    }
    final draw = _span(t, 0.05, 0.85);

    // What is still owed: the hatched area under the line.
    final area = Path.from(stair)
      ..lineTo(right, bottom)
      ..lineTo(left, bottom)
      ..close();
    canvas.save();
    canvas.clipPath(area);
    canvas.clipRect(
      Rect.fromLTRB(left, top - 2, left + (right - left) * draw, bottom),
    );
    _hatch(
      canvas,
      const Rect.fromLTRB(left, top, right, bottom),
      _line(p.sage, 0.45),
      gap: 3.2,
    );
    canvas.restore();

    canvas.drawLine(
      const Offset(left, top - 6),
      const Offset(left, bottom),
      _line(p.ruleStrong),
    );
    canvas.drawLine(
      const Offset(left, bottom),
      const Offset(right + 4, bottom),
      _line(p.ruleStrong),
    );
    canvas.drawPath(_partial(stair, draw), _line(p.ink, 0.9));

    // Each drop is a repayment.
    for (var i = 1; i < levels.length; i++) {
      final shown = _span(t, 0.12 + i * 0.15, 0.4 + i * 0.15);
      if (shown <= 0) continue;
      canvas.drawLine(
        Offset(x(i), y(i - 1)),
        Offset(x(i), y(i - 1) + (y(i) - y(i - 1)) * shown),
        _line(p.accent, 1.8),
      );
      canvas.drawCircle(Offset(x(i), y(i - 1)), 1.9 * shown, _fill(p.accent));
    }
    final end = _span(t, 0.8, 1);
    if (end > 0) {
      final from = Offset(right, y(levels.length - 1));
      for (var d = 0.0; d < (bottom - from.dy) * end; d += 3) {
        canvas.drawLine(
          from + Offset(0, d),
          from + Offset(0, math.min(d + 1.5, bottom - from.dy)),
          _line(p.accent, 0.8),
        );
      }
      canvas.drawCircle(const Offset(right, bottom), 2.6 * end, _fill(p.paper));
      canvas.drawCircle(
        const Offset(right, bottom),
        2.6 * end,
        _line(p.accent, 0.9),
      );
    }
  }

  void _month(Canvas canvas) {
    final p = palette;
    const cols = 7, rows = 5;
    const cell = 9.2, gap = 2.6;
    const width = cols * cell + (cols - 1) * gap;
    const height = rows * cell + (rows - 1) * gap;
    const left = (100 - width) / 2;
    const top = (100 - height) / 2 + 5;

    final head = _span(t, 0, 0.4);
    canvas.drawLine(
      const Offset(left, top - 6),
      Offset(left + width * head, top - 6),
      _line(p.ink, 0.7),
    );
    for (var c = 0; c < cols; c++) {
      final cx = left + c * (cell + gap) + cell / 2;
      canvas.drawLine(
        Offset(cx - 1.6, top - 10),
        Offset(cx + 1.6, top - 10),
        _line(p.ruleStrong.withValues(alpha: p.ruleStrong.a * head), 0.7),
      );
    }

    const overdue = 9, today = 18, due = 22;
    for (var n = 0; n < cols * rows; n++) {
      final shown = _span(t, 0.1 + n * 0.014, 0.4 + n * 0.014);
      if (shown <= 0) continue;
      final r = n ~/ cols, c = n % cols;
      final rect = Rect.fromLTWH(
        left + c * (cell + gap),
        top + r * (cell + gap),
        cell,
        cell,
      );
      final inset = rect.deflate(cell * 0.5 * (1 - shown));
      if (n == overdue) {
        canvas.drawRect(inset, _fill(p.alert));
      } else if (n == today) {
        canvas.drawRect(inset, _fill(p.accent));
      } else if (n > today && n < due) {
        canvas.drawRect(inset, _fill(p.sage.withValues(alpha: 0.38)));
        canvas.drawRect(inset, _line(p.sage, 0.45));
      } else if (n == due) {
        canvas.drawRect(inset, _line(p.accent, 1.1));
        canvas.drawCircle(rect.center, 1.5 * _span(t, 0.7, 1), _fill(p.accent));
      } else {
        canvas.drawRect(inset, _line(n < today ? p.rule : p.ruleStrong, 0.45));
      }
    }
  }

  @override
  bool shouldRepaint(OnboardingPainter old) =>
      old.t != t || old.index != index || old.palette != palette;
}

class _RulePainter extends CustomPainter {
  const _RulePainter({
    required this.value,
    required this.track,
    required this.fill,
    required this.rtl,
  });

  final double value;
  final Color track;
  final Color fill;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height - 0.5;
    canvas.drawLine(
      Offset(0, y),
      Offset(size.width, y),
      Paint()
        ..color = track
        ..strokeWidth = 1,
    );
    if (value <= 0) return;
    final reach = size.width * value;
    final line = Paint()
      ..color = fill
      ..strokeWidth = 2;
    final mid = size.height - 1;
    canvas.drawLine(
      Offset(rtl ? size.width : 0, mid),
      Offset(rtl ? size.width - reach : reach, mid),
      line,
    );
  }

  @override
  bool shouldRepaint(_RulePainter old) =>
      old.value != value ||
      old.track != track ||
      old.fill != fill ||
      old.rtl != rtl;
}

class _BalanceBarPainter extends CustomPainter {
  const _BalanceBarPainter({
    required this.repaid,
    required this.writtenOff,
    required this.empty,
    required this.palette,
    required this.rtl,
  });

  /// Shares of the whole, 0–1.
  final double repaid;
  final double writtenOff;
  final bool empty;
  final Palette palette;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final p = palette;
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = p.ruleStrong;
    final whole = Offset.zero & size;
    if (empty) {
      canvas.drawRect(whole.deflate(0.5), outline);
      return;
    }
    canvas.save();
    if (rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final gap = size.width > 40 ? 2.0 : 0.0;
    final repaidEnd = size.width * repaid.clamp(0.0, 1.0);
    final writtenStart = size.width * (1 - writtenOff.clamp(0.0, 1.0));

    if (repaidEnd > 0) {
      canvas.drawRect(
        Rect.fromLTRB(0, 0, repaidEnd, size.height),
        Paint()..color = p.accent,
      );
    }
    final remaining = Rect.fromLTRB(
      repaidEnd > 0 ? math.min(repaidEnd + gap, writtenStart) : 0,
      0,
      writtenStart < size.width
          ? math.max(writtenStart - gap, repaidEnd)
          : size.width,
      size.height,
    );
    if (remaining.width > 0.5) {
      _hatch(
        canvas,
        remaining,
        Paint()
          ..color = p.sage
          ..strokeWidth = 1.1,
        gap: size.height > 12 ? 5 : 3.5,
      );
      canvas.drawRect(remaining.deflate(0.5), outline..color = p.sage);
    }
    if (writtenStart < size.width) {
      canvas.drawRect(
        Rect.fromLTRB(writtenStart, 0, size.width, size.height).deflate(0.5),
        outline..color = p.ruleStrong,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BalanceBarPainter old) =>
      old.repaid != repaid ||
      old.writtenOff != writtenOff ||
      old.empty != empty ||
      old.palette != palette ||
      old.rtl != rtl;
}

/// Small line drawings for empty states, on a 64-unit grid.
class EmptyGlyphPainter extends CustomPainter {
  const EmptyGlyphPainter({
    required this.glyph,
    required this.line,
    required this.accent,
    required this.faint,
  });

  final EmptyGlyph glyph;
  final Color line;
  final Color accent;
  final Color faint;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.shortestSide / 64);
    Paint stroke(Color color, [double width = 1.6]) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.square;

    switch (glyph) {
      case EmptyGlyph.ledger:
        canvas.drawRect(const Rect.fromLTRB(11, 6, 53, 58), stroke(line));
        canvas.drawLine(
          const Offset(19, 18),
          const Offset(33, 18),
          stroke(accent, 2.2),
        );
        for (final y in <double>[28, 37, 46]) {
          canvas.drawLine(Offset(19, y), Offset(45, y), stroke(faint, 1.3));
        }
      case EmptyGlyph.search:
        canvas.drawCircle(const Offset(27, 27), 16, stroke(line));
        canvas.drawLine(
          const Offset(39.5, 39.5),
          const Offset(55, 55),
          stroke(line, 2.2),
        );
        canvas.drawLine(
          const Offset(20, 27),
          const Offset(34, 27),
          stroke(faint, 1.3),
        );
      case EmptyGlyph.calendar:
        canvas.drawRect(const Rect.fromLTRB(8, 12, 56, 56), stroke(line));
        canvas.drawLine(
          const Offset(8, 24),
          const Offset(56, 24),
          stroke(line, 1.3),
        );
        canvas.drawLine(
          const Offset(20, 6),
          const Offset(20, 16),
          stroke(line, 2),
        );
        canvas.drawLine(
          const Offset(44, 6),
          const Offset(44, 16),
          stroke(line, 2),
        );
        for (var r = 0; r < 2; r++) {
          for (var c = 0; c < 3; c++) {
            final rect = Rect.fromLTWH(16.0 + c * 12, 31.0 + r * 11, 6, 6);
            if (r == 1 && c == 1) {
              canvas.drawRect(rect, Paint()..color = accent);
            } else {
              canvas.drawRect(rect, stroke(faint, 1.2));
            }
          }
        }
      case EmptyGlyph.receipt:
        final outline = Path()
          ..moveTo(14, 56)
          ..lineTo(14, 6)
          ..lineTo(50, 6)
          ..lineTo(50, 56)
          ..lineTo(44, 51)
          ..lineTo(38, 56)
          ..lineTo(32, 51)
          ..lineTo(26, 56)
          ..lineTo(20, 51)
          ..close();
        canvas.drawPath(outline, stroke(line)..strokeJoin = StrokeJoin.miter);
        canvas.drawLine(
          const Offset(22, 18),
          const Offset(42, 18),
          stroke(faint, 1.3),
        );
        canvas.drawLine(
          const Offset(22, 27),
          const Offset(42, 27),
          stroke(faint, 1.3),
        );
        canvas.drawLine(
          const Offset(30, 38),
          const Offset(42, 38),
          stroke(accent, 2.2),
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(EmptyGlyphPainter old) =>
      old.glyph != glyph ||
      old.line != line ||
      old.accent != accent ||
      old.faint != faint;
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter({required this.t, required this.color});

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final path = Path()
      ..moveTo(s * 0.16, s * 0.54)
      ..lineTo(s * 0.41, s * 0.77)
      ..lineTo(s * 0.86, s * 0.25);
    canvas.drawPath(
      _partial(path, t),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.12
        ..strokeCap = StrokeCap.square
        ..strokeJoin = StrokeJoin.miter,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.t != t || old.color != color;
}
