import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';

// =====================================================================
// 1. DATA: palette + surface style
// =====================================================================
enum SurfaceKind { glass, neumorphic, clay, brutal, neon, flat, folk }
enum SurfaceVariant { raised, inset }

class AppPalette {
  final String id;
  final String name;
  final Brightness brightness;
  final List<Color> background; // page gradient
  final Color surface;
  final Color accentA;
  final Color accentB;
  final Color onSurface;
  final Color border;
  final Color shadowDark;
  final Color shadowLight;
  final SurfaceKind kind;
  final double radius;
  final double borderWidth;
  final bool blobs; // glow blobs in background
  final String? fontFamily;

  const AppPalette({
    required this.id,
    required this.name,
    required this.brightness,
    required this.background,
    required this.surface,
    required this.accentA,
    required this.accentB,
    required this.onSurface,
    required this.kind,
    this.border = const Color(0x2EFFFFFF),
    this.shadowDark = const Color(0xFF000000),
    this.shadowLight = const Color(0xFFFFFFFF),
    this.radius = 20,
    this.borderWidth = 1,
    this.blobs = false,
    this.fontFamily,
  });

  bool get isDark => brightness == Brightness.dark;
}

// =====================================================================
// 2. THE THEMES (add your own here)
// =====================================================================
class AppPalettes {
  static const glassDark = AppPalette(
    id: 'glass_dark',
    name: 'Glass Dark',
    brightness: Brightness.dark,
    background: [Color(0xFF0B0F2B), Color(0xFF1A237E), Color(0xFF5E35B1)],
    surface: Color(0xFF1B1F4B),
    accentA: Color(0xFF7C4DFF),
    accentB: Color(0xFF00E5FF),
    onSurface: Colors.white,
    kind: SurfaceKind.glass,
    radius: 24,
    blobs: true,
  );

  static const glassLight = AppPalette(
    id: 'glass_light',
    name: 'Glass Light',
    brightness: Brightness.light,
    background: [Color(0xFFF3F4FF), Color(0xFFC5CAE9), Color(0xFFD1C4E9)],
    surface: Color(0xFFE6E9F5),
    accentA: Color(0xFF5C6BC0),
    accentB: Color(0xFF00ACC1),
    onSurface: Color(0xFF1A237E),
    kind: SurfaceKind.glass,
    radius: 24,
    blobs: true,
  );

  static const neumorphicDark = AppPalette(
    id: 'neu_dark',
    name: 'Neumorphic Dark',
    brightness: Brightness.dark,
    background: [Color(0xFF1B1F4B), Color(0xFF1B1F4B)],
    surface: Color(0xFF1B1F4B),
    accentA: Color(0xFF7C4DFF),
    accentB: Color(0xFF00E5FF),
    onSurface: Colors.white,
    kind: SurfaceKind.neumorphic,
    shadowDark: Color(0xFF10132F),
    shadowLight: Color(0xFF282E6B),
    radius: 18,
  );

  static const neumorphicLight = AppPalette(
    id: 'neu_light',
    name: 'Neumorphic Light',
    brightness: Brightness.light,
    background: [Color(0xFFE6E9F5), Color(0xFFE6E9F5)],
    surface: Color(0xFFE6E9F5),
    accentA: Color(0xFF5C6BC0),
    accentB: Color(0xFF00ACC1),
    onSurface: Color(0xFF2A2F55),
    kind: SurfaceKind.neumorphic,
    shadowDark: Color(0xFFB8BDD6),
    shadowLight: Colors.white,
    radius: 18,
  );

  static const neonCyber = AppPalette(
    id: 'neon_cyber',
    name: 'Neon Cyber',
    brightness: Brightness.dark,
    background: [Color(0xFF05010F), Color(0xFF0D0221), Color(0xFF1A0536)],
    surface: Color(0xFF120826),
    accentA: Color(0xFFFF00E5),
    accentB: Color(0xFF00F0FF),
    onSurface: Colors.white,
    kind: SurfaceKind.neon,
    radius: 14,
    blobs: true,
  );

  static const aurora = AppPalette(
    id: 'aurora',
    name: 'Aurora',
    brightness: Brightness.dark,
    background: [Color(0xFF020B1A), Color(0xFF063B4F), Color(0xFF0B6E5C)],
    surface: Color(0xFF0A2A3A),
    accentA: Color(0xFF64FFDA),
    accentB: Color(0xFF7C4DFF),
    onSurface: Colors.white,
    kind: SurfaceKind.glass,
    radius: 26,
    blobs: true,
  );

  static const brutalLight = AppPalette(
    id: 'brutal_light',
    name: 'Neobrutal Light',
    brightness: Brightness.light,
    background: [Color(0xFFFFF8E1), Color(0xFFFFF8E1)],
    surface: Colors.white,
    accentA: Color(0xFFFF5C8A),
    accentB: Color(0xFF4DD0E1),
    onSurface: Colors.black,
    kind: SurfaceKind.brutal,
    border: Colors.black,
    radius: 6,
    borderWidth: 3,
  );

  static const brutalYellow = AppPalette(
    id: 'brutal_yellow',
    name: 'Neobrutal Yellow',
    brightness: Brightness.light,
    background: [Color(0xFFFFE14D), Color(0xFFFFE14D)],
    surface: Colors.white,
    accentA: Color(0xFF7C4DFF),
    accentB: Color(0xFFFF5C8A),
    onSurface: Colors.black,
    kind: SurfaceKind.brutal,
    border: Colors.black,
    radius: 4,
    borderWidth: 3,
  );

  static const clayPastel = AppPalette(
    id: 'clay_pastel',
    name: 'Clay Pastel',
    brightness: Brightness.light,
    background: [Color(0xFFFDE2F3), Color(0xFFE2D9FF), Color(0xFFD6F0FF)],
    surface: Color(0xFFF6EEFF),
    accentA: Color(0xFF9B7BFF),
    accentB: Color(0xFFFF8FB8),
    onSurface: Color(0xFF3B2F63),
    kind: SurfaceKind.clay,
    shadowDark: Color(0xFFC9B8EA),
    shadowLight: Colors.white,
    radius: 28,
  );

  static const sunset = AppPalette(
    id: 'sunset',
    name: 'Sunset',
    brightness: Brightness.dark,
    background: [Color(0xFF2B0A3D), Color(0xFFC2185B), Color(0xFFFF8F00)],
    surface: Color(0xFF3A1450),
    accentA: Color(0xFFFFB300),
    accentB: Color(0xFFFF4081),
    onSurface: Colors.white,
    kind: SurfaceKind.glass,
    radius: 24,
    blobs: true,
  );

  static const minimalDark = AppPalette(
    id: 'minimal_dark',
    name: 'Minimal Dark',
    brightness: Brightness.dark,
    background: [Color(0xFF0F1115), Color(0xFF0F1115)],
    surface: Color(0xFF1A1D24),
    accentA: Color(0xFF4C8DFF),
    accentB: Color(0xFF7DD3FC),
    onSurface: Color(0xFFE6E8EE),
    kind: SurfaceKind.flat,
    radius: 12,
  );

  /// Original warm Indian terracotta (geru) backdrop paired with panels
  /// darkened 60% from the parchment tone, light ivory ink, sindoor, and gold.
  static const geruFolk = AppPalette(
    id: 'geru_folk',
    name: 'Geru Folk',
    brightness: Brightness.dark,
    background: [Color(0xFF8E341D), Color(0xFFA84224), Color(0xFF6B2313)],
    surface: Color(0xFF6E4938), // 60% darker warm clay from #F6EBDC
    accentA: Color(0xFFE86A33), // warm sindoor vermilion
    accentB: Color(0xFFF5B642), // glowing haldi / diya gold
    onSurface: Color(0xFFFFF6E8), // crisp warm rice-paste ivory
    kind: SurfaceKind.folk,
    border: Color(0xFFD4885A),
    shadowDark: Color(0xFF3A120A),
    shadowLight: Color(0xFFFDF5E6),
    radius: 14,
    borderWidth: 1.2,
  );

  static const liquidGlass = AppPalette(
    id: 'liquid_glass',
    name: 'Liquid Glass',
    brightness: Brightness.dark,
    background: [Color(0xFF0A1228), Color(0xFF142B4D), Color(0xFF0E445A)],
    surface: Color(0xFF18304F),
    accentA: Color(0xFF60A5FA),
    accentB: Color(0xFF67E8F9),
    onSurface: Color(0xFFF4F9FF),
    kind: SurfaceKind.glass,
    radius: 22,
    blobs: true,
  );

  static const List<AppPalette> all = [
    liquidGlass, geruFolk, glassDark, glassLight, neumorphicDark, neumorphicLight, neonCyber,
    aurora, brutalLight, brutalYellow, clayPastel, sunset, minimalDark,
  ];

  static AppPalette byId(String? id) =>
      all.firstWhere((p) => p.id == id, orElse: () => liquidGlass);
}

// =====================================================================
// 3. ThemeData builder + ThemeExtension (lets widgets read the palette)
// =====================================================================
class AppStyleTokens extends ThemeExtension<AppStyleTokens> {
  final AppPalette palette;
  const AppStyleTokens(this.palette);

  @override
  AppStyleTokens copyWith({AppPalette? palette}) =>
      AppStyleTokens(palette ?? this.palette);

  @override
  AppStyleTokens lerp(ThemeExtension<AppStyleTokens>? other, double t) =>
      (other is AppStyleTokens && t >= 0.5) ? other : this;
}

extension AppThemeContext on BuildContext {
  AppPalette get palette =>
      Theme.of(this).extension<AppStyleTokens>()?.palette ?? AppPalettes.minimalDark;

  ArtooSemanticColors get semanticColors => ArtooSemanticColors.forPalette(palette);
}

class ArtooSemanticColors {
  final Color success;
  final Color warning;
  final Color danger;
  final Color info;
  final Color diffAddBg;
  final Color diffRemoveBg;

  const ArtooSemanticColors({
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
    required this.diffAddBg,
    required this.diffRemoveBg,
  });

  factory ArtooSemanticColors.forPalette(AppPalette p) {
    final brutal = p.kind == SurfaceKind.brutal;
    final folk = p.kind == SurfaceKind.folk;
    if (folk) {
      return ArtooSemanticColors(
        success: const Color(0xFF5AC98A), // soft neem mint
        warning: const Color(0xFFF2B441), // haldi diya gold
        danger: const Color(0xFFF26D5B), // kumkum coral
        info: p.accentB,
        diffAddBg: const Color(0x285AC98A),
        diffRemoveBg: const Color(0x28F26D5B),
      );
    }
    if (p.isDark) {
      return ArtooSemanticColors(
        success: const Color(0xFF4ADE80),
        warning: const Color(0xFFFBBF24),
        danger: const Color(0xFFF87171),
        info: p.accentB,
        diffAddBg: const Color(0x284ADE80),
        diffRemoveBg: const Color(0x28F87171),
      );
    }
    return ArtooSemanticColors(
      success: brutal ? const Color(0xFF008A3E) : const Color(0xFF15803D),
      warning: brutal ? const Color(0xFFB45309) : const Color(0xFFD97706),
      danger: brutal ? const Color(0xFFD00000) : const Color(0xFFDC2626),
      info: p.accentA,
      diffAddBg: const Color(0x2416A34A),
      diffRemoveBg: const Color(0x24DC2626),
    );
  }
}

ThemeData buildAppTheme(AppPalette p) {
  final outlineSubtle = p.onSurface.withValues(alpha: 0.09);
  final outlineFaint = p.onSurface.withValues(alpha: 0.05);
  final inputFill = p.isDark
      ? Color.lerp(p.background.first, p.surface, 0.42)!
      : Colors.white.withValues(alpha: 0.78);
  // High-contrast selection color tuned for readability (especially on Geru Folk).
  final selectionBg = p.kind == SurfaceKind.folk
      ? const Color(0xFF0F766E).withValues(alpha: 0.78) // peacock teal vs terracotta
      : p.isDark
          ? const Color(0xFF2563EB).withValues(alpha: 0.58)
          : p.accentA.withValues(alpha: 0.28);

  final scheme = ColorScheme.fromSeed(
    seedColor: p.accentA,
    brightness: p.brightness,
  ).copyWith(
    primary: p.accentA,
    secondary: p.accentB,
    surface: p.surface,
    onSurface: p.onSurface,
    outline: outlineSubtle,
    outlineVariant: outlineFaint,
  );
  final base = ThemeData(
    useMaterial3: true,
    brightness: p.brightness,
    colorScheme: scheme,
    fontFamily: p.fontFamily,
  );
  return base.copyWith(
    scaffoldBackgroundColor: p.background.first,
    textTheme: base.textTheme.apply(bodyColor: p.onSurface, displayColor: p.onSurface),
    textSelectionTheme: TextSelectionThemeData(
      selectionColor: selectionBg,
      cursorColor: p.accentB,
      selectionHandleColor: p.accentB,
    ),
    extensions: <ThemeExtension<dynamic>>[AppStyleTokens(p)],
    sliderTheme: SliderThemeData(
      activeTrackColor: p.accentB,
      thumbColor: p.accentB,
      inactiveTrackColor: p.onSurface.withValues(alpha: 0.12),
      overlayColor: p.accentB.withValues(alpha: 0.16),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: inputFill,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: outlineFaint),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: outlineFaint),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: p.accentA.withValues(alpha: 0.55), width: 1.4),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: p.onSurface.withValues(alpha: 0.03)),
      ),
      labelStyle: TextStyle(color: p.onSurface.withValues(alpha: 0.65), fontSize: 12),
      floatingLabelStyle: TextStyle(color: p.accentB, fontSize: 12),
      hintStyle: TextStyle(color: p.onSurface.withValues(alpha: 0.42)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: p.onSurface.withValues(alpha: 0.035),
        foregroundColor: p.onSurface.withValues(alpha: 0.9),
        side: BorderSide(color: outlineSubtle),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: WidgetStatePropertyAll(BorderSide(color: outlineSubtle)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return p.accentA.withValues(alpha: 0.22);
          }
          return p.onSurface.withValues(alpha: 0.03);
        }),
      ),
    ),
    expansionTileTheme: const ExpansionTileThemeData(
      shape: Border(),
      collapsedShape: Border(),
    ),
    chipTheme: base.chipTheme.copyWith(
      side: BorderSide(color: outlineSubtle),
      backgroundColor: p.onSurface.withValues(alpha: 0.04),
    ),
    dividerColor: outlineFaint,
    dividerTheme: DividerThemeData(color: outlineFaint, thickness: 1),
    iconTheme: IconThemeData(color: p.onSurface),
    dropdownMenuTheme: DropdownMenuThemeData(
      textStyle: TextStyle(color: p.onSurface),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.surface,
      contentTextStyle: TextStyle(color: p.onSurface),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

// =====================================================================
// 4. CONTROLLER (set / cycle / restore by id)
// =====================================================================
class AppThemeController extends ChangeNotifier {
  AppThemeController._();
  static final AppThemeController instance = AppThemeController._();

  AppPalette _current = AppPalettes.liquidGlass;
  ThemeData? _cache;

  AppPalette get current => _current;
  ThemeData get themeData => _cache ??= buildAppTheme(_current);

  void set(AppPalette p) {
    if (p.id == _current.id) return;
    _current = p;
    _cache = null;
    notifyListeners();
  }

  void setById(String? id) => set(AppPalettes.byId(id));

  void next() {
    final i = AppPalettes.all.indexWhere((p) => p.id == _current.id);
    set(AppPalettes.all[(i + 1) % AppPalettes.all.length]);
  }
}

/// Wrap your MaterialApp with this.
class AppThemeScope extends StatelessWidget {
  final Widget Function(BuildContext context, ThemeData theme) builder;
  const AppThemeScope({super.key, required this.builder});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppThemeController.instance,
      builder: (ctx, _) => builder(ctx, AppThemeController.instance.themeData),
    );
  }
}

// =====================================================================
// 5. REUSABLE STYLED WIDGETS
// =====================================================================
class StyledBackground extends StatelessWidget {
  final Widget child;
  const StyledBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final colors = p.background.length > 1
        ? p.background
        : [p.background.first, p.background.first];
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (p.blobs) ...[
            Positioned(top: -120, left: -80, child: _Blob(color: p.accentA, size: 380)),
            Positioned(bottom: -140, right: -60, child: _Blob(color: p.accentB, size: 340)),
          ],
          if (p.kind == SurfaceKind.folk)
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: _GeruFolkBackdropPainter()),
              ),
            ),
          child,
        ],
      ),
    );
  }
}

/// Subtle rice-paste (chawal / aipan) folk border dots and corner diamond
/// motifs painted softly over the warm terracotta (geru) backdrop.
class _GeruFolkBackdropPainter extends CustomPainter {
  const _GeruFolkBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = const Color(0xFFFDF5E6).withValues(alpha: 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final dotPaint = Paint()
      ..color = const Color(0xFFFDF5E6).withValues(alpha: 0.16)
      ..style = PaintingStyle.fill;
    final goldDot = Paint()
      ..color = const Color(0xFFF59E0B).withValues(alpha: 0.22)
      ..style = PaintingStyle.fill;

    // Fine inner rice-paste frame line.
    const inset = 6.0;
    final frame = Rect.fromLTWH(
      inset,
      inset,
      (size.width - inset * 2).clamp(0.0, size.width),
      (size.height - inset * 2).clamp(0.0, size.height),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(frame, const Radius.circular(14)),
      linePaint,
    );

    // Repeating Warli / Aipan geometric dot trail along top & bottom edges.
    for (double x = 44; x < size.width - 44; x += 36) {
      canvas.drawCircle(Offset(x, 6), 1.9, dotPaint);
      canvas.drawCircle(Offset(x + 18, 6), 1.2, goldDot);
      canvas.drawCircle(Offset(x, size.height - 6), 1.9, dotPaint);
      canvas.drawCircle(Offset(x + 18, size.height - 6), 1.2, goldDot);
    }

    // Subtle corner lotus / diamond motifs.
    final corners = [
      const Offset(28, 28),
      Offset(size.width - 28, 28),
      Offset(28, size.height - 28),
      Offset(size.width - 28, size.height - 28),
    ];
    for (final c in corners) {
      canvas.drawCircle(c, 22, linePaint);
      for (int i = 0; i < 8; i++) {
        final a = i * math.pi / 4;
        final pt = Offset(c.dx + math.cos(a) * 22, c.dy + math.sin(a) * 22);
        canvas.drawCircle(pt, i.isEven ? 2.1 : 1.3, i.isEven ? dotPaint : goldDot);
      }
      final diamond = Path()
        ..moveTo(c.dx, c.dy - 11)
        ..lineTo(c.dx + 11, c.dy)
        ..lineTo(c.dx, c.dy + 11)
        ..lineTo(c.dx - 11, c.dy)
        ..close();
      canvas.drawPath(diamond, linePaint);
      canvas.drawCircle(c, 2.8, goldDot);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _GlassSpecularRimPainter extends CustomPainter {
  final double radius;
  final Color topColor;
  final Color bottomColor;
  final double strokeWidth;

  const _GlassSpecularRimPainter({
    required this.radius,
    required this.topColor,
    required this.bottomColor,
    this.strokeWidth = 1.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(strokeWidth / 2),
      Radius.circular(radius),
    );
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [topColor, topColor.withValues(alpha: topColor.a * 0.35), bottomColor],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, borderPaint);

    // Subtle crisp top-edge specular sheen.
    final sheenRect = Rect.fromLTWH(radius * 0.5, 0.5, (size.width - radius).clamp(0.0, size.width), 1.0);
    final sheenPaint = Paint()
      ..shader = LinearGradient(
        colors: [
          Colors.white.withValues(alpha: 0),
          topColor.withValues(alpha: (topColor.a * 1.1).clamp(0.0, 0.85)),
          Colors.white.withValues(alpha: 0),
        ],
      ).createShader(sheenRect);
    canvas.drawRect(sheenRect, sheenPaint);
  }

  @override
  bool shouldRepaint(covariant _GlassSpecularRimPainter old) =>
      old.radius != radius ||
      old.topColor != topColor ||
      old.bottomColor != bottomColor ||
      old.strokeWidth != strokeWidth;
}

class _Blob extends StatelessWidget {
  final Color color;
  final double size;
  const _Blob({required this.color, required this.size});

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [color.withValues(alpha: 0.45), color.withValues(alpha: 0)],
            ),
          ),
        ),
      );
}

/// Panel / card / input container that adapts to the current style.
class StyledSurface extends StatelessWidget {
  final Widget child;
  final SurfaceVariant variant;
  final EdgeInsets padding;
  final double? radius;
  final double? width;
  final double? height;
  final BoxConstraints? constraints;
  final Color? borderColor;
  final bool enableBlur;

  const StyledSurface({
    super.key,
    required this.child,
    this.variant = SurfaceVariant.raised,
    this.padding = const EdgeInsets.all(16),
    this.radius,
    this.width,
    this.height,
    this.constraints,
    this.borderColor,
    this.enableBlur = true,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final r = radius ?? p.radius;
    final inset = variant == SurfaceVariant.inset;
    final br = BorderRadius.circular(r);

    if (p.kind == SurfaceKind.glass) {
      if (inset) {
        return Container(
          width: width,
          height: height,
          constraints: constraints,
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: br,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.black.withValues(alpha: p.isDark ? 0.28 : 0.06),
                Colors.black.withValues(alpha: p.isDark ? 0.12 : 0.02),
              ],
            ),
            border: Border.all(
              color: borderColor ??
                  Colors.white.withValues(alpha: p.isDark ? 0.12 : 0.55),
            ),
          ),
          child: child,
        );
      }
      final isLiquid = p.id == 'liquid_glass';
      final rimTop = Colors.white.withValues(alpha: p.isDark ? (isLiquid ? 0.34 : 0.24) : 0.88);
      final rimBottom = Colors.white.withValues(alpha: p.isDark ? 0.06 : 0.34);
      final bodyColors = p.isDark
          ? [
              Colors.white.withValues(alpha: isLiquid ? 0.17 : 0.14),
              p.surface.withValues(alpha: isLiquid ? 0.22 : 0.16),
              Colors.white.withValues(alpha: isLiquid ? 0.06 : 0.04),
            ]
          : [
              Colors.white.withValues(alpha: 0.78),
              Colors.white.withValues(alpha: 0.42),
              Colors.white.withValues(alpha: 0.28),
            ];
      final innerGlass = CustomPaint(
        foregroundPainter: borderColor == null
            ? _GlassSpecularRimPainter(
                radius: r,
                topColor: rimTop,
                bottomColor: rimBottom,
                strokeWidth: isLiquid ? 1.2 : 1.0,
              )
            : null,
        child: Container(
          width: width,
          height: height,
          constraints: constraints,
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: br,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: bodyColors,
              stops: const [0.0, 0.45, 1.0],
            ),
            border: borderColor != null ? Border.all(color: borderColor!) : null,
          ),
          child: child,
        ),
      );
      return Container(
        decoration: BoxDecoration(
          borderRadius: br,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: p.isDark ? 0.28 : 0.08),
              blurRadius: isLiquid ? 22 : 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: br,
          child: enableBlur
              ? BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: isLiquid ? 22 : 16,
                    sigmaY: isLiquid ? 22 : 16,
                  ),
                  child: innerGlass,
                )
              : innerGlass,
        ),
      );
    }
    return Container(
      width: width,
      height: height,
      constraints: constraints,
      padding: padding,
      decoration: _decoration(p, br, inset),
      child: child,
    );
  }

  BoxDecoration _decoration(AppPalette p, BorderRadius br, bool inset) {
    switch (p.kind) {
      case SurfaceKind.neumorphic:
        return BoxDecoration(
          color: p.surface,
          borderRadius: br,
          boxShadow: inset
              ? null
              : [
                  BoxShadow(color: p.shadowDark, offset: const Offset(5, 5), blurRadius: 12),
                  BoxShadow(color: p.shadowLight.withValues(alpha: 0.8), offset: const Offset(-5, -5), blurRadius: 12),
                ],
          gradient: inset
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [p.shadowDark, p.surface],
                )
              : null,
          border: borderColor != null
              ? Border.all(color: borderColor!)
              : (inset ? Border.all(color: Colors.black.withValues(alpha: 0.1)) : null),
        );
      case SurfaceKind.clay:
        return BoxDecoration(
          borderRadius: br,
          border: borderColor != null ? Border.all(color: borderColor!) : null,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: inset
                ? [Color.lerp(p.surface, Colors.black, 0.08)!, p.surface]
                : [Color.lerp(p.surface, Colors.white, 0.45)!, p.surface],
          ),
          boxShadow: inset
              ? null
              : [
                  BoxShadow(color: p.shadowDark, offset: const Offset(8, 8), blurRadius: 18),
                  BoxShadow(color: p.shadowLight, offset: const Offset(-6, -6), blurRadius: 12),
                ],
        );
      case SurfaceKind.brutal:
        return BoxDecoration(
          color: inset ? Color.lerp(p.surface, p.accentB, 0.18) : p.surface,
          borderRadius: br,
          border: Border.all(color: borderColor ?? p.border, width: p.borderWidth),
          boxShadow: inset
              ? null
              : [BoxShadow(color: p.border, offset: Offset(p.borderWidth * 2, p.borderWidth * 2), blurRadius: 0)],
        );
      case SurfaceKind.neon:
        return BoxDecoration(
          color: inset ? Colors.black.withValues(alpha: 0.35) : p.surface.withValues(alpha: 0.75),
          borderRadius: br,
          border: Border.all(
            color: borderColor ?? (inset ? p.accentA : p.accentB).withValues(alpha: inset ? 0.6 : 0.9),
            width: inset ? 1 : 1.5,
          ),
          boxShadow: inset
              ? null
              : [BoxShadow(color: (borderColor ?? p.accentB).withValues(alpha: 0.35), blurRadius: 18, spreadRadius: 1)],
        );
      case SurfaceKind.folk:
        return BoxDecoration(
          color: inset
              ? Color.lerp(p.surface, Colors.black, 0.22)
              : p.surface.withValues(alpha: 0.96),
          borderRadius: br,
          border: Border.all(
            color: borderColor ??
                p.border.withValues(alpha: inset ? 0.36 : 0.56),
            width: inset ? 1.0 : p.borderWidth,
          ),
          boxShadow: inset
              ? null
              : [
                  BoxShadow(
                    color: p.shadowDark.withValues(alpha: 0.32),
                    offset: const Offset(0, 4),
                    blurRadius: 10,
                  ),
                ],
        );
      case SurfaceKind.flat:
      case SurfaceKind.glass:
        return BoxDecoration(
          color: inset ? p.onSurface.withValues(alpha: 0.05) : p.surface,
          borderRadius: br,
          border: Border.all(color: borderColor ?? p.onSurface.withValues(alpha: 0.08)),
        );
    }
  }
}

/// Primary action button that adapts to the current style.
class StyledButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool compact;
  const StyledButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.compact = true,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final enabled = onPressed != null;
    final br = BorderRadius.circular(
      compact ? p.radius.clamp(6, 12).toDouble() : p.radius.clamp(4, 18).toDouble(),
    );
    final brutal = p.kind == SurfaceKind.brutal;
    final fg = brutal ? Colors.black : Colors.white;

    final deco = brutal
        ? BoxDecoration(
            color: p.accentA,
            borderRadius: br,
            border: Border.all(color: p.border, width: p.borderWidth),
            boxShadow: [
              BoxShadow(
                color: p.border,
                offset: Offset(
                  compact ? p.borderWidth : p.borderWidth * 1.5,
                  compact ? p.borderWidth : p.borderWidth * 1.5,
                ),
              ),
            ],
          )
        : BoxDecoration(
            borderRadius: br,
            gradient: LinearGradient(colors: [p.accentA, p.accentB]),
            boxShadow: enabled
                ? [
                    BoxShadow(
                      color: p.accentA.withValues(alpha: compact ? 0.32 : 0.48),
                      blurRadius: compact ? 12 : 24,
                      offset: Offset(0, compact ? 3 : 8),
                    ),
                  ]
                : null,
          );

    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: InkWell(
        borderRadius: br,
        onTap: onPressed,
        child: Container(
          padding: EdgeInsets.symmetric(
            vertical: compact ? 9 : 16,
            horizontal: compact ? 14 : 20,
          ),
          alignment: Alignment.center,
          decoration: deco,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, color: fg, size: compact ? 15 : 18),
                SizedBox(width: compact ? 6 : 8),
              ],
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w600,
                    fontSize: compact ? 12.5 : 15,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Text with an accent gradient.
class GradientTitle extends StatelessWidget {
  final String text;
  final double size;
  const GradientTitle(this.text, {super.key, this.size = 28});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (p.kind == SurfaceKind.brutal) {
      return Text(text, style: TextStyle(fontSize: size, fontWeight: FontWeight.w900, color: p.onSurface));
    }
    return ShaderMask(
      shaderCallback: (r) => LinearGradient(colors: [p.onSurface, p.accentB]).createShader(r),
      child: Text(text, style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: Colors.white)),
    );
  }
}

// =====================================================================
// 6. THEME SWITCHERS
// =====================================================================
/// Compact popup menu to pick any theme.
class ThemeMenuButton extends StatelessWidget {
  const ThemeMenuButton({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppThemeController.instance;
    return PopupMenuButton<AppPalette>(
      tooltip: 'Change theme',
      icon: Icon(Icons.palette_outlined, color: context.palette.accentB),
      onSelected: c.set,
      itemBuilder: (_) => [
        for (final p in AppPalettes.all)
          PopupMenuItem(
            value: p,
            child: Row(children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [p.accentA, p.accentB]),
                ),
              ),
              const SizedBox(width: 10),
              Text(p.name),
              if (p.id == c.current.id) ...[
                const Spacer(),
                const Icon(Icons.check, size: 16),
              ],
            ]),
          ),
      ],
    );
  }
}

/// Chip row to pick a theme (for a settings screen).
class ThemePicker extends StatelessWidget {
  const ThemePicker({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppThemeController.instance;
    return ListenableBuilder(
      listenable: c,
      builder: (_, _) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final p in AppPalettes.all)
            ChoiceChip(
              label: Text(p.name),
              selected: p.id == c.current.id,
              onSelected: (_) => c.set(p),
              avatar: CircleAvatar(
                backgroundColor: p.accentA,
                child: CircleAvatar(radius: 5, backgroundColor: p.accentB),
              ),
            ),
        ],
      ),
    );
  }
}

/// One-tap button that cycles through every theme.
class ThemeCycleButton extends StatelessWidget {
  const ThemeCycleButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Next theme',
        icon: Icon(Icons.auto_awesome, color: context.palette.accentB),
        onPressed: AppThemeController.instance.next,
      );
}
