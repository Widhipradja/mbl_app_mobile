import 'package:flutter/material.dart';

import '../../config/events_tokens.dart';
import '../launcher/launcher_models.dart' show monthsShort;
import 'event_data.dart';

/// One event in the selected-day panel. Edit and delete show only for
/// writers; tapping the card opens the detail (attendance lives there).
class EventDayCard extends StatelessWidget {
  const EventDayCard({
    super.key,
    required this.event,
    required this.onTap,
    this.onEdit,
    this.onDelete,
  });

  final MobileEvent event;
  final VoidCallback onTap;
  final VoidCallback? onEdit, onDelete;

  /// "08:00–10:00", "Seluruh hari" or "12 Nov – 14 Nov 2026".
  static String when(MobileEvent e) {
    String f(DateTime d) => '${d.day} ${monthsShort[d.month - 1]}';
    final s = e.start, t = e.end;
    if (e.isMultiDay && s != null && t != null) {
      return '${f(s)} – ${f(t)} ${t.year}';
    }
    if (e.isAnnouncement && s != null) return '${f(s)} ${s.year}';
    return e.hasTime ? '${e.startTime}–${e.endTime}' : 'Seluruh hari';
  }

  @override
  Widget build(BuildContext context) {
    final e = event;
    final level = e.level.isEmpty ? null : EvLevel.of(e.level);
    final status = _status(e.status);
    final hasActions = onEdit != null || onDelete != null;

    final content = Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: hasActions ? 4 : 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        when(e),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Ev.accentText,
                          fontFeatures: Ev.tabular,
                        ),
                      ),
                      if (e.isAnnouncement)
                        _badge('Pengumuman', Ev.warningSoft, Ev.warningText,
                            Ev.warningBorder),
                      _category(e.category),
                      if (level != null)
                        _badge(level.label, level.soft, level.text, level.dot),
                      if (status != null)
                        _badge(status.$1, status.$2, status.$3, status.$4),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(e.title,
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                          color: Ev.text)),
                  if (e.location.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(e.location, style: _muted),
                  ],
                  if (e.description.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(e.description, style: _muted),
                  ],
                  if (e.materials.isNotEmpty) _materials(e.materials),
                ],
              ),
            ),
          ),
          if (hasActions)
            Column(
              children: [
                if (onEdit != null)
                  _action(Icons.edit_outlined, 'Ubah kegiatan', onEdit!,
                      Ev.textMuted),
                if (onDelete != null)
                  _action(Icons.delete_outline_rounded, 'Hapus kegiatan',
                      onDelete!, Ev.textMuted,
                      pressed: Ev.dangerSoft),
              ],
            ),
        ],
      ),
    );

    return Semantics(
      button: true,
      label: '${e.title}, ${when(e)}',
      child: Container(
        decoration: Ev.card(),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Ev.surface,
          child: InkWell(
            onTap: onTap,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (e.isAnnouncement)
                    Container(width: 3, color: Ev.warning),
                  Expanded(child: content),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const _muted =
      TextStyle(fontSize: 14, height: 1.4, color: Ev.textMuted);

  Widget _action(IconData icon, String tip, VoidCallback onPressed, Color color,
          {Color? pressed}) =>
      IconButton(
        tooltip: tip,
        onPressed: onPressed,
        icon: Icon(icon, size: 18, color: color),
        style: IconButton.styleFrom(
          minimumSize: const Size(36, 36),
          fixedSize: const Size(36, 36),
          padding: EdgeInsets.zero,
          highlightColor: pressed ?? Ev.surfacePressed,
        ),
      );

  Widget _materials(List<EventMaterial> items) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.only(top: 10),
          decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Ev.border))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('MATERI',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.66,
                      color: Ev.textSubtle)),
              const SizedBox(height: 4),
              for (var i = 0; i < items.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text.rich(TextSpan(
                    style: const TextStyle(
                        fontSize: 14, height: 1.4, color: Ev.text),
                    children: [
                      TextSpan(text: '${i + 1}. ${items[i].title}'),
                      if (items[i].speaker.isNotEmpty)
                        TextSpan(
                            text: ' · ${items[i].speaker}',
                            style: const TextStyle(color: Ev.textMuted)),
                    ],
                  )),
                ),
            ],
          ),
        ),
      );

  Widget _category(String c) => c.toLowerCase() == 'generus'
      ? _badge(c, Ev.accentSoft, Ev.accentText, Ev.accentSoft)
      : _badge(c, Ev.surfaceMuted, Ev.textMuted, Ev.border);

  static Widget _badge(String label, Color bg, Color fg, Color border) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(Ev.rPill),
          border: Border.all(color: border),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w600, color: fg)),
      );

  /// Only the states worth noticing; `Scheduled` is the normal case.
  static (String, Color, Color, Color)? _status(String s) {
    switch (s) {
      case 'Ongoing':
        return ('Berlangsung', Ev.warningSoft, Ev.warningText, Ev.warningBorder);
      case 'Completed':
        return ('Selesai', Ev.successSoft, Ev.successText, Ev.successBorder);
      case 'Cancelled':
        return ('Dibatalkan', Ev.dangerSoft, Ev.dangerText, Ev.dangerBorder);
    }
    return null;
  }
}
