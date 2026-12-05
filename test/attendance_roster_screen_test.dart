import 'dart:async';

import 'package:baraka_funds/screens/events/attendance_roster_screen.dart';
import 'package:baraka_funds/screens/events/event_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/attendance_fixture.dart';

/// Records status saves; `get` answers a fixed event.
class _Events extends EventRepository {
  final updates = <Map<String, dynamic>>[];

  @override
  Future<MobileEvent> get(String id) async => MobileEvent.fromJson({
        'id': id,
        'title': 'Pengajian Kelompok',
        'status': 'Ongoing',
        'category': 'Pengajian',
        'level': 'Kelompok',
        'start_date': '2026-11-12',
      });

  @override
  Future<MobileEvent> update(String id, Map<String, dynamic> body) async {
    updates.add(body);
    return MobileEvent.fromJson({...body, 'id': id});
  }
}

Future<void> _open(WidgetTester tester, FakeAttendanceRepo repo,
    {Future<void> Function()? onSignInAgain, EventRepository? events}) async {
  tester.view.physicalSize = const Size(390, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
      home: AttendanceRosterScreen(
          eventId: 'ev1',
          repo: repo,
          events: events,
          onSignInAgain: onSignInAgain)));
  await tester.pumpAndSettle();
}

/// Rows shown as present.
int _present(WidgetTester t) => find
    .byWidgetPredicate(
        (w) => w is Semantics && (w.properties.label ?? '').endsWith(': hadir'))
    .evaluate()
    .length;

void main() {
  testWidgets('shows the server numbers and tab counts from the rows',
      (t) async {
    await _open(t, FakeAttendanceRepo([rosterJson()]));
    expect(find.text('40 dari 63 hadir'), findsOneWidget);
    expect(find.text('Berlangsung'), findsOneWidget);
    expect(find.text('Laki-laki (1/2)'), findsOneWidget);
    expect(find.text('Perempuan (0/1)'), findsOneWidget);
    expect(find.text('Budi X'), findsOneWidget);
    expect(find.text('Dewi X'), findsNothing); // women are on the other tab
  });

  group('toggle', () {
    testWidgets('sends one PUT, then reads the roster again', (t) async {
      final repo = FakeAttendanceRepo([
        rosterJson(),
        rosterJson(rows: [
          row('m1', 'Budi', here: true),
          row('m2', 'Candra', here: true),
          row('w1', 'Dewi', sex: 'F'),
        ], tally: {
          'expected': 63,
          'present': 41,
          'online': 3,
          'permission': 5,
          'absent': 17
        }),
      ]);
      await _open(t, repo);
      await t.tap(find.text('Candra X'));
      await t.pumpAndSettle();
      expect(repo.singles, [
        {'member': 'm2', 'is_attending': true}
      ]);
      expect(repo.rosterCalls, 2);
      expect(find.text('41 dari 63 hadir'), findsOneWidget);
    });

    testWidgets('a refusal puts the tick back', (t) async {
      final repo = FakeAttendanceRepo([rosterJson()])
        ..singleError = failure(502, {'error': 'events is unavailable'});
      await _open(t, repo);
      expect(_present(t), 1);
      await t.tap(find.text('Candra X'));
      await t.pumpAndSettle();
      expect(_present(t), 1); // back to how it was
      expect(repo.singles.length, 1); // no automatic retry
      expect(repo.rosterCalls, 1);
      expect(find.textContaining('Tidak bisa terhubung ke layanan kegiatan'),
          findsOneWidget);
    });

    testWidgets('marking an online member absent also sends offline',
        (t) async {
      final repo = FakeAttendanceRepo([
        rosterJson(rows: [row('m1', 'Budi', here: true, mode: 'online')]),
      ]);
      await _open(t, repo);
      await t.tap(find.text('Budi X'));
      await t.pumpAndSettle();
      expect(repo.singles, [
        {'member': 'm1', 'is_attending': false, 'presence_mode': 'offline'}
      ]);
    });

    testWidgets('Online is only for a present member', (t) async {
      final repo = FakeAttendanceRepo([rosterJson()]);
      await _open(t, repo);
      await t.tap(find.text('Online').at(1)); // Candra, absent
      await t.pumpAndSettle();
      expect(repo.singles, isEmpty);
      await t.tap(find.text('Online').at(0)); // Budi, present
      await t.pumpAndSettle();
      expect(repo.singles, [
        {'member': 'm1', 'presence_mode': 'online'}
      ]);
    });
  });

  testWidgets('a note is sent alone and the numbers come from the server',
      (t) async {
    final repo = FakeAttendanceRepo([
      rosterJson(),
      rosterJson(rows: [
        row('m1', 'Budi', here: true),
        row('m2', 'Candra', remark: 'sakit'),
        row('w1', 'Dewi', sex: 'F'),
      ], tally: {
        'expected': 63,
        'present': 40,
        'online': 3,
        'permission': 6,
        'absent': 17
      }),
    ]);
    await _open(t, repo);
    await t.tap(find.byTooltip('Tambah catatan').at(1)); // Candra
    await t.pumpAndSettle();
    expect(find.text('Catatan: Candra X'), findsOneWidget);
    expect(find.text('Anggota yang tidak hadir dengan catatan dihitung izin.'),
        findsOneWidget);
    await t.enterText(find.byType(TextField).last, 'sakit');
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();
    expect(repo.singles, [
      {'member': 'm2', 'remark': 'sakit'}
    ]);
    expect(repo.rosterCalls, 2);
    // Absent with a note: shown as Izin.
    expect(find.text('Izin'), findsOneWidget);
  });

  group('bulk', () {
    testWidgets('Tandai semua hadir is one request for the visible rows only',
        (t) async {
      final repo = FakeAttendanceRepo([rosterJson()]);
      await _open(t, repo);
      await t.tap(find.text('Tandai semua hadir'));
      await t.pumpAndSettle();
      expect(repo.bulks.length, 1);
      expect(repo.bulks.single['ids'], ['m1', 'm2']); // the Laki-laki tab
      expect(repo.bulks.single['is_attending'], true);
      expect(repo.singles, isEmpty);
    });

    testWidgets('search narrows what the bulk touches', (t) async {
      final repo = FakeAttendanceRepo([rosterJson()]);
      await _open(t, repo);
      await t.enterText(find.byType(TextField), 'cand');
      await t.pumpAndSettle();
      expect(find.text('Budi X'), findsNothing);
      await t.tap(find.text('Tandai semua hadir'));
      await t.pumpAndSettle();
      expect(repo.bulks.single['ids'], ['m2']);
    });

    testWidgets('Kosongkan asks first, then sends one request', (t) async {
      final repo = FakeAttendanceRepo([rosterJson()]);
      await _open(t, repo);
      await t.tap(find.widgetWithText(OutlinedButton, 'Kosongkan'));
      await t.pumpAndSettle();
      expect(repo.bulks, isEmpty);
      await t.tap(find.widgetWithText(TextButton, 'Kosongkan'));
      await t.pumpAndSettle();
      expect(repo.bulks.single['ids'], ['m1', 'm2']);
      expect(repo.bulks.single['is_attending'], false);
    });

    testWidgets('buttons that would do nothing are off', (t) async {
      await _open(t, FakeAttendanceRepo([rosterJson()]));
      await t.tap(find.text('Perempuan (0/1)'));
      await t.pumpAndSettle();
      final clear = t.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, 'Kosongkan'));
      expect(clear.onPressed, isNull); // nobody here is present
    });

    testWidgets('more than 1000 members: no bulk, no splitting', (t) async {
      final rows = [for (var i = 0; i < 1001; i++) row('m$i', 'N$i')];
      final repo = FakeAttendanceRepo([rosterJson(rows: rows)]);
      await _open(t, repo);
      final btn = t.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, 'Tandai semua hadir'));
      expect(btn.onPressed, isNull);
      expect(find.textContaining('maks 1000'), findsOneWidget);
    });
  });

  testWidgets('an empty roster offers Sinkronkan, then fills up', (t) async {
    final repo = FakeAttendanceRepo([
      rosterJson(rows: [], tally: {
        'expected': 0,
        'present': 0,
        'online': 0,
        'permission': 0,
        'absent': 0
      }),
      rosterJson(),
    ]);
    await _open(t, repo);
    expect(
        find.textContaining('Belum ada anggota di daftar ini'), findsOneWidget);
    await t.tap(find.text('Sinkronkan anggota').last);
    await t.pumpAndSettle();
    expect(repo.syncs, 1);
    expect(find.text('Budi X'), findsOneWidget);
  });

  testWidgets('Sinkronkan reports what changed', (t) async {
    final repo = FakeAttendanceRepo([rosterJson()]);
    await _open(t, repo);
    await t.tap(find.text('Sinkronkan anggota'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Daftar diperbarui: 12 ditambah, 0 dihapus.'),
        findsOneWidget);
  });

  group('status', () {
    testWidgets('Tandai selesai confirms with the tally, then saves Completed',
        (t) async {
      final events = _Events();
      final repo =
          FakeAttendanceRepo([rosterJson(), rosterJson(status: 'Completed')]);
      await _open(t, repo, events: events);
      await t.tap(find.text('Tandai selesai'));
      await t.pumpAndSettle();
      expect(
          find.text('Hadir 40 · Izin 5 · Alpa 18. Kehadiran terkunci sampai '
              'dibuka kembali.'),
          findsOneWidget);
      await t.tap(find.text('Konfirmasi'));
      await t.pumpAndSettle();
      expect(events.updates.single['status'], 'Completed');
      expect(events.updates.single['title'], 'Pengajian Kelompok');
      expect(find.text('Buka kembali'), findsOneWidget);
      expect(find.text('Selesai'), findsOneWidget);
    });

    testWidgets('cancelling the confirmation saves nothing', (t) async {
      final events = _Events();
      await _open(t, FakeAttendanceRepo([rosterJson()]), events: events);
      await t.tap(find.text('Tandai selesai'));
      await t.pumpAndSettle();
      await t.tap(find.text('Batal'));
      await t.pumpAndSettle();
      expect(events.updates, isEmpty);
    });

    testWidgets('Buka kembali saves Ongoing without asking', (t) async {
      final events = _Events();
      final repo =
          FakeAttendanceRepo([rosterJson(status: 'Completed'), rosterJson()]);
      await _open(t, repo, events: events);
      await t.tap(find.text('Buka kembali'));
      await t.pumpAndSettle();
      expect(events.updates.single['status'], 'Ongoing');
      expect(find.text('Tandai selesai'), findsOneWidget);
    });
  });

  testWidgets('a Completed event is read-only with a notice', (t) async {
    final repo = FakeAttendanceRepo([rosterJson(status: 'Completed')]);
    await _open(t, repo);
    expect(find.textContaining('kehadirannya terkunci'), findsOneWidget);
    expect(find.text('Tandai semua hadir'), findsNothing);
    expect(find.text('Kosongkan'), findsNothing);
    expect(find.text('Sinkronkan anggota'), findsNothing);
    await t.tap(find.text('Candra X'));
    await t.pumpAndSettle();
    expect(repo.singles, isEmpty);
    // Summary still opens, with Alpa as a number and the rate.
    await t.tap(find.text('Ringkasan'));
    await t.pumpAndSettle();
    expect(find.text('Diharapkan'), findsOneWidget);
    expect(find.text('18'), findsOneWidget);
    expect(find.text('40 (63,5%)'), findsOneWidget);
  });

  testWidgets('Summary of a running event hides Alpa and copies', (t) async {
    String? copied;
    t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await _open(t, FakeAttendanceRepo([rosterJson()]));
    await t.tap(find.text('Ringkasan'));
    await t.pumpAndSettle();
    expect(find.text('Belum dicatat'), findsOneWidget);
    expect(find.text('18'), findsNothing);
    await t.tap(find.text('Salin'));
    await t.pump();
    expect(copied, startsWith('Ringkasan kehadiran'));
    expect(find.text('Ringkasan disalin.'), findsOneWidget);
  });

  group('refusals', () {
    testWidgets('upstream_unauthorized keeps the session and offers sign in',
        (t) async {
      final repo = FakeAttendanceRepo([rosterJson()])
        ..rosterError =
            failure(403, {'code': 'upstream_unauthorized', 'error': 'x'});
      var signedIn = 0;
      await _open(t, repo, onSignInAgain: () async => signedIn++);
      expect(find.text('Sesi Anda tidak dikenali oleh layanan kegiatan.'),
          findsOneWidget);
      expect(signedIn, 0); // nothing happens by itself
      await t.tap(find.text('Masuk lagi'));
      await t.pump();
      expect(signedIn, 1);
    });

    testWidgets('not_event_writer goes back to the previous screen', (t) async {
      final repo = FakeAttendanceRepo([rosterJson()])
        ..rosterError =
            failure(403, {'code': 'not_event_writer', 'error': 'x'});
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(
                  builder: (_) =>
                      AttendanceRosterScreen(eventId: 'ev1', repo: repo))),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.text('open'), findsOneWidget); // back on the first screen
      expect(
          find.text(
              'Anda tidak punya akses untuk mencatat kehadiran kegiatan ini.'),
          findsOneWidget);
    });

    testWidgets('a network error shows Coba lagi and it reloads', (t) async {
      final repo = FakeAttendanceRepo([rosterJson()])
        ..rosterError = failure(503, {'error': 'events is unavailable'});
      await _open(t, repo);
      expect(find.text('Coba lagi'), findsOneWidget);
      repo.rosterError = null;
      await t.tap(find.text('Coba lagi'));
      await t.pumpAndSettle();
      expect(find.text('Budi X'), findsOneWidget);
    });

    testWidgets('locked on write: told why, roster reloaded', (t) async {
      final repo =
          FakeAttendanceRepo([rosterJson(), rosterJson(status: 'Completed')])
            ..singleError =
                failure(409, {'code': 'attendance_locked', 'error': 'x'});
      await _open(t, repo);
      await t.tap(find.text('Candra X'));
      await t.pumpAndSettle();
      expect(find.textContaining('kehadirannya terkunci'), findsWidgets);
      expect(repo.rosterCalls, 2);
    });
  });

  testWidgets('an event that does not track attendance says so', (t) async {
    await _open(t, FakeAttendanceRepo([rosterJson(track: false, rows: [])]));
    expect(find.textContaining('tidak mencatat kehadiran'), findsOneWidget);
    expect(find.text('Sinkronkan anggota'), findsNothing);
    expect(find.text('Tandai selesai'), findsNothing);
  });

  group('sex tabs', () {
    testWidgets('Tidak diisi appears only when someone is in it', (t) async {
      final repo = FakeAttendanceRepo([
        rosterJson(rows: [
          row('m1', 'Budi', here: true),
          row('w1', 'Dewi', sex: 'F'),
          row('u1', 'Eka', sex: ''),
          row('u2', 'Fajar', sex: 'X', here: true),
        ]),
      ]);
      await _open(t, repo);
      expect(find.text('Laki-laki (1/1)'), findsOneWidget);
      expect(find.text('Perempuan (0/1)'), findsOneWidget);
      expect(find.text('Tidak diisi (1/2)'), findsOneWidget);
      await t.tap(find.text('Perempuan (0/1)'));
      await t.pumpAndSettle();
      expect(find.text('Dewi X'), findsOneWidget);
      expect(find.text('Eka X'), findsNothing);
      // The tabs scroll sideways when the labels don't fit.
      await t.ensureVisible(find.text('Tidak diisi (1/2)'));
      await t.pumpAndSettle();
      await t.tap(find.text('Tidak diisi (1/2)'));
      await t.pumpAndSettle();
      expect(find.text('Eka X'), findsOneWidget);
      expect(find.text('Fajar X'), findsOneWidget);
    });

    testWidgets('no Tidak diisi tab when every row is M or F', (t) async {
      await _open(t, FakeAttendanceRepo([rosterJson()]));
      expect(find.textContaining('Tidak diisi'), findsNothing);
    });

    testWidgets('no match in the tab says so', (t) async {
      await _open(t, FakeAttendanceRepo([rosterJson()]));
      await t.enterText(find.byType(TextField), 'zzz');
      await t.pumpAndSettle();
      expect(find.text('Tidak ada yang cocok di tab ini.'), findsOneWidget);
    });
  });

  group('reload after writes is coalesced', () {
    testWidgets('writes made during a reload share one more reload', (t) async {
      final repo = FakeAttendanceRepo([
        rosterJson(rows: [
          row('m1', 'Budi'),
          row('m2', 'Candra'),
          row('m3', 'Dodi'),
          row('m4', 'Eko'),
        ]),
      ]);
      await _open(t, repo);
      expect(repo.rosterCalls, 1);

      // First write: its reload starts and is held.
      repo.holdRoster = Completer<void>();
      await t.tap(find.text('Budi X'));
      await t.pump();
      await t.pump();
      expect(repo.rosterCalls, 2);

      // Three more writes land while that reload is still running.
      await t.tap(find.text('Candra X'));
      await t.pump();
      await t.tap(find.text('Dodi X'));
      await t.pump();
      await t.tap(find.text('Eko X'));
      await t.pump();
      expect(repo.singles.length, 4);
      expect(repo.rosterCalls, 2); // none started a reload of its own

      repo.holdRoster!.complete();
      await t.pumpAndSettle();
      expect(repo.rosterCalls, 3); // one reload for all three, not three
    });

    testWidgets('writes in flight together cause one reload', (t) async {
      final repo = FakeAttendanceRepo([rosterJson()]);
      await _open(t, repo);
      repo.holdWrite = Completer<void>();
      await t.tap(find.text('Budi X'));
      await t.pump();
      await t.tap(find.text('Candra X'));
      await t.pump();
      expect(repo.singles.length, 2); // both on the wire
      expect(repo.rosterCalls, 1);
      repo.holdWrite!.complete();
      await t.pumpAndSettle();
      expect(repo.rosterCalls, 2); // one reload, not one per write
    });
  });
}
