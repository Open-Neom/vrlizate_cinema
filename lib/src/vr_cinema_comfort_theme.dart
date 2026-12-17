import 'package:flutter/material.dart';
import 'package:vrlizate_scene/vrlizate_scene.dart' show VrLook;

/// Low-glare, low-blue-light palette designed for comfortable TV & Cinema
/// viewing in smartphone VR lenses and 1D handheld mode without OLED halation
/// or stark white-on-black eye fatigue.
abstract final class VrCinemaComfortTheme {
  static const Color bgDeep = Color(0xFF121620);
  static const Color bgSurface = Color(0xFF1A202E);
  static const Color bgCard = Color(0xFF222A3B);
  static const Color bgCardFocused = Color(0xFF2D384F);

  /// Warm off-white (~88% luminance) avoids chromatic halation in VR optics.
  static const Color textPrimary = Color(0xFFECE8DF);
  static const Color textSecondary = Color(0xFFB7B2A8);
  static const Color textMuted = Color(0xFF8C887F);

  static const Color accentAmber = Color(0xFFE0B26B);
  static const Color accentSky = Color(0xFF6EC4D4);
  static const Color accentSage = Color(0xFF7BC49A);
  static const Color accentCoral = Color(0xFFD98276);
  static const Color accentLavender = Color(0xFFB59CE0);

  static const Color borderSubtle = Color(0x2EECE8DF);
  static const Color borderAmber = Color(0x7AE0B26B);

  /// Subtle warm-amber optical veil (~8.5% opacity) reducing blue-light peak.
  static const Color warmVeil = Color(0x16E8A85A);

  /// Softens overly saturated neon colors so badges stay distinct yet easy on
  /// the eyes inside stereoscopic lenses.
  static Color softenAccent(Color color) =>
      Color.lerp(color, textPrimary, 0.22)!;

  /// Reduced bloom & gentler contrast prevent bright halo bleed around text.
  static const VrLook cinemaLook = VrLook(
    exposure: 0.95,
    saturation: 0.94,
    contrast: 1.02,
    bloomIntensity: 0.06,
    bloomThreshold: 0.94,
    vignetteIntensity: 0.14,
    ambientOcclusion: true,
  );
}
