import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_router.dart';
import '../../controllers/journey_controller.dart';
import '../../models/attendance_history.dart';
import '../../models/field_work.dart';
import '../../models/workspace.dart';
import '../../services/attendance_device.dart';
import '../../services/field_service.dart';
import '../../widgets/first_run_components.dart';
import '../attendance/attendance_components.dart';
import '../attendance/office_map.dart' show formatDistanceMetres;
import 'field_components.dart';
import 'visit_camera_page.dart';

class VisitPage extends StatefulWidget {
  const VisitPage({super.key, required this.member, required this.visitId});
  final WorkspaceMembership member;
  final String visitId;

  @override
  State<VisitPage> createState() => _VisitPageState();
}

class _VisitPageState extends State<VisitPage> {
  final _notes = TextEditingController();
  final _scroll = ScrollController();
  FieldVisit? _visit;
  CapturedVisitPhoto? _pendingPhoto;
  VisitPurpose _purpose = VisitPurpose.orderFollowUp;
  VisitOutcome? _outcome;
  String? _error;
  String? _photoError;
  bool _required = false;
  bool _loading = true;
  bool _ending = false;
  bool _uploading = false;
  bool _cameraOpen = false;
  bool _justCompleted = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_visit?.active == true) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _notes.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final visit = await context.read<FieldService>().visit(
        widget.member,
        widget.visitId,
      );
      if (!mounted) return;
      if (visit == null) throw StateError('Visit unavailable');
      setState(() {
        if (_visit == null) {
          _purpose = visit.purpose;
          _notes.text = visit.notes ?? '';
        }
        _visit = visit;
        if (visit.photos.any((photo) => photo.id == _pendingPhoto?.id)) {
          _pendingPhoto = null;
          _photoError = null;
        }
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = FieldService.message(error, 'visit detail'));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _capture(FieldVisit visit) async {
    if (_cameraOpen ||
        _uploading ||
        _pendingPhoto != null ||
        _ending ||
        visit.photos.length >= 10) {
      return;
    }
    _cameraOpen = true;
    final device = context.read<AttendanceDevice>();
    try {
      final photo = await Navigator.of(context, rootNavigator: true)
          .push<CapturedVisitPhoto>(
            MaterialPageRoute(
              builder: (_) => VisitCameraPage(
                device: device,
                number: visit.photos.length + 1,
              ),
            ),
          );
      if (mounted && photo != null) {
        setState(() => _pendingPhoto = photo);
        await _upload();
      }
    } finally {
      _cameraOpen = false;
    }
  }

  Future<void> _upload() async {
    final photo = _pendingPhoto;
    if (_uploading || photo == null) return;
    setState(() {
      _uploading = true;
      _photoError = null;
    });
    try {
      final visit = await context.read<FieldService>().uploadPhoto(
        widget.member,
        widget.visitId,
        photo,
      );
      if (mounted) {
        setState(() {
          _visit = visit;
          _pendingPhoto = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _photoError = FieldService.message(error, 'visit photo');
          if (error is PostgrestException &&
              error.message == 'visit_photo_location_uncertain') {
            _pendingPhoto = null;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _finish() async {
    if (_ending || _uploading || _pendingPhoto != null) return;
    final outcome = _outcome;
    if (outcome == null) {
      setState(() => _required = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) {
          unawaited(
            _scroll.animateTo(
              _scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
            ),
          );
        }
      });
      return;
    }
    setState(() {
      _ending = true;
      _error = null;
    });
    try {
      final visit = await context.read<FieldService>().finishVisit(
        widget.member,
        widget.visitId,
        _purpose,
        outcome,
        _notes.text,
      );
      if (mounted) {
        context.read<JourneyController?>()?.refreshVisits(visit.workDate);
        setState(() {
          _visit = visit;
          _justCompleted = true;
        });
        if (_scroll.hasClients) _scroll.jumpTo(0);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = FieldService.message(error, 'visit completion'),
        );
      }
    } finally {
      if (mounted) setState(() => _ending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visit = _visit;
    final active = visit?.active == true;
    return PopScope(
      canPop: !_uploading && !_ending,
      child: Scaffold(
        backgroundColor: attendanceBackground,
        appBar: AppBar(
          title: Text(
            active
                ? 'Visit in progress'
                : _justCompleted
                ? 'Visit summary'
                : 'Visit detail',
          ),
          centerTitle: true,
          actions: [
            if (active && visit != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: Center(
                  child: Text(
                    _duration(visit.seconds),
                    style: const TextStyle(
                      color: attendanceSuccess,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  controller: _scroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_loading) const LinearProgressIndicator(),
                    if (_error case final error?)
                      FieldError(error, retry: visit == null ? _load : null),
                    if (visit != null) ...[
                      if (_justCompleted) ...[
                        const CircleAvatar(
                          radius: 33,
                          backgroundColor: FirstRunColors.successSurface,
                          child: CircleAvatar(
                            radius: 23,
                            backgroundColor: attendanceSuccess,
                            child: Icon(Icons.check, color: Colors.white),
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Visit completed',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 23,
                          ),
                        ),
                        Text(
                          '${visit.customerName} · ${attendanceDuration(visit.seconds)}',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 15),
                      ],
                      AttendanceCard(
                        padding: EdgeInsets.zero,
                        child: FieldCustomerTile(
                          name: visit.customerName,
                          subtitle: visit.address,
                          trailing: IconButton(
                            tooltip: 'Call customer',
                            icon: const Icon(Icons.call_outlined),
                            onPressed: () => launchFieldAction(
                              context,
                              Uri(scheme: 'tel', path: visit.phone),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      AttendanceCard(
                        color: visit.reason == null
                            ? FirstRunColors.successSurface
                            : const Color(0xFFFFF1DF),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              visit.reason == null
                                  ? 'Location verified'
                                  : 'Started away from customer',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${formatDistanceMetres(visit.distance)} from customer · GPS ±${visit.accuracy.round()} m',
                            ),
                            if (visit.reason case final reason?) Text(reason),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (active) ...[
                        DropdownButtonFormField<VisitPurpose>(
                          initialValue: _purpose,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Purpose of visit',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (final purpose in VisitPurpose.values)
                              DropdownMenuItem(
                                value: purpose,
                                child: Text(purpose.label),
                              ),
                          ],
                          onChanged: _ending
                              ? null
                              : (value) {
                                  if (value != null) {
                                    setState(() => _purpose = value);
                                  }
                                },
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _notes,
                          minLines: 3,
                          maxLines: 6,
                          maxLength: 2000,
                          enabled: !_ending,
                          decoration: const InputDecoration(
                            labelText: 'Notes',
                            border: OutlineInputBorder(),
                            alignLabelWithHint: true,
                          ),
                        ),
                      ] else ...[
                        AttendanceCard(
                          child: Column(
                            children: [
                              _fact(
                                'Check-in',
                                fieldTime(visit.startedAt, visit),
                              ),
                              _fact(
                                'Check-out',
                                fieldTime(visit.endedAt!, visit),
                              ),
                              _fact(
                                'Duration',
                                attendanceDuration(visit.seconds),
                              ),
                              _fact('Purpose', visit.purpose.label),
                              _fact('Outcome', visit.outcome!.label),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (!_justCompleted)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox(
                              height: 120,
                              child: FieldMap(
                                interactive: false,
                                pins: [
                                  FieldMapPin(visit.customerLocation),
                                  FieldMapPin(
                                    visit.location,
                                    color: attendanceSuccess,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (visit.notes case final notes?) ...[
                          const SizedBox(height: 10),
                          AttendanceCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Notes',
                                  style: TextStyle(fontWeight: FontWeight.w800),
                                ),
                                Text(notes),
                              ],
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: 12),
                      if (active || visit.photos.isNotEmpty) ...[
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Photos',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                            if (active) Text('${visit.photos.length}/10'),
                          ],
                        ),
                        const SizedBox(height: 7),
                        Wrap(
                          spacing: 7,
                          runSpacing: 7,
                          children: [
                            for (final photo in visit.photos)
                              _PrivatePhoto(
                                key: ValueKey(photo.id),
                                member: widget.member,
                                photo: photo,
                                visit: visit,
                              ),
                            if (_pendingPhoto case final photo?)
                              SizedBox.square(
                                dimension: 68,
                                child: Image.memory(
                                  photo.bytes,
                                  fit: BoxFit.cover,
                                ),
                              ),
                            if (active &&
                                visit.photos.length < 10 &&
                                _pendingPhoto == null)
                              SizedBox.square(
                                dimension: 68,
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    padding: EdgeInsets.zero,
                                  ),
                                  onPressed: _ending
                                      ? null
                                      : () => _capture(visit),
                                  child: const Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.add_a_photo_outlined,
                                        size: 20,
                                      ),
                                      Text(
                                        'Add',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (_uploading)
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: LinearProgressIndicator(),
                          ),
                        if (_photoError case final error?)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: FieldError(
                              error,
                              retry: _pendingPhoto != null ? _upload : null,
                            ),
                          ),
                      ],
                      if (active) ...[
                        const SizedBox(height: 15),
                        Text(
                          'Outcome *',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: _required ? FirstRunColors.error : null,
                          ),
                        ),
                        Wrap(
                          spacing: 7,
                          children: [
                            for (final outcome in VisitOutcome.values)
                              ChoiceChip(
                                selected: _outcome == outcome,
                                label: Text(outcome.label),
                                onSelected: _ending
                                    ? null
                                    : (_) => setState(() {
                                        _outcome = outcome;
                                        _required = false;
                                      }),
                                side: _required
                                    ? const BorderSide(
                                        color: FirstRunColors.error,
                                      )
                                    : null,
                              ),
                          ],
                        ),
                        if (_required)
                          const Text(
                            'Select an outcome before ending the visit.',
                            style: TextStyle(
                              color: FirstRunColors.error,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        bottomNavigationBar: visit == null || (!active && !_justCompleted)
            ? null
            : SafeArea(
                minimum: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: FirstRunButton(
                    label: active ? 'End visit' : 'Done',
                    loading: _ending,
                    showArrow: false,
                    onPressed: active
                        ? (_pendingPhoto != null || _uploading ? null : _finish)
                        : () {
                            if (context.canPop()) {
                              context.pop();
                            } else {
                              context.go(AppRoutes.visitHistory);
                            }
                          },
                  ),
                ),
              ),
      ),
    );
  }

  String _duration(int seconds) =>
      '${(seconds ~/ 3600).toString().padLeft(2, '0')}:'
      '${(seconds ~/ 60 % 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';

  Widget _fact(String name, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      children: [
        Expanded(child: Text(name)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
      ],
    ),
  );
}

class _PrivatePhoto extends StatefulWidget {
  const _PrivatePhoto({
    super.key,
    required this.member,
    required this.photo,
    required this.visit,
  });
  final WorkspaceMembership member;
  final VisitPhoto photo;
  final FieldVisit visit;

  @override
  State<_PrivatePhoto> createState() => _PrivatePhotoState();
}

class _PrivatePhotoState extends State<_PrivatePhoto> {
  late Future<Uint8List> _image = _load();
  Future<Uint8List> _load() =>
      context.read<FieldService>().photo(widget.member, widget.photo.path);

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 68,
    child: FutureBuilder<Uint8List>(
      future: _image,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return IconButton(
            tooltip: 'Retry photo',
            onPressed: () => setState(() => _image = _load()),
            icon: const Icon(Icons.broken_image_outlined),
          );
        }
        final bytes = snapshot.data;
        if (bytes == null) {
          return const Center(child: CircularProgressIndicator(strokeWidth: 2));
        }
        return InkWell(
          onTap: () => showDialog<void>(
            context: context,
            builder: (context) => Dialog(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: Image.memory(bytes, fit: BoxFit.contain)),
                    if (widget.photo.caption case final caption?) Text(caption),
                    Text(
                      'Geo-tagged · ${fieldTime(widget.photo.capturedAt, widget.visit)} · ±${widget.photo.accuracy.round()} m',
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(bytes, fit: BoxFit.cover),
          ),
        );
      },
    ),
  );
}

class VisitHistoryPage extends StatefulWidget {
  const VisitHistoryPage({super.key, required this.member, this.customerId});
  final WorkspaceMembership member;
  final String? customerId;

  @override
  State<VisitHistoryPage> createState() => _VisitHistoryPageState();
}

class _VisitHistoryPageState extends State<VisitHistoryPage> {
  late String _period = widget.customerId == null ? 'today' : 'all';
  VisitHistory? _history;
  FieldVisit? _active;
  List<FieldVisit> _items = [];
  String? _error;
  bool _loading = true;
  int _loadId = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    final id = ++_loadId;
    final service = context.read<FieldService>();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (history, active) = await (
        service.history(
          widget.member,
          _period,
          customerId: widget.customerId,
          offset: append ? _items.length : 0,
        ),
        append ? Future.value(_active) : service.visit(widget.member),
      ).wait;
      if (!mounted || id != _loadId) return;
      setState(() {
        _history = history;
        _active = active;
        _items = append ? [..._items, ...history.items] : history.items;
      });
    } catch (error) {
      if (mounted && id == _loadId) {
        setState(
          () => _error = FieldService.message(
            error is ParallelWaitError
                ? ((error.errors as (AsyncError?, AsyncError?)).$1?.error ??
                      (error.errors as (AsyncError?, AsyncError?)).$2?.error ??
                      error)
                : error,
            'visit history',
          ),
        );
      }
    } finally {
      if (mounted && id == _loadId) setState(() => _loading = false);
    }
  }

  Future<void> _open(FieldVisit visit) async {
    await context.push<void>(AppRoutes.visit(visit.id));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final history = _history;
    final active = _active;
    final showActive =
        active != null &&
        (widget.customerId == null || widget.customerId == active.customerId) &&
        !_items.any((visit) => visit.id == active.id);
    return Scaffold(
      backgroundColor: attendanceBackground,
      appBar: AppBar(
        title: const Text('Visits'),
        actions: [
          IconButton(
            tooltip: 'Customers',
            onPressed: () => context.push(AppRoutes.customers),
            icon: const Icon(Icons.people_outline),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  if (widget.customerId == null)
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'today', label: Text('Today')),
                        ButtonSegment(value: 'week', label: Text('This week')),
                        ButtonSegment(
                          value: 'month',
                          label: Text('This month'),
                        ),
                      ],
                      selected: {_period},
                      showSelectedIcon: false,
                      onSelectionChanged: (values) {
                        setState(() {
                          _period = values.single;
                          _history = null;
                          _items = [];
                        });
                        _load();
                      },
                    ),
                  if (_loading) const LinearProgressIndicator(),
                  if (_error case final error?) FieldError(error, retry: _load),
                  if (showActive)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: AttendanceCard(
                        padding: EdgeInsets.zero,
                        child: FieldCustomerTile(
                          name: active.customerName,
                          subtitle: 'In progress · Resume visit',
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _open(active),
                        ),
                      ),
                    ),
                  if (history != null && _items.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: AttendanceMetric(
                            Icons.place_outlined,
                            'Visits',
                            '${history.count}',
                          ),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: AttendanceMetric(
                            Icons.schedule,
                            'Time spent',
                            attendanceDuration(history.seconds),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: AttendanceMetric(
                            Icons.shopping_bag_outlined,
                            'Orders',
                            '${history.orders}',
                          ),
                        ),
                      ],
                    ),
                    for (var index = 0; index < _items.length; index++) ...[
                      if (index == 0 ||
                          _items[index - 1].workDate != _items[index].workDate)
                        Padding(
                          padding: const EdgeInsets.only(top: 14, bottom: 5),
                          child: Text(
                            DateFormat('EEE, d MMM')
                                .format(_items[index].workDate),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: AttendanceCard(
                          padding: EdgeInsets.zero,
                          child: FieldCustomerTile(
                            name: _items[index].customerName,
                            subtitle:
                                '${fieldTime(_items[index].startedAt, _items[index])} · ${_items[index].outcome?.label ?? 'In progress'}',
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _open(_items[index]),
                          ),
                        ),
                      ),
                    ],
                    if (history.hasMore)
                      TextButton(
                        onPressed: _loading ? null : () => _load(append: true),
                        child: const Text('Load more visits'),
                      ),
                  ],
                  if (history != null && _items.isEmpty && !showActive) ...[
                    const SizedBox(height: 55),
                    const CircleAvatar(
                      radius: 29,
                      child: Icon(
                        Icons.map_outlined,
                        color: FirstRunColors.blue,
                      ),
                    ),
                    const SizedBox(height: 15),
                    Text(
                      _period == 'today'
                          ? 'No visits logged today'
                          : 'No visits logged',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 20,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Choose a customer to start a visit.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 13),
                    FirstRunButton(
                      label: 'Start visit',
                      onPressed: () => context.push(
                        widget.customerId == null
                            ? AppRoutes.customers
                            : AppRoutes.customer(widget.customerId!),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
