import 'package:baraka_funds/config/events_tokens.dart';
import 'package:baraka_funds/screens/events/calendar_grid.dart';
import 'package:baraka_funds/screens/events/event_data.dart';
import 'package:baraka_funds/screens/events/event_day_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(Widget child) => MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: child)));

void main() {
  group('CalendarGrid', () {
    testWidgets('starts the week on Monday and blanks outside days',
        (tester) async {
      DateTime? picked;
      await tester.pumpWidget(_wrap(CalendarGrid(
        month: DateTime(2026, 12),
        selected: DateTime(2026, 12, 4),
        today: DateTime(2026, 12, 4),
        marks: (d) => d.day == 2
            ? [EvLevel.kelompok, EvLevel.kelompok]
            : d.day == 5
                ? [EvLevel.daerah, EvLevel.desa, EvLevel.pusat,
                    EvLevel.none, EvLevel.kelompok, EvLevel.kelompok]
                : const [],
        onSelect: (d) => picked = d,
      )));

      final labels = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data)
          .toList();
      expect(labels.take(7),
          ['SEN', 'SEL', 'RAB', 'KAM', 'JUM', 'SAB', 'MIN']);
      // 1 Dec 2026 is a Tuesday: one blank before it, 31 days in total.
      expect(find.text('31'), findsOneWidget);
      expect(find.text('+2'), findsOneWidget); // 6 marks, 4 dots

      expect(
          find.bySemanticsLabel('Rabu, 2 Desember 2026, 2 kegiatan'),
          findsOneWidget);
      expect(
          find.bySemanticsLabel('Selasa, 1 Desember 2026, tidak ada kegiatan'),
          findsOneWidget);

      await tester.tap(find.text('10'));
      expect(picked, DateTime(2026, 12, 10));
    });
  });

  group('EventDayCard', () {
    const base = MobileEvent(
      id: '1',
      title: 'Musy Pengurus PPG',
      startDate: '2026-12-04',
      startTime: '08:00',
      endTime: '10:00',
      location: "Masjid Baitul Lu'Lui",
      level: 'Kelompok',
      category: 'Umum',
    );

    testWidgets('shows time, badges and no actions for readers',
        (tester) async {
      await tester.pumpWidget(_wrap(EventDayCard(event: base, onTap: () {})));
      expect(find.text('08:00–10:00'), findsOneWidget);
      expect(find.text('Umum'), findsOneWidget);
      expect(find.text('Kelompok'), findsOneWidget);
      expect(find.text('Musy Pengurus PPG'), findsOneWidget);
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
    });

    testWidgets('writers get edit and delete; materials are numbered',
        (tester) async {
      var edited = false, deleted = false;
      await tester.pumpWidget(_wrap(EventDayCard(
        event: const MobileEvent(
          id: '2',
          title: 'Pengajian',
          startDate: '2026-12-05',
          status: 'Cancelled',
          materials: [
            EventMaterial(title: 'Fiqih', speaker: 'Ust. A'),
            EventMaterial(title: 'Akhlak'),
          ],
        ),
        onTap: () {},
        onEdit: () => edited = true,
        onDelete: () => deleted = true,
      )));
      expect(find.text('Seluruh hari'), findsOneWidget);
      expect(find.text('Dibatalkan'), findsOneWidget);
      expect(find.text('MATERI'), findsOneWidget);
      expect(find.textContaining('1. Fiqih', findRichText: true),
          findsOneWidget);
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      expect(edited && deleted, isTrue);
    });

    testWidgets('an announcement shows its date and a Pengumuman badge',
        (tester) async {
      await tester.pumpWidget(_wrap(EventDayCard(
        event: const MobileEvent(
          id: '3',
          title: 'Libur',
          kind: 'announcement',
          startDate: '2026-12-24',
          endDate: '2026-12-26',
        ),
        onTap: () {},
      )));
      expect(find.text('Pengumuman'), findsOneWidget);
      expect(find.text('24 Des – 26 Des 2026'), findsOneWidget);
    });
  });
}
