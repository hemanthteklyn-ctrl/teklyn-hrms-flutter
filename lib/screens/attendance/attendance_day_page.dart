import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../controllers/attendance_controller.dart';
import '../../controllers/journey_controller.dart';
import '../../models/attendance.dart';
import '../../models/attendance_history.dart';
import '../../models/journey.dart';
import '../../models/workspace.dart';
import '../../services/attendance_service.dart';
import '../../widgets/employee_auth_components.dart';
import '../../widgets/first_run_components.dart';
import '../journey/journey_map.dart';
import '../journey/journey_page.dart';
import 'attendance_components.dart';

Future<void> openAttendanceDay(
  BuildContext context,
  AttendanceService service,
  WorkspaceMembership member,
  DateTime date, {
  AttendanceDay? initial,
  DateTime? today,
  bool missedCheckout = false,
}) {
  AttendanceController? shared;
  try {
    shared = context.read<AttendanceController>();
  } on ProviderNotFoundException {
    shared = null;
  }
  final page = _AttendanceDayPage(
    service: service,
    member: member,
    date: date,
    initial: initial,
    today: today,
    missedCheckout: missedCheckout,
  );
  return Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(
      builder: (_) => shared == null
          ? page
          : ChangeNotifierProvider<AttendanceController>.value(
              value: shared,
              child: page,
            ),
    ),
  );
}

class _AttendanceDayPage extends StatefulWidget {
  const _AttendanceDayPage({
    required this.service,
    required this.member,
    required this.date,
    this.initial,
    this.today,
    required this.missedCheckout,
  });

  final AttendanceService service;
  final WorkspaceMembership member;
  final DateTime date;
  final AttendanceDay? initial;
  final DateTime? today;
  final bool missedCheckout;

  @override
  State<_AttendanceDayPage> createState() => _AttendanceDayPageState();
}

class _AttendanceDayPageState extends State<_AttendanceDayPage> {
  AttendanceDay? _day;
  DateTime? _today;
  bool _loading = false;
  String? _error;
  bool _submitted = false;
  bool _openedRecovery = false;
  bool _endingBreak = false;
  String? _endingBreakId;
  String? _endRequest;

  AttendanceController? _watchAttendance(BuildContext context) {
    try {
      return context.watch<AttendanceController>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  Future<void> _endBreak({
    required AttendanceBreak activeBreak,
    required AttendanceDay currentDay,
    AttendanceController? attendance,
  }) async {
    if (_endingBreak || attendance?.updating == true) return;
    if (_endingBreakId != activeBreak.id) {
      _endingBreakId = activeBreak.id;
      _endRequest = const Uuid().v4();
    }
    setState(() => _endingBreak = true);
    try {
      if (attendance != null && attendance.data?.session != null) {
        final updated = await attendance.mutate(
          attendance.data!.session!,
          _endRequest!,
          AttendanceAction.resume,
          breakId: activeBreak.id,
        );
        if (mounted) setState(() => _day = updated);
      } else {
        final sessionId = currentDay.punches.lastOrNull?.id;
        if (sessionId == null) return;
        final updated = await widget.service.mutate(
          widget.member,
          sessionId,
          _endRequest!,
          AttendanceAction.resume,
          breakId: activeBreak.id,
        );
        if (mounted) setState(() => _day = updated);
      }
      _endingBreakId = null;
      _endRequest = null;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Couldn’t end the break. Tap End break to try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _endingBreak = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _day = widget.initial;
    _today = widget.today;
    if (_day == null || _today == null) _refresh();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadJourney();
    });
    if (widget.missedCheckout) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openRecovery());
    }
  }

  Future<void> _loadJourney() async {
    final tracking = context.read<JourneyController?>();
    final today = tracking?.today ?? _today;
    if (tracking == null ||
        today == null ||
        widget.date.isAfter(today) ||
        widget.date.isBefore(
          DateTime(today.year, today.month, today.day - 89),
        )) {
      return;
    }
    await tracking.loadDay(widget.date);
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.service.month(
        widget.member,
        month: widget.date,
      );
      if (!mounted) return;
      setState(() {
        _today = data.today;
        _day = data.days.firstWhere((day) => day.date == widget.date);
      });
      if (widget.missedCheckout) _openRecovery();
    } catch (cause) {
      if (mounted) {
        setState(() => _error = AttendanceService.loadError(cause, 'workday'));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openRecovery() {
    final day = _day;
    if (mounted &&
        !_openedRecovery &&
        day != null &&
        day.correction?.pending != true) {
      _openedRecovery = true;
      _request(day, initialKind: CorrectionKind.missedOut);
    }
  }

  Future<void> _request(
    AttendanceDay day, {
    CorrectionKind? initialKind,
  }) async {
    final submitted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _RegularisationPage(
          service: widget.service,
          member: widget.member,
          day: day,
          initialKind: initialKind,
        ),
      ),
    );
    if (!mounted || submitted != true) return;
    setState(() => _submitted = true);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Regularisation request sent for review.')),
    );
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final attendance = _watchAttendance(context);
    final liveDay = attendance?.data?.activeDay;
    final day =
        (liveDay != null && liveDay.date == widget.date ? liveDay : null) ??
        _day;
    final activeBreak = day != null && day.open ? day.activeBreak : null;
    final correction = day?.correction;
    final canRequest =
        day != null &&
        _today != null &&
        !day.date.isAfter(_today!) &&
        correction?.pending != true &&
        (!_submitted || correction != null);
    return Scaffold(
      backgroundColor: attendanceBackground,
      appBar: AppBar(
        title: Column(
          children: [
            Text(DateFormat('EEE, d MMM yyyy').format(widget.date)),
            if (day?.shift case final shift?)
              Text(shift.name, style: const TextStyle(fontSize: 11)),
          ],
        ),
        centerTitle: true,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: RefreshIndicator(
            onRefresh: () async {
              await _refresh();
              if (mounted) await _loadJourney();
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (_loading) const LinearProgressIndicator(),
                if (_error case final message?) ...[
                  AuthNotice(message),
                  TextButton(onPressed: _refresh, child: const Text('Retry')),
                ],
                if (day != null) ...[
                  AttendanceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: AttendanceMetric(
                                Icons.login,
                                'Check-in',
                                day.localIn ?? '—',
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: AttendanceMetric(
                                Icons.logout,
                                'Check-out',
                                day.localOut ?? '—',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                day.holiday ??
                                    day.leave ??
                                    (day.missedCheckout
                                        ? 'Missed check-out'
                                        : activeBreak != null
                                        ? 'On break · ${activeBreak.kind.label}'
                                        : day.status.label),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color:
                                      day.status == AttendanceStatus.late ||
                                          day.missedCheckout ||
                                          activeBreak != null
                                      ? attendanceOrange
                                      : FirstRunColors.ink,
                                ),
                              ),
                            ),
                            if (activeBreak != null)
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: attendanceOrange,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed:
                                    _endingBreak || attendance?.updating == true
                                    ? null
                                    : () => _endBreak(
                                          activeBreak: activeBreak,
                                          currentDay: day,
                                          attendance: attendance,
                                        ),
                                child: const Text('End break'),
                              ),
                          ],
                        ),
                        const Divider(),
                        _detail('Worked', attendanceDuration(day.workSeconds)),
                        _detail('Breaks', attendanceDuration(day.breakSeconds)),
                        for (final punch in day.punches)
                          if (punch.site != null)
                            _detail('Worksite', punch.site!),
                      ],
                    ),
                  ),
                  if (correction != null || _submitted) ...[
                    const SizedBox(height: 10),
                    AttendanceCard(
                      color: correction?.status == 'rejected'
                          ? const Color(0xFFFFF2EE)
                          : FirstRunColors.successSurface,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            switch (correction?.status) {
                              'approved' => 'Regularisation approved',
                              'rejected' => 'Regularisation declined',
                              _ => 'Regularisation pending review',
                            },
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          if (correction?.decisionNote case final note?)
                            Text(note),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  _DayJourney(date: widget.date),
                  Text(
                    'Timeline',
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  AttendanceCard(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      children: [
                        if (day.timeline.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(6),
                            child: Text('No activity recorded for this day.'),
                          ),
                        for (final (index, event) in day.timeline.indexed)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 49,
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(
                                    event.localTime,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: FirstRunColors.secondary,
                                    ),
                                  ),
                                ),
                              ),
                              Column(
                                children: [
                                  const SizedBox(height: 8),
                                  const Icon(
                                    Icons.circle,
                                    color: FirstRunColors.blue,
                                    size: 11,
                                  ),
                                  if (index < day.timeline.length - 1)
                                    Container(
                                      width: 2,
                                      height: 25,
                                      color: FirstRunColors.border,
                                    ),
                                ],
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 7,
                                  ),
                                  child: Text(event.label),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: canRequest
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
                child: OutlinedButton.icon(
                  onPressed: () => _request(day),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Request regularisation'),
                ),
              ),
            )
          : null,
    );
  }

  Widget _detail(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: FirstRunColors.secondary),
          ),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

class _DayJourney extends StatelessWidget {
  const _DayJourney({required this.date});
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final tracking = context.watch<JourneyController?>();
    final data = tracking?.day(date);
    if (tracking == null) return const SizedBox.shrink();
    final route = tracking.route(date);
    if (data == null && route.points.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AttendanceCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (route.points.isNotEmpty)
              SizedBox(
                height: 128,
                child: JourneyMap(
                  route: route,
                  site: data?.context.worksite,
                  interactive: false,
                  recenter: false,
                ),
              ),
            ListTile(
              leading: const Icon(
                Icons.route_outlined,
                color: FirstRunColors.blue,
              ),
              title: Text(
                route.points.isEmpty
                    ? 'No journey recorded'
                    : journeyDistance(route.distance),
              ),
              subtitle: const Text('Journey distance'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openJourney(context, date),
            ),
          ],
        ),
      ),
    );
  }
}

class _RegularisationPage extends StatefulWidget {
  const _RegularisationPage({
    required this.day,
    required this.service,
    required this.member,
    this.initialKind,
  });
  final AttendanceDay day;
  final AttendanceService service;
  final WorkspaceMembership member;
  final CorrectionKind? initialKind;

  @override
  State<_RegularisationPage> createState() => _RegularisationPageState();
}

class _RegularisationPageState extends State<_RegularisationPage> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  final _requestId = const Uuid().v4();
  late CorrectionKind _kind = widget.initialKind ?? CorrectionKind.wrongTime;
  late final _punches = widget.day.punches
      .where((punch) => punch.id != null)
      .toList();
  int _punchIndex = 0;
  TimeOfDay? _in;
  TimeOfDay? _out;
  AttendanceProof? _proof;
  bool _nextDay = false;
  bool _busy = false;
  bool _picking = false;
  bool _attempted = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialKind == CorrectionKind.missedOut) {
      final open = _punches.indexWhere((punch) => punch.localOut == null);
      if (open >= 0) _punchIndex = open;
    }
    _usePunch(_punchIndex);
  }

  void _usePunch(int index) {
    final punch = _punches.isEmpty
        ? widget.day.punches.firstOrNull
        : _punches[index];
    _punchIndex = index;
    _in = _parse(punch?.localIn ?? widget.day.shift?.start);
    _out = _parse(punch?.localOut ?? widget.day.shift?.end);
    _nextDay = punch?.localOut != null
        ? punch!.overnight
        : _in != null &&
              _out != null &&
              _timeString(_out!).compareTo(_timeString(_in!)) < 0;
  }

  TimeOfDay? _parse(String? value) {
    if (value == null) return null;
    final parts = value.split(':');
    return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
  }

  String _timeString(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  Future<void> _pickTime(bool checkIn) async {
    final value = await showTimePicker(
      context: context,
      initialTime: (checkIn ? _in : _out) ?? TimeOfDay.now(),
    );
    if (!mounted || value == null) return;
    setState(() {
      if (checkIn) {
        _in = value;
      } else {
        _out = value;
      }
    });
  }

  Future<void> _attach() async {
    if (_picking || _attempted) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'PDF and images',
            extensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
            mimeTypes: [
              'application/pdf',
              'image/jpeg',
              'image/png',
              'image/webp',
            ],
            uniformTypeIdentifiers: [
              'com.adobe.pdf',
              'public.jpeg',
              'public.png',
              'org.webmproject.webp',
            ],
          ),
        ],
      );
      if (file == null || !mounted) return;
      final suffix = file.name.split('.').last.toLowerCase();
      final extension = suffix == 'jpeg' ? 'jpg' : suffix;
      if (!AttendanceProof.mimeTypes.containsKey(extension) ||
          await file.length() > AttendanceProof.maxBytes) {
        if (mounted) {
          setState(
            () =>
                _error = 'Choose a PDF, JPEG, PNG or WebP file of up to 5 MB.',
          );
        }
        return;
      }
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || bytes.length > AttendanceProof.maxBytes) {
        throw const FormatException();
      }
      if (mounted) {
        setState(() => _proof = AttendanceProof(file.name, extension, bytes));
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Couldn’t open that attachment.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _submit() async {
    if (_busy || _picking || !_form.currentState!.validate()) return;
    final checkIn = _in;
    final checkOut = _out;
    if (checkIn == null ||
        checkOut == null ||
        (!_nextDay &&
            _timeString(checkIn).compareTo(_timeString(checkOut)) >= 0) ||
        (_nextDay &&
            _timeString(checkOut).compareTo(_timeString(checkIn)) > 0)) {
      setState(
        () => _error = 'Enter a check-out after check-in within 24 hours.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _attempted = true;
      _error = null;
    });
    try {
      await widget.service.submitCorrection(
        widget.member,
        requestId: _requestId,
        date: widget.day.date,
        sessionId: _punches.isEmpty ? null : _punches[_punchIndex].id,
        kind: _kind,
        localIn: _timeString(checkIn),
        localOut: _timeString(checkOut),
        nextDay: _nextDay,
        reason: _reason.text.trim(),
        proof: _proof,
      );
      if (mounted) Navigator.pop(context, true);
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(
          () => _error = switch (error.message) {
            'invalid_correction_times' =>
              'Enter completed work times in the workspace time zone.',
            'correction_already_pending' => 'This day already has a request pending review. Return to the workday to view it.',
            _ => 'Couldn’t submit the request. Try again.',
          },
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Couldn’t submit the request. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FirstRunScaffold(
    footer: FirstRunButton(
      label: 'Submit request',
      loading: _busy,
      onPressed: _busy || _picking ? null : _submit,
      showArrow: false,
    ),
    child: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Back',
                onPressed: _busy ? null : () => Navigator.pop(context),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  'Regularise attendance',
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          AttendanceCard(
            color: attendanceBackground,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.event_outlined,
                color: attendanceOrange,
              ),
              title: Text(DateFormat('EEEE, d MMMM').format(widget.day.date)),
              subtitle: Text(
                '${widget.day.localIn ?? 'No check-in'} – ${widget.day.localOut ?? 'No check-out'}',
              ),
              trailing: Text(widget.day.status.label),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'What needs correcting?',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 5,
            children: [
              for (final kind in CorrectionKind.values)
                ChoiceChip(
                  label: Text(kind.label),
                  selected: _kind == kind,
                  onSelected: _busy
                      ? null
                      : (_) => setState(() => _kind = kind),
                ),
            ],
          ),
          if (_punches.length > 1) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _punchIndex,
              decoration: const InputDecoration(labelText: 'Recorded session'),
              onChanged: _busy
                  ? null
                  : (index) {
                      if (index != null) setState(() => _usePunch(index));
                    },
              items: [
                for (final (index, punch) in _punches.indexed)
                  DropdownMenuItem(
                    value: index,
                    child: Text(
                      '${punch.localIn} – ${punch.localOut ?? 'Open'}',
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _timeButton('Correct check-in', _in, true)),
              const SizedBox(width: 8),
              Expanded(child: _timeButton('Correct check-out', _out, false)),
            ],
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Check-out was the next day'),
            value: _nextDay,
            onChanged: _busy
                ? null
                : (value) => setState(() => _nextDay = value ?? false),
          ),
          TextFormField(
            controller: _reason,
            enabled: !_busy,
            minLines: 3,
            maxLines: 5,
            maxLength: 1000,
            decoration: const InputDecoration(
              labelText: 'Reason',
              hintText: 'Describe what happened',
              border: OutlineInputBorder(),
            ),
            validator: (text) => (text?.trim().length ?? 0) < 3
                ? 'Enter a reason for the correction.'
                : null,
          ),
          if (_proof case final proof?)
            AttendanceCard(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.attachment),
                title: Text(proof.name),
                trailing: _attempted
                    ? null
                    : IconButton(
                        tooltip: 'Remove proof',
                        icon: const Icon(Icons.close),
                        onPressed: _busy
                            ? null
                            : () => setState(() => _proof = null),
                      ),
              ),
            )
          else
            OutlinedButton.icon(
              onPressed: _busy || _picking || _attempted ? null : _attach,
              icon: const Icon(Icons.upload_file_outlined),
              label: const Padding(
                padding: EdgeInsets.symmetric(vertical: 15),
                child: Text('Attach proof (optional)'),
              ),
            ),
          if (_error case final error?) ...[
            const SizedBox(height: 10),
            AuthNotice(error),
          ],
        ],
      ),
    ),
  );

  Widget _timeButton(String label, TimeOfDay? value, bool checkIn) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
      ),
      OutlinedButton.icon(
        onPressed: _busy ? null : () => _pickTime(checkIn),
        icon: const Icon(Icons.schedule, size: 18),
        label: Text(value?.format(context) ?? 'Choose time'),
      ),
    ],
  );
}
