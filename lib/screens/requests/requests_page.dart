import 'dart:async';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:platform_text_recognition/platform_text_recognition.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../controllers/journey_controller.dart';
import '../../models/attendance_history.dart';
import '../../models/workspace.dart';
import '../../services/request_service.dart';
import '../../widgets/first_run_components.dart';
import '../attendance/attendance_components.dart';
import '../field/field_components.dart';
import '../journey/journey_map.dart';

String _label(Object? value) {
  final text = (value as String? ?? '').replaceAll('_', ' ');
  return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}

String _date(DateTime value) => DateFormat('EEE, d MMM yyyy').format(value);
String _range(Object? from, Object? to) {
  final start = DateTime.parse(from as String);
  return from == to
      ? _date(start)
      : '${_date(start)} – ${_date(DateTime.parse(to as String))}';
}

Future<T?> _open<T>(BuildContext context, Widget page) => Navigator.of(
  context,
  rootNavigator: true,
).push<T>(MaterialPageRoute(builder: (_) => page));

Future<void> openEmployeeRequest(
  BuildContext context,
  WorkspaceMembership member,
  String id, {
  required bool leave,
}) async {
  final data = await context.read<RequestService>().overview(member);
  final row = requestRows(data['requests'])
      .where((r) => r['id'] == id && (r['kind'] == 'leave') == leave)
      .firstOrNull;
  if (row == null) throw StateError('Request unavailable');
  if (context.mounted) {
    await _open<void>(
      context,
      _RequestDetail(member: member, overview: data, request: row),
    );
  }
}

class RequestsPage extends StatefulWidget {
  const RequestsPage({super.key, required this.member, this.expenses = false});
  final WorkspaceMembership member;
  final bool expenses;
  @override
  State<RequestsPage> createState() => _RequestsPageState();
}

class _RequestsPageState extends State<RequestsPage> {
  late bool _expenses = widget.expenses;
  RequestData? _data;
  bool _loading = true;
  String? _error;
  int _loadId = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(RequestsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.expenses != oldWidget.expenses) _expenses = widget.expenses;
    if (widget.member.workspaceId != oldWidget.member.workspaceId ||
        widget.member.clerkUserId != oldWidget.member.clerkUserId) {
      _data = null;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final id = ++_loadId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await context.read<RequestService>().overview(widget.member);
      if (mounted && id == _loadId) setState(() => _data = data);
    } catch (error) {
      if (mounted && id == _loadId) {
        setState(() {
          _data = null;
          _error = RequestService.error(error);
        });
      }
    } finally {
      if (mounted && id == _loadId) setState(() => _loading = false);
    }
  }

  Future<void> _compose(String kind, {bool camera = false}) async {
    final data = _data;
    if (data == null) return;
    await _open<void>(
      context,
      _RequestForm(
        member: widget.member,
        overview: data,
        kind: kind,
        scanOnOpen: camera,
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final all = requestRows(data?['requests']);
    final today = DateTime.tryParse(data?['today'] as String? ?? '');
    final month = today == null ? '' : attendanceDate(today).substring(0, 7);
    final displayed = all
        .where(
          (row) => _expenses
              ? row['kind'] != 'leave' &&
                    (row['starts_on'] as String).startsWith(month)
              : row['kind'] == 'leave',
        )
        .toList();
    final types = requestRows(data?['types']);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Requests'),
        actions: [
          IconButton(
            tooltip: 'Request history',
            onPressed: data == null
                ? null
                : () =>
                      _open<void>(
                        context,
                        _RequestHistory(
                          member: widget.member,
                          overview: data,
                          expenses: _expenses,
                        ),
                      ).then((_) {
                        if (mounted) unawaited(_load());
                      }),
            icon: const Icon(Icons.history),
          ),
        ],
      ),
      backgroundColor: attendanceBackground,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  SegmentedButton<bool>(
                    selected: {_expenses},
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: FirstRunColors.ink,
                      selectedBackgroundColor: FirstRunColors.blue,
                      selectedForegroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      side: const BorderSide(color: FirstRunColors.border),
                    ),
                    segments: const [
                      ButtonSegment(value: false, label: Text('Leave')),
                      ButtonSegment(value: true, label: Text('Expenses')),
                    ],
                    onSelectionChanged: (value) {
                      final router = GoRouter.maybeOf(context);
                      if (router == null) {
                        setState(() => _expenses = value.single);
                      } else {
                        router.go(
                          value.single ? '/requests?tab=expenses' : '/requests',
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  if (_loading) const LinearProgressIndicator(),
                  if (_error case final error?) FieldError(error, retry: _load),
                  if (data != null) ...[
                    if (_expenses) ...[
                      if (displayed.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 26),
                          child: Column(
                            children: [
                              CircleAvatar(
                                radius: 25,
                                child: Icon(Icons.receipt_long_outlined),
                              ),
                              SizedBox(height: 12),
                              Text(
                                'No claims this month',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        _expenseTotals(displayed, data['currency'], today),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 7,
                        runSpacing: 6,
                        children: [
                          FilledButton.icon(
                            onPressed: () => _compose('receipt', camera: true),
                            icon: const Icon(Icons.camera_alt_outlined),
                            label: const Text('Scan receipt'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _compose('mileage'),
                            icon: const Icon(Icons.route_outlined),
                            label: const Text('Mileage'),
                          ),
                          TextButton(
                            onPressed: () => _compose('receipt'),
                            child: const Text('Enter manually'),
                          ),
                        ],
                      ),
                    ] else ...[
                      if (types.isEmpty)
                        const AttendanceCard(
                          child: Text(
                            'Your workspace has no configured leave types.',
                          ),
                        ),
                      if (types.isNotEmpty)
                        SizedBox(
                          height: 132,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: types.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemBuilder: (context, index) {
                              final type = types[index];
                              final limited = type['requires_balance'] == true;
                              final allocated = requestInt(type['allocated']);
                              final remaining = _available(type);
                              final color = const [
                                FirstRunColors.purple,
                                Colors.blue,
                                attendanceSuccess,
                              ][index % 3];
                              return SizedBox(
                                width:
                                    ((MediaQuery.sizeOf(context).width - 48) /
                                            3)
                                        .clamp(106.0, 154.0),
                                child: AttendanceCard(
                                  padding: EdgeInsets.zero,
                                  child: InkWell(
                                    onTap: () => _open<void>(
                                      context,
                                      _BalancePage(
                                        type: type,
                                        requests: all,
                                        today: today!,
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          CircleAvatar(
                                            radius: 14,
                                            backgroundColor: color.withValues(
                                              alpha: .1,
                                            ),
                                            child: Icon(
                                              Icons.event_available_outlined,
                                              color: color,
                                              size: 16,
                                            ),
                                          ),
                                          const SizedBox(height: 5),
                                          FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text.rich(
                                              TextSpan(
                                                text: limited
                                                    ? requestDays(remaining)
                                                    : 'Unlimited',
                                                style: const TextStyle(
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                                children: [
                                                  if (limited)
                                                    TextSpan(
                                                      text:
                                                          ' / ${requestDays(allocated)}',
                                                      style: const TextStyle(
                                                        fontSize: 12,
                                                        color: FirstRunColors
                                                            .secondary,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          Expanded(
                                            child: Text(
                                              type['label'] as String,
                                              style: const TextStyle(
                                                fontSize: 12,
                                              ),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          if (limited)
                                            LinearProgressIndicator(
                                              value: allocated == 0
                                                  ? 0
                                                  : (remaining / allocated)
                                                        .clamp(0.0, 1.0),
                                              color: color,
                                              backgroundColor: color.withValues(
                                                alpha: .1,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      const SizedBox(height: 10),
                      FirstRunButton(
                        label: 'Apply for leave',
                        onPressed: types.isEmpty
                            ? null
                            : () => _compose('leave'),
                        showArrow: false,
                      ),
                    ],
                    const SizedBox(height: 18),
                    Text(
                      _expenses ? 'Recent claims' : 'My requests',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 7),
                    for (final row in displayed.take(12))
                      _RequestTile(
                        row: row,
                        onTap: () async {
                          await _open<void>(
                            context,
                            _RequestDetail(
                              member: widget.member,
                              overview: data,
                              request: row,
                            ),
                          );
                          if (mounted) await _load();
                        },
                      ),
                    if (!_expenses && displayed.isEmpty)
                      const AttendanceCard(
                        child: Text('No leave requests yet.'),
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

  Widget _expenseTotals(
    List<RequestData> rows,
    Object? currency,
    DateTime? today,
  ) {
    int total(Iterable<RequestData> items) =>
        items.fold(0, (sum, row) => sum + requestInt(row['amount_minor']));
    final currencies = rows.map((row) => row['currency']).toSet();
    final payable = rows.where((row) => row['status'] != 'rejected');
    return AttendanceCard(
      color: FirstRunColors.blue,
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              today == null
                  ? 'Monthly expenses'
                  : '${DateFormat.MMMM().format(today)} claims',
            ),
            Text(
              currencies.length == 1
                  ? requestMoney(total(payable), currencies.single ?? currency)
                  : '${rows.length} claims',
              style: const TextStyle(fontSize: 29, fontWeight: FontWeight.w900),
            ),
            for (final code in currencies)
              Text(
                'Approved ${requestMoney(total(rows.where((row) => row['currency'] == code && ['approved', 'reimbursed'].contains(row['status']))), code)}'
                '  ·  Pending ${requestMoney(total(rows.where((row) => row['currency'] == code && row['status'] == 'pending')), code)}',
              ),
          ],
        ),
      ),
    );
  }
}

int _available(RequestData data) =>
    requestInt(data['allocated']) -
    requestInt(data['used']) -
    requestInt(data['pending']);

class _BalancePage extends StatelessWidget {
  const _BalancePage({
    required this.type,
    required this.requests,
    required this.today,
  });
  final RequestData type;
  final List<RequestData> requests;
  final DateTime today;
  @override
  Widget build(BuildContext context) => _RequestScaffold(
    title: 'Leave balance',
    children: [
      AttendanceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${type['label']} · ${today.year}',
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
            if (type['requires_balance'] == true) ...[
              Text(
                '${requestDays(_available(type))} days available',
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                'Allocated ${requestDays(requestInt(type['allocated']))} days',
              ),
            ],
            Text('Used ${requestDays(requestInt(type['used']))} days'),
            Text('Pending ${requestDays(requestInt(type['pending']))} days'),
          ],
        ),
      ),
      const SizedBox(height: 12),
      const Text('History', style: TextStyle(fontWeight: FontWeight.w800)),
      for (final row in requests.where(
        (r) =>
            r['kind'] == 'leave' &&
            r['category'] == type['code'] &&
            (r['starts_on'] as String).compareTo('${today.year}-12-31') <= 0 &&
            (r['ends_on'] as String).compareTo('${today.year}-01-01') >= 0,
      ))
        _RequestTile(row: row),
    ],
  );
}

class _RequestHistory extends StatelessWidget {
  const _RequestHistory({
    required this.member,
    required this.overview,
    required this.expenses,
  });
  final WorkspaceMembership member;
  final RequestData overview;
  final bool expenses;
  @override
  Widget build(BuildContext context) {
    final rows = requestRows(overview['requests'])
        .where((row) => (row['kind'] != 'leave') == expenses);
    return _RequestScaffold(
      title: expenses ? 'Expense history' : 'Leave history',
      children: [
        if (rows.isEmpty) const AttendanceCard(child: Text('No requests yet.')),
        for (final row in rows)
          _RequestTile(
            row: row,
            onTap: () => _open<void>(
              context,
              _RequestDetail(member: member, overview: overview, request: row),
            ),
          ),
      ],
    );
  }
}

class _RequestTile extends StatelessWidget {
  const _RequestTile({required this.row, this.onTap});
  final RequestData row;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final leave = row['kind'] == 'leave';
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: AttendanceCard(
        padding: EdgeInsets.zero,
        child: ListTile(
          onTap: onTap,
          leading: CircleAvatar(
            backgroundColor: const Color(0xFFE9EDFF),
            child: Icon(
              leave ? Icons.event_available : Icons.receipt_long,
              color: FirstRunColors.blue,
              size: 18,
            ),
          ),
          title: Text(
            leave
                ? '${row['label']} · ${requestDays(requestInt(row['half_units']))} days'
                : '${row['merchant'] ?? _label(row['label'])} · ${requestMoney(row['amount_minor'], row['currency'])}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          subtitle: Text(_range(row['starts_on'], row['ends_on'])),
          trailing: _Status(row['status']),
        ),
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status(this.status);
  final Object? status;
  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'approved' || 'reimbursed' => attendanceSuccess,
      'rejected' => FirstRunColors.error,
      'withdrawn' => FirstRunColors.secondary,
      _ => attendanceOrange,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Text(
          _label(status),
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w800,
            fontSize: 11,
          ),
        ),
      ),
    );
  }
}

class _RequestScaffold extends StatelessWidget {
  const _RequestScaffold({
    required this.title,
    required this.children,
    this.footer,
    this.scroll,
  });
  final String title;
  final List<Widget> children;
  final Widget? footer;
  final ScrollController? scroll;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title), centerTitle: true),
    backgroundColor: attendanceBackground,
    body: SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(
            controller: scroll,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ),
    ),
    bottomNavigationBar: footer == null
        ? null
        : SafeArea(
            minimum: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 5, 16, 12),
              child: footer,
            ),
          ),
  );
}

class _RequestForm extends StatefulWidget {
  const _RequestForm({
    required this.member,
    required this.overview,
    required this.kind,
    this.existing,
    this.scanOnOpen = false,
  });
  final WorkspaceMembership member;
  final RequestData overview;
  final String kind;
  final RequestData? existing;
  final bool scanOnOpen;
  @override
  State<_RequestForm> createState() => _RequestFormState();
}

class _RequestFormState extends State<_RequestForm> {
  final _form = GlobalKey<FormState>();
  final _scroll = ScrollController();
  final _description = TextEditingController();
  final _amount = TextEditingController();
  final _merchant = TextEditingController();
  final _uuid = const Uuid();
  late String _operation = _uuid.v4();
  late final DateTime _today = DateTime.parse(
    widget.overview['today'] as String,
  );
  late DateTime _start;
  late DateTime _end;
  late String _category;
  String? _half;
  RequestFile? _file;
  RequestData? _quote;
  String? _quoteError;
  String? _error;
  String? _ocrNotice;
  bool _busy = false;
  bool _quoting = false;
  bool _reading = false;
  int _quoteVersion = 0;
  bool get _leave => widget.kind == 'leave';
  bool get _mileage => widget.kind == 'mileage';
  List<RequestData> get _types => requestRows(widget.overview['types']);
  RequestData? get _type =>
      _types.where((type) => type['code'] == _category).firstOrNull;
  static const _categories = [
    'travel',
    'food',
    'lodging',
    'fuel',
    'parking',
    'phone',
    'gifts',
    'supplies',
    'other',
  ];

  @override
  void initState() {
    super.initState();
    final old = widget.existing;
    _start = old == null ? _today : DateTime.parse(old['starts_on'] as String);
    _end = _start;
    _category =
        old?['category'] as String? ??
        (_leave
            ? (_types.firstOrNull?['code'] as String? ?? '')
            : _mileage
            ? 'two_wheeler'
            : 'food');
    _description.text = old?['description'] as String? ?? '';
    _merchant.text = old?['merchant'] as String? ?? '';
    if (old != null) {
      _amount.text = (requestInt(old['amount_minor']) / 100).toStringAsFixed(2);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_leave || _mileage) unawaited(_refreshQuote());
      if (_mileage) context.read<JourneyController?>()?.refreshVisits(_start);
      if (widget.scanOnOpen) unawaited(_scan());
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _description.dispose();
    _amount.dispose();
    _merchant.dispose();
    super.dispose();
  }

  Future<void> _refreshQuote() async {
    if (_category.isEmpty) return;
    final version = ++_quoteVersion;
    final service = context.read<RequestService>();
    setState(() {
      _quoting = true;
      _quote = null;
      _quoteError = null;
    });
    try {
      final quote = _leave
          ? await service.leaveQuote(
              widget.member,
              _category,
              _start,
              _end,
              _half,
            )
          : await service.mileageQuote(widget.member, _start, _category);
      if (mounted && version == _quoteVersion) setState(() => _quote = quote);
    } catch (error) {
      if (mounted && version == _quoteVersion) {
        setState(() => _quoteError = RequestService.error(error));
      }
    } finally {
      if (mounted && version == _quoteVersion) setState(() => _quoting = false);
    }
  }

  Future<void> _dates() async {
    if (_leave) {
      final range = await showDateRangePicker(
        context: context,
        initialDateRange: DateTimeRange(start: _start, end: _end),
        firstDate: DateTime(_today.year - 1),
        lastDate: DateTime(_today.year + 2, 12, 31),
      );
      if (!mounted || range == null) return;
      setState(() {
        _start = range.start;
        _end = range.end;
        if (_start != _end) _half = null;
      });
    } else {
      final date = await showDatePicker(
        context: context,
        initialDate: _start,
        firstDate: DateTime(_today.year - 2),
        lastDate: _today,
      );
      if (!mounted || date == null) return;
      setState(() {
        _start = date;
        _end = date;
      });
    }
    if (_leave || _mileage) await _refreshQuote();
  }

  Future<void> _choose() async {
    try {
      final file = await RequestFile.choose(imagesOnly: !_leave);
      if (mounted && file != null) {
        setState(() {
          _file = file;
          _error = null;
          _operation = _uuid.v4();
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = RequestService.error(error));
    }
  }

  Future<void> _scan() async {
    if (_reading || _busy) return;
    setState(() {
      _reading = true;
      _ocrNotice = null;
      _error = null;
    });
    try {
      final image = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 1700,
        imageQuality: 85,
      );
      if (image == null || !mounted) return;
      final file = await RequestFile.fromFile(image);
      if (!mounted) return;
      setState(() {
        _file = file;
        _operation = _uuid.v4();
      });
      final text = await PlatformTextRecognizer.instance
          .recognizeText(image.path)
          .timeout(const Duration(seconds: 15));
      final values = receiptSuggestions(text);
      if (!mounted) return;
      setState(() {
        if (values['amount_minor'] case final int total) {
          _amount.text = (total / 100).toStringAsFixed(2);
        }
        if (values['merchant'] case final String merchant) {
          _merchant.text = merchant;
        }
        if (values['date'] case final DateTime date
            when !date.isAfter(_today) &&
                !date.isBefore(DateTime(_today.year - 2))) {
          _start = date;
          _end = date;
        }
        _ocrNotice = values.values.any((value) => value != null)
            ? 'Review the receipt suggestions before submitting.'
            : 'No receipt fields were detected. Enter the details manually.';
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _ocrNotice = 'Receipt scanning is unavailable. You can attach a receipt and enter its details manually.',
        );
      }
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _pickCategory() async {
    final value = await showAttendanceSheet<String>(
      context,
      AttendanceSheet(
        title: _leave ? 'Leave type' : 'Choose category',
        children: [
          if (_leave)
            for (final type in _types)
              ListTile(
                title: Text(type['label'] as String),
                subtitle: Text(
                  type['requires_balance'] == true
                      ? '${requestDays(_available(type))} days available'
                      : 'No balance limit',
                ),
                trailing: Icon(
                  type['code'] == _category
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: FirstRunColors.blue,
                ),
                onTap: () => Navigator.pop(context, type['code'] as String),
              )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final category in _categories)
                  ChoiceChip(
                    label: Text(_label(category)),
                    selected: _category == category,
                    onSelected: (_) => Navigator.pop(context, category),
                  ),
              ],
            ),
        ],
      ),
    );
    if (!mounted || value == null) return;
    setState(() {
      _category = value;
      if (_type?['allows_half_day'] != true) _half = null;
    });
    if (_leave) await _refreshQuote();
  }

  Future<void> _submit() async {
    if (_busy || _reading || _quoting) return;
    final valid = _form.currentState!.validate();
    final needsFile = _leave
        ? (_type?['requires_attachment'] == true)
        : !_mileage && widget.overview['requires_receipt'] == true;
    if (!valid ||
        (needsFile &&
            _file == null &&
            widget.existing?['attachment'] == null)) {
      setState(
        () => _error =
            needsFile && _file == null && widget.existing?['attachment'] == null
            ? 'Attach the required document or receipt.'
            : 'Review the highlighted fields.',
      );
      _scroll.jumpTo(0);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await context.read<RequestService>().submit(
        widget.member,
        _operation,
        {
          'kind': widget.kind,
          'category': _category,
          'starts_on': attendanceDate(_start),
          'ends_on': attendanceDate(_end),
          'half_period': _half,
          'description': _description.text.trim(),
          if (!_leave && !_mileage) ...{
            'merchant': _merchant.text.trim(),
            'amount_minor': expenseMinor(_amount.text),
          },
        },
        existing: widget.existing?['id'] as String?,
        file: _file,
      );
      if (mounted) {
        await _open<void>(
          context,
          _RequestDetail(
            member: widget.member,
            overview: widget.overview,
            request: response,
            success: true,
          ),
        );
        if (mounted) Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = RequestService.error(error));
        _scroll.jumpTo(0);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final quote = _quote;
    final travel = _mileage ? context.watch<JourneyController?>() : null;
    final route = travel?.route(_start);
    final disabled =
        (_leave &&
            (quote?['sufficient'] != true ||
                requestInt(quote?['half_units']) == 0)) ||
        (_mileage && requestInt(quote?['amount_minor']) <= 0);
    return Form(
      key: _form,
      child: _RequestScaffold(
        title: _leave
            ? 'Apply leave'
            : _mileage
            ? 'Mileage claim'
            : widget.existing == null
            ? 'New expense'
            : 'Edit expense',
        scroll: _scroll,
        footer: FirstRunButton(
          label: _leave ? 'Submit request' : 'Submit claim',
          loading: _busy,
          onPressed: disabled || _reading || _quoting ? null : _submit,
          showArrow: false,
        ),
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: _error == null ? 0 : 8),
            child: _error == null
                ? const SizedBox.shrink()
                : FieldError(_error!),
          ),
          if (_reading)
            const AttendanceCard(
              child: Column(
                children: [
                  Text('Reading your receipt…'),
                  LinearProgressIndicator(),
                ],
              ),
            ),
          if (_ocrNotice case final notice?)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(notice),
            ),
          if (!_leave && !_mileage) ...[
            if (_file case final file?)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(
                  file.bytes,
                  height: 145,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Text(file.name),
                ),
              ),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy || _reading ? null : _scan,
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: Text(_file == null ? 'Scan receipt' : 'Retake'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy || _reading ? null : _choose,
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Attach receipt'),
                ),
              ],
            ),
            if (_file == null && widget.existing?['attachment'] != null)
              const Text('Existing receipt attached'),
            const SizedBox(height: 10),
            _input(
              _amount,
              'Amount (${widget.existing?['currency'] ?? widget.overview['currency']})',
              number: true,
              validator: (v) => expenseMinor(v ?? '') == null
                  ? 'Enter a positive amount with up to two decimals.'
                  : null,
            ),
            _input(
              _merchant,
              'Merchant',
              max: 160,
              validator: (v) =>
                  (v?.trim().isEmpty ?? true) ? 'Enter the merchant.' : null,
            ),
          ],
          if (_mileage) ...[
            const AttendanceCard(
              child: Text(
                'Claim distance from your recorded, checked-out workday.',
              ),
            ),
            if (route != null && route.points.isNotEmpty)
              SizedBox(
                height: 145,
                child: JourneyMap(
                  route: route,
                  site: travel?.day(_start)?.context.worksite,
                  interactive: false,
                  recenter: false,
                ),
              ),
          ],
          if (!_mileage)
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickCategory,
              icon: Icon(
                _leave ? Icons.event_available : Icons.category_outlined,
              ),
              label: Text(
                _leave
                    ? (_type?['label'] as String? ?? 'Choose leave type')
                    : 'Category · ${_label(_category)}',
              ),
            ),
          OutlinedButton.icon(
            onPressed: _busy
                ? null
                : () async {
                    await _dates();
                    if (mounted && _mileage) travel?.refreshVisits(_start);
                  },
            icon: const Icon(Icons.calendar_month_outlined),
            label: Text(_range(attendanceDate(_start), attendanceDate(_end))),
          ),
          if (_leave &&
              _start == _end &&
              _type?['allows_half_day'] == true) ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Half day'),
              value: _half != null,
              onChanged: _busy
                  ? null
                  : (on) {
                      setState(() => _half = on ? 'first' : null);
                      unawaited(_refreshQuote());
                    },
            ),
            if (_half != null)
              SegmentedButton<String>(
                selected: {_half!},
                segments: const [
                  ButtonSegment(value: 'first', label: Text('First half')),
                  ButtonSegment(value: 'second', label: Text('Second half')),
                ],
                onSelectionChanged: _busy
                    ? null
                    : (selection) {
                        setState(() => _half = selection.single);
                        unawaited(_refreshQuote());
                      },
              ),
          ],
          if (_mileage)
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(
                labelText: 'Vehicle',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(
                  value: 'two_wheeler',
                  child: Text('Two-wheeler'),
                ),
                DropdownMenuItem(value: 'car', child: Text('Car')),
              ],
              onChanged: _busy
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() => _category = value);
                        unawaited(_refreshQuote());
                      }
                    },
            ),
          if (_quoting) const LinearProgressIndicator(),
          if (_quoteError case final error?)
            FieldError(error, retry: _refreshQuote),
          if (_leave && quote != null) ...[
            AttendanceCard(
              child: Text(
                '${requestDays(requestInt(quote['half_units']))} working '
                '${requestInt(quote['half_units']) == 2 ? 'day' : 'days'}'
                '${_type?['requires_balance'] == true ? ' · ${requestDays(_available(quote))} available' : ''}',
              ),
            ),
            if (quote['sufficient'] != true)
              const FieldError(
                'Insufficient leave balance. Shorten the range or switch leave type.',
              ),
            if (requestInt(quote['half_units']) == 0)
              const FieldError('No scheduled working days in this selection.'),
          ],
          if (_mileage && quote != null)
            AttendanceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Eligible distance · ${(requestInt(quote['distance_m']) / 1000).toStringAsFixed(3)} km',
                  ),
                  Text(
                    'Rate · ${requestMoney(quote['rate_minor'], widget.overview['currency'])}/km',
                  ),
                  Text(
                    'Claim amount · ${requestMoney(quote['amount_minor'], widget.overview['currency'])}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  if (requestInt(quote['amount_minor']) == 0)
                    const Text(
                      'Check out and sync the journey to claim eligible distance.',
                    ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          _input(
            _description,
            _leave ? 'Reason' : 'Description',
            max: 2000,
            lines: 3,
            validator: (v) => (v?.trim().length ?? 0) < 3
                ? 'Enter at least three characters.'
                : null,
          ),
          if (_leave)
            OutlinedButton.icon(
              onPressed: _busy ? null : _choose,
              icon: const Icon(Icons.attach_file),
              label: Text(
                _file?.name ??
                    (_type?['requires_attachment'] == true
                        ? 'Attach required document'
                        : 'Attach document (optional)'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _input(
    TextEditingController controller,
    String label, {
    String? Function(String?)? validator,
    int? max,
    int lines = 1,
    bool number = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      controller: controller,
      maxLength: max,
      maxLines: lines,
      enabled: !_busy && !_reading,
      validator: validator,
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      decoration: InputDecoration(
        labelText: label,
        counterText: '',
        border: const OutlineInputBorder(),
      ),
    ),
  );
}

class _RequestDetail extends StatefulWidget {
  const _RequestDetail({
    required this.member,
    required this.overview,
    required this.request,
    this.success = false,
  });
  final WorkspaceMembership member;
  final RequestData overview;
  final RequestData request;
  final bool success;
  @override
  State<_RequestDetail> createState() => _RequestDetailState();
}

class _RequestDetailState extends State<_RequestDetail> {
  late RequestData _row = widget.request;
  late bool _success = widget.success;
  String? _error;
  bool _busy = false;

  Future<void> _withdraw() async {
    final agreed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Withdraw this request?'),
        content: const Text(
          'The pending request will be cancelled and its reserved balance will be released.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Withdraw'),
          ),
        ],
      ),
    );
    if (!mounted || agreed != true) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final row = await context.read<RequestService>().withdraw(
        widget.member,
        _row['id'] as String,
      );
      if (mounted) setState(() => _row = row);
    } catch (error) {
      if (mounted) setState(() => _error = RequestService.error(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit({bool again = false}) async {
    final page = _RequestForm(
      member: widget.member,
      overview: widget.overview,
      kind: _row['kind'] as String,
      existing: again ? null : _row,
    );
    await _open<void>(context, page);
    if (!mounted) return;
    try {
      final refreshed = await context.read<RequestService>().overview(
        widget.member,
      );
      final found = requestRows(refreshed['requests'])
          .where((row) => row['id'] == _row['id'])
          .firstOrNull;
      if (mounted && found != null) setState(() => _row = found);
    } catch (error) {
      if (mounted) setState(() => _error = RequestService.error(error));
    }
  }

  Future<void> _preview(String path) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await context.read<RequestService>().download(
        widget.member,
        path,
      );
      if (!mounted) return;
      if (path.endsWith('.pdf')) {
        await FileSaver.instance.saveAs(
          name: 'Request attachment',
          bytes: bytes,
          fileExtension: 'pdf',
          mimeType: MimeType.pdf,
        );
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: Image.memory(bytes, fit: BoxFit.contain)),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = RequestService.error(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final leave = _row['kind'] == 'leave';
    final status = _row['status'];
    final events = requestRows(_row['events']);
    return _RequestScaffold(
      title: leave ? 'Leave request' : 'Expense claim',
      footer: _success
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FirstRunButton(
                  label: 'Back to requests',
                  onPressed: () => Navigator.pop(context),
                  showArrow: false,
                ),
                TextButton(
                  onPressed: () => setState(() => _success = false),
                  child: const Text('View request'),
                ),
              ],
            )
          : leave && status == 'pending'
          ? OutlinedButton(
              onPressed: _busy ? null : _withdraw,
              child: const Text('Withdraw'),
            )
          : status == 'rejected'
          ? FirstRunButton(
              label: leave ? 'Apply again' : 'Edit & resubmit',
              showArrow: false,
              onPressed: () => _edit(again: leave),
            )
          : null,
      children: [
        if (_success) ...[
          const SizedBox(height: 22),
          const CircleAvatar(
            radius: 32,
            backgroundColor: FirstRunColors.successSurface,
            child: CircleAvatar(
              radius: 22,
              backgroundColor: attendanceSuccess,
              child: Icon(Icons.check, color: Colors.white),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            leave ? 'Request sent!' : 'Claim submitted',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 14),
        ],
        if (_error case final error?) FieldError(error),
        AttendanceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Status(status),
              const SizedBox(height: 8),
              Text(
                leave
                    ? '${_row['label']} · ${requestDays(requestInt(_row['half_units']))} days'
                    : requestMoney(_row['amount_minor'], _row['currency']),
                style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (!leave)
                Text(
                  [
                    if (_row['merchant'] != null) _row['merchant'],
                    _label(_row['label']),
                  ].join(' · '),
                ),
              Text(_range(_row['starts_on'], _row['ends_on'])),
              if (_row['half_period'] case final String half)
                Text('${_label(half)} half'),
              if (_row['kind'] == 'mileage')
                Text(
                  '${(requestInt(_row['distance_m']) / 1000).toStringAsFixed(3)} km · ${requestMoney(_row['rate_minor'], _row['currency'])}/km',
                ),
              const Divider(),
              Text(_row['description'] as String),
              if (_row['attachment'] case final String path)
                TextButton.icon(
                  onPressed: _busy ? null : () => _preview(path),
                  icon: const Icon(Icons.attachment),
                  label: const Text('View attachment'),
                ),
            ],
          ),
        ),
        if (!_success) ...[
          const SizedBox(height: 14),
          const Text(
            'Approval history',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
          ),
          const SizedBox(height: 6),
          AttendanceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final event in events)
                  ListTile(
                    leading: Icon(
                      event['status'] == 'rejected'
                          ? Icons.cancel_outlined
                          : Icons.check_circle_outline,
                      color: event['status'] == 'rejected'
                          ? FirstRunColors.error
                          : attendanceSuccess,
                    ),
                    title: Text(_label(event['status'])),
                    subtitle: Text(
                      '${event['actor']} · ${DateFormat.yMMMd().add_jm().format(DateTime.parse(event['at'] as String).toLocal())}'
                      '${event['note'] == null ? '' : '\n${event['note']}'}',
                    ),
                  ),
                if (status == 'pending')
                  const ListTile(
                    leading: Icon(Icons.schedule, color: attendanceOrange),
                    title: Text('Awaiting review'),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
