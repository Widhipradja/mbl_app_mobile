import 'package:baraka_funds/screens/events/event_data.dart';
import 'package:baraka_funds/screens/events/event_form_sheet.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DioException _fail(int status, [Map<String, dynamic> body = const {}]) {
  final req = RequestOptions(path: '/api/m/v1/events/ev1/attendance-settings');
  return DioException(
      requestOptions: req,
      response: Response(requestOptions: req, statusCode: status, data: body));
}

Map<String, dynamic> _event({String kind = 'event'}) => {
      'id': 'ev1',
      'title': 'Pengajian Kelompok',
      'category': 'Pengajian',
      'level': 'Kelompok',
      'kind': kind,
      'status': 'Scheduled',
      'start_date': '2026-12-10',
    };

class _Repo extends EventRepository {
  _Repo({this.settings = const {}, this.settingsLoadError});

  final Map<String, dynamic> settings;
  final Object? settingsLoadError;
  Object? settingsSaveError;
  String createdId = 'new1';
  final calls = <String>[];
  final settingsSaves = <(String, Map<String, dynamic>)>[];

  @override
  Future<MobileEvent> get(String id) async {
    calls.add('get');
    return MobileEvent.fromJson(_event());
  }

  @override
  Future<EventLookups> lookups() async => EventLookups.fromJson({
        'categories': [
          {'value': 'Pengajian', 'order': 1},
          {'value': 'Umum', 'order': 2},
        ],
        'locations': [],
      });

  @override
  Future<MobileEvent> create(Map<String, dynamic> body) async {
    calls.add('create');
    return MobileEvent.fromJson({...body, 'id': createdId});
  }

  @override
  Future<MobileEvent> update(String id, Map<String, dynamic> body) async {
    calls.add('update');
    return MobileEvent.fromJson({...body, 'id': id});
  }

  @override
  Future<AttendanceSettings> attendanceSettings(String id) async {
    calls.add('settings');
    if (settingsLoadError != null) throw settingsLoadError!;
    return AttendanceSettings.fromJson(settings);
  }

  @override
  Future<AttendanceSettings> saveAttendanceSettings(
      String id, Map<String, dynamic> changes) async {
    calls.add('saveSettings');
    settingsSaves.add((id, changes));
    if (settingsSaveError != null) throw settingsSaveError!;
    return AttendanceSettings.fromJson({...settings, ...changes});
  }
}

/// Opens the form from a button; the returned list receives the pop result.
Future<List<bool?>> _open(WidgetTester t, _Repo repo,
    {bool edit = true}) async {
  t.view.physicalSize = const Size(390, 2600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final results = <bool?>[];
  await t.pumpWidget(MaterialApp(
    home: Builder(
      builder: (c) => Scaffold(
        body: TextButton(
          onPressed: () async {
            results.add(await Navigator.of(c).push(MaterialPageRoute<bool>(
                builder: (_) => Scaffold(
                    body: EventFormSheet(
                        event: edit ? MobileEvent.fromJson(_event()) : null,
                        initialDate: DateTime(2026, 12, 10),
                        repo: repo)))));
          },
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  return results;
}

Future<void> _scrollTo(WidgetTester t, Finder f) async {
  await t.scrollUntilVisible(f, 300, scrollable: find.byType(Scrollable).first);
  await t.pumpAndSettle();
}

Future<void> _save(WidgetTester t) async {
  await t.tap(find.text('Simpan'));
  await t.pumpAndSettle();
}

void main() {
  group('AttendanceSettings', () {
    test('reads the server shape with defaults', () {
      final a = AttendanceSettings.fromJson({
        'track_attendance': true,
        'attendee_categories': ['DEWASA', '', 3],
        'sex_filter': 'F',
        'pic_member_id': '',
      });
      expect(a.trackAttendance, isTrue);
      expect(a.attendeeCategories, ['DEWASA']);
      expect(a.sexFilter, 'F');
      expect(a.picMemberId, isNull);
      final none = AttendanceSettings.fromJson({});
      expect(none.trackAttendance, isFalse);
      expect(none.sexFilter, '');
    });

    test('changesFrom sends only what the app edits and what changed', () {
      const before = AttendanceSettings(
          trackAttendance: true,
          attendeeCategories: ['DEWASA'],
          picMemberId: 'p');
      expect(before.changesFrom(before), isEmpty);
      expect(before.copyWith(sexFilter: 'M').changesFrom(before),
          {'sex_filter': 'M'});
      expect(before.copyWith(trackAttendance: false).changesFrom(before),
          {'track_attendance': false});
    });
  });

  testWidgets('editing: turning tracking on saves the event, then the settings',
      (t) async {
    final repo = _Repo();
    final results = await _open(t, repo);
    await _scrollTo(t, find.text('Catat kehadiran'));
    expect(find.text('Peserta'), findsNothing);
    await t.tap(find.text('Catat kehadiran'));
    await t.pumpAndSettle();
    await _scrollTo(t, find.text('Perempuan'));
    await t.tap(find.text('Perempuan'));
    await t.pumpAndSettle();
    expect(find.textContaining('Sinkronkan anggota'), findsOneWidget);
    await _save(t);
    expect(repo.calls, ['get', 'settings', 'update', 'saveSettings']);
    expect(repo.settingsSaves.single.$1, 'ev1');
    expect(repo.settingsSaves.single.$2,
        {'track_attendance': true, 'sex_filter': 'F'});
    expect(results, [true]);
  });

  testWidgets('editing without touching the settings sends none', (t) async {
    final repo = _Repo(settings: {'track_attendance': true, 'sex_filter': 'M'});
    await _open(t, repo);
    await _save(t);
    expect(repo.calls.contains('update'), isTrue);
    expect(repo.settingsSaves, isEmpty);
  });

  testWidgets('categories and PIC from the web are shown and never sent',
      (t) async {
    final repo = _Repo(settings: {
      'track_attendance': true,
      'attendee_categories': ['DEWASA', 'REMAJA'],
      'pic_member_id': 'p-1',
    });
    await _open(t, repo);
    await _scrollTo(t, find.text('Kategori anggota: DEWASA, REMAJA'));
    expect(find.text('PIC sudah ditentukan.'), findsOneWidget);
    await t.tap(find.text('Laki-laki'));
    await t.pumpAndSettle();
    await _save(t);
    expect(repo.settingsSaves.single.$2, {'sex_filter': 'M'});
  });

  testWidgets(
      'settings that cannot be read: the event still saves, settings untouched',
      (t) async {
    final repo = _Repo(settingsLoadError: _fail(404, {'error': 'x'}));
    final results = await _open(t, repo);
    await _scrollTo(t, find.textContaining('belum tersedia di server'));
    expect(find.text('Catat kehadiran'), findsNothing);
    await _save(t);
    expect(repo.calls, ['get', 'settings', 'update']);
    expect(
        results, [true]); // a settings 404 does not close the form as "deleted"
  });

  testWidgets(
      'a failed settings save is reported; the event is saved and the form closes',
      (t) async {
    final repo = _Repo()..settingsSaveError = _fail(502);
    final results = await _open(t, repo);
    await _scrollTo(t, find.text('Catat kehadiran'));
    await t.tap(find.text('Catat kehadiran'));
    await t.pumpAndSettle();
    await _save(t);
    expect(results, [true]);
    expect(
        find.textContaining(
            'Kegiatan tersimpan, tetapi pengaturan kehadiran belum'),
        findsOneWidget);
  });

  testWidgets('adding: settings go to the new event\'s id after it is created',
      (t) async {
    final repo = _Repo();
    final results = await _open(t, repo, edit: false);
    await t.enterText(find.byType(TextFormField).first, 'Rapat pengurus');
    await _scrollTo(t, find.text('Catat kehadiran'));
    await t.tap(find.text('Catat kehadiran'));
    await t.pumpAndSettle();
    await _save(t);
    expect(repo.calls, ['create', 'saveSettings']);
    expect(repo.settingsSaves.single.$1, 'new1');
    expect(repo.settingsSaves.single.$2, {'track_attendance': true});
    expect(results, [true]);
  });

  testWidgets('a server without the settings route says so, not "event gone"',
      (t) async {
    final repo = _Repo()..settingsSaveError = _fail(404, {'error': 'x'});
    final results = await _open(t, repo, edit: false);
    await t.enterText(find.byType(TextFormField).first, 'Rapat pengurus');
    await _scrollTo(t, find.text('Catat kehadiran'));
    await t.tap(find.text('Catat kehadiran'));
    await t.pumpAndSettle();
    await _save(t);
    expect(results, [true]);
    expect(find.textContaining('belum tersedia di server'), findsOneWidget);
    expect(find.textContaining('sudah tidak ada'), findsNothing);
  });

  testWidgets('adding without tracking makes no settings call', (t) async {
    final repo = _Repo();
    await _open(t, repo, edit: false);
    await t.enterText(find.byType(TextFormField).first, 'Rapat pengurus');
    await _save(t);
    expect(repo.calls, ['create']);
  });

  testWidgets('an announcement has no Kehadiran section', (t) async {
    final repo = _Repo();
    await _open(t, repo, edit: false);
    await t.tap(find.text('Pengumuman'));
    await t.pumpAndSettle();
    expect(find.text('Kehadiran'), findsNothing);
    expect(find.text('Catat kehadiran'), findsNothing);
  });
}
