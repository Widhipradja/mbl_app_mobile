import 'package:flutter/material.dart';

/// Light-theme tokens of the Kegiatan calendar. Kept in one place so a dark
/// theme can be added later by swapping this class' values.
class Ev {
  Ev._();

  // Surfaces
  static const surface = Color(0xFFFFFFFF);
  static const surfaceMuted = Color(0xFFF8F9FB);
  static const surfacePressed = Color(0xFFF0F2F5);
  static const border = Color(0xFFE4E7EC);
  static const borderStrong = Color(0xFFD0D5DD);

  // Text
  static const text = Color(0xFF101828);
  static const textMuted = Color(0xFF475467);
  static const textSubtle = Color(0xFF667085);

  // Accent
  static const accent = Color(0xFF0369A1);
  static const accentSoft = Color(0xFFE0F2FE);
  static const accentText = Color(0xFF075985);
  static const onAccent = Color(0xFFFFFFFF);

  // Status
  static const danger = Color(0xFFD92D20);
  static const dangerSoft = Color(0xFFFEF3F2);
  static const dangerBorder = Color(0xFFFECDCA);
  static const dangerText = Color(0xFFB42318);
  static const success = Color(0xFF17B26A);
  static const successSoft = Color(0xFFECFDF3);
  static const successBorder = Color(0xFFABEFC6);
  static const successText = Color(0xFF067647);
  static const warning = Color(0xFFF79009);
  static const warningSoft = Color(0xFFFFFAEB);
  static const warningBorder = Color(0xFFFEDF89);
  static const warningText = Color(0xFFB54708);
  static const info = Color(0xFF2E90FA);
  static const infoSoft = Color(0xFFEFF8FF);
  static const infoBorder = Color(0xFFB2DDFF);
  static const infoText = Color(0xFF175CD3);

  // Radius
  static const double r6 = 6, r8 = 8, r12 = 12, rPill = 999;

  static const shadowSm = [
    BoxShadow(color: Color(0x0D101828), blurRadius: 2, offset: Offset(0, 1)),
  ];

  static const tabular = [FontFeature.tabularFigures()];

  static BoxDecoration card() => BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(r12),
        border: Border.all(color: border),
        boxShadow: shadowSm,
      );
}

/// A level's colours on the calendar: dot, soft background and text.
class EvLevel {
  const EvLevel(this.key, this.label, this.dot, this.soft, this.text);

  /// Sort order and filter value; [none] is an event without a level.
  final String key, label;
  final Color dot, soft, text;

  static const kelompok = EvLevel('kelompok', 'Kelompok', Color(0xFF0369A1),
      Color(0xFFE0F2FE), Color(0xFF075985));
  static const desa = EvLevel(
      'desa', 'Desa', Color(0xFF059669), Color(0xFFD1FAE5), Color(0xFF047857));
  static const daerah = EvLevel('daerah', 'Daerah', Color(0xFF7C3AED),
      Color(0xFFEDE9FE), Color(0xFF6D28D9));
  static const pusat = EvLevel(
      'pusat', 'Pusat', Color(0xFFDB2777), Color(0xFFFCE7F3), Color(0xFFBE185D));
  static const none = EvLevel('none', 'Tanpa level', Color(0xFF98A2B3),
      Color(0xFFF2F4F7), Color(0xFF475467));

  /// An announcement is not a level: it gets the warning dot.
  static const announcement = EvLevel(
      'announcement', 'Pengumuman', Ev.warning, Ev.warningSoft, Ev.warningText);

  static const all = [kelompok, desa, daerah, pusat];

  /// The style for a level as the server writes it.
  static EvLevel of(String raw) {
    final l = raw.trim().toLowerCase();
    for (final k in all) {
      if (l.contains(k.key)) return k;
    }
    return none;
  }
}
