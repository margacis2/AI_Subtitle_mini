import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// ThemeExtension carrying the active Liquid Glass state across all routes,
/// dialogs, bottom sheets, app bars, and custom panels.
class LiquidGlassThemeConfig extends ThemeExtension<LiquidGlassThemeConfig> {
  final bool enabled;
  final bool isAmoled;

  const LiquidGlassThemeConfig({
    this.enabled = false,
    this.isAmoled = false,
  });

  static bool isActive(BuildContext context) {
    return Theme.of(context).extension<LiquidGlassThemeConfig>()?.enabled ??
        false;
  }

  @override
  LiquidGlassThemeConfig copyWith({bool? enabled, bool? isAmoled}) {
    return LiquidGlassThemeConfig(
      enabled: enabled ?? this.enabled,
      isAmoled: isAmoled ?? this.isAmoled,
    );
  }

  @override
  LiquidGlassThemeConfig lerp(
    covariant ThemeExtension<LiquidGlassThemeConfig>? other,
    double t,
  ) {
    if (other is! LiquidGlassThemeConfig) return this;
    return t < 0.5 ? this : other;
  }
}

/// Root luminous wallpaper/ambient canvas rendered behind all transparent
/// Scaffolds when Apple Liquid Glass mode is enabled.
class LiquidGlassBackdropHost extends StatelessWidget {
  final bool enabled;
  final bool isAmoled;
  final Widget child;

  const LiquidGlassBackdropHost({
    super.key,
    required this.enabled,
    required this.isAmoled,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _LiquidAmbientPainter(
              isDark: isDark,
              isAmoled: isAmoled,
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _LiquidAmbientPainter extends CustomPainter {
  final bool isDark;
  final bool isAmoled;

  const _LiquidAmbientPainter({
    required this.isDark,
    required this.isAmoled,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // Base fill
    final baseColor = isDark
        ? (isAmoled ? const Color(0xFF000000) : const Color(0xFF070B16))
        : const Color(0xFFE9EFF9);
    canvas.drawRect(rect, Paint()..color = baseColor);

    // Three soft luminous aurora orbs for realistic glass refraction & depth
    void drawOrb(Offset centerFrac, double radiusFrac, Color color) {
      final center = Offset(size.width * centerFrac.dx, size.height * centerFrac.dy);
      final radius = size.longestSide * radiusFrac;
      final paint = Paint()
        ..shader = ui.Gradient.radial(
          center,
          radius,
          [color, color.withValues(alpha: 0.0)],
        );
      canvas.drawCircle(center, radius, paint);
    }

    if (isDark) {
      final alpha = isAmoled ? 0.22 : 0.34;
      drawOrb(const Offset(0.14, 0.12), 0.55, const Color(0xFF4F46E5).withValues(alpha: alpha));
      drawOrb(const Offset(0.88, 0.36), 0.52, const Color(0xFF0EA5E9).withValues(alpha: alpha * 0.85));
      drawOrb(const Offset(0.32, 0.86), 0.58, const Color(0xFF7C3AED).withValues(alpha: alpha * 0.80));
    } else {
      drawOrb(const Offset(0.15, 0.12), 0.58, const Color(0xFF818CF8).withValues(alpha: 0.35));
      drawOrb(const Offset(0.86, 0.34), 0.54, const Color(0xFF38BDF8).withValues(alpha: 0.30));
      drawOrb(const Offset(0.28, 0.85), 0.60, const Color(0xFFC084FC).withValues(alpha: 0.26));
    }
  }

  @override
  bool shouldRepaint(covariant _LiquidAmbientPainter oldDelegate) {
    return oldDelegate.isDark != isDark || oldDelegate.isAmoled != isAmoled;
  }
}

/// Shared AppBar that stays clean Material 3 by default and switches to a
/// translucent blurred glass navigation chrome when Apple Liquid Glass is on.
class StudioAppBar extends StatelessWidget implements PreferredSizeWidget {
  final Widget? title;
  final Widget? leading;
  final List<Widget>? actions;
  final double? titleSpacing;
  final bool centerTitle;
  final PreferredSizeWidget? bottom;

  const StudioAppBar({
    super.key,
    this.title,
    this.leading,
    this.actions,
    this.titleSpacing,
    this.centerTitle = false,
    this.bottom,
  });

  @override
  Size get preferredSize => Size.fromHeight(
        kToolbarHeight + (bottom?.preferredSize.height ?? 0.0),
      );

  @override
  Widget build(BuildContext context) {
    final glassOn = LiquidGlassThemeConfig.isActive(context);
    if (!glassOn) {
      return AppBar(
        title: title,
        leading: leading,
        actions: actions,
        titleSpacing: titleSpacing,
        centerTitle: centerTitle,
        bottom: bottom,
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tint = isDark
        ? const Color(0xFF0F1526).withValues(alpha: 0.55)
        : Colors.white.withValues(alpha: 0.62);
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.white.withValues(alpha: 0.85);

    return AppBar(
      title: title,
      leading: leading,
      actions: actions,
      titleSpacing: titleSpacing,
      centerTitle: centerTitle,
      bottom: bottom,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      flexibleSpace: ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: tint,
              border: Border(
                bottom: BorderSide(color: hairline, width: 0.8),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Wraps modal dialogs in a real refractive [AdaptiveGlass] platter when Apple
/// Liquid Glass is enabled, or renders a standard Material [AlertDialog] slot
/// otherwise. Keep interactive buttons inside opaque/solid (Rule 2).
class GlassAwareDialogSurface extends StatelessWidget {
  final Widget child;
  final double borderRadius;

  const GlassAwareDialogSurface({
    super.key,
    required this.child,
    this.borderRadius = 24,
  });

  @override
  Widget build(BuildContext context) {
    if (!LiquidGlassThemeConfig.isActive(context)) {
      return child;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final glassColor = isDark
        ? const Color(0xFF141B2D).withValues(alpha: 0.72)
        : Colors.white.withValues(alpha: 0.82);

    return AdaptiveGlass(
      shape: LiquidRoundedSuperellipse(borderRadius: borderRadius),
      quality: GlassQuality.standard,
      settings: LiquidGlassSettings(
        blur: 18,
        thickness: 22,
        glassColor: glassColor,
        lightIntensity: isDark ? 0.55 : 0.75,
        fresnelStrength: 1.0,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.22)
                : Colors.white.withValues(alpha: 0.90),
            width: 1,
          ),
        ),
        child: child,
      ),
    );
  }
}
