import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'Widgets/glyphs.dart';
import 'Widgets/line_icon.dart';

/// Every colour and shape of the app. The idea is paper and a highlighter.

/// From this width on, the side panel is always open.
const wideFrom = 840.0;

/// Text is never wider than this, or the lines get too long to read.
const textWidth = 720.0;

/// The highlighter. Yellow means marked: proof, what is chosen, what works now, and what was just touched. Only proof is
/// a yellow block with words in it.
extension Marker on ColorScheme {
  Color get marker => tertiary;
  Color get onMarker => onTertiary;

  /// For thin lines without a shape around them. Yellow cannot be seen on light paper.
  Color get accent => brightness == Brightness.dark ? marker : primary;
}

/// The logo looks the same in both themes, like the icon of the app.
abstract final class Logo {
  static const pine = Color(0xFF17523F), paper = Color(0xFFEBF2ED), line = Color(0xFFFFE04A);
}

/// Zero if the phone asks for less movement.
Duration motion(BuildContext context, [int milliseconds = 220]) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : Duration(milliseconds: milliseconds);

/// The side where a line of the app begins: left in English, right in Arabic.
extension Side on BuildContext {
  bool get rightToLeft => Directionality.maybeOf(this) == TextDirection.rtl;

  /// For a name that keeps its own direction, but stands where the lines of the app begin.
  TextAlign get startSide => rightToLeft ? TextAlign.right : TextAlign.left;
}

/// Drawing for a screen that reads from right to left.
extension Mirror on Canvas {
  /// Turns everything that is drawn after this to the other side, if [on].
  void mirror(Size size, bool on) => on
      ? (this
          ..translate(size.width, 0)
          ..scale(-1, 1))
      : null;
}

const _font = 'Readex Pro';

/// The icons have two colours and small parts, so they are a little larger than usual.
const _icon = 26.0;

ColorScheme _colors(Brightness b) {
  final light = b == Brightness.light;
  final sheet = light ? const Color(0xFFFBFDFB) : const Color(0xFF10261F);
  final ink = light ? const Color(0xFF10261F) : const Color(0xFFE6F0EA);
  return ColorScheme(
    brightness: b,
    primary: light ? const Color(0xFF17523F) : const Color(0xFF8FD0B2),
    onPrimary: light ? const Color(0xFFFBFDFB) : const Color(0xFF05231A),
    primaryContainer: light ? const Color(0xFFD0E4D7) : const Color(0xFF1F4336),
    onPrimaryContainer: ink,
    secondary: light ? const Color(0xFF4A6058) : const Color(0xFFA3B8AD),
    onSecondary: sheet,
    tertiary: light ? const Color(0xFFFFE04A) : const Color(0xFFF0CB3C),
    onTertiary: const Color(0xFF10261F),
    error: light ? const Color(0xFFA2301F) : const Color(0xFFFFB4A6),
    onError: light ? const Color(0xFFFBFDFB) : const Color(0xFF4A0E05),
    surface: sheet,
    onSurface: ink,
    onSurfaceVariant: light ? const Color(0xFF4A6058) : const Color(0xFFA3B8AD),
    surfaceContainerLow: sheet,
    surfaceContainer: sheet,
    surfaceContainerHigh: sheet,
    surfaceContainerHighest: light ? const Color(0xFFDFEAE3) : const Color(0xFF1A352B),
    outline: light ? const Color(0xFF6F877D) : const Color(0xFF6C857A),
    outlineVariant: light ? const Color(0xFFCBDAD1) : const Color(0xFF274539),
    inverseSurface: light ? const Color(0xFF10261F) : const Color(0xFFE6F0EA),
    onInverseSurface: light ? const Color(0xFFE6F0EA) : const Color(0xFF10261F),
    inversePrimary: light ? const Color(0xFF8FD0B2) : const Color(0xFF17523F),
  );
}

final _corner = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));

/// A button gives way a little under the finger. Made once, because two of these are never equal, and a theme that is
/// not equal to the last one makes the whole app fade over.
final _corners = WidgetStateProperty.resolveWith(
  (states) => states.contains(WidgetState.pressed)
      ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))
      : _corner,
);

/// Not written in the theme itself, because two functions are never equal, see [_corners].
Widget _back(BuildContext _) => const LineIcon(Glyph.back);

ThemeData buildTheme([Brightness brightness = Brightness.light]) {
  final light = brightness == Brightness.light;
  final c = _colors(brightness);
  final paper = light ? const Color(0xFFEBF2ED) : const Color(0xFF051916);
  final text = TextTheme(
    headlineMedium: const TextStyle(fontSize: 28, height: 1.25, fontWeight: FontWeight.w600),
    titleLarge: const TextStyle(fontSize: 20, height: 1.3, fontWeight: FontWeight.w600),
    titleMedium: const TextStyle(fontSize: 16, height: 1.35, fontWeight: FontWeight.w600),
    bodyLarge: const TextStyle(fontSize: 16, height: 1.55),
    bodyMedium: TextStyle(fontSize: 14, height: 1.45, color: c.onSurfaceVariant),
    bodySmall: TextStyle(fontSize: 13, height: 1.4, color: c.onSurfaceVariant),
    labelLarge: const TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w600),
  );
  const button = Size(48, 48);
  OutlineInputBorder field(Color color, [double width = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: color, width: width),
  );
  return ThemeData(
    colorScheme: c,
    fontFamily: _font,
    textTheme: text,
    scaffoldBackgroundColor: paper,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: c.onSurface,
      iconTheme: IconThemeData(size: _icon, color: c.primary),
      actionsIconTheme: IconThemeData(size: _icon, color: c.primary),
      scrolledUnderElevation: 0,
      titleTextStyle: text.titleMedium!.copyWith(fontFamily: _font, color: c.onSurface),
      systemOverlayStyle: (light ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light).copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        systemNavigationBarIconBrightness: light ? Brightness.dark : Brightness.light,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: button, iconSize: _icon).copyWith(shape: _corners),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: button,
        foregroundColor: c.onSurface,
        side: BorderSide(color: c.outline),
      ).copyWith(shape: _corners),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: button, iconSize: 22).copyWith(shape: _corners),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        iconSize: _icon,
        foregroundColor: c.primary,
        disabledForegroundColor: c.onSurface.withValues(alpha: .38),
      ),
    ),
    iconTheme: IconThemeData(size: _icon, color: c.primary),
    actionIconTheme: const ActionIconThemeData(backButtonIconBuilder: _back),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      iconSize: _icon,
      backgroundColor: c.primary,
      foregroundColor: c.onPrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.surface,
      selectedColor: c.primaryContainer,
      checkmarkColor: c.accent,
      labelStyle: text.bodyMedium!.copyWith(fontFamily: _font, color: c.onSurface),
      side: BorderSide(color: c.outlineVariant),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: c.primary,
      titleTextStyle: text.bodyLarge!.copyWith(fontFamily: _font, color: c.onSurface, height: 1.4),
      subtitleTextStyle: text.bodySmall!.copyWith(fontFamily: _font),
      selectedColor: c.onPrimaryContainer,
      selectedTileColor: c.primaryContainer,
      shape: _corner,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surface,
      enabledBorder: field(c.outline),
      focusedBorder: field(c.accent, 2),
      errorBorder: field(c.error),
      focusedErrorBorder: field(c.error, 2),
      errorMaxLines: 3,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c.accent,
      selectionHandleColor: c.accent,
      selectionColor: c.marker.withValues(alpha: light ? .6 : .35),
    ),
    // A slip with a cut corner, like the icons.
    checkboxTheme: CheckboxThemeData(
      shape: const BeveledRectangleBorder(borderRadius: BorderRadius.only(topRight: Radius.circular(5))),
      fillColor: WidgetStateProperty.fromMap({
        WidgetState.disabled: Colors.transparent,
        WidgetState.selected: c.marker,
        WidgetState.any: Colors.transparent,
      }),
      checkColor: WidgetStatePropertyAll(c.onMarker),
      side: WidgetStateBorderSide.fromMap({
        WidgetState.disabled: BorderSide(color: c.outlineVariant, width: 2),
        WidgetState.selected: BorderSide(color: light ? c.onMarker : c.marker, width: 2),
        WidgetState.any: BorderSide(color: c.primary, width: 1.6),
      }),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      showDragHandle: true,
      constraints: BoxConstraints(maxWidth: 640),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: text.titleLarge!.copyWith(fontFamily: _font, color: c.onSurface),
    ),
    popupMenuTheme: PopupMenuThemeData(shape: _corner),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: _corner),
    dividerTheme: DividerThemeData(color: c.outlineVariant, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.accent,
      linearTrackColor: c.surfaceContainerHighest,
    ),
  );
}

/// Real pages are white. That is too bright beside the dark green, so they get the paper of the light theme, and its
/// marker, whatever the app looks like.
final pagePaper = buildTheme().scaffoldBackgroundColor;
final pageMarker = buildTheme().colorScheme.marker;

/// Under paper that lies on something.
const paperShadow = Color(0x40000000);
