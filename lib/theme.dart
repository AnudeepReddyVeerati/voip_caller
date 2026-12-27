import 'package:flutter/material.dart';

import 'models/contact.dart';

const ink = Color(0xFF1B1533);
const _answer = Color(0xFF14804A);
const _end = Color(0xFFD12D3A);

/// A colour that belongs to a person. It marks them in every list and fills
/// the screen when they call, so you know who it is before you read the name.
class PersonColor {
  final String name;
  final Color fill;
  final Color on;
  const PersonColor(this.name, this.fill, this.on);

  // Every pair has a contrast ratio of at least 5:1.
  static const all = [
    PersonColor('Teal', Color(0xFF0B6E69), Colors.white),
    PersonColor('Marigold', Color(0xFFF5B21A), ink),
    PersonColor('Cobalt', Color(0xFF2447C8), Colors.white),
    PersonColor('Pink', Color(0xFFF29BB8), ink),
    PersonColor('Plum', Color(0xFF6B2A6E), Colors.white),
    PersonColor('Sky', Color(0xFF86C8F2), ink),
    PersonColor('Rust', Color(0xFFB3441F), Colors.white),
    PersonColor('Leaf', Color(0xFF2F7A32), Colors.white),
  ];

  static int indexFor(Contact c) {
    final chosen = c.colorIndex;
    if (chosen != null && chosen >= 0 && chosen < all.length) return chosen;
    var hash = 0;
    for (final unit in c.id.codeUnits) {
      hash = (hash * 31 + unit) & 0x3fffffff;
    }
    return hash % all.length;
  }

  static PersonColor of(Contact c) => all[indexFor(c)];
}

/// Colours that Material's scheme has no name for.
class AppColors extends ThemeExtension<AppColors> {
  final Color answer;
  final Color answerText;
  final Color end;
  final Color endText;
  final Color muted;

  const AppColors({
    required this.answer,
    required this.answerText,
    required this.end,
    required this.endText,
    required this.muted,
  });

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>()!;

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) => t < .5 ? this : (other ?? this);
}

const displayFont = 'Gabarito';
const tabular = [FontFeature.tabularFigures()];

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final background = dark ? ink : Colors.white;
  final surface = dark ? const Color(0xFF2B234C) : const Color(0xFFF0EFF6);
  final text = dark ? const Color(0xFFF4F2FB) : ink;
  final muted = dark ? const Color(0xFFB3ACCF) : const Color(0xFF645E7C);
  final line = dark ? const Color(0xFF3B3262) : const Color(0xFFDDDAE8);

  final scheme = ColorScheme(
    brightness: brightness,
    primary: text,
    onPrimary: background,
    secondary: text,
    onSecondary: background,
    secondaryContainer: surface,
    onSecondaryContainer: text,
    error: dark ? const Color(0xFFFF9AA2) : _end,
    onError: dark ? ink : Colors.white,
    surface: background,
    onSurface: text,
    onSurfaceVariant: muted,
    surfaceContainerLowest: background,
    surfaceContainerLow: background,
    surfaceContainer: surface,
    surfaceContainerHigh: surface,
    surfaceContainerHighest: surface,
    outline: line,
    outlineVariant: line,
    inverseSurface: text,
    onInverseSurface: background,
    surfaceTint: Colors.transparent,
  );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Figtree',
    scaffoldBackgroundColor: background,
  );

  TextStyle display(double size, [FontWeight weight = FontWeight.w700]) =>
      TextStyle(
        fontFamily: displayFont,
        fontSize: size,
        height: 1.08,
        fontWeight: weight,
        color: text,
      );

  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  const buttonText = TextStyle(
      fontFamily: 'Figtree', fontSize: 16, fontWeight: FontWeight.w600);

  return base.copyWith(
    extensions: [
      AppColors(
        answer: _answer,
        answerText: dark ? const Color(0xFF6FD9A0) : _answer,
        end: _end,
        endText: dark ? const Color(0xFFFF9AA2) : _end,
        muted: muted,
      ),
    ],
    textTheme: base.textTheme
        .copyWith(
          displaySmall: display(36),
          headlineMedium: display(28),
          titleLarge: display(22, FontWeight.w600),
          titleMedium: const TextStyle(
              fontFamily: 'Figtree',
              letterSpacing: 0,
              fontSize: 17,
              height: 1.25,
              fontWeight: FontWeight.w600),
          bodyLarge: const TextStyle(
              fontFamily: 'Figtree',
              letterSpacing: 0,
              fontSize: 16,
              height: 1.45),
          bodyMedium: const TextStyle(
              fontFamily: 'Figtree',
              letterSpacing: 0,
              fontSize: 14.5,
              height: 1.4),
          labelLarge: buttonText,
        )
        .apply(bodyColor: text, displayColor: text),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 54),
        shape: shape,
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: shape,
        textStyle: buttonText,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      labelStyle: TextStyle(color: muted),
      hintStyle: TextStyle(color: muted),
      prefixIconColor: muted,
      suffixIconColor: muted,
      border: _FieldBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: _FieldBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: text, width: 2),
      ),
      errorBorder: _FieldBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: scheme.error, width: 2),
      ),
      focusedErrorBorder: _FieldBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: scheme.error, width: 2),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: background,
      elevation: 0,
      height: 72,
      indicatorColor: surface,
      indicatorShape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? text : muted)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontFamily: 'Figtree',
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: s.contains(WidgetState.selected) ? text : muted,
          )),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: background,
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(maxWidth: 560),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: display(22, FontWeight.w600),
    ),
    chipTheme: ChipThemeData(
      showCheckmark: false,
      side: BorderSide.none,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      color: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? text : surface),
      labelStyle: TextStyle(
        fontFamily: 'Figtree',
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: text,
      ),
      secondaryLabelStyle: TextStyle(
        fontFamily: 'Figtree',
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: background,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: text,
      contentTextStyle:
          TextStyle(fontFamily: 'Figtree', fontSize: 15, color: background),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

/// A filled box with a full outline when focused, whose label sits inside the
/// box rather than cutting through its edge.
class _FieldBorder extends OutlineInputBorder {
  const _FieldBorder({super.borderSide, super.borderRadius});

  @override
  bool get isOutline => false;

  @override
  _FieldBorder copyWith({
    BorderSide? borderSide,
    BorderRadius? borderRadius,
    double? gapPadding,
  }) =>
      _FieldBorder(
        borderSide: borderSide ?? this.borderSide,
        borderRadius: borderRadius ?? this.borderRadius,
      );

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is _FieldBorder
      ? copyWith(borderSide: BorderSide.lerp(a.borderSide, borderSide, t))
      : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is _FieldBorder
      ? copyWith(borderSide: BorderSide.lerp(borderSide, b.borderSide, t))
      : super.lerpTo(b, t);

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0,
    double gapPercentage = 0,
    TextDirection? textDirection,
  }) =>
      super.paint(canvas, rect, textDirection: textDirection);
}
