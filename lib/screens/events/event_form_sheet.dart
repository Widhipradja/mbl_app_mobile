import 'package:flutter/material.dart';

import '../../config/events_tokens.dart';
import 'event_data.dart';

const _statuses = {
  'Scheduled': 'Terjadwal',
  'Ongoing': 'Berlangsung',
  'Completed': 'Selesai',
  'Cancelled': 'Dibatalkan',
};
const _levels = ['', 'Kelompok', 'Desa', 'Daerah', 'Pusat'];
const _maxMaterials = 50;
const _maxMaterialText = 255;

/// event-reminder's limit on the categories of one event.
const _maxAttendeeCategories = 20;

/// Opens the add/edit form as a full-height sheet. Resolves `true` after a
/// saved change, `false` when the account turned out not to be allowed to
/// write, and `null` when closed without saving.
///
/// A new event starts on [initialDate] (the day picked in the calendar).
Future<bool?> showEventFormSheet(
  BuildContext context, {
  MobileEvent? event,
  DateTime? initialDate,
}) =>
    showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // Typed text is only dropped by Batal or the close button, never by a
      // stray swipe on a long form.
      enableDrag: false,
      isDismissible: false,
      backgroundColor: Ev.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(Ev.r12))),
      builder: (_) => EventFormSheet(event: event, initialDate: initialDate),
    );

class _MaterialRow {
  _MaterialRow({String title = '', String speaker = ''})
      : title = TextEditingController(text: title),
        speaker = TextEditingController(text: speaker);

  final key = UniqueKey();
  final TextEditingController title, speaker;

  bool get isEmpty => title.text.trim().isEmpty && speaker.text.trim().isEmpty;

  void dispose() {
    title.dispose();
    speaker.dispose();
  }
}

/// Create (no [event]) or edit one. Pops `true` after a saved change, and
/// `false` when the account turned out not to be allowed to write.
class EventFormSheet extends StatefulWidget {
  const EventFormSheet({super.key, this.event, this.initialDate, this.repo});

  final MobileEvent? event;
  final DateTime? initialDate;

  /// Where the event is read and saved (tests pass a fake).
  final EventRepository? repo;

  @override
  State<EventFormSheet> createState() => _EventFormSheetState();
}

class _EventFormSheetState extends State<EventFormSheet> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _location = TextEditingController();
  final _description = TextEditingController();

  bool _announcement = false;

  /// One of the lookup categories; null until chosen. An edited event keeps
  /// its own category even when the lookup no longer lists it.
  String? _category;
  String _level = '';
  String _status = 'Scheduled';
  bool _multiDay = false;
  late DateTime? _start = widget.initialDate ?? DateTime.now();
  DateTime? _end;
  TimeOfDay? _from, _to;
  final List<_MaterialRow> _materials = [];

  EventLookups? _lookups;
  bool _lookupsLoading = true;
  String? _categoryError;

  /// Editing: the event is read from the server first (`GET events/:id`).
  late bool _loading = widget.event != null;
  String? _loadError;

  bool _saving = false;
  String? _error;

  bool get _editing => widget.event != null;

  EventRepository get _repo => widget.repo ?? eventRepo;

  /// Attendance settings as read with the event (a new event starts with
  /// none) and as edited. Null [_attendanceBefore] means the server did not
  /// send them (an older gateway): the section is hidden and nothing is sent.
  AttendanceSettings? _attendanceBefore = const AttendanceSettings();
  AttendanceSettings _attendance = const AttendanceSettings();

  /// Member categories the server offers; null until loaded or after a
  /// failure ([_memberCategoriesError]). The section works without them: the
  /// categories already on the event stay selectable.
  List<String>? _memberCategories;
  bool _memberCategoriesLoading = false;
  String? _memberCategoriesError;

  @override
  void initState() {
    super.initState();
    _loadLookups();
    _loadMemberCategories();
    if (_editing) _loadEvent();
  }

  /// Fills the form from [e].
  void _apply(MobileEvent e) {
    _title.text = e.title;
    _location.text = e.location;
    _description.text = e.description;
    _announcement = e.isAnnouncement;
    _attendanceBefore = e.settings;
    _attendance = e.settings ?? const AttendanceSettings();
    _category = e.category.isEmpty ? null : e.category;
    _level = _levels.contains(e.level) ? e.level : '';
    _status = _statuses.containsKey(e.status) ? e.status : 'Scheduled';
    _multiDay = e.isMultiDay;
    _start = e.start ?? DateTime.now();
    _end = e.isMultiDay ? e.end : null;
    _from = _parseTime(e.startTime);
    _to = _parseTime(e.endTime);
    for (final m in _materials) {
      m.dispose();
    }
    _materials
      ..clear()
      ..addAll(e.materials
          .map((m) => _MaterialRow(title: m.title, speaker: m.speaker)));
  }

  Future<void> _loadEvent() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final e = await _repo.get(widget.event!.id);
      if (!mounted) return;
      setState(() => _apply(e));
    } catch (e) {
      debugPrint('Event form load error: $e');
      if (!mounted) return;
      if (eventFailure(e) == EventFailure.notFound) {
        // Deleted meanwhile: back to the list, which reloads.
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(eventError(e))));
        Navigator.of(context).pop(true);
        return;
      }
      setState(() => _loadError = eventError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMemberCategories() async {
    setState(() {
      _memberCategoriesLoading = true;
      _memberCategoriesError = null;
    });
    try {
      final list = await _repo.memberCategories();
      if (!mounted) return;
      setState(() => _memberCategories = list);
    } catch (e) {
      // Only the category choice is affected; the event can still be saved.
      debugPrint('Member categories error: $e');
      if (!mounted) return;
      setState(() => _memberCategoriesError = eventError(e));
    } finally {
      if (mounted) setState(() => _memberCategoriesLoading = false);
    }
  }

  Future<void> _loadLookups() async {
    setState(() => _lookupsLoading = true);
    try {
      final l = await _repo.lookups();
      if (!mounted) return;
      setState(() {
        _lookups = l;
        // A new event starts on the first category.
        if (_category == null && !_editing && l.categories.isNotEmpty) {
          _category = l.categories.first;
        }
      });
    } catch (e) {
      // The categories are needed; the form says so and offers a retry.
      debugPrint('Event lookups error: $e');
    } finally {
      if (mounted) setState(() => _lookupsLoading = false);
    }
  }

  /// The lookup categories, plus the event's own when the lookup lacks it.
  List<String> get _categoryOptions {
    final list = [...?_lookups?.categories];
    final own = _category;
    if (own != null && own.isNotEmpty && !list.contains(own)) {
      list.insert(0, own);
    }
    return list;
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _description.dispose();
    for (final m in _materials) {
      m.dispose();
    }
    super.dispose();
  }

  static TimeOfDay? _parseTime(String s) {
    final p = s.split(':');
    if (p.length < 2) return null;
    final h = int.tryParse(p[0]), m = int.tryParse(p[1]);
    return h == null || m == null ? null : TimeOfDay(hour: h, minute: m);
  }

  static String _fmt(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static const _monthsShort = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', //
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];

  static String _dateLabel(DateTime? d) => d == null
      ? 'Pilih tanggal'
      : '${d.day} ${_monthsShort[d.month - 1]} ${d.year}';

  Future<void> _pickDate({required bool end}) async {
    final initial = (end ? _end : _start) ?? _start ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      if (end) {
        _end = picked;
      } else {
        _start = picked;
        if (_end != null && _end!.isBefore(picked)) _end = picked;
      }
    });
  }

  Future<void> _pickTime({required bool to}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: (to ? _to : _from) ?? const TimeOfDay(hour: 8, minute: 0),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked != null) setState(() => to ? _to = picked : _from = picked);
  }

  /// The rows that will be saved: fully empty ones are dropped.
  List<_MaterialRow> get _filledMaterials => [
        for (final m in _materials)
          if (!m.isEmpty) m
      ];

  /// The first problem, in the order of the form; the server stays the
  /// judge of everything else.
  String? _validate() {
    if (_title.text.trim().isEmpty) return 'Judul wajib diisi.';
    if (_category == null || _category!.isEmpty) return 'Pilih kategori.';
    if (_start == null) return 'Tanggal wajib diisi.';
    if (_multiDay) {
      if (_end == null) return 'Tanggal selesai wajib diisi.';
      if (_end!.isBefore(_start!)) {
        return 'Tanggal selesai tidak boleh sebelum tanggal mulai.';
      }
    } else if (!_announcement) {
      if ((_from == null) != (_to == null)) {
        return 'Jam mulai dan jam selesai harus diisi bersamaan.';
      }
      if (_from != null &&
          _to!.hour * 60 + _to!.minute <= _from!.hour * 60 + _from!.minute) {
        return 'Jam selesai harus setelah jam mulai.';
      }
    }
    if (!_announcement) {
      for (var i = 0; i < _materials.length; i++) {
        final m = _materials[i];
        if (m.isEmpty) continue;
        // A row with only a pemateri is kept and must get its materi.
        if (m.title.text.trim().isEmpty) {
          return 'Materi nomor ${i + 1} belum diisi.';
        }
        if (m.title.text.trim().length > _maxMaterialText ||
            m.speaker.text.trim().length > _maxMaterialText) {
          return 'Materi dan pemateri maksimal $_maxMaterialText karakter.';
        }
      }
    }
    return null;
  }

  Map<String, dynamic> _body() {
    final multi = _multiDay;
    final timed = !multi && !_announcement && _from != null && _to != null;
    final materials = _filledMaterials;
    return {
      'title': _title.text.trim(),
      'description': _description.text.trim(),
      'location': _announcement ? '' : _location.text.trim(),
      'category': _category,
      'level': _level,
      'kind': _announcement ? 'announcement' : 'event',
      if (_editing) 'status': _status,
      'start_date': eventDay(_start!),
      // Editing: `null` clears an end date left from a multi-day event.
      if (multi)
        'end_date': eventDay(_end!)
      else if (_editing)
        'end_date': null,
      if (timed) 'start_time': _fmt(_from!),
      if (timed) 'end_time': _fmt(_to!),
      // Editing replaces the list; an empty one clears it.
      if (!_announcement && (_editing || materials.isNotEmpty))
        'materials': [
          for (final m in materials)
            EventMaterial(
                    title: m.title.text.trim(), speaker: m.speaker.text.trim())
                .toJson()
        ],
      // Only what the user changed: a key left out keeps its stored value.
      if (!_announcement && _attendanceBefore != null)
        ..._attendance.bodyChanges(_attendanceBefore!),
    };
  }

  Future<void> _save() async {
    if (_saving || _loading) return;
    final problem = _validate();
    if (problem != null) {
      _formKey.currentState?.validate();
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _categoryError = null;
    });
    try {
      final body = _body();
      if (_editing) {
        await _repo.update(widget.event!.id, body);
      } else {
        await _repo.create(body);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      debugPrint('Event save error: $e');
      if (!mounted) return;
      final failure = eventFailure(e);
      if (failure == EventFailure.notWriter ||
          failure == EventFailure.notProvisioned) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(eventError(e))));
        Navigator.of(context).pop(false);
        return;
      }
      if (failure == EventFailure.notFound) {
        // Deleted while the form was open: back to the list, which reloads.
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(eventError(e))));
        Navigator.of(context).pop(true);
        return;
      }
      // Stay on the form with everything typed so far.
      setState(() {
        _saving = false;
        _error = eventError(e);
        if (failure == EventFailure.badCategory) {
          // Also shown at the field; the list may have changed, so reload.
          _categoryError = eventError(e);
          _loadLookups();
        }
      });
    }
  }

  // ── Building blocks ─────────────────────────────────────────────────────

  static const _fieldText =
      TextStyle(fontSize: 15, height: 1.3, color: Ev.text);

  static OutlineInputBorder _border(Color c, [double w = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(Ev.r8),
        borderSide: BorderSide(color: c, width: w),
      );

  /// A 44pt field with its label above it, not inside.
  InputDecoration _dec({String? hint, String? error}) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(fontSize: 15, color: Ev.textSubtle),
        errorText: error,
        isDense: true,
        filled: true,
        fillColor: Ev.surface,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: _border(Ev.borderStrong),
        enabledBorder: _border(Ev.borderStrong),
        focusedBorder: _border(Ev.accent, 1.5),
        errorBorder: _border(Ev.danger),
        focusedErrorBorder: _border(Ev.danger, 1.5),
        disabledBorder: _border(Ev.border),
      );

  Widget _labeled(String label, Widget field, {bool required = false}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(text: label, children: [
              if (required)
                const TextSpan(
                    text: ' *', style: TextStyle(color: Ev.dangerText)),
            ]),
            style: const TextStyle(
                fontSize: 14, fontWeight: FontWeight.w500, color: Ev.textMuted),
          ),
          const SizedBox(height: 6),
          field,
        ],
      );

  /// Two fields side by side when there is room, else one under the other.
  Widget _pair(Widget a, Widget b) => LayoutBuilder(builder: (context, c) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        if (c.maxWidth < 300 * scale) {
          return Column(children: [a, const SizedBox(height: 16), b]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: a),
          const SizedBox(width: 12),
          Expanded(child: b),
        ]);
      });

  Widget _picker(String value, VoidCallback onTap,
          {IconData icon = Icons.calendar_today_outlined}) =>
      InkWell(
        onTap: _saving ? null : onTap,
        borderRadius: BorderRadius.circular(Ev.r8),
        child: InputDecorator(
          decoration: _dec()
              .copyWith(suffixIcon: Icon(icon, size: 18, color: Ev.textSubtle)),
          child: Text(value, style: _fieldText),
        ),
      );

  Widget _dropdown<T>(
          {required T value,
          required List<(T, String)> items,
          required ValueChanged<T?>? onChanged,
          String? error}) =>
      DropdownButtonFormField<T>(
        value: value,
        isExpanded: true,
        style: _fieldText,
        dropdownColor: Ev.surface,
        borderRadius: BorderRadius.circular(Ev.r8),
        icon: const Icon(Icons.expand_more_rounded, color: Ev.textSubtle),
        decoration: _dec(error: error),
        items: [
          for (final i in items)
            DropdownMenuItem<T>(
                value: i.$1,
                child: Text(i.$2, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: _saving ? null : onChanged,
      );

  // ── Build ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final kindWord = _announcement ? 'pengumuman' : 'kegiatan';
    final title = _editing ? 'Ubah $kindWord' : 'Tambah $kindWord';
    return Theme(
      // The sheet follows the calendar's light tokens whatever the system
      // brightness.
      data: Theme.of(context).copyWith(
        brightness: Brightness.light,
        colorScheme: Theme.of(context).colorScheme.copyWith(
            brightness: Brightness.light,
            primary: Ev.accent,
            onPrimary: Ev.onAccent,
            surface: Ev.surface,
            onSurface: Ev.text),
      ),
      child: Padding(
        // The footer rides above the keyboard.
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            _header(title),
            const Divider(height: 1, color: Ev.border),
            Expanded(child: _body2()),
            if (_error != null) _errorBox(_error!),
            _footer(),
          ],
        ),
      ),
    );
  }

  Widget _header(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Row(children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Ev.text)),
            ),
          ),
          IconButton(
            tooltip: 'Tutup',
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, color: Ev.textMuted),
          ),
        ]),
      );

  Widget _body2() {
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_loadError!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, color: Ev.textMuted)),
            const SizedBox(height: 12),
            OutlinedButton(
                onPressed: _loadEvent, child: const Text('Coba lagi')),
          ]),
        ),
      );
    }
    if (_loading) return const Center(child: CircularProgressIndicator());

    const gap = SizedBox(height: 16);
    return Form(
      key: _formKey,
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          // The type is fixed once saved: event-reminder refuses a change.
          if (!_editing) ...[
            _kindSwitch(),
            if (_announcement) ...[
              const SizedBox(height: 8),
              const Text(
                  'Pemberitahuan yang tampil pada tanggalnya, misalnya '
                  'tenggat. Tanpa jam, materi, atau absensi.',
                  style: TextStyle(
                      fontSize: 13, height: 1.4, color: Ev.textSubtle)),
            ],
            gap,
          ],
          _labeled(
            'Judul',
            TextFormField(
              controller: _title,
              enabled: !_saving,
              style: _fieldText,
              decoration: _dec(),
              textCapitalization: TextCapitalization.sentences,
              maxLength: 255,
              buildCounter: (_,
                      {required currentLength,
                      required isFocused,
                      maxLength}) =>
                  null,
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Judul wajib diisi.' : null,
            ),
            required: true,
          ),
          gap,
          _pair(
            _labeled('Kategori', _categoryField(), required: true),
            _labeled(
              'Level',
              _dropdown<String>(
                value: _level,
                items: [
                  for (final l in _levels) (l, l.isEmpty ? 'Tanpa level' : l)
                ],
                onChanged: (v) => setState(() => _level = v ?? ''),
              ),
            ),
          ),
          gap,
          _labeled(
            'Keterangan',
            TextFormField(
              controller: _description,
              enabled: !_saving,
              style: _fieldText,
              decoration: _dec(),
              textCapitalization: TextCapitalization.sentences,
              minLines: 3,
              maxLines: 6,
            ),
          ),
          if (!_announcement) ...[
            gap,
            _labeled(
              'Lokasi',
              TextFormField(
                controller: _location,
                enabled: !_saving,
                style: _fieldText,
                decoration: _dec(),
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
              ),
            ),
            ..._locationSuggestions(),
          ],
          if (_editing) ...[
            gap,
            _labeled(
              'Status',
              _dropdown<String>(
                value: _status,
                items: [for (final s in _statuses.entries) (s.key, s.value)],
                onChanged: (v) => setState(() => _status = v ?? 'Scheduled'),
              ),
            ),
          ],
          gap,
          _labeled(
            _multiDay ? 'Tanggal mulai' : 'Tanggal',
            _picker(_dateLabel(_start), () => _pickDate(end: false)),
            required: true,
          ),
          const SizedBox(height: 4),
          CheckboxListTile(
            value: _multiDay,
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            activeColor: Ev.accent,
            title: const Text('Beberapa hari',
                style: TextStyle(fontSize: 15, color: Ev.text)),
            onChanged: _saving
                ? null
                : (v) => setState(() {
                      _multiDay = v ?? false;
                      if (_multiDay) {
                        _from = _to = null;
                        _end ??= _start;
                      }
                    }),
          ),
          if (_multiDay) ...[
            const SizedBox(height: 4),
            _labeled(
              'Tanggal selesai',
              _picker(_dateLabel(_end), () => _pickDate(end: true)),
              required: true,
            ),
          ] else if (!_announcement) ...[
            const SizedBox(height: 4),
            _pair(
              _labeled(
                  'Jam mulai',
                  _picker(_from == null ? 'Seluruh hari' : _fmt(_from!),
                      () => _pickTime(to: false),
                      icon: Icons.schedule_rounded)),
              _labeled(
                  'Jam selesai',
                  _picker(_to == null ? 'Seluruh hari' : _fmt(_to!),
                      () => _pickTime(to: true),
                      icon: Icons.schedule_rounded)),
            ),
            if (_from != null || _to != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed:
                      _saving ? null : () => setState(() => _from = _to = null),
                  child: const Text('Kosongkan jam (seluruh hari)'),
                ),
              ),
          ],
          if (!_announcement) ..._materialSection(),
          if (!_announcement) ..._attendanceSection(),
        ],
      ),
    );
  }

  /// Two or more choices side by side, one selected.
  Widget _segmented<T>(
      T selected, List<(T, String)> options, ValueChanged<T>? onSelect) {
    Widget part((T, String) o) {
      final on = selected == o.$1;
      return Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? Ev.accentSoft : Ev.surface,
          child: InkWell(
            onTap: _saving || onSelect == null ? null : () => onSelect(o.$1),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Center(
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                  child: Text(o.$2,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                          color: on ? Ev.accentText : Ev.textMuted)),
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Side by side while every label fits on one line; else one per row.
    return LayoutBuilder(builder: (context, box) {
      final scaler = MediaQuery.textScalerOf(context);
      var widest = 0.0;
      for (final o in options) {
        final tp = TextPainter(
          text: TextSpan(
              text: o.$2,
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        if (tp.width > widest) widest = tp.width;
        tp.dispose();
      }
      final across = (widest + 16) * options.length <= box.maxWidth;
      return Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Ev.r8),
          border: Border.all(color: Ev.borderStrong),
        ),
        clipBehavior: Clip.antiAlias,
        child: across
            ? IntrinsicHeight(
                child: Row(children: [
                  for (var i = 0; i < options.length; i++) ...[
                    if (i > 0)
                      const VerticalDivider(
                          width: 1, thickness: 1, color: Ev.borderStrong),
                    Expanded(child: part(options[i])),
                  ],
                ]),
              )
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < options.length; i++) ...[
                  if (i > 0)
                    const Divider(
                        height: 1, thickness: 1, color: Ev.borderStrong),
                  part(options[i]),
                ],
              ]),
      );
    });
  }

  static const _sexOptions = [
    ('', 'Semua'),
    ('M', 'Laki-laki'),
    ('F', 'Perempuan')
  ];

  /// The categories to choose from: the server's list, plus any already on
  /// the event that it lacks, so editing never drops one set elsewhere.
  List<String> get _categoryChoices {
    final list = [...?_memberCategories];
    for (final c in _attendance.attendeeCategories) {
      if (!list.contains(c)) list.add(c);
    }
    return list;
  }

  void _toggleMemberCategory(String c, bool on) {
    final options = _categoryChoices;
    final picked = {..._attendance.attendeeCategories};
    on ? picked.add(c) : picked.remove(c);
    setState(() => _attendance = _attendance.copyWith(
            // Server order, so the same choice always sends the same list.
            attendeeCategories: [
              for (final o in options)
                if (picked.contains(o)) o
            ]));
  }

  Widget _categoryChips() {
    const note = TextStyle(fontSize: 13, height: 1.4, color: Ev.textSubtle);
    final choices = _categoryChoices;
    final picked = _attendance.attendeeCategories;
    final full = picked.length >= _maxAttendeeCategories;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (_memberCategoriesLoading && choices.isEmpty)
        const Text('Memuat kategori...', style: note),
      if (choices.isNotEmpty)
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in choices)
            FilterChip(
              label: Text(c),
              selected: picked.contains(c),
              showCheckmark: true,
              checkmarkColor: Ev.accentText,
              selectedColor: Ev.accentSoft,
              backgroundColor: Ev.surface,
              side: BorderSide(
                  color: picked.contains(c) ? Ev.accent : Ev.borderStrong),
              labelStyle: TextStyle(
                  fontSize: 14,
                  fontWeight:
                      picked.contains(c) ? FontWeight.w700 : FontWeight.w500,
                  color: picked.contains(c) ? Ev.accentText : Ev.textMuted),
              // At the limit only unselecting is possible.
              onSelected: _saving || (full && !picked.contains(c))
                  ? null
                  : (v) => _toggleMemberCategory(c, v),
            ),
        ]),
      if (full)
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child:
              Text('Maksimal $_maxAttendeeCategories kategori.', style: note),
        ),
      if (_memberCategoriesError != null)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Ev.dangerSoft,
            borderRadius: BorderRadius.circular(Ev.r8),
            border: Border.all(color: Ev.dangerBorder),
          ),
          child: Row(children: [
            const Expanded(
              child: Text(
                  'Daftar kategori belum bisa dimuat. Kegiatan tetap bisa '
                  'disimpan; kategori yang sudah dipilih tidak berubah.',
                  style: TextStyle(
                      fontSize: 14, height: 1.4, color: Ev.dangerText)),
            ),
            TextButton(
              onPressed: _saving ? null : _loadMemberCategories,
              style: TextButton.styleFrom(foregroundColor: Ev.dangerText),
              child: const Text('Coba lagi'),
            ),
          ]),
        ),
    ]);
  }

  /// Kehadiran: whether attendance is taken and who is expected, by sex and
  /// member category. The PIC is set on the web for now: shown here, never
  /// sent. Hidden when the server did not send the settings, because they
  /// are then unknown.
  List<Widget> _attendanceSection() {
    final before = _attendanceBefore;
    if (before == null) return const [];
    const note = TextStyle(fontSize: 13, height: 1.4, color: Ev.textSubtle);
    final a = _attendance;
    final sexOptions = [
      ..._sexOptions,
      // A value set elsewhere that the app does not know is kept and shown.
      if (!_sexOptions.any((o) => o.$1 == a.sexFilter))
        (a.sexFilter, a.sexFilter),
    ];
    return [
      const SizedBox(height: 24),
      const Divider(height: 1, color: Ev.border),
      const SizedBox(height: 16),
      const Text('Kehadiran',
          style: TextStyle(
              fontSize: 16, fontWeight: FontWeight.w600, color: Ev.text)),
      const SizedBox(height: 4),
      SwitchListTile(
        value: a.trackAttendance,
        contentPadding: EdgeInsets.zero,
        activeColor: Ev.accent,
        title: const Text('Catat kehadiran',
            style: TextStyle(fontSize: 15, color: Ev.text)),
        subtitle: const Text(
            'Daftar hadir dibuat dari anggota yang sesuai pengaturan di bawah.',
            style: note),
        onChanged: _saving
            ? null
            : (v) =>
                setState(() => _attendance = a.copyWith(trackAttendance: v)),
      ),
      if (a.trackAttendance) ...[
        const SizedBox(height: 8),
        _labeled(
          'Peserta',
          _segmented<String>(a.sexFilter, sexOptions,
              (v) => setState(() => _attendance = a.copyWith(sexFilter: v))),
        ),
        const SizedBox(height: 16),
        _labeled('Kategori anggota', _categoryChips()),
        const SizedBox(height: 4),
        const Text('Tanpa pilihan berarti semua kategori.', style: note),
        if (a.picMemberId != null) ...[
          const SizedBox(height: 12),
          const Text('PIC sudah ditentukan.',
              style: TextStyle(fontSize: 14, color: Ev.textMuted)),
        ],
        const SizedBox(height: 4),
        const Text('PIC saat ini diatur lewat web.', style: note),
      ],
      // The roster is built when "Sinkronkan anggota" runs, not on save.
      if (_editing &&
          a.trackAttendance &&
          a.bodyChanges(before).isNotEmpty) ...[
        const SizedBox(height: 8),
        const Text(
            'Setelah disimpan, buka Daftar hadir lalu pakai "Sinkronkan '
            'anggota" agar daftarnya mengikuti pengaturan ini.',
            style: note),
      ],
    ];
  }

  /// [Kegiatan | Pengumuman], only when adding.
  Widget _kindSwitch() {
    Widget part(bool value, String label) {
      final on = _announcement == value;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: Material(
            color: on ? Ev.accentSoft : Ev.surface,
            child: InkWell(
              onTap: _saving
                  ? null
                  : () => setState(() {
                        _announcement = value;
                        if (_announcement) _from = _to = null;
                      }),
              child: SizedBox(
                height: 40,
                child: Center(
                  child: Text(label,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                          color: on ? Ev.accentText : Ev.textMuted)),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Ev.r8),
        border: Border.all(color: Ev.borderStrong),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(children: [
        part(false, 'Kegiatan'),
        const SizedBox(
            height: 40,
            child: VerticalDivider(
                width: 1, thickness: 1, color: Ev.borderStrong)),
        part(true, 'Pengumuman'),
      ]),
    );
  }

  /// The category is one of the lookup list; an edited event's own category
  /// is kept in the list even when the lookup lacks it.
  Widget _categoryField() {
    if (_lookupsLoading && _categoryOptions.isEmpty) {
      return InputDecorator(
        decoration: _dec(),
        child: const Text('Memuat…',
            style: TextStyle(fontSize: 15, color: Ev.textSubtle)),
      );
    }
    final options = _categoryOptions;
    if (options.isEmpty) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_categoryError ?? 'Daftar kategori belum bisa dimuat.',
            style: const TextStyle(fontSize: 13, color: Ev.dangerText)),
        TextButton(onPressed: _loadLookups, child: const Text('Coba lagi')),
      ]);
    }
    final inLookup = _lookups?.categories ?? const <String>[];
    return _dropdown<String?>(
      value: options.contains(_category) ? _category : null,
      error: _categoryError,
      items: [
        for (final c in options) (c, inLookup.contains(c) ? c : '$c (saat ini)')
      ],
      onChanged: (v) => setState(() {
        _category = v;
        _categoryError = null;
      }),
    );
  }

  /// Known places as one-tap suggestions; the field stays free text.
  List<Widget> _locationSuggestions() {
    final list = _lookups?.locations ?? const <String>[];
    if (list.isEmpty) return const [];
    return [
      const SizedBox(height: 8),
      SizedBox(
        height: 36,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: list.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) => ChoiceChip(
            avatar: const Icon(Icons.place_outlined, size: 16),
            label: Text(list[i]),
            selected: _location.text.trim() == list[i],
            showCheckmark: false,
            onSelected: _saving
                ? null
                : (_) => setState(() => _location.text = list[i]),
          ),
        ),
      ),
    ];
  }

  void _moveMaterial(int from, int to) =>
      setState(() => _materials.insert(to, _materials.removeAt(from)));

  List<Widget> _materialSection() => [
        const SizedBox(height: 24),
        const Divider(height: 1, color: Ev.border),
        const SizedBox(height: 16),
        const Text('Materi',
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w600, color: Ev.text)),
        const SizedBox(height: 4),
        Text(
            _materials.isEmpty
                ? (_editing
                    ? 'Tanpa materi. Menyimpan akan mengosongkan daftar.'
                    : 'Belum ada materi.')
                : 'Baris yang kosong tidak ikut disimpan.',
            style: const TextStyle(fontSize: 13, color: Ev.textSubtle)),
        for (var i = 0; i < _materials.length; i++) _materialRow(i),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _saving || _materials.length >= _maxMaterials
                ? null
                : () => setState(() => _materials.add(_MaterialRow())),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(_materials.length >= _maxMaterials
                ? 'Maksimal $_maxMaterials materi'
                : 'Tambah materi'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Ev.accentText,
              side: const BorderSide(color: Ev.borderStrong),
              minimumSize: const Size(0, 40),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Ev.r8)),
            ),
          ),
        ),
      ];

  Widget _materialRow(int i) {
    final m = _materials[i];
    Widget act(IconData icon, String tip, VoidCallback? onPressed) =>
        IconButton(
          tooltip: tip,
          onPressed: _saving ? null : onPressed,
          icon: Icon(icon, size: 20),
          color: Ev.textMuted,
          style: IconButton.styleFrom(
              minimumSize: const Size(40, 40), padding: EdgeInsets.zero),
        );
    return Padding(
      key: m.key,
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 12),
        decoration: BoxDecoration(
          color: Ev.surfaceMuted,
          borderRadius: BorderRadius.circular(Ev.r8),
          border: Border.all(color: Ev.border),
        ),
        child: Column(children: [
          Row(children: [
            Text('${i + 1}.',
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Ev.textMuted,
                    fontFeatures: Ev.tabular)),
            const Spacer(),
            act(Icons.arrow_upward_rounded, 'Naikkan materi ${i + 1}',
                i == 0 ? null : () => _moveMaterial(i, i - 1)),
            act(
                Icons.arrow_downward_rounded,
                'Turunkan materi ${i + 1}',
                i == _materials.length - 1
                    ? null
                    : () => _moveMaterial(i, i + 1)),
            act(Icons.close_rounded, 'Hapus materi ${i + 1}',
                () => setState(() => _materials.removeAt(i).dispose())),
          ]),
          _labeled(
            'Materi',
            TextField(
              controller: m.title,
              enabled: !_saving,
              style: _fieldText,
              maxLength: _maxMaterialText,
              buildCounter: (_,
                      {required currentLength,
                      required isFocused,
                      maxLength}) =>
                  null,
              decoration: _dec(),
            ),
          ),
          const SizedBox(height: 12),
          _labeled(
            'Pemateri',
            TextField(
              controller: m.speaker,
              enabled: !_saving,
              style: _fieldText,
              maxLength: _maxMaterialText,
              buildCounter: (_,
                      {required currentLength,
                      required isFocused,
                      maxLength}) =>
                  null,
              decoration: _dec(),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _errorBox(String message) => Semantics(
        liveRegion: true,
        container: true,
        child: Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Ev.dangerSoft,
            borderRadius: BorderRadius.circular(Ev.r8),
            border: Border.all(color: Ev.dangerBorder),
          ),
          child: Text(message,
              style: const TextStyle(
                  fontSize: 14, height: 1.4, color: Ev.dangerText)),
        ),
      );

  Widget _footer() => Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: const BoxDecoration(
          color: Ev.surface,
          border: Border(top: BorderSide(color: Ev.border)),
        ),
        child: SafeArea(
          top: false,
          child: Row(children: [
            Expanded(
              child: SizedBox(
                height: 44,
                child: OutlinedButton(
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Ev.text,
                    side: const BorderSide(color: Ev.borderStrong),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Ev.r8)),
                    textStyle: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  child: const Text('Batal'),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 44,
                child: FilledButton(
                  onPressed:
                      _saving || _loading || _loadError != null ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: Ev.accent,
                    foregroundColor: Ev.onAccent,
                    disabledBackgroundColor: Ev.accent.withOpacity(0.5),
                    disabledForegroundColor: Ev.onAccent,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Ev.r8)),
                    textStyle: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  child: Text(_saving ? 'Menyimpan...' : 'Simpan'),
                ),
              ),
            ),
          ]),
        ),
      );
}
