import 'package:flutter/material.dart';

/// DNK Radio brand palette — “ngôi nhà âm nhạc”: a dark, warm interior lit by
/// antique copper-gold light spilling through an arched window.
abstract final class DnkColors {
  // ---- ink / surfaces (plum-tinted near-black, never flat #000)
  static const Color ink = Color(0xFF08060A);
  static const Color ink2 = Color(0xFF0D0A12);
  static const Color surface = Color(0xFF14101C);
  static const Color surface2 = Color(0xFF1B1524);
  static const Color surface3 = Color(0xFF241C2F);
  static const Color border = Color(0xFF35283F);
  static const Color borderSoft = Color(0xFF261E31);

  // ---- antique gold / copper (primary brand)
  static const Color gold = Color(0xFFD4A24C);
  static const Color goldDeep = Color(0xFF9A6B2C);
  static const Color goldBright = Color(0xFFF0CE8E);
  static const Color goldGlow = Color(0xFFFFE7B0);
  static const Color copper = Color(0xFFB5773F);

  // ---- moon / secondary accent (Chang'e night sky)
  static const Color moon = Color(0xFFCFE3F5);
  static const Color moonDim = Color(0xFF9FB8CF);
  static const Color lotus = Color(0xFFF3A6C0);
  static const Color jade = Color(0xFF7FD8C4);

  // ---- semantic
  static const Color heart = Color(0xFFFF5C8A);
  static const Color live = Color(0xFFFF3B5C);
  static const Color success = Color(0xFF4ADE80);
  static const Color warning = Color(0xFFF5A524);
  static const Color danger = Color(0xFFFF5A5F);

  // ---- text
  static const Color textPrimary = Color(0xFFF6F1EA);
  static const Color textSecondary = Color(0xFFB6A9C0);
  static const Color textTertiary = Color(0xFF8B7E99);
  static const Color textOnGold = Color(0xFF241603);

  // ---- gradients
  static const LinearGradient goldGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [goldBright, gold, copper, goldDeep],
    stops: [0.0, 0.36, 0.72, 1.0],
  );

  static const LinearGradient goldSheen = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFF7E6BC), Color(0xFFD9A652), Color(0xFF8C6A2F)],
    stops: [0.0, 0.55, 1.0],
  );

  /// The light that pours out of the vault door.
  static const RadialGradient portalLight = RadialGradient(
    colors: [Color(0xFFFFF3D0), Color(0xFFF0C983), Color(0x00D4A24C)],
    stops: [0.0, 0.42, 1.0],
  );

  static const RadialGradient moonGlow = RadialGradient(
    colors: [Color(0xFFF4FAFF), Color(0xFFBFD9F0), Color(0x00A8C6E8)],
    stops: [0.0, 0.5, 1.0],
  );

  static const LinearGradient nightSky = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF0A0A18), Color(0xFF14101C), Color(0xFF231A2B)],
  );

  static const LinearGradient cardSheen = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0x1FFFFFFF), Color(0x08FFFFFF)],
  );

  static const LinearGradient liveGradient = LinearGradient(
    colors: [Color(0xFFFF5C8A), Color(0xFFFF3B5C)],
  );

  // ---- shadows
  static List<BoxShadow> get goldGlowShadow => [
        BoxShadow(color: gold.withValues(alpha: 0.35), blurRadius: 24, spreadRadius: 1),
      ];

  static List<BoxShadow> get softShadow => [
        BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 18, offset: const Offset(0, 8)),
      ];
}

/// Material Design 3 token layer.
///
/// The brand palette above stays the source of colour truth; these are the MD3
/// *roles* the newer surfaces speak in (surface containers, on-surface variants,
/// outlines, state-layer opacities and the emphasised easing curve). Keeping them
/// in one place is what makes the shell, the lobby header and the navigation
/// surfaces look like one system instead of three hand-tuned greys.
abstract final class Md3 {
  // ---- surface container ladder (dark theme: lowest → highest elevation)
  static const Color surfaceContainerLowest = Color(0xFF0A070E);
  static const Color surfaceContainerLow = Color(0xFF110D18);
  static const Color surfaceContainer = Color(0xFF16111F);
  static const Color surfaceContainerHigh = Color(0xFF1D1727);
  static const Color surfaceContainerHighest = DnkColors.surface3;

  // ---- content roles
  static const Color onSurface = DnkColors.textPrimary;
  static const Color onSurfaceVariant = DnkColors.textSecondary;
  static const Color outline = Color(0xFF4A3A57);
  static const Color outlineVariant = DnkColors.borderSoft;

  // ---- state layers, exactly as the MD3 spec grades them
  static const double stateHover = 0.08;
  static const double stateFocus = 0.10;
  static const double statePressed = 0.12;
  static const double stateDragged = 0.16;

  /// MD3 emphasised motion: fast start, long settle. Used for navigation
  /// indicators and anything that must read as "the system moved, not a page".
  static const Duration emphasized = Duration(milliseconds: 340);
  static const Curve emphasizedCurve = Cubic(0.2, 0.0, 0.0, 1.0);

  /// MD3 standard motion for state changes.
  static const Duration standard = Duration(milliseconds: 200);
  static const Curve standardCurve = Cubic(0.2, 0.0, 0.0, 1.0);

  /// Filled-button shape radius (MD3 "full").
  static const double shapeFull = 999;
}

/// Spacing / radius / duration tokens (8pt rhythm).
abstract final class DnkSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
}

abstract final class DnkRadius {
  static const double sm = 10;
  static const double md = 16;
  static const double lg = 22;
  static const double xl = 28;
  static const double pill = 999;

  /// The signature arch: a rounded window with a narrow top.
  static const BorderRadius arch = BorderRadius.only(
    topLeft: Radius.circular(120),
    topRight: Radius.circular(120),
    bottomLeft: Radius.circular(18),
    bottomRight: Radius.circular(18),
  );
}

abstract final class DnkDurations {
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration normal = Duration(milliseconds: 280);
  static const Duration slow = Duration(milliseconds: 520);
  static const Duration splash = Duration(milliseconds: 2600);
}
