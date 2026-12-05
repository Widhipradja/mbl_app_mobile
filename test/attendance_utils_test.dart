import 'package:baraka_funds/screens/events/attendance_data.dart';
import 'package:baraka_funds/screens/events/attendance_utils.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/attendance_fixture.dart';

AttendanceRoster _r(
        {String status = 'Ongoing',
        List<Map<String, dynamic>>? rows,
        Map<String, dynamic>? tally}) =>
    AttendanceRoster.fromJson(tally == null
        ? rosterJson(status: status, rows: rows)
        : rosterJson(status: status, rows: rows, tally: tally));

void main() {
  final rows = AttendanceRoster.fromJson(rosterJson(rows: [
    row('m2', 'candra'),
    row('m1', 'Budi', here: true),
    row('w1', 'Dewi', sex: 'F', remark: 'sakit'),
    row('u1', 'Eka', sex: ''),
    row('u2', 'Fajar', sex: 'X', here: true, remark: 'telat'),
  ])).rows;

  group('tabs', () {
    test('M and F by sex, anything else is Tidak diisi', () {
      expect(rows.map(rosterTabOf).toList(), [
        RosterTab.men,
        RosterTab.men,
        RosterTab.women,
        RosterTab.other,
        RosterTab.other,
      ]);
      expect(rosterTabLabel(RosterTab.other), 'Tidak diisi');
    });

    test('counts are (present, total) of the tab', () {
      expect(rosterTabCount(rows, RosterTab.men), (1, 2));
      expect(rosterTabCount(rows, RosterTab.women), (0, 1));
      expect(rosterTabCount(rows, RosterTab.other), (1, 2));
    });
  });

  group('visibleRows', () {
    test('one tab, sorted by name ignoring case', () {
      expect(visibleRows(rows, RosterTab.men, '').map((r) => r.memberId),
          ['m1', 'm2']);
    });

    test('search is case-insensitive and trimmed', () {
      expect(visibleRows(rows, RosterTab.men, '  CAND ').map((r) => r.memberId),
          ['m2']);
      expect(visibleRows(rows, RosterTab.women, 'budi'), isEmpty);
    });
  });

  test('izin is absent with a note, not present with one', () {
    expect(isPermission(rows[2]), isTrue); // Dewi
    expect(isPermission(rows[4]), isFalse); // Fajar is present
    expect(isPermission(rows[0]), isFalse); // no note
  });

  group('numbers', () {
    test('Alpa is Belum dicatat until Completed', () {
      expect(absentText(_r()), notRecordedYet);
      expect(absentText(_r(status: 'Completed')), '18');
    });

    test('rate only once Completed, one decimal with a comma', () {
      expect(presentText(_r()), '40');
      expect(presentText(_r(status: 'Completed')), '40 (63,5%)');
    });

    test('a whole rate has no decimal', () {
      final r = _r(status: 'Completed', tally: {
        'expected': 20,
        'present': 10,
        'online': 0,
        'permission': 0,
        'absent': 10
      });
      expect(presentText(r), '10 (50%)');
    });

    test('no expected members: no rate, no division', () {
      final r = _r(status: 'Completed', rows: [], tally: {
        'expected': 0,
        'present': 0,
        'online': 0,
        'permission': 0,
        'absent': 0
      });
      expect(presentText(r), '0');
    });
  });

  test('rosterWhen is the date for an all-day event', () {
    expect(rosterWhen(_r()), '12 Nov 2026');
  });

  test('absenceNotes lists absent members with notes, by name', () {
    expect(absenceNotes(rows), [('Dewi X', 'sakit')]);
  });

  group('summaryText', () {
    test('running event', () {
      final text = summaryText(_r(rows: [
        row('m1', 'Budi', here: true),
        row('w1', 'Dewi', sex: 'F', remark: 'sakit'),
      ]));
      expect(text, '''
Ringkasan kehadiran
Pengajian Kelompok - 12 Nov 2026

Diharapkan: 63
Hadir: 40
Izin (tidak hadir dengan catatan): 5
Alpa: Belum dicatat
Offline: 37
Online: 3

Laki-laki: 1/1
Perempuan: 0/1

Alasan tidak hadir:
- Dewi X: sakit''');
    });

    test('Tidak diisi is listed only when someone is in it; no notes says so',
        () {
      final text = summaryText(_r(status: 'Completed', rows: [
        row('u1', 'Eka', sex: ''),
      ]));
      expect(text, contains('Hadir: 40 (63,5%)'));
      expect(text, contains('Alpa: 18'));
      expect(text, contains('Tidak diisi: 0/1'));
      expect(text, endsWith('Tidak ada catatan.'));
    });
  });

  test('completeConfirmMessage works Alpa out as the server will', () {
    expect(
        completeConfirmMessage(const AttendanceTally(
            expected: 63, present: 40, online: 3, permission: 5, absent: 0)),
        'Hadir 40 · Izin 5 · Alpa 18. Kehadiran terkunci sampai dibuka kembali.');
    expect(completeConfirmMessage(null),
        'Hadir 0 · Izin 0 · Alpa 0. Kehadiran terkunci sampai dibuka kembali.');
  });
}
