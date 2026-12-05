import 'package:flutter/material.dart';

import '../../config/events_tokens.dart';

const _weekdays = ['SEN', 'SEL', 'RAB', 'KAM', 'JUM', 'SAB', 'MIN'];
const dayNamesLong = [
  'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu', //
];
const monthNamesLong = [
  'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', //
  'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
];

/// "Jumat, 4 Desember 2026".
String fullDateLabel(DateTime d) =>
    '${dayNamesLong[d.weekday - 1]}, ${d.day} ${monthNamesLong[d.month - 1]} '
    '${d.year}';

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// A month as a 7-column grid, Monday first. Days outside the month are
/// blank. [marks] gives the level of each item on a day, already ordered;
/// up to three dots are drawn, or two and "+N" when there are more.
///
/// Seven columns leave about 40pt a day on a small phone, so the grid's
/// text grows with the system size only up to [maxTextScale]; the full
/// date and count are in each day's screen-reader label.
class CalendarGrid extends StatelessWidget {
  const CalendarGrid({
    super.key,
    required this.month,
    required this.selected,
    required this.today,
    required this.marks,
    required this.onSelect,
  });

  final DateTime month, selected, today;
  final List<EvLevel> Function(DateTime day) marks;
  final ValueChanged<DateTime> onSelect;

  static const _gap = 3.0;
  static const _maxDots = 3;
  static const maxTextScale = 1.3;

  @override
  Widget build(BuildContext context) {
    final first = DateTime(month.year, month.month);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final lead = first.weekday - 1; // Monday = 0 blanks before the 1st
    final cells = <DateTime?>[
      for (var i = 0; i < lead; i++) null,
      for (var d = 1; d <= days; d++) DateTime(month.year, month.month, d),
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: maxTextScale,
      child: Column(
        children: [
          Row(
            children: [
              for (final w in _weekdays)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      w,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.66,
                        color: Ev.textSubtle,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          for (var r = 0; r < cells.length; r += 7)
            Padding(
              padding: EdgeInsets.only(top: r == 0 ? 0 : _gap),
              child: Row(
                children: [
                  for (var c = 0; c < 7; c++) ...[
                    if (c > 0) const SizedBox(width: _gap),
                    Expanded(child: _cell(cells[r + c])),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _cell(DateTime? day) {
    if (day == null) return const SizedBox(height: 52);
    final m = marks(day);
    final isSelected = sameDay(day, selected);
    final isToday = sameDay(day, today);
    final label = '${fullDateLabel(day)}, '
        '${m.isEmpty ? 'tidak ada kegiatan' : '${m.length} kegiatan'}';

    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: isSelected ? Ev.accentSoft : Ev.surface,
        borderRadius: BorderRadius.circular(Ev.r8),
        child: InkWell(
          borderRadius: BorderRadius.circular(Ev.r8),
          onTap: () => onSelect(day),
          child: Container(
            height: 52,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Ev.r8),
              border: Border.all(color: isSelected ? Ev.accent : Ev.border),
            ),
            // The inner ring, so a selected day reads as outlined and tinted
            // while its dots stay visible.
            foregroundDecoration: isSelected
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(Ev.r8 - 1),
                    border: Border.all(color: Ev.accent),
                  )
                : null,
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: isToday
                      ? const BoxDecoration(
                          color: Ev.accentSoft, shape: BoxShape.circle)
                      : null,
                  child: Text(
                    '${day.day}',
                    style: TextStyle(
                      fontSize: 14,
                      height: 1,
                      fontWeight: isToday || isSelected
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: isToday || isSelected ? Ev.accentText : Ev.text,
                      fontFeatures: Ev.tabular,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                SizedBox(height: 10, child: _dots(m)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dots(List<EvLevel> m) {
    if (m.isEmpty) return const SizedBox.shrink();
    // Three fit a small phone's day; with more, two dots and "+N" take
    // the same width, so every day's dots keep one size.
    final shown = m.length <= _maxDots ? m : m.take(_maxDots - 1).toList();
    final more = m.length - shown.length;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            Container(
              width: 7,
              height: 7,
              decoration:
                  BoxDecoration(color: shown[i].dot, shape: BoxShape.circle),
            ),
          ],
          if (more > 0) ...[
            const SizedBox(width: 3),
            Text('+$more',
                style: const TextStyle(
                    fontSize: 10, height: 1, color: Ev.textSubtle)),
          ],
        ],
      ),
    );
  }
}
