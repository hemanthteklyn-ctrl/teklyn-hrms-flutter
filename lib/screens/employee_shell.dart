import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../config/app_router.dart';
import '../controllers/attendance_controller.dart';
import '../controllers/first_run_controller.dart';
import '../controllers/journey_controller.dart';
import '../l10n/generated/app_localizations.dart';
import '../services/attendance_service.dart';

enum EmployeeTab {
  home(AppRoutes.home, Icons.home_outlined, Icons.home_rounded),
  attendance(
    '/attendance',
    Icons.access_time_outlined,
    Icons.access_time_filled_rounded,
  ),
  visits('/visits', Icons.location_on_outlined, Icons.location_on_rounded),
  requests('/requests', Icons.description_outlined, Icons.description_rounded),
  profile('/profile', Icons.person_outline_rounded, Icons.person_rounded);

  const EmployeeTab(this.path, this.icon, this.selectedIcon);

  final String path;
  final IconData icon;
  final IconData selectedIcon;

  String label(AppLocalizations copy) => switch (this) {
    home => copy.homeTab,
    attendance => copy.attendanceTab,
    visits => copy.visitsTab,
    requests => copy.requestsTab,
    profile => copy.profileTab,
  };
}

T? _readOptional<T>(BuildContext context) {
  try {
    return context.read<T>();
  } on ProviderNotFoundException {
    return null;
  }
}

class EmployeeShell extends StatelessWidget {
  const EmployeeShell({super.key, required this.navigation});

  final StatefulNavigationShell navigation;

  @override
  Widget build(BuildContext context) {
    final member = context.select((FirstRunController flow) => flow.membership);
    final scaffold = _ShellScaffold(navigation: navigation);
    if (member == null) return scaffold;
    final attendanceService = _readOptional<AttendanceService>(context);
    if (attendanceService == null) return scaffold;
    final journey = _readOptional<JourneyController>(context);
    return ChangeNotifierProvider<AttendanceController>(
      key: ValueKey((member.workspaceId, member.clerkUserId)),
      create: (_) => AttendanceController(
        attendanceService,
        member,
        onMutation: journey?.attendanceChanged,
      )..load(),
      child: _ShellLifecycleObserver(child: scaffold),
    );
  }
}

class _ShellScaffold extends StatelessWidget {
  const _ShellScaffold({required this.navigation});

  final StatefulNavigationShell navigation;

  @override
  Widget build(BuildContext context) {
    final copy = AppLocalizations.of(context);
    return Scaffold(
      body: navigation,
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigation.currentIndex,
        onDestinationSelected: (index) => navigation.goBranch(
          index,
          initialLocation: index == navigation.currentIndex,
        ),
        destinations: [
          for (final tab in EmployeeTab.values)
            NavigationDestination(
              key: ValueKey(tab),
              icon: Icon(tab.icon),
              selectedIcon: Icon(tab.selectedIcon),
              label: tab.label(copy),
            ),
        ],
      ),
    );
  }
}

class _ShellLifecycleObserver extends StatefulWidget {
  const _ShellLifecycleObserver({required this.child});

  final Widget child;

  @override
  State<_ShellLifecycleObserver> createState() =>
      _ShellLifecycleObserverState();
}

class _ShellLifecycleObserverState extends State<_ShellLifecycleObserver>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final controller = context.read<AttendanceController>();
      if (!controller.updating) unawaited(controller.load());
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class EmployeeTabPlaceholder extends StatelessWidget {
  const EmployeeTabPlaceholder({super.key, required this.tab});

  final EmployeeTab tab;

  @override
  Widget build(BuildContext context) {
    final copy = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tab.label(copy))),
      body: Center(child: Text(copy.tabComingSoon)),
    );
  }
}
