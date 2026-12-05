import '../launcher/launcher_models.dart' show monthsShort;
import 'attendance_data.dart';

/// Pure helpers for the roster screen. The present / izin / alpa numbers are
/// always the server's tally; these only sort, filter and word things.

/// The roster's tabs. [other] holds anyone whose sex is not recorded, so
/// nobody drops out and the record can be fixed.
enum RosterTab { men, women, other }

RosterTab rosterTabOf(AttendanceRow r) => r.sex == 'M'
    ? RosterTab.men
    : r.sex == 'F'
        ? RosterTab.women
        : RosterTab.other;

String rosterTabLabel(RosterTab t) => switch (t) {
      RosterTab.men => 'Laki-laki',
      RosterTab.women => 'Perempuan',
      RosterTab.other => 'Tidak diisi',
    };

/// `(present, total)` of one tab.
(int, int) rosterTabCount(List<AttendanceRow> rows, RosterTab tab) {
  final inTab = rows.where((r) => rosterTabOf(r) == tab);
  return (inTab.where((r) => r.isAttending).length, inTab.length);
}

/// The rows of [tab] whose name contains [query] (any case), by name.
List<AttendanceRow> visibleRows(
    List<AttendanceRow> rows, RosterTab tab, String query) {
  final q = query.trim().toLowerCase();
  return [
    for (final r in rows)
      if (rosterTabOf(r) == tab &&
          (q.isEmpty || r.name.toLowerCase().contains(q)))
        r
  ]..sort((a, b) {
      final c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return c != 0 ? c : a.memberId.compareTo(b.memberId);
    });
}

/// An absent member with a note counts as izin (permission).
bool isPermission(AttendanceRow r) => !r.isAttending && r.remark.isNotEmpty;

/// "Belum dicatat" until the event is Completed: before that, nobody is
/// absent yet.
const notRecordedYet = 'Belum dicatat';

String absentText(AttendanceRoster r) =>
    r.isCompleted ? '${r.tally?.absent ?? 0}' : notRecordedYet;

/// "40 (63,5%)": the rate only once the event is Completed, one decimal,
/// rounded as present*1000/expected then /10.
String presentText(AttendanceRoster r) {
  final t = r.tally;
  if (t == null) return '0';
  if (!r.isCompleted || t.expected == 0) return '${t.present}';
  final rate = (t.present * 1000 / t.expected).round() / 10;
  final s = rate == rate.roundToDouble()
      ? rate.toStringAsFixed(0)
      : rate.toStringAsFixed(1).replaceAll('.', ',');
  return '${t.present} ($s%)';
}

/// "4 Des 2026 · 08:00–10:00" (no time for an all-day event).
String rosterWhen(AttendanceRoster r) {
  final e = r.event;
  final d = e.start;
  final date = d == null
      ? e.startDate
      : '${d.day} ${monthsShort[d.month - 1]} ${d.year}';
  return e.hasTime ? '$date · ${e.startTime}–${e.endTime}' : date;
}

/// The text the Salin button puts on the clipboard.
String summaryText(AttendanceRoster r) {
  final t = r.tally;
  final b = StringBuffer()
    ..writeln('Ringkasan kehadiran')
    ..writeln('${r.event.title} - ${rosterWhen(r)}');
  if (r.event.location.isNotEmpty) b.writeln(r.event.location);
  b
    ..writeln()
    ..writeln('Diharapkan: ${t?.expected ?? 0}')
    ..writeln('Hadir: ${presentText(r)}')
    ..writeln('Izin (tidak hadir dengan catatan): ${t?.permission ?? 0}')
    ..writeln('Alpa: ${absentText(r)}')
    ..writeln('Offline: ${(t?.present ?? 0) - (t?.online ?? 0)}')
    ..writeln('Online: ${t?.online ?? 0}')
    ..writeln();
  for (final tab in RosterTab.values) {
    final (p, n) = rosterTabCount(r.rows, tab);
    if (tab == RosterTab.other && n == 0) continue;
    b.writeln('${rosterTabLabel(tab)}: $p/$n');
  }
  b
    ..writeln()
    ..writeln('Alasan tidak hadir:');
  final notes = absenceNotes(r.rows);
  if (notes.isEmpty) {
    b.write('Tidak ada catatan.');
  } else {
    b.write([for (final n in notes) '- ${n.$1}: ${n.$2}'].join('\n'));
  }
  return b.toString();
}

/// `(name, note)` of every absent member with a note, by name.
List<(String, String)> absenceNotes(List<AttendanceRow> rows) => [
      for (final r in [...rows]..sort((a, b) => a.name.compareTo(b.name)))
        if (isPermission(r)) (r.name, r.remark)
    ];

/// The question before marking an event Completed. Absent is counted as the
/// server would once it is completed: expected − present − permission.
String completeConfirmMessage(AttendanceTally? t) {
  final expected = t?.expected ?? 0,
      present = t?.present ?? 0,
      permission = t?.permission ?? 0;
  final absent = expected - present - permission;
  return 'Hadir $present · Izin $permission · Alpa ${absent < 0 ? 0 : absent}. '
      'Kehadiran terkunci sampai dibuka kembali.';
}
