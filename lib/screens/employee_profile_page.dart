import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_router.dart';
import '../controllers/attendance_controller.dart';
import '../controllers/journey_controller.dart';
import '../controllers/login_controller.dart';
import '../models/attendance_history.dart';
import '../models/workspace.dart';
import '../services/attendance_service.dart';
import '../services/employee_centre_service.dart';
import '../widgets/first_run_components.dart';
import 'attendance/attendance_components.dart';
import 'attendance/attendance_history_page.dart';
import 'employee_inbox.dart';

Future<T?> _open<T>(BuildContext context, Widget page) => Navigator.of(
  context,
  rootNavigator: true,
).push<T>(MaterialPageRoute(builder: (_) => page));
const _blue = FirstRunColors.blue;
void _notice(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));

class EmployeeProfilePage extends StatefulWidget {
  const EmployeeProfilePage({super.key, required this.member});
  final WorkspaceMembership member;
  @override
  State<EmployeeProfilePage> createState() => _ProfileState();
}

class _ProfileState extends State<EmployeeProfilePage> {
  late final service = context.read<EmployeeCentreService>();
  CentreRow? data;
  AttendanceMonth? month;
  Uint8List? avatar;
  bool failed = false;
  int generation = 0;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final current = ++generation;
    final attendance = context.read<AttendanceService>();
    await Future.wait([
      () async {
        try {
          final result = await service.overview(widget.member);
          if (!mounted || current != generation) return;
          setState(() {
            data = result;
            failed = false;
            avatar = null;
          });
          final path = result['details']?['avatar'];
          if (path != null) {
            final image = await service.download(
              widget.member,
              path,
              avatar: true,
            );
            if (mounted && current == generation) {
              setState(() => avatar = image);
            }
          }
        } catch (_) {
          if (mounted && current == generation) setState(() => failed = true);
        }
      }(),
      () async {
        try {
          final result = await attendance.month(widget.member);
          if (mounted && current == generation) setState(() => month = result);
        } catch (_) {
          if (mounted && current == generation) setState(() => month = null);
        }
      }(),
    ]);
  }

  Future<void> logout(LoginController login) async {
    final journey = context.read<JourneyController>();
    final session = context.read<AttendanceController>().data?.session;
    final active =
        journey.context?.session != null ||
        (session != null && session.checkedOutAt == null);
    final queued = journey.pendingCount;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.logout, color: Colors.red),
        title: const Text('Log out of Teklyn HR?'),
        content: Text(
          [
            if (active)
              'You’re checked in. Logging out stops tracking and leaves your shift open. Check out first to complete your day.'
            else
              'Logging out stops tracking on this device. It won’t check you out.',
            if (queued > 0)
              '$queued unsynced location points will stay encrypted on this device and retry when you sign back into this workspace.'
            else
              'Any unsynced points stay on this device until you sign back in.',
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm_logout'),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    await login.signOut();
    if (mounted && login.errorMessage != null) {
      _notice(context, login.errorMessage!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final login = context.watch<LoginController>();
    final user = login.authenticatedUser;
    if (user == null) return const SizedBox.shrink();
    final synced = login.syncedProfile;
    final details = <String, dynamic>{
      'mobile': user.phoneNumber,
      ...?data?['details'] as CentreRow?,
    };
    final info = <String, String?>{
      'Full name': synced?.fullName ?? user.displayName,
      'Employee ID': details['employee_number'] ?? user.employeeId,
      'Designation': details['job_title'],
      'Department':
          details['department'] ?? synced?.department ?? user.department,
      'Reporting manager': details['manager'],
      'Date of joining': details['joined_on'],
      'Work email': synced?.email ?? user.email,
    };
    final present =
        (month?.count(AttendanceStatus.present) ?? 0) +
        (month?.count(AttendanceStatus.late) ?? 0);
    final expected = present + (month?.count(AttendanceStatus.absent) ?? 0);
    final syncError = login.profileSyncError ?? login.supabaseConfigError;
    return Scaffold(
      backgroundColor: attendanceBackground,
      body: RefreshIndicator(
        onRefresh: load,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Stack(
            children: [
              Container(
                height: 230,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [_blue, FirstRunColors.purple],
                  ),
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Profile',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 23,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Refresh profile',
                            onPressed: load,
                            icon: const Icon(
                              Icons.refresh,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      AttendanceCard(
                        child: Column(
                          children: [
                            _avatar(avatar, user.initials),
                            const SizedBox(height: 8),
                            Text(
                              info['Full name']!,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              [
                                info['Designation'] ?? info['Department'],
                                info['Employee ID'],
                              ].nonNulls.join(' · '),
                              style: const TextStyle(
                                color: FirstRunColors.secondary,
                              ),
                            ),
                            const Divider(height: 24),
                            Row(
                              children: [
                                for (final item in [
                                  (
                                    expected == 0
                                        ? '—'
                                        : '${(100 * present / expected).round()}%',
                                    'Attendance',
                                  ),
                                  (
                                    data?['visits']?.toString() ?? '—',
                                    'Visits',
                                  ),
                                  (
                                    data?['leave']?.toString() ?? '—',
                                    'Leave left',
                                  ),
                                ])
                                  Expanded(
                                    child: Column(
                                      children: [
                                        Text(
                                          item.$1,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 17,
                                          ),
                                        ),
                                        Text(
                                          item.$2,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: FirstRunColors.secondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      AttendanceCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            _menu(
                              Icons.person_outline,
                              'Personal details',
                              () async {
                                await _open<void>(
                                  context,
                                  _Personal(
                                    widget.member,
                                    info,
                                    details,
                                    avatar,
                                    user.initials,
                                    data != null,
                                  ),
                                );
                                if (mounted) await load();
                              },
                            ),
                            _menu(
                              Icons.folder_outlined,
                              'Documents',
                              () => _open<void>(
                                context,
                                EmployeeInbox(
                                  member: widget.member,
                                  documents: true,
                                ),
                              ),
                              data == null
                                  ? ''
                                  : '${data!['documents']} ${data!['documents'] == 1 ? 'file' : 'files'}',
                            ),
                            _menu(
                              Icons.calendar_month_outlined,
                              'Shift & holidays',
                              () async {
                                if (month == null) await load();
                                if (!context.mounted) return;
                                if (month == null) {
                                  _notice(
                                    context,
                                    'Shift information unavailable. Try again.',
                                  );
                                  return;
                                }
                                await _open<void>(
                                  context,
                                  ShiftsPage(data: month!),
                                );
                              },
                              month?.shift?.name ?? '',
                            ),
                            _menu(
                              Icons.notifications_none,
                              'Notifications',
                              () async {
                                await context.push(AppRoutes.notifications);
                                if (mounted) await load();
                              },
                              (data?['unread'] ?? 0) > 0
                                  ? '${data!['unread']} new'
                                  : '',
                            ),
                            _menu(
                              Icons.help_outline,
                              'Help & support',
                              () => _open<void>(
                                context,
                                _Help(data?['support'] ?? <String, dynamic>{}),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      AttendanceCard(
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          key: const ValueKey('home_sign_out_btn'),
                          leading: const Icon(Icons.logout, color: Colors.red),
                          title: const Text(
                            'Log out',
                            style: TextStyle(
                              color: Colors.red,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onTap: login.isBusy ? null : () => logout(login),
                        ),
                      ),
                      if (failed)
                        TextButton(
                          onPressed: load,
                          child: const Text(
                            'Couldn’t load all profile data. Retry',
                          ),
                        ),
                      if (syncError != null) ...[
                        Text(syncError),
                        if (login.isSupabaseConfigured)
                          TextButton(
                            key: const ValueKey('retry_profile_sync_btn'),
                            onPressed: login.isBusy
                                ? null
                                : login.syncProfileNow,
                            child: const Text('Retry Supabase Sync'),
                          ),
                      ],
                      if (login.isSyncingProfile)
                        const LinearProgressIndicator(),
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 12,
                          children: [
                            for (final label in [
                              'Clerk Session Active',
                              if (synced != null) 'Supabase Profile Synced',
                            ])
                              Text(
                                label,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: FirstRunColors.secondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _menu(
    IconData icon,
    String title,
    VoidCallback tap, [
    String extra = '',
  ]) => ListTile(
    leading: CircleAvatar(
      radius: 17,
      backgroundColor: attendanceBackground,
      child: Icon(icon, size: 17, color: FirstRunColors.secondary),
    ),
    title: Text(
      title,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    ),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (extra.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 78),
            child: Text(
              extra,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                color: FirstRunColors.secondary,
              ),
            ),
          ),
        const Icon(Icons.chevron_right, size: 18),
      ],
    ),
    onTap: tap,
  );
}

Widget _avatar(Uint8List? image, String initials) => CircleAvatar(
  radius: 38,
  backgroundColor: const Color(0xffdfe7ff),
  foregroundImage: image == null ? null : MemoryImage(image),
  child: Text(
    initials,
    style: const TextStyle(
      color: _blue,
      fontWeight: FontWeight.w800,
      fontSize: 25,
    ),
  ),
);

class _Personal extends StatefulWidget {
  const _Personal(
    this.member,
    this.info,
    this.details,
    this.image,
    this.initials,
    this.ready,
  );
  final WorkspaceMembership member;
  final Map<String, String?> info;
  final CentreRow details;
  final Uint8List? image;
  final String initials;
  final bool ready;
  @override
  State<_Personal> createState() => _PersonalState();
}

class _PersonalState extends State<_Personal> {
  late CentreRow row = widget.details;
  Uint8List? photo;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: attendanceBackground,
    appBar: AppBar(
      title: const Text('Personal details'),
      centerTitle: true,
      actions: [
        IconButton(
          tooltip: 'Edit details',
          icon: const Icon(Icons.edit_outlined),
          onPressed: !widget.ready
              ? null
              : () async {
                  final result = await _open<(CentreRow, Uint8List?)>(
                    context,
                    _Edit(
                      widget.member,
                      row,
                      widget.info['Employee ID'],
                      widget.initials,
                      photo ?? widget.image,
                    ),
                  );
                  if (result != null && context.mounted) {
                    setState(() {
                      row = result.$1;
                      photo = result.$2;
                    });
                    _notice(context, 'Changes saved');
                  }
                },
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        section('Basic info', Map.fromEntries(widget.info.entries.take(6))),
        section('Contact', {
          'Work email': widget.info['Work email'],
          for (final key in contactLabels.keys.take(3))
            contactLabels[key]!: row[key],
        }),
        section('Emergency contact', {
          'Name': row['emergency_name'],
          'Phone': row['emergency_phone'],
        }),
        AttendanceCard(
          color: const Color(0xffedf1ff),
          child: Text(
            widget.ready
                ? 'Your work identity and employment details are managed by HR.'
                : 'Contact data unavailable. Refresh your profile before editing.',
            style: const TextStyle(color: _blue),
          ),
        ),
      ],
    ),
  );
  Widget section(String title, Map<String, String?> values) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title),
      const SizedBox(height: 8),
      AttendanceCard(
        child: Column(
          children: [
            for (final e in values.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        e.key,
                        style: const TextStyle(
                          color: FirstRunColors.secondary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        e.value ?? '—',
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 18),
    ],
  );
}

class _Edit extends StatefulWidget {
  const _Edit(
    this.member,
    this.details,
    this.number,
    this.initials,
    this.image,
  );
  final WorkspaceMembership member;
  final CentreRow details;
  final String? number;
  final String initials;
  final Uint8List? image;
  @override
  State<_Edit> createState() => _EditState();
}

class _EditState extends State<_Edit> {
  final form = GlobalKey<FormState>();
  late final fields = {
    for (final k in contactLabels.keys)
      k: TextEditingController(text: widget.details[k]),
  };
  Uint8List? photo;
  String? extension;
  bool saving = false;
  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> pick() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 960,
        maxHeight: 960,
        imageQuality: 85,
      );
      if (file == null || !mounted) return;
      final ext = file.name.split('.').last.toLowerCase();
      if (!['jpg', 'jpeg', 'png', 'webp'].contains(ext) ||
          await file.length() > 3145728) {
        throw const FormatException();
      }
      final bytes = await file.readAsBytes();
      if (mounted) {
        setState(() {
          photo = bytes;
          extension = ext;
        });
      }
    } catch (_) {
      if (mounted) _notice(context, 'Choose a JPG, PNG or WebP up to 3 MB.');
    }
  }

  Future<void> save() async {
    if (saving || !form.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      final updated = await context.read<EmployeeCentreService>().save(
        widget.member,
        fields.map(
          (k, v) => MapEntry(k, v.text.trim().isEmpty ? null : v.text.trim()),
        ),
        photo: photo,
        extension: extension,
      );
      if (mounted) Navigator.pop(context, (updated, photo ?? widget.image));
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        _notice(
          context,
          'Could not save changes. Check your details and try again.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    appBar: AppBar(title: const Text('Edit details'), centerTitle: true),
    body: SafeArea(
      child: Form(
        key: form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(19),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: _avatar(photo ?? widget.image, widget.initials)),
              TextButton(
                onPressed: saving ? null : pick,
                child: const Text('Change photo'),
              ),
              TextFormField(
                initialValue: widget.number ?? '—',
                enabled: false,
                decoration: const InputDecoration(
                  labelText: 'Employee ID',
                  suffixIcon: Icon(Icons.lock_outline),
                ),
              ),
              for (final entry in fields.entries)
                Padding(
                  padding: const EdgeInsets.only(top: 19),
                  child: TextFormField(
                    controller: entry.value,
                    enabled: !saving,
                    maxLines: entry.key == 'address' ? 3 : 1,
                    maxLength: switch (entry.key) {
                      'address' => 500,
                      'personal_email' => 254,
                      'emergency_name' => 100,
                      _ => 16,
                    },
                    decoration: InputDecoration(
                      labelText: contactLabels[entry.key],
                      counterText: '',
                      border: const OutlineInputBorder(),
                    ),
                    keyboardType: switch (entry.key) {
                      'mobile' || 'emergency_phone' => TextInputType.phone,
                      'personal_email' => TextInputType.emailAddress,
                      _ => TextInputType.text,
                    },
                    validator: (raw) {
                      final value = raw!.trim();
                      if (value.isEmpty) {
                        if (entry.key == 'emergency_name' &&
                            fields['emergency_phone']!.text.trim().isNotEmpty) {
                          return 'Enter a name';
                        }
                        if (entry.key == 'emergency_phone' &&
                            fields['emergency_name']!.text.trim().isNotEmpty) {
                          return 'Enter a phone number';
                        }
                        return null;
                      }
                      if (entry.key == 'personal_email' &&
                          !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                              .hasMatch(value)) {
                        return 'Enter a valid email';
                      }
                      if ((entry.key == 'mobile' ||
                              entry.key == 'emergency_phone') &&
                          !RegExp(r'^\+?[0-9]{8,15}$').hasMatch(value)) {
                        return 'Use 8–15 digits, optionally starting with +';
                      }
                      return null;
                    },
                  ),
                ),
              const SizedBox(height: 24),
              FirstRunButton(
                label: 'Save changes',
                showArrow: false,
                loading: saving,
                onPressed: save,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Help extends StatefulWidget {
  const _Help(this.contacts);
  final CentreRow contacts;
  @override
  State<_Help> createState() => _HelpState();
}

class _HelpState extends State<_Help> {
  String search = '';
  static const faq = {
    'Why was my check-in marked late?': 'Check your shift start and grace period in Shift & holidays. Open the day in Attendance to request regularisation.',
    'How does location tracking work?': 'Tracking follows your workspace rules while checked in. Open Visits to see your route and any interruptions.',
    'Can I check in without internet?': 'Check-in needs server confirmation. After check-in, offline journey points sync when you reconnect.',
    'How are mileage claims calculated?': 'Eligible recorded distance for a completed workday is multiplied by your workspace vehicle rate.',
    'How do I change my shift?': 'Contact HR to update your assigned shift.',
  };
  Widget action(String key, String label, IconData icon) {
    final uri = supportUri(key, widget.contacts[key]);
    return AttendanceCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        enabled: uri != null,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 17,
              backgroundColor: key == 'phone'
                  ? FirstRunColors.successSurface
                  : const Color(0xffedf1ff),
              child: Icon(
                icon,
                size: 18,
                color: key == 'phone' ? attendanceSuccess : _blue,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        subtitle: Text(
          uri == null
              ? 'Not configured'
              : key == 'phone'
              ? widget.contacts['hours'] ?? widget.contacts[key]
              : key == 'email'
              ? widget.contacts[key]
              : 'Open HR chat',
        ),
        onTap: uri == null
            ? null
            : () async {
                try {
                  if (await launchUrl(
                    uri,
                    mode: LaunchMode.externalApplication,
                  )) {
                    return;
                  }
                } catch (_) {}
                if (mounted) {
                  _notice(context, 'No app available to open this contact.');
                }
              },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = faq.entries
        .where((e) => '${e.key} ${e.value}'.toLowerCase().contains(search))
        .toList();
    return Scaffold(
      backgroundColor: attendanceBackground,
      appBar: AppBar(title: const Text('Help & support'), centerTitle: true),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search help articles',
                filled: true,
                fillColor: Colors.white,
              ),
              onChanged: (s) => setState(() => search = s.toLowerCase().trim()),
            ),
            const SizedBox(height: 18),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: action(
                    'chat_url',
                    'Chat with HR',
                    Icons.chat_outlined,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: action('phone', 'Call support', Icons.phone_outlined),
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Text(
                'Frequently asked',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            if (items.isEmpty)
              const Text('No matching articles')
            else
              AttendanceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final e in items)
                      ExpansionTile(
                        key: ValueKey(e.key),
                        title: Text(
                          e.key,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        childrenPadding: const EdgeInsets.all(16),
                        children: [Text(e.value)],
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 22),
            action('email', 'Raise a ticket', Icons.add),
          ],
        ),
      ),
    );
  }
}
