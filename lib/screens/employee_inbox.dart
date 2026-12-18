import 'dart:typed_data';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:pdfx/pdfx.dart';
import 'package:provider/provider.dart';

import '../config/app_router.dart';
import '../models/workspace.dart';
import '../services/attendance_service.dart';
import '../services/employee_centre_service.dart';
import '../widgets/first_run_components.dart';
import 'attendance/attendance_components.dart';
import 'attendance/attendance_day_page.dart';
import 'requests/requests_page.dart';

class EmployeeInbox extends StatefulWidget {
  const EmployeeInbox({
    super.key,
    required this.member,
    this.documents = false,
  });
  final WorkspaceMembership member;
  final bool documents;
  @override
  State<EmployeeInbox> createState() => _EmployeeInboxState();
}

class _EmployeeInboxState extends State<EmployeeInbox> {
  late final service = context.read<EmployeeCentreService>();
  bool get docs => widget.documents;
  WorkspaceMembership get member => widget.member;
  List<CentreRow>? rows;
  int filter = 0;
  int _generation = 0;
  bool busy = false, failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(EmployeeInbox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.documents != docs ||
        oldWidget.member.workspaceId != member.workspaceId ||
        oldWidget.member.clerkUserId != member.clerkUserId) {
      filter = 0;
      rows = null;
      load();
    }
  }

  Future<void> load() async {
    final request = ++_generation;
    setState(() {
      failed = false;
      if (docs) rows = null;
    });
    try {
      final result = await (docs
          ? service.documents(member, filter: DocumentFilter.values[filter])
          : service.notifications(member));
      if (mounted && request == _generation) {
        setState(() {
          rows = result;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted && request == _generation) setState(() => failed = true);
    }
  }

  Future<void> act(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              docs
                  ? 'Unable to access this document. Check your connection and access.'
                  : 'Unable to load this update. Pull down to refresh.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> read([CentreRow? row]) async {
    if (row?['read_at'] == null) {
      await service.markRead(member, row?['id']);
      if (!mounted) return;
      setState(() {
        for (final item in rows!) {
          if (row == null || item['id'] == row['id']) {
            item['read_at'] ??= DateTime.now().toIso8601String();
          }
        }
      });
    }
    if (row == null) return;
    switch (row['target']) {
      case 'attendance':
        await openAttendanceDay(
          context,
          context.read<AttendanceService>(),
          member,
          DateTime.parse(row['work_date']),
        );
      case 'visit':
        await context.push(AppRoutes.visit(row['target_id']));
      case 'leave':
      case 'expense':
        await openEmployeeRequest(
          context,
          member,
          row['target_id'],
          leave: row['target'] == 'leave',
        );
      default:
        throw const FormatException();
    }
  }

  Future<void> file(CentreRow row, {bool save = false}) async {
    final request = _generation;
    final bytes = await service.download(member, row['object_path']);
    if (!mounted || request != _generation) return;
    if (save) {
      await _save(row, bytes);
      return;
    }
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute(builder: (_) => _Viewer(row, bytes)));
  }

  @override
  Widget build(BuildContext context) {
    final labels = docs
        ? ['All', 'Company', 'Personal']
        : ['All', 'Approvals', 'Reminders'];
    final visible =
        rows
            ?.where(
              (r) =>
                  filter == 0 ||
                  (docs
                      ? (r['clerk_user_id'] == null) == (filter == 1)
                      : r['category'] == labels[filter].toLowerCase()),
            )
            .toList() ??
        [];
    final unread = rows?.any((r) => r['read_at'] == null) ?? false;
    final today = DateUtils.dateOnly(DateTime.now());
    String group(CentreRow r) =>
        DateTime.parse(r['created_at']).toLocal().isBefore(today)
        ? 'Earlier'
        : 'Today';
    return Scaffold(
      backgroundColor: attendanceBackground,
      appBar: AppBar(
        centerTitle: true,
        title: Text(docs ? 'Documents' : 'Notifications'),
        actions: [
          if (!docs && unread)
            TextButton(
              onPressed: busy ? null : () => act(() => read()),
              child: const Text('Read all'),
            ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              AttendanceCard(
                padding: const EdgeInsets.all(4),
                child: Row(
                  children: [
                    for (int i = 0; i < labels.length; i++)
                      Expanded(
                        child: TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            backgroundColor: i == filter
                                ? FirstRunColors.blue
                                : Colors.white,
                            foregroundColor: i == filter
                                ? Colors.white
                                : FirstRunColors.ink,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () {
                            if (filter == i) return;
                            setState(() => filter = i);
                            if (docs) load();
                          },
                          child: Text(
                            labels[i],
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (busy) const LinearProgressIndicator(),
              if (failed && docs) ...[
                const Text(
                  'Couldn’t load documents.',
                  textAlign: TextAlign.center,
                ),
                TextButton(onPressed: load, child: const Text('Retry')),
              ] else if (failed)
                TextButton(
                  onPressed: load,
                  child: const Text('Could not refresh. Retry'),
                )
              else if (rows == null)
                const Center(child: CircularProgressIndicator())
              else if (visible.isEmpty)
                Column(
                  children: [
                    const SizedBox(height: 78),
                    CircleAvatar(
                      radius: 50,
                      backgroundColor: const Color(0xffe8edff),
                      child: Icon(
                        docs ? Icons.folder_open : Icons.notifications_none,
                        size: 39,
                        color: FirstRunColors.blue,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      docs ? 'No documents yet' : 'You’re all caught up',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (!docs)
                      const Text(
                        'Approvals, reminders and shift updates will appear here.',
                        textAlign: TextAlign.center,
                      ),
                  ],
                ),
              for (int i = 0; i < visible.length; i++) ...[
                if (!docs &&
                    (i == 0 || group(visible[i]) != group(visible[i - 1])))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(group(visible[i])),
                  ),
                tile(visible[i]),
                const SizedBox(height: 6),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget tile(CentreRow row) {
    final unread = !docs && row['read_at'] == null;
    final date = DateTime.parse(row['created_at']).toLocal();
    final (icon, color) = switch (row['target']) {
      'leave' => (Icons.event_available, attendanceSuccess),
      'expense' => (Icons.receipt_long, Colors.lightBlue),
      'visit' => (Icons.place_outlined, FirstRunColors.purple),
      'attendance' => (Icons.schedule, attendanceOrange),
      _ => (Icons.description_outlined, FirstRunColors.blue),
    };
    return AttendanceCard(
      padding: EdgeInsets.zero,
      color: unread ? const Color(0xffedf1ff) : Colors.white,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 11),
        leading: Container(
          decoration: BoxDecoration(
            color: color.withValues(alpha: .10),
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.all(9),
          child: Icon(icon, size: 20, color: color),
        ),
        title: Text(
          row['title'],
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
        subtitle: Text(
          docs
              ? [
                  row['clerk_user_id'] == null ? 'Company' : 'Personal',
                  DateFormat.yMMMd().format(date),
                  ?row['status'],
                ].join(' · ')
              : row['body'],
          style: const TextStyle(fontSize: 12),
        ),
        trailing: docs
            ? IconButton(
                tooltip: 'Download',
                icon: const Icon(Icons.download_outlined),
                onPressed: () => act(() => file(row, save: true)),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    (DateUtils.isSameDay(date, DateTime.now())
                            ? DateFormat.Hm()
                            : DateFormat.MMMd())
                        .format(date),
                    style: const TextStyle(fontSize: 11),
                  ),
                  if (unread)
                    const Icon(
                      Icons.circle,
                      size: 8,
                      color: FirstRunColors.blue,
                    ),
                ],
              ),
        onTap: () => act(() => docs ? file(row) : read(row)),
      ),
    );
  }
}

Future<void> _save(CentreRow row, Uint8List bytes) async {
  final ext = (row['object_path'] as String).split('.').last;
  final title = (row['title'] as String)
      .replaceAll(RegExp(r'[^\w .-]'), '_')
      .replaceFirst(RegExp(r'\.[a-zA-Z]{3,4}$'), '');
  await FileSaver.instance.saveAs(
    name: title,
    bytes: bytes,
    fileExtension: ext,
    mimeType: ext == 'pdf' ? MimeType.pdf : MimeType.custom,
    customMimeType: ext == 'pdf'
        ? null
        : 'image/${ext == 'jpg' ? 'jpeg' : ext}',
  );
}

class _Viewer extends StatefulWidget {
  const _Viewer(this.row, this.bytes);
  final CentreRow row;
  final Uint8List bytes;
  @override
  State<_Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<_Viewer> {
  PdfControllerPinch? pdf;
  int page = 1, total = 0;
  bool error = false;
  @override
  void initState() {
    super.initState();
    if (widget.row['object_path'].endsWith('.pdf')) {
      pdf = PdfControllerPinch(document: PdfDocument.openData(widget.bytes));
    }
  }

  @override
  void dispose() {
    pdf?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const duration = Duration(milliseconds: 240);
    const unavailable = Center(
      child: Text('Preview unavailable. Try downloading the file.'),
    );
    return Scaffold(
      backgroundColor: attendanceBackground,
      appBar: AppBar(
        title: Text(widget.row['title']),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Download',
            onPressed: () async {
              try {
                await _save(widget.row, widget.bytes);
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Could not save file.')),
                  );
                }
              }
            },
            icon: const Icon(Icons.download_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: error
                  ? unavailable
                  : pdf == null
                  ? InteractiveViewer(
                      child: Center(
                        child: Image.memory(
                          widget.bytes,
                          errorBuilder: (_, _, _) => unavailable,
                        ),
                      ),
                    )
                  : PdfViewPinch(
                      controller: pdf!,
                      onDocumentLoaded: (doc) {
                        if (mounted) setState(() => total = doc.pagesCount);
                      },
                      onDocumentError: (_) {
                        if (mounted) setState(() => error = true);
                      },
                      onPageChanged: (n) {
                        if (mounted) setState(() => page = n);
                      },
                    ),
            ),
            if (total > 0)
              Container(
                margin: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: FirstRunColors.ink,
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      color: Colors.white,
                      disabledColor: Colors.grey,
                      onPressed: page == 1
                          ? null
                          : () => pdf!.previousPage(
                              duration: duration,
                              curve: Curves.easeOut,
                            ),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Text(
                      '$page / $total',
                      style: const TextStyle(color: Colors.white),
                    ),
                    IconButton(
                      color: Colors.white,
                      disabledColor: Colors.grey,
                      onPressed: page >= total
                          ? null
                          : () => pdf!.nextPage(
                              duration: duration,
                              curve: Curves.easeOut,
                            ),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
