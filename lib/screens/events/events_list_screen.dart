import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/events_tokens.dart';
import '../launcher/launcher_models.dart' show monthsShort;
import 'attendance_monthly_screen.dart';
import 'calendar_grid.dart';
import 'event_data.dart';
import 'event_day_card.dart';
import 'event_detail_screen.dart';
import 'event_form_screen.dart';

/// The month as a calendar with the picked day's events below it. Writers
/// (`events/access`) also get add, edit and delete; everyone else is
/// read-only.
class EventsListScreen extends StatefulWidget {
  const EventsListScreen({super.key, this.initialDate});

  /// Opens on this day (and its month); today when null.
  final DateTime? initialDate;

  @override
  State<EventsListScreen> createState() => _EventsListScreenState();
}

class _EventsListScreenState extends State<EventsListScreen>
    with WidgetsBindingObserver {
  late DateTime _selected = _dayOf(widget.initialDate ?? DateTime.now());
  late DateTime _month = DateTime(_selected.year, _selected.month);
  List<MobileEvent> _events = const [];
  bool _loading = true;
  bool _canManage = false;
  String? _error;

  /// Filters; null is "Semua". Both narrow the loaded month on the phone.
  String? _levelKey, _category;

  static DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _checkAccess();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// A role change upstream can lag a few minutes: check again on resume.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkAccess();
  }

  Future<void> _checkAccess() async {
    try {
      final can = await eventRepo.canManage();
      if (mounted) setState(() => _canManage = can);
    } catch (e) {
      debugPrint('Events access error: $e');
      // Unknown: keep the controls hidden.
      if (mounted) setState(() => _canManage = false);
    }
  }

  Future<void> _load() async {
    final month = _month;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await eventRepo.month(month);
      if (!mounted || month != _month) return;
      setState(() => _events = list);
    } catch (e) {
      debugPrint('Events load error: $e');
      if (!mounted || month != _month) return;
      setState(() {
        _events = const [];
        _error = eventError(e);
      });
    } finally {
      if (mounted && month == _month) setState(() => _loading = false);
    }
  }

  /// Another month: select today when it is in it, otherwise the 1st.
  void _goMonth(DateTime m) {
    final month = DateTime(m.year, m.month);
    final now = DateTime.now();
    setState(() {
      _month = month;
      _selected = month.year == now.year && month.month == now.month
          ? _dayOf(now)
          : month;
      _events = const [];
    });
    _load();
  }

  void _goToday() {
    final now = DateTime.now();
    final sameMonth = _month.year == now.year && _month.month == now.month;
    if (sameMonth) {
      setState(() => _selected = _dayOf(now));
    } else {
      _goMonth(now);
    }
  }

  void _pick(DateTime day) {
    HapticFeedback.selectionClick();
    setState(() => _selected = day);
  }

  Future<void> _open(MobileEvent e) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => EventDetailScreen(event: e, canManage: _canManage)));
    if (!mounted) return;
    _load();
    _checkAccess();
  }

  Future<void> _add() async {
    final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => const EventFormScreen()));
    if (!mounted) return;
    if (saved == true) {
      _load();
    } else if (saved == false) {
      // Refused as a writer: re-check, which hides the add button.
      _checkAccess();
    }
  }

  Future<void> _edit(MobileEvent e) async {
    final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => EventFormScreen(event: e)));
    if (!mounted) return;
    if (saved == true) {
      _load();
    } else if (saved == false) {
      _checkAccess();
    }
  }

  Future<void> _delete(MobileEvent e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Hapus kegiatan'),
        content: Text('Hapus "${e.title}"? Tindakan ini tidak bisa '
            'dibatalkan.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              style: TextButton.styleFrom(foregroundColor: Ev.danger),
              child: const Text('Hapus')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await eventRepo.delete(e.id);
    } catch (err) {
      debugPrint('Event delete error: $err');
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(eventError(err))));
      // Not a writer after all: hide the controls.
      if (eventFailure(err) == EventFailure.notWriter) {
        setState(() => _canManage = false);
      }
    }
    if (mounted) _load();
  }

  // ── Data for the grid and the panel ───────────────────────────────────────

  List<MobileEvent> get _shown => [
        for (final e in _events)
          if ((_category == null ||
                  e.category.toLowerCase() == _category!.toLowerCase()) &&
              (_levelKey == null ||
                  (e.level.isEmpty
                          ? EvLevel.none
                          : EvLevel.of(e.level))
                      .key ==
                      _levelKey))
            e
      ];

  /// Every day an event covers (a multi-day one covers each of them).
  static Iterable<DateTime> _daysOf(MobileEvent e) sync* {
    final s = e.start;
    if (s == null) return;
    final t = e.end ?? s;
    var d = s;
    for (var i = 0; i < 62 && !d.isAfter(t); i++) {
      yield d;
      d = DateTime(d.year, d.month, d.day + 1);
    }
  }

  static EvLevel _markOf(MobileEvent e) => e.isAnnouncement
      ? EvLevel.announcement
      : (e.level.isEmpty ? EvLevel.none : EvLevel.of(e.level));

  static int _order(EvLevel l) {
    final i = EvLevel.all.indexOf(l);
    if (i >= 0) return i;
    return l == EvLevel.announcement ? 5 : 4;
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final byDay = <String, List<MobileEvent>>{};
    for (final e in shown) {
      for (final d in _daysOf(e)) {
        byDay.putIfAbsent(eventDay(d), () => []).add(e);
      }
    }
    List<EvLevel> marks(DateTime d) {
      final l = [for (final e in byDay[eventDay(d)] ?? const <MobileEvent>[]) _markOf(e)];
      l.sort((a, b) => _order(a).compareTo(_order(b)));
      return l;
    }

    final legend = <EvLevel>{
      for (final e in shown) _markOf(e),
    }.toList()
      ..sort((a, b) => _order(a).compareTo(_order(b)));

    final dayEvents = [...(byDay[eventDay(_selected)] ?? const <MobileEvent>[])]
      ..sort((a, b) {
        // All-day and announcements first, then by start time.
        final c = a.startTime.compareTo(b.startTime);
        return c != 0 ? c : a.title.compareTo(b.title);
      });
    final today = _dayOf(DateTime.now());

    return Scaffold(
      backgroundColor: Ev.surfaceMuted,
      appBar: AppBar(
        title: const Text('Kegiatan'),
        backgroundColor: Ev.surface,
        foregroundColor: Ev.text,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        actions: [
          if (_canManage)
            IconButton(
              tooltip: 'Laporan kehadiran',
              icon: const Icon(Icons.fact_check_outlined),
              onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => const AttendanceMonthlyScreen())),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await Future.wait([_load(), _checkAccess()]);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _header(),
              const SizedBox(height: 16),
              if (_error != null) ...[
                _errorBox(_error!),
                const SizedBox(height: 16),
              ],
              _calendarCard(marks, legend, shown.isEmpty),
              const SizedBox(height: 16),
              _dayPanel(dayEvents, sameDay(_selected, today)),
            ],
          ),
        ),
      ),
    );
  }

  // ── Pieces ────────────────────────────────────────────────────────────────

  Widget _header() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${monthNamesLong[_month.month - 1]} ${_month.year}',
            style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.48,
                height: 1.2,
                color: Ev.text),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _segmented(),
              _dropdown('Level', _levelKey, [
                const (null, 'Semua'),
                for (final l in EvLevel.all) (l.key, l.label),
              ], (v) => setState(() => _levelKey = v)),
              _dropdown('Kategori', _category, const [
                (null, 'Semua'),
                ('Umum', 'Umum'),
                ('Generus', 'Generus'),
              ], (v) => setState(() => _category = v)),
            ],
          ),
        ],
      );

  Widget _segmented() {
    Widget part(Widget child, VoidCallback onTap, String tip) => Tooltip(
          message: tip,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
                height: 36,
                child: Center(
                    child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: child))),
          ),
        );
    const divider = VerticalDivider(
        width: 1, thickness: 1, color: Ev.borderStrong);
    return Container(
      height: 36,
      decoration: BoxDecoration(
        color: Ev.surface,
        borderRadius: BorderRadius.circular(Ev.r8),
        border: Border.all(color: Ev.borderStrong),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Ev.surface,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          part(const Icon(Icons.chevron_left_rounded, size: 20, color: Ev.text),
              () => _goMonth(DateTime(_month.year, _month.month - 1)),
              'Bulan sebelumnya'),
          divider,
          part(
              const Text('Hari ini',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Ev.text)),
              _goToday,
              'Ke hari ini'),
          divider,
          part(const Icon(Icons.chevron_right_rounded, size: 20, color: Ev.text),
              () => _goMonth(DateTime(_month.year, _month.month + 1)),
              'Bulan berikutnya'),
        ]),
      ),
    );
  }

  Widget _dropdown(String label, String? value,
      List<(String?, String)> options, ValueChanged<String?> onChanged) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(label,
          style: const TextStyle(fontSize: 13, color: Ev.textMuted)),
      const SizedBox(width: 8),
      Container(
        height: 36,
        padding: const EdgeInsets.only(left: 12, right: 6),
        decoration: BoxDecoration(
          color: Ev.surface,
          borderRadius: BorderRadius.circular(Ev.r8),
          border: Border.all(color: Ev.borderStrong),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String?>(
            value: value,
            isDense: true,
            borderRadius: BorderRadius.circular(Ev.r8),
            dropdownColor: Ev.surface,
            icon: const Icon(Icons.expand_more_rounded,
                size: 20, color: Ev.textSubtle),
            style: const TextStyle(
                fontSize: 13, fontWeight: FontWeight.w500, color: Ev.text),
            items: [
              for (final o in options)
                DropdownMenuItem<String?>(value: o.$1, child: Text(o.$2)),
            ],
            onChanged: onChanged,
          ),
        ),
      ),
    ]);
  }

  Widget _errorBox(String message) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Ev.dangerSoft,
          borderRadius: BorderRadius.circular(Ev.r8),
          border: Border.all(color: Ev.dangerBorder),
        ),
        child: Row(children: [
          Expanded(
              child: Text(message,
                  style: const TextStyle(
                      fontSize: 14, height: 1.4, color: Ev.dangerText))),
          TextButton(
            onPressed: _load,
            style: TextButton.styleFrom(foregroundColor: Ev.dangerText),
            child: const Text('Coba lagi'),
          ),
        ]),
      );

  Widget _calendarCard(List<EvLevel> Function(DateTime) marks,
          List<EvLevel> legend, bool empty) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: Ev.card(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CalendarGrid(
              month: _month,
              selected: _selected,
              today: _dayOf(DateTime.now()),
              marks: marks,
              onSelect: _pick,
            ),
            if (_loading) ...[
              const SizedBox(height: 12),
              const Text('Memuat kegiatan...',
                  style: TextStyle(fontSize: 13, color: Ev.textSubtle)),
            ] else if (_error == null && empty) ...[
              const SizedBox(height: 12),
              const Text('Tidak ada kegiatan bulan ini.',
                  style: TextStyle(fontSize: 13, color: Ev.textSubtle)),
            ],
            if (legend.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 16, runSpacing: 6, children: [
                for (final l in legend)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                            color: l.dot, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Text(l.label,
                        style: const TextStyle(
                            fontSize: 12, color: Ev.textSubtle)),
                  ]),
              ]),
            ],
          ],
        ),
      );

  Widget _dayPanel(List<MobileEvent> events, bool isToday) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: Ev.card(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(isToday ? 'HARI INI' : 'HARI DIPILIH',
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.72,
                              color: Ev.textSubtle)),
                      const SizedBox(height: 2),
                      Text(fullDateLabel(_selected),
                          style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              height: 1.25,
                              color: Ev.text)),
                    ],
                  ),
                ),
                if (_canManage) ...[
                  const SizedBox(width: 12),
                  SizedBox(
                    height: 36,
                    child: FilledButton(
                      onPressed: _add,
                      style: FilledButton.styleFrom(
                        backgroundColor: Ev.accent,
                        foregroundColor: Ev.onAccent,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(Ev.r8)),
                        textStyle: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      child: const Text('Tambah'),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            if (events.isEmpty)
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                decoration: BoxDecoration(
                  color: Ev.surfaceMuted,
                  borderRadius: BorderRadius.circular(Ev.r8),
                  border: Border.all(color: Ev.borderStrong),
                ),
                child: Text(
                  _canManage
                      ? 'Tidak ada kegiatan di hari ini. Gunakan "Tambah" '
                          'untuk menambahkan.'
                      : 'Tidak ada kegiatan di hari ini.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 15, height: 1.4, color: Ev.textSubtle),
                ),
              )
            else
              for (var i = 0; i < events.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                EventDayCard(
                  event: events[i],
                  onTap: () => _open(events[i]),
                  onEdit: _canManage ? () => _edit(events[i]) : null,
                  onDelete: _canManage ? () => _delete(events[i]) : null,
                ),
              ],
          ],
        ),
      );
}

/// "08:00 – 10:00", "Seluruh hari" or "12 Nov – 14 Nov".
String eventWhen(MobileEvent e) {
  if (e.isMultiDay) {
    final s = e.start!, t = e.end!;
    return '${s.day} ${monthsShort[s.month - 1]} – ${t.day} ${monthsShort[t.month - 1]}';
  }
  return e.hasTime ? '${e.startTime} – ${e.endTime}' : 'Seluruh hari';
}

/// Only the states worth noticing; `Scheduled` is the normal case.
({String label, Color fg, Color tint})? eventStatusChip(String status) {
  switch (status) {
    case 'Ongoing':
      return (
        label: 'Berlangsung',
        fg: const Color(0xFF15803D),
        tint: const Color(0xFFDCFCE7)
      );
    case 'Completed':
      return (
        label: 'Selesai',
        fg: const Color(0xFF475569),
        tint: const Color(0xFFF1F5F9)
      );
    case 'Cancelled':
      return (
        label: 'Dibatalkan',
        fg: const Color(0xFFB91C1C),
        tint: const Color(0xFFFEE2E2)
      );
  }
  return null;
}

class EventChip extends StatelessWidget {
  const EventChip(this.label, this.fg, this.tint, {super.key, this.icon});
  final String label;
  final Color fg, tint;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration:
            BoxDecoration(color: tint, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
          ],
          Text(label,
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
        ]),
      );
}

