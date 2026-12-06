import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../config/events_tokens.dart';
import '../../config/launcher_tokens.dart';
import '../../providers/auth_provider.dart';
import '../../providers/configuration_provider.dart';
import '../../providers/home_summary_provider.dart';
import '../../providers/zakat_provider.dart';
import 'attendance_data.dart';
import 'attendance_utils.dart';
import 'event_data.dart';
import 'events_list_screen.dart' show eventStatusChip;

/// `Hadir 40 dari 63 · Izin 5 · Alpa: Belum dicatat`. Every number is the
/// server's tally; `Alpa` is a number only for a completed event.
String attendanceSummaryLine(AttendanceRoster r) {
  final t = r.tally;
  if (t == null) return 'Belum ada daftar';
  return 'Hadir ${t.present} dari ${t.expected} · Izin ${t.permission}'
      ' · Alpa: ${absentText(r)}';
}

({String label, Color fg, Color tint}) attendanceStatusChip(String status) {
  final c = eventStatusChip(status);
  final fg = c?.fg ?? Lx.primary;
  final tint = c?.tint ?? Lx.primaryLight;
  return (label: status, fg: fg, tint: tint);
}

/// The event's status as a badge: (label, background, text, border).
(String, Color, Color, Color) _statusBadge(String status) => switch (status) {
      'Ongoing' => (
          'Berlangsung',
          Ev.warningSoft,
          Ev.warningText,
          Ev.warningBorder
        ),
      'Completed' => (
          'Selesai',
          Ev.successSoft,
          Ev.successText,
          Ev.successBorder
        ),
      'Cancelled' => (
          'Dibatalkan',
          Ev.dangerSoft,
          Ev.dangerText,
          Ev.dangerBorder
        ),
      _ => ('Terjadwal', Ev.surfaceMuted, Ev.textMuted, Ev.border),
    };

/// Roster of one event: mark who came, add notes, fill or clear the visible
/// list, rebuild it from the event's settings, mark the event completed or
/// reopen it.
///
/// Writes go straight to the server. A row flips at once and flips back if
/// the server refuses; after every successful write the roster is read again,
/// because the numbers (tally) are the server's, never worked out here.
///
/// Only event writers can read a roster (others get `not_event_writer` and
/// are sent back), so everyone here may write; [frozen] covers a completed
/// event.
class AttendanceRosterScreen extends StatefulWidget {
  const AttendanceRosterScreen({
    super.key,
    required this.eventId,
    this.repo = attendanceRepo,
    this.events,
    this.onSignInAgain,
  });

  final String eventId;

  final AttendanceRepository repo;

  /// Where the event is read and its status saved (tests pass a fake).
  final EventRepository? events;

  /// Replaces the default sign-out + login (tests).
  final Future<void> Function()? onSignInAgain;

  @override
  State<AttendanceRosterScreen> createState() => _AttendanceRosterScreenState();
}

class _AttendanceRosterScreenState extends State<AttendanceRosterScreen> {
  AttendanceRoster? _roster;
  bool _loading = true;
  bool _unauthorized = false;
  String? _error;
  String _query = '';
  final _search = TextEditingController();
  RosterTab _tab = RosterTab.men;
  bool _reloading = false, _reloadQueued = false;
  bool _bulkBusy = false, _syncBusy = false, _statusBusy = false;
  int _inflight = 0;
  final _pending = <String>{};

  EventRepository get _events => widget.events ?? eventRepo;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Completed, not tracked, or not loaded: nothing can change.
  bool get _frozen {
    final r = _roster;
    return r == null || r.isCompleted || !r.trackAttendance;
  }

  bool get _busy => _bulkBusy || _syncBusy || _statusBusy;

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// Leaves for the previous screen and says why.
  void _leave(String text) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(SnackBar(content: Text(text)));
    Navigator.of(context).pop();
  }

  Future<void> _load({bool silent = false, bool afterWrite = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final r = await widget.repo.roster(widget.eventId);
      if (!mounted) return;
      // Rows still being written, or another reload already asked for: this
      // answer is out of date, and the next one replaces it.
      if (afterWrite && (_pending.isNotEmpty || _reloadQueued)) return;
      setState(() {
        _roster = r;
        _error = null;
        _unauthorized = false;
      });
    } catch (e) {
      debugPrint('Attendance load error: $e');
      if (!mounted) return;
      if (silent) {
        _snack(afterWrite
            ? 'Tersimpan, tetapi angkanya belum bisa dimuat ulang. Tarik ke '
                'bawah untuk memuat ulang.'
            : attendanceError(e));
      } else {
        _fail(e, initial: true);
      }
    } finally {
      if (mounted && _loading) setState(() => _loading = false);
    }
  }

  /// Reload after a write. One reload runs at a time; asks that arrive while
  /// it runs share the next one. While other rows are still being written the
  /// last of them does the reload.
  Future<void> _reloadAfterWrite() async {
    if (_inflight > 0) return;
    if (_reloading) {
      _reloadQueued = true;
      return;
    }
    _reloading = true;
    try {
      do {
        _reloadQueued = false;
        await _load(silent: true, afterWrite: true);
      } while (_reloadQueued && mounted);
    } finally {
      _reloading = false;
      _reloadQueued = false;
    }
  }

  /// What each refusal means for the screen.
  void _fail(Object e, {bool initial = false}) {
    final text = attendanceError(e);
    switch (attendanceFailure(e)) {
      case AttendanceFailure.notWriter:
      case AttendanceFailure.moduleOff:
      case AttendanceFailure.eventNotFound:
        _leave(text);
      case AttendanceFailure.notProvisioned:
        // The session is fine: no sign-out, the user chooses.
        setState(() => _unauthorized = true);
      case AttendanceFailure.locked:
      case AttendanceFailure.notRostered:
      case AttendanceFailure.notTracked:
        _snack(text);
        _load(silent: true);
      default:
        if (initial && _roster == null) {
          setState(() => _error = text);
        } else {
          _snack(text);
        }
    }
  }

  void _replace(AttendanceRow row) {
    final r = _roster;
    if (r == null) return;
    setState(() => _roster = r.withRows(
        [for (final x in r.rows) x.memberId == row.memberId ? row : x]));
  }

  /// One member: show the change now, undo it if the server says no.
  Future<void> _write(
    AttendanceRow row, {
    bool? isAttending,
    String? presenceMode,
    String? remark,
  }) async {
    if (_frozen || _busy || _pending.contains(row.memberId)) return;
    // Marking someone absent also puts them back to offline.
    if (isAttending == false && row.isOnline) presenceMode = 'offline';
    _pending.add(row.memberId);
    _inflight++;
    _replace(row.copyWith(
        isAttending: isAttending, presenceMode: presenceMode, remark: remark));
    var ok = false;
    try {
      await widget.repo.setOne(widget.eventId, row.memberId,
          isAttending: isAttending, presenceMode: presenceMode, remark: remark);
      ok = true;
    } catch (e) {
      debugPrint('Attendance write error: $e');
      if (mounted) {
        _replace(row);
        _fail(e);
      }
    } finally {
      _pending.remove(row.memberId);
      _inflight--;
    }
    // Wait for the last write in flight, so a reload never undoes another row.
    if (ok && mounted) await _reloadAfterWrite();
  }

  /// Mark all present / Kosongkan: only the members visible in this tab and
  /// search, in one request.
  Future<void> _bulk(List<AttendanceRow> visible, bool attending) async {
    if (_frozen || _busy || visible.isEmpty) return;
    if (!attending) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Kosongkan kehadiran'),
          content: Text('Tandai ${visible.length} anggota yang tampil sebagai '
              'tidak hadir? Catatan tetap disimpan.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Batal')),
            TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Kosongkan')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _bulkBusy = true);
    try {
      // One request for everyone shown, never one per member.
      await widget.repo.setMany(
          widget.eventId, [for (final x in visible) x.memberId], attending);
      if (mounted) await _reloadAfterWrite();
    } catch (e) {
      debugPrint('Attendance bulk error: $e');
      if (mounted) _fail(e);
    } finally {
      if (mounted) setState(() => _bulkBusy = false);
    }
  }

  /// Adds members who now match the event's settings and removes those who
  /// no longer do; never anyone with attendance already recorded.
  Future<void> _sync() async {
    if (_frozen || _busy) return;
    setState(() => _syncBusy = true);
    try {
      final res = await widget.repo.sync(widget.eventId);
      _snack(res.unchanged
          ? 'Daftar sudah terbaru.'
          : 'Daftar diperbarui: ${res.added} ditambah, ${res.removed} dihapus.');
      if (mounted) await _load(silent: true);
    } catch (e) {
      debugPrint('Attendance sync error: $e');
      if (mounted) _fail(e);
    } finally {
      if (mounted) setState(() => _syncBusy = false);
    }
  }

  /// Completed (after a confirmation) or back to Ongoing. The event is read
  /// first and sent back whole: an update replaces every field.
  Future<void> _setStatus(String status) async {
    final r = _roster;
    if (r == null || _busy) return;
    if (status == attendanceCompleted) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Tandai selesai'),
          content: Text(completeConfirmMessage(r.tally)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Batal')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                style: FilledButton.styleFrom(backgroundColor: Ev.accent),
                child: const Text('Konfirmasi')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _statusBusy = true);
    try {
      final e = await _events.get(widget.eventId);
      await _events.update(widget.eventId, e.toWriteBody(status: status));
      _snack(status == attendanceCompleted
          ? 'Kegiatan ditandai selesai.'
          : 'Kegiatan dibuka kembali.');
      if (mounted) await _load(silent: true);
    } catch (e) {
      debugPrint('Event status error: $e');
      if (!mounted) return;
      _snack(eventError(e));
      if (eventFailure(e) == EventFailure.notFound) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _statusBusy = false);
    }
  }

  Future<void> _openNote(AttendanceRow row) async {
    final readOnly = _frozen;
    final failure = await showNoteSheet(
      context,
      name: row.name,
      initial: row.remark,
      readOnly: readOnly,
      onSave: (text) async {
        if (text == row.remark) return null;
        try {
          await widget.repo.setOne(widget.eventId, row.memberId, remark: text);
          if (mounted) _replace(row.copyWith(remark: text));
          return null;
        } catch (e) {
          debugPrint('Attendance note error: $e');
          return e;
        }
      },
    );
    if (!mounted) return;
    if (failure != null) {
      _fail(failure);
    } else if (!readOnly) {
      await _reloadAfterWrite();
    }
  }

  void _summary() {
    final r = _roster;
    if (r == null || r.tally == null) return;
    showSummarySheet(context, r);
  }

  Future<void> _signInAgain() async {
    final custom = widget.onSignInAgain;
    if (custom != null) return custom();
    final auth = context.read<AuthProvider>();
    final zakat = context.read<ZakatProvider>();
    final config = context.read<ConfigurationProvider>();
    final home = context.read<HomeSummaryProvider>();
    await auth.logout();
    zakat.reset();
    config.reset();
    home.reset();
    if (mounted) context.go('/login');
  }

  // ── Build ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Ev.surfaceMuted,
      appBar: AppBar(
        title: const Text('Daftar hadir'),
        backgroundColor: Ev.surface,
        foregroundColor: Ev.text,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_unauthorized) {
      return _centered(_Box(
        child: Column(children: [
          const Text(attendanceNotRecognized,
              textAlign: TextAlign.center, style: _boxText),
          const SizedBox(height: 12),
          FilledButton(
              onPressed: _signInAgain,
              style: FilledButton.styleFrom(backgroundColor: Ev.accent),
              child: const Text('Masuk lagi')),
        ]),
      ));
    }
    final r = _roster;
    if (_loading && r == null) {
      return _centered(const _Box(
          child:
              Text('Memuat...', textAlign: TextAlign.center, style: _boxText)));
    }
    if (r == null) {
      return _centered(_ErrorBox(
          message: _error ?? 'Terjadi kesalahan. Coba lagi.', onRetry: _load));
    }

    final rows = r.rows;
    final hasOther = rows.any((x) => rosterTabOf(x) == RosterTab.other);
    // The Tidak diisi tab exists only while someone is in it.
    final tab = _tab == RosterTab.other && !hasOther ? RosterTab.men : _tab;
    final visible = visibleRows(rows, tab, _query);
    final listed = r.trackAttendance && rows.isNotEmpty && r.tally != null;

    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                _header(r),
                if (!r.trackAttendance) ...[
                  const SizedBox(height: 16),
                  const _Box(
                    child: Text(
                        'Kegiatan ini tidak mencatat kehadiran. Nyalakan '
                        '"Catat kehadiran" saat mengubah kegiatan.',
                        textAlign: TextAlign.center,
                        style: _boxText),
                  ),
                ] else ...[
                  if (r.isCompleted) ...[
                    const SizedBox(height: 12),
                    _completedNote(),
                  ],
                  if (!listed) ...[
                    const SizedBox(height: 16),
                    _Box(
                      child: Column(children: [
                        const Text(
                            'Belum ada anggota di daftar ini. Tambahkan anggota '
                            'dulu, lalu pakai "Sinkronkan anggota".',
                            textAlign: TextAlign.center,
                            style: _boxText),
                        if (!r.isCompleted) ...[
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: _busy ? null : _sync,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Ev.text,
                              side: const BorderSide(color: Ev.borderStrong),
                              minimumSize: const Size(0, 44),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(Ev.r8)),
                              textStyle: const TextStyle(
                                  fontSize: 14, fontWeight: FontWeight.w600),
                            ),
                            child: Text(_syncBusy
                                ? 'Menyinkronkan...'
                                : 'Sinkronkan anggota'),
                          ),
                        ],
                      ]),
                    ),
                  ],
                ],
                const SizedBox(height: 12),
              ]),
            ),
          ),
          if (listed) ...[
            SliverPersistentHeader(
              pinned: true,
              delegate: _TabsHeader(
                height: 48,
                child: _tabs(rows, tab, hasOther),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              sliver: SliverToBoxAdapter(child: _toolbar(visible)),
            ),
            if (visible.isEmpty)
              const SliverPadding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 24),
                sliver: SliverToBoxAdapter(
                  child: _Box(
                      child: Text('Tidak ada yang cocok di tab ini.',
                          textAlign: TextAlign.center, style: _boxText)),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                sliver: SliverList.separated(
                  itemCount: visible.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final row = visible[i];
                    final busy = _pending.contains(row.memberId);
                    return RosterRow(
                      row: row,
                      frozen: _frozen || _busy,
                      busy: busy,
                      onToggle: () =>
                          _write(row, isAttending: !row.isAttending),
                      onOnline: (v) =>
                          _write(row, presenceMode: v ? 'online' : 'offline'),
                      onNote: () => _openNote(row),
                    );
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }

  static Widget _centered(Widget child) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [const SizedBox(height: 24), child],
      );

  Widget _header(AttendanceRoster r) {
    final e = r.event;
    final t = r.tally;
    final status = _statusBadge(e.status);
    final meta = [
      rosterWhen(r),
      if (e.location.isNotEmpty) e.location,
    ].join(' · ');
    final canChange =
        r.trackAttendance && !r.isCompleted && e.status != 'Cancelled';

    ButtonStyle outlined() => OutlinedButton.styleFrom(
          foregroundColor: Ev.text,
          side: const BorderSide(color: Ev.borderStrong),
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Ev.r8)),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        );
    final filled = FilledButton.styleFrom(
      backgroundColor: Ev.accent,
      foregroundColor: Ev.onAccent,
      minimumSize: const Size(0, 40),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ev.r8)),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: Ev.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(e.title,
            style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                height: 1.25,
                color: Ev.text)),
        const SizedBox(height: 4),
        Text(meta,
            style: const TextStyle(
                fontSize: 14, height: 1.4, color: Ev.textMuted)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 6, children: [
          _badge(status.$1, status.$2, status.$3, status.$4),
          if (t != null)
            _badge('${t.present} dari ${t.expected} hadir', Ev.accentSoft,
                Ev.accentText, Ev.accentSoft),
        ]),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (t != null)
            OutlinedButton(
                onPressed: _summary,
                style: outlined(),
                child: const Text('Ringkasan')),
          if (canChange)
            OutlinedButton(
                onPressed: _busy ? null : _sync,
                style: outlined(),
                child: Text(
                    _syncBusy ? 'Menyinkronkan...' : 'Sinkronkan anggota')),
          if (r.isCompleted)
            OutlinedButton(
                onPressed: _busy ? null : () => _setStatus('Ongoing'),
                style: outlined(),
                child: Text(_statusBusy ? 'Menyimpan...' : 'Buka kembali'))
          else if (canChange)
            FilledButton(
                onPressed: _busy ? null : () => _setStatus(attendanceCompleted),
                style: filled,
                child: Text(_statusBusy ? 'Menyimpan...' : 'Tandai selesai')),
        ]),
      ]),
    );
  }

  Widget _completedNote() => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Ev.warningSoft,
          borderRadius: BorderRadius.circular(Ev.r8),
          border: Border.all(color: Ev.warningBorder),
        ),
        child:
            const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.lock_outline_rounded, size: 18, color: Ev.warningText),
          SizedBox(width: 8),
          Expanded(
            child: Text(
                'Kegiatan ini sudah selesai, jadi kehadirannya terkunci. Buka '
                'kembali untuk mengubah.',
                style: TextStyle(
                    fontSize: 14, height: 1.4, color: Ev.warningText)),
          ),
        ]),
      );

  Widget _tabs(List<AttendanceRow> rows, RosterTab tab, bool hasOther) {
    final tabs = [
      RosterTab.men,
      RosterTab.women,
      if (hasOther) RosterTab.other,
    ];
    return Container(
      decoration: const BoxDecoration(
        color: Ev.surfaceMuted,
        border: Border(bottom: BorderSide(color: Ev.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      // Equal thirds while the labels fit; past that the tabs scroll
      // sideways so no count is cut off.
      child: LayoutBuilder(builder: (context, box) {
        // Measured at the bold weight, plus each tab's side padding.
        final scaler = MediaQuery.textScalerOf(context);
        final widest = tabs.map((t) {
          final (p, n) = rosterTabCount(rows, t);
          final tp = TextPainter(
            text: TextSpan(
                text: '${rosterTabLabel(t)} ($p/$n)',
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          final w = tp.width;
          tp.dispose();
          return w;
        }).reduce((x, y) => x > y ? x : y);
        final fits = (widest + 8) * tabs.length <= box.maxWidth;
        Widget tabOf(RosterTab t) {
          final (p, n) = rosterTabCount(rows, t);
          final on = t == tab;
          return Semantics(
            selected: on,
            button: true,
            child: InkWell(
              onTap: () => setState(() => _tab = t),
              child: Container(
                alignment: Alignment.center,
                padding: EdgeInsets.symmetric(horizontal: fits ? 4 : 12),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                        color: on ? Ev.accent : Colors.transparent, width: 2),
                  ),
                ),
                child: Text(
                  '${rosterTabLabel(t)} ($p/$n)',
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                    color: on ? Ev.accentText : Ev.textMuted,
                    fontFeatures: Ev.tabular,
                  ),
                ),
              ),
            ),
          );
        }

        if (fits) {
          return Row(children: [
            for (final t in tabs) Expanded(child: tabOf(t)),
          ]);
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final t in tabs) tabOf(t)],
            ),
          ),
        );
      }),
    );
  }

  Widget _toolbar(List<AttendanceRow> visible) {
    final frozen = _frozen || _busy;
    final tooMany = visible.length > attendanceBulkMax;
    final allHere = visible.isNotEmpty && visible.every((x) => x.isAttending);
    final noneHere = !visible.any((x) => x.isAttending);
    OutlineInputBorder border(Color c) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(Ev.r8),
          borderSide: BorderSide(color: c),
        );
    final btnStyle = OutlinedButton.styleFrom(
      foregroundColor: Ev.text,
      side: const BorderSide(color: Ev.borderStrong),
      minimumSize: const Size(0, 40),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ev.r8)),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: 44,
        child: TextField(
          controller: _search,
          style: const TextStyle(fontSize: 15, color: Ev.text),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: Ev.surface,
            hintText: 'Cari nama',
            hintStyle: const TextStyle(fontSize: 15, color: Ev.textSubtle),
            prefixIcon: const Icon(Icons.search_rounded,
                size: 20, color: Ev.textSubtle),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Hapus pencarian',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => setState(() {
                      _search.clear();
                      _query = '';
                    }),
                  ),
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: border(Ev.borderStrong),
            enabledBorder: border(Ev.borderStrong),
            focusedBorder: border(Ev.accent),
          ),
          onChanged: (v) => setState(() => _query = v.trim()),
        ),
      ),
      if (!_frozen) ...[
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: frozen || tooMany || allHere || visible.isEmpty
                  ? null
                  : () => _bulk(visible, true),
              style: btnStyle,
              child: const Text('Tandai semua hadir'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              onPressed: frozen || tooMany || noneHere
                  ? null
                  : () => _bulk(visible, false),
              style: btnStyle,
              child: const Text('Kosongkan'),
            ),
          ),
        ]),
        if (tooMany)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
                'Terlalu banyak anggota untuk satu permintaan (maks '
                '$attendanceBulkMax). Persempit dengan pencarian.',
                style: TextStyle(fontSize: 13, color: Ev.textSubtle)),
          ),
      ],
    ]);
  }
}

Widget _badge(String label, Color bg, Color fg, Color border) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(Ev.rPill),
        border: Border.all(color: border),
      ),
      child: Text(label,
          style:
              TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg)),
    );

const _boxText = TextStyle(fontSize: 15, height: 1.4, color: Ev.textSubtle);

/// One member: tap the name area to flip present / absent; Online and the
/// note button sit on the right.
class RosterRow extends StatelessWidget {
  const RosterRow({
    super.key,
    required this.row,
    required this.frozen,
    required this.busy,
    required this.onToggle,
    required this.onOnline,
    required this.onNote,
  });

  final AttendanceRow row;

  /// Nothing can change (completed, or another write runs).
  final bool frozen;

  /// This row is being saved.
  final bool busy;
  final VoidCallback onToggle, onNote;
  final ValueChanged<bool> onOnline;

  @override
  Widget build(BuildContext context) {
    final here = row.isAttending;
    final izin = isPermission(row);
    final hasNote = row.remark.isNotEmpty;
    final onlineEnabled = here && !frozen && !busy;
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      decoration: BoxDecoration(
        color: here ? const Color(0xFFF0F9FF) : Ev.surface,
        borderRadius: BorderRadius.circular(Ev.r8),
        border: Border.all(color: here ? const Color(0xFFBAE6FD) : Ev.border),
      ),
      child: Row(children: [
        Expanded(
          child: Semantics(
            button: true,
            toggled: here,
            label: '${row.name}: ${here ? 'hadir' : 'tidak hadir'}',
            excludeSemantics: true,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius:
                    const BorderRadius.horizontal(left: Radius.circular(Ev.r8)),
                highlightColor: Ev.surfacePressed,
                onTap: frozen || busy ? null : onToggle,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                    child: Row(children: [
                      _check(here),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(row.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                    color: Ev.text)),
                            if (izin) ...[
                              const SizedBox(height: 3),
                              Row(children: [
                                _badge('Izin', Ev.warningSoft, Ev.warningText,
                                    Ev.warningBorder),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(row.remark,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 13,
                                          fontStyle: FontStyle.italic,
                                          color: Ev.textMuted)),
                                ),
                              ]),
                            ],
                          ],
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
        Opacity(
          opacity: onlineEnabled ? 1 : 0.4,
          child: Semantics(
            label: 'Online',
            toggled: row.isOnline,
            enabled: onlineEnabled,
            child: InkWell(
              onTap: onlineEnabled ? () => onOnline(!row.isOnline) : null,
              borderRadius: BorderRadius.circular(Ev.rPill),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: row.isOnline ? Ev.infoSoft : Ev.surface,
                    borderRadius: BorderRadius.circular(Ev.rPill),
                    border: Border.all(
                        color: row.isOnline ? Ev.infoBorder : Ev.borderStrong),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(
                        row.isOnline ? Icons.check_rounded : Icons.wifi_rounded,
                        size: 14,
                        color: row.isOnline ? Ev.infoText : Ev.textSubtle),
                    const SizedBox(width: 4),
                    Text('Online',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: row.isOnline ? Ev.infoText : Ev.textMuted)),
                  ]),
                ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: hasNote ? 'Catatan' : 'Tambah catatan',
          // A completed roster's note can still be read.
          onPressed: busy || (frozen && !hasNote) ? null : onNote,
          style: IconButton.styleFrom(
              minimumSize: const Size(40, 40), padding: EdgeInsets.zero),
          icon: Icon(
            hasNote
                ? Icons.chat_bubble_rounded
                : Icons.chat_bubble_outline_rounded,
            size: 20,
            color: hasNote ? Ev.accentText : Ev.textSubtle,
          ),
        ),
        const SizedBox(width: 4),
      ]),
    );
  }

  static Widget _check(bool here) => Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: here ? Ev.success : Colors.transparent,
          border:
              Border.all(color: here ? Ev.success : Ev.borderStrong, width: 2),
        ),
        child: here
            ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
            : null,
      );
}

/// The note of one member. [onSave] gets the trimmed text (empty clears the
/// note) and answers null when saved, or the error. Resolves to that error,
/// or null.
Future<Object?> showNoteSheet(
  BuildContext context, {
  required String name,
  required String initial,
  required bool readOnly,
  required Future<Object?> Function(String text) onSave,
}) =>
    showModalBottomSheet<Object?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Ev.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(Ev.r12))),
      builder: (_) => NoteSheet(
          name: name, initial: initial, readOnly: readOnly, onSave: onSave),
    );

class NoteSheet extends StatefulWidget {
  const NoteSheet({
    super.key,
    required this.name,
    required this.initial,
    required this.readOnly,
    required this.onSave,
  });

  final String name, initial;
  final bool readOnly;
  final Future<Object?> Function(String text) onSave;

  @override
  State<NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<NoteSheet> {
  late final _c = TextEditingController(text: widget.initial);
  bool _saving = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final failure = await widget.onSave(_c.text.trim());
    if (mounted) Navigator.of(context).pop(failure);
  }

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color c) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(Ev.r8),
          borderSide: BorderSide(color: c),
        );
    final btnShape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ev.r8));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Catatan: ${widget.name}',
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w700, color: Ev.text)),
            const SizedBox(height: 16),
            const Text('Alasan atau catatan',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: Ev.textMuted)),
            const SizedBox(height: 6),
            TextField(
              controller: _c,
              autofocus: !widget.readOnly,
              readOnly: widget.readOnly || _saving,
              minLines: 4,
              maxLines: 6,
              maxLength: attendanceRemarkMax,
              style: const TextStyle(fontSize: 15, color: Ev.text),
              decoration: InputDecoration(
                hintText: 'mis. sakit, ke luar kota',
                hintStyle: const TextStyle(color: Ev.textSubtle),
                helperText:
                    'Anggota yang tidak hadir dengan catatan dihitung izin.',
                helperMaxLines: 2,
                border: border(Ev.borderStrong),
                enabledBorder: border(Ev.borderStrong),
                focusedBorder: border(Ev.accent),
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    onPressed:
                        _saving ? null : () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                        foregroundColor: Ev.text,
                        side: const BorderSide(color: Ev.borderStrong),
                        shape: btnShape),
                    child: Text(widget.readOnly ? 'Tutup' : 'Batal'),
                  ),
                ),
              ),
              if (!widget.readOnly) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      style: FilledButton.styleFrom(
                          backgroundColor: Ev.accent,
                          foregroundColor: Ev.onAccent,
                          shape: btnShape),
                      child: Text(_saving ? 'Menyimpan...' : 'Simpan'),
                    ),
                  ),
                ),
              ],
            ]),
          ],
        ),
      ),
    );
  }
}

/// The roster's numbers, men and women, and the reasons for absence, with a
/// Salin button that copies [summaryText].
Future<void> showSummarySheet(BuildContext context, AttendanceRoster r) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Ev.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(Ev.r12))),
      builder: (_) => SummarySheet(roster: r),
    );

class SummarySheet extends StatelessWidget {
  const SummarySheet({super.key, required this.roster});

  final AttendanceRoster roster;

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: summaryText(roster)));
      messenger
          .showSnackBar(const SnackBar(content: Text('Ringkasan disalin.')));
    } catch (e) {
      debugPrint('Summary copy error: $e');
      messenger.showSnackBar(
          const SnackBar(content: Text('Ringkasan tidak bisa disalin.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = roster;
    final t = r.tally;
    final notes = absenceNotes(r.rows);
    Widget line(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Expanded(
                child: Text(k,
                    style: const TextStyle(fontSize: 15, color: Ev.textMuted))),
            Text(v,
                style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Ev.text,
                    fontFeatures: Ev.tabular)),
          ]),
        );
    final btnShape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ev.r8));
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 1,
      builder: (context, scroll) => Column(children: [
        Expanded(
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            children: [
              const Text('Ringkasan',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Ev.text)),
              const SizedBox(height: 2),
              Text('${r.event.title} · ${rosterWhen(r)}',
                  style: const TextStyle(fontSize: 14, color: Ev.textMuted)),
              const SizedBox(height: 12),
              line('Diharapkan', '${t?.expected ?? 0}'),
              line('Hadir', presentText(r)),
              line('Izin', '${t?.permission ?? 0}'),
              line('Alpa', absentText(r)),
              line('Offline', '${(t?.present ?? 0) - (t?.online ?? 0)}'),
              line('Online', '${t?.online ?? 0}'),
              const Divider(height: 20, color: Ev.border),
              for (final tab in RosterTab.values)
                if (tab != RosterTab.other ||
                    rosterTabCount(r.rows, tab).$2 > 0)
                  Builder(builder: (_) {
                    final (p, n) = rosterTabCount(r.rows, tab);
                    return line(rosterTabLabel(tab), '$p/$n');
                  }),
              const SizedBox(height: 16),
              const Text('Alasan tidak hadir',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Ev.text)),
              const SizedBox(height: 6),
              if (notes.isEmpty)
                const Text('Tidak ada catatan.',
                    style: TextStyle(fontSize: 15, color: Ev.textSubtle))
              else
                for (final (name, note) in notes)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text.rich(TextSpan(
                      style: const TextStyle(
                          fontSize: 15, height: 1.4, color: Ev.text),
                      children: [
                        TextSpan(
                            text: name,
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                        TextSpan(
                            text: ': $note',
                            style: const TextStyle(color: Ev.textMuted)),
                      ],
                    )),
                  ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                        foregroundColor: Ev.text,
                        side: const BorderSide(color: Ev.borderStrong),
                        shape: btnShape),
                    child: const Text('Tutup'),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: FilledButton(
                    onPressed: () => _copy(context),
                    style: FilledButton.styleFrom(
                        backgroundColor: Ev.accent,
                        foregroundColor: Ev.onAccent,
                        shape: btnShape),
                    child: const Text('Salin'),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// The tabs, pinned while the list scrolls.
class _TabsHeader extends SliverPersistentHeaderDelegate {
  _TabsHeader({required this.height, required this.child});
  final double height;
  final Widget child;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(
          BuildContext context, double shrinkOffset, bool overlapsContent) =>
      SizedBox.expand(child: child);

  @override
  bool shouldRebuild(_TabsHeader old) => true;
}

/// A dashed, muted box for empty and loading states.
class _Box extends StatelessWidget {
  const _Box({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _DashedBorder(),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
          decoration: BoxDecoration(
            color: Ev.surfaceMuted,
            borderRadius: BorderRadius.circular(Ev.r8),
          ),
          child: child,
        ),
      );
}

class _DashedBorder extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Ev.borderStrong
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
          Offset.zero & size, const Radius.circular(Ev.r8)));
    for (final metric in path.computeMetrics()) {
      for (double d = 0; d < metric.length; d += 8) {
        canvas.drawPath(metric.extractPath(d, d + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => false;
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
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
            onPressed: onRetry,
            style: TextButton.styleFrom(foregroundColor: Ev.dangerText),
            child: const Text('Coba lagi'),
          ),
        ]),
      );
}
