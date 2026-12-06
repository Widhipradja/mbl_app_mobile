import 'package:baraka_funds/screens/events/event_data.dart';
import 'package:baraka_funds/screens/events/event_form_sheet.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
  _Repo({
    Map<String, dynamic>? settings,
    this.withSettings = true,
    this.categories = const ['DEWASA', 'REMAJA', 'ANAK'],
    this.categoriesError,
  }) : settings = settings ?? const {};

  /// What the member-categories call answers, or throws.
  final List<String> categories;
  final Object? categoriesError;

  /// The four settings the read answers with.
  final Map<String, dynamic> settings;

  /// False: an older gateway whose read carries no settings.
  final bool withSettings;
  final calls = <String>[];

  /// The calls about the event itself, without the categories read.
  List<String> get writes => [
        for (final c in calls)
          if (c != 'categories') c
      ];
  final bodies = <Map<String, dynamic>>[];

  @override
  Future<MobileEvent> get(String id) async {
    calls.add('get');
    return MobileEvent.fromJson({
      ..._event(),
      if (withSettings) ...{
        'track_attendance': false,
        'attendee_categories': <String>[],
        'sex_filter': null,
        'pic_member_id': null,
        ...settings,
      },
    });
  }

  @override
  Future<List<String>> memberCategories() async {
    calls.add('categories');
    if (categoriesError != null) throw categoriesError!;
    return categories;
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
    bodies.add(body);
    return MobileEvent.fromJson({...body, 'id': 'new1'});
  }

  @override
  Future<MobileEvent> update(String id, Map<String, dynamic> body) async {
    calls.add('update');
    bodies.add(body);
    return MobileEvent.fromJson({...body, 'id': id});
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
      final none = AttendanceSettings.fromJson({'sex_filter': null});
      expect(none.trackAttendance, isFalse);
      expect(none.sexFilter, '');
    });

    test('an event carries settings only when the read answered with them', () {
      expect(MobileEvent.fromJson(_event()).settings, isNull);
      final e = MobileEvent.fromJson({
        ..._event(),
        'track_attendance': true,
        'sex_filter': 'M',
        'pic_member_id': 'p-1',
      });
      expect(e.settings!.trackAttendance, isTrue);
      expect(e.settings!.sexFilter, 'M');
      expect(e.settings!.picMemberId, 'p-1');
    });

    test('bodyChanges sends only what the app edits and what changed', () {
      const before = AttendanceSettings(
          trackAttendance: true,
          attendeeCategories: ['DEWASA'],
          sexFilter: 'F',
          picMemberId: 'p');
      expect(before.bodyChanges(before), isEmpty);
      // Everyone is `null`, which clears the stored value.
      expect(before.copyWith(sexFilter: '').bodyChanges(before),
          {'sex_filter': null});
      expect(before.copyWith(sexFilter: 'M').bodyChanges(before),
          {'sex_filter': 'M'});
      // Off: false is sent, and the sex filter is left as stored.
      expect(
          before
              .copyWith(trackAttendance: false, sexFilter: 'M')
              .bodyChanges(before),
          {'track_attendance': false});
    });

    test('categories go as the whole list, only when the set changed', () {
      const before = AttendanceSettings(
          trackAttendance: true, attendeeCategories: ['DEWASA', 'REMAJA']);
      // Same set in another order: nothing to send.
      expect(
          before.copyWith(
              attendeeCategories: ['REMAJA', 'DEWASA']).bodyChanges(before),
          isEmpty);
      expect(
          before.copyWith(attendeeCategories: ['DEWASA']).bodyChanges(before), {
        'attendee_categories': ['DEWASA']
      });
      // Empty means every category and must be sent to clear the stored list.
      expect(before.copyWith(attendeeCategories: []).bodyChanges(before),
          {'attendee_categories': <String>[]});
      // Tracking off: the stored list is left alone.
      expect(
          before.copyWith(
              trackAttendance: false,
              attendeeCategories: []).bodyChanges(before),
          {'track_attendance': false});
    });
  });

  testWidgets('editing: turning tracking on is one request with the settings',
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
    expect(repo.writes, ['get', 'update']); // no second call
    expect(repo.bodies.single['track_attendance'], true);
    expect(repo.bodies.single['sex_filter'], 'F');
    expect(repo.bodies.single['title'], 'Pengajian Kelompok');
    expect(results, [true]);
  });

  testWidgets('editing without touching the settings sends none of the keys',
      (t) async {
    final repo = _Repo(settings: {'track_attendance': true, 'sex_filter': 'M'});
    await _open(t, repo);
    await _save(t);
    final body = repo.bodies.single;
    for (final k in [
      'track_attendance',
      'attendee_categories',
      'sex_filter',
      'pic_member_id'
    ]) {
      expect(body.containsKey(k), isFalse,
          reason: '$k must keep its stored value');
    }
  });

  testWidgets('turning tracking off sends false and leaves the filter alone',
      (t) async {
    final repo = _Repo(settings: {'track_attendance': true, 'sex_filter': 'M'});
    await _open(t, repo);
    await _scrollTo(t, find.text('Catat kehadiran'));
    await t.tap(find.text('Catat kehadiran'));
    await t.pumpAndSettle();
    await _save(t);
    expect(repo.bodies.single['track_attendance'], false);
    expect(repo.bodies.single.containsKey('sex_filter'), isFalse);
  });

  testWidgets('choosing Semua clears a stored sex filter with null', (t) async {
    final repo = _Repo(settings: {'track_attendance': true, 'sex_filter': 'M'});
    await _open(t, repo);
    await _scrollTo(t, find.text('Semua'));
    await t.tap(find.text('Semua'));
    await t.pumpAndSettle();
    await _save(t);
    expect(repo.bodies.single.containsKey('sex_filter'), isTrue);
    expect(repo.bodies.single['sex_filter'], isNull);
  });

  testWidgets('the PIC from the web is shown and never sent', (t) async {
    final repo = _Repo(settings: {
      'track_attendance': true,
      'pic_member_id': 'p-1',
    });
    await _open(t, repo);
    await _scrollTo(t, find.text('PIC sudah ditentukan.'));
    await t.tap(find.text('Laki-laki'));
    await t.pumpAndSettle();
    await _save(t);
    expect(repo.bodies.single['sex_filter'], 'M');
    expect(repo.bodies.single.containsKey('pic_member_id'), isFalse);
  });

  group('member categories', () {
    bool selected(WidgetTester t, String label) =>
        t.widget<FilterChip>(find.widgetWithText(FilterChip, label)).selected;

    testWidgets('the server list is offered and the stored ones are selected',
        (t) async {
      final repo = _Repo(settings: {
        'track_attendance': true,
        'attendee_categories': ['DEWASA'],
      });
      await _open(t, repo);
      await _scrollTo(t, find.text('Kategori anggota'));
      expect(selected(t, 'DEWASA'), isTrue);
      expect(selected(t, 'REMAJA'), isFalse);
      expect(find.widgetWithText(FilterChip, 'ANAK'), findsOneWidget);
      expect(
          find.text('Tanpa pilihan berarti semua kategori.'), findsOneWidget);
    });

    testWidgets('choosing one sends the whole list in the server order',
        (t) async {
      final repo = _Repo(settings: {
        'track_attendance': true,
        'attendee_categories': ['ANAK'],
      });
      await _open(t, repo);
      await _scrollTo(t, find.widgetWithText(FilterChip, 'DEWASA'));
      await t.tap(find.widgetWithText(FilterChip, 'DEWASA'));
      await t.pumpAndSettle();
      await _save(t);
      expect(repo.bodies.single['attendee_categories'], ['DEWASA', 'ANAK']);
    });

    testWidgets('untouched categories are not sent', (t) async {
      final repo = _Repo(settings: {
        'track_attendance': true,
        'attendee_categories': ['DEWASA'],
      });
      await _open(t, repo);
      await _save(t);
      expect(repo.bodies.single.containsKey('attendee_categories'), isFalse);
    });

    testWidgets('unselecting the last one sends [] (every category)',
        (t) async {
      final repo = _Repo(settings: {
        'track_attendance': true,
        'attendee_categories': ['DEWASA'],
      });
      await _open(t, repo);
      await _scrollTo(t, find.widgetWithText(FilterChip, 'DEWASA'));
      await t.tap(find.widgetWithText(FilterChip, 'DEWASA'));
      await t.pumpAndSettle();
      await _save(t);
      expect(repo.bodies.single['attendee_categories'], <String>[]);
    });

    testWidgets('a stored category the server list lacks is kept', (t) async {
      final repo = _Repo(settings: {
        'track_attendance': true,
        'attendee_categories': ['LAMA'],
      });
      await _open(t, repo);
      await _scrollTo(t, find.widgetWithText(FilterChip, 'LAMA'));
      expect(selected(t, 'LAMA'), isTrue);
      await t.tap(find.widgetWithText(FilterChip, 'REMAJA'));
      await t.pumpAndSettle();
      await _save(t);
      expect(repo.bodies.single['attendee_categories'], ['REMAJA', 'LAMA']);
    });

    testWidgets('adding: the chosen categories go in the create body',
        (t) async {
      final repo = _Repo();
      await _open(t, repo, edit: false);
      await t.enterText(find.byType(TextFormField).first, 'Rapat pengurus');
      await _scrollTo(t, find.text('Catat kehadiran'));
      await t.tap(find.text('Catat kehadiran'));
      await t.pumpAndSettle();
      await _scrollTo(t, find.widgetWithText(FilterChip, 'ANAK'));
      await t.tap(find.widgetWithText(FilterChip, 'ANAK'));
      await t.pumpAndSettle();
      await _save(t);
      expect(repo.bodies.single['track_attendance'], true);
      expect(repo.bodies.single['attendee_categories'], ['ANAK']);
    });

    testWidgets('no more than 20 can be chosen', (t) async {
      final all = [
        for (var i = 1; i <= 22; i++) 'K${i.toString().padLeft(2, '0')}'
      ];
      final repo = _Repo(
        categories: all,
        settings: {
          'track_attendance': true,
          'attendee_categories': all.take(20).toList()
        },
      );
      await _open(t, repo);
      await _scrollTo(t, find.text('Maksimal 20 kategori.'));
      expect(
          t
              .widget<FilterChip>(find.widgetWithText(FilterChip, 'K21'))
              .onSelected,
          isNull);
      // Unselecting still works.
      expect(
          t
              .widget<FilterChip>(find.widgetWithText(FilterChip, 'K01'))
              .onSelected,
          isNotNull);
    });

    testWidgets('a failed load keeps the stored ones, says so, and still saves',
        (t) async {
      final repo = _Repo(
        categoriesError: DioException(
            requestOptions: RequestOptions(path: '/x'),
            response: Response(
                requestOptions: RequestOptions(path: '/x'), statusCode: 502)),
        settings: {
          'track_attendance': true,
          'attendee_categories': ['DEWASA'],
        },
      );
      final results = await _open(t, repo);
      await _scrollTo(
          t, find.textContaining('Daftar kategori belum bisa dimuat'));
      expect(selected(t, 'DEWASA'), isTrue);
      expect(find.widgetWithText(FilterChip, 'REMAJA'), findsNothing);
      await _save(t);
      expect(repo.bodies.single.containsKey('attendee_categories'), isFalse);
      expect(results, [true]);
    });
  });

  testWidgets('a gateway that does not send the settings hides the section',
      (t) async {
    final repo = _Repo(withSettings: false);
    await _open(t, repo);
    await t.scrollUntilVisible(find.text('Tambah materi'), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Kehadiran'), findsNothing);
    await _save(t);
    expect(repo.bodies.single.containsKey('track_attendance'), isFalse);
  });

  testWidgets('adding with tracking on sends the settings in the create body',
      (t) async {
    final repo = _Repo();
    final results = await _open(t, repo, edit: false);
    await t.enterText(find.byType(TextFormField).first, 'Rapat pengurus');
    await _scrollTo(t, find.text('Catat kehadiran'));
    await t.tap(find.text('Catat kehadiran'));
    await t.pumpAndSettle();
    await _save(t);
    expect(repo.writes, ['create']);
    expect(repo.bodies.single['track_attendance'], true);
    expect(repo.bodies.single.containsKey('sex_filter'), isFalse);
    expect(results, [true]);
  });

  testWidgets('adding without tracking leaves the settings out', (t) async {
    final repo = _Repo();
    await _open(t, repo, edit: false);
    await t.enterText(find.byType(TextFormField).first, 'Rapat pengurus');
    await _save(t);
    expect(repo.writes, ['create']);
    expect(repo.bodies.single.containsKey('track_attendance'), isFalse);
  });

  testWidgets('an announcement has no Kehadiran section and sends no settings',
      (t) async {
    final repo = _Repo();
    await _open(t, repo, edit: false);
    await t.tap(find.text('Pengumuman'));
    await t.pumpAndSettle();
    expect(find.text('Kehadiran'), findsNothing);
    expect(find.text('Catat kehadiran'), findsNothing);
    await t.enterText(find.byType(TextFormField).first, 'Tenggat laporan');
    await _save(t);
    expect(repo.bodies.single.containsKey('track_attendance'), isFalse);
  });
}
