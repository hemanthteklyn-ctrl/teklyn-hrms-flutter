import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../config/app_router.dart';
import '../controllers/first_run_controller.dart';
import '../services/device_permission_service.dart';
import '../widgets/employee_auth_components.dart';
import '../widgets/first_run_components.dart';

enum DeviceSetupStep { checklist, battery, done }

class DeviceSetupPage extends StatefulWidget {
  const DeviceSetupPage({super.key, required this.step});

  final DeviceSetupStep step;

  @override
  State<DeviceSetupPage> createState() => _DeviceSetupPageState();
}

class _DeviceSetupPageState extends State<DeviceSetupPage>
    with WidgetsBindingObserver {
  Map<SetupPermission, SetupPermissionStatus> _statuses = {};
  SetupPermission? _requesting;
  final _requested = <SetupPermission>{};
  bool _loading = true;
  bool _openingSettings = false;
  String? _error;
  int _read = 0;

  DevicePermissionService get _service =>
      context.read<DevicePermissionService>();

  bool get _trackingPermissionsReady =>
      !_service.isAndroid ||
      SetupPermission.values
          .where((permission) => permission != SetupPermission.battery)
          .every(
            (permission) =>
                _statuses[permission] == SetupPermissionStatus.allowed,
          );

  bool get _batteryReady =>
      _statuses[SetupPermission.battery] == SetupPermissionStatus.allowed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_checkOnEntry());
    });
  }

  Future<void> _checkOnEntry() async {
    await _refresh();
    if (!mounted ||
        !_service.isAndroid ||
        widget.step != DeviceSetupStep.checklist) {
      return;
    }
    // Foreground location also asks for precision. Background access and
    // battery exemptions may require a separate user action in Settings.
    for (final permission in const [
      SetupPermission.location,
      SetupPermission.camera,
      SetupPermission.notifications,
    ]) {
      if (!mounted || _requesting != null || _loading) return;
      if (_statuses[permission] == SetupPermissionStatus.request) {
        await _ask(permission);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final request = ++_read;
    setState(() => _loading = true);
    try {
      final statuses = await _service.readStatuses();
      if (!mounted || request != _read) return;
      setState(() {
        _statuses = statuses;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _read) return;
      setState(() {
        _statuses = {};
        _loading = false;
        _error = 'Couldn’t read device permissions. Check them in Settings.';
      });
    }
  }

  Future<void> _ask(SetupPermission permission) async {
    setState(() {
      _requesting = permission;
      _error = null;
    });
    try {
      if (_requested.contains(permission) &&
          _statuses[permission] == SetupPermissionStatus.request &&
          permission != SetupPermission.location) {
        if (!await _service.openSettings()) {
          throw StateError('Settings unavailable');
        }
      } else {
        await _service.request(permission);
      }
      _requested.add(permission);
      if (mounted) await _refresh();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Couldn’t open the permission prompt. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _requesting = null);
    }
  }

  Future<void> _openBattery() async {
    setState(() {
      _openingSettings = true;
      _error = null;
    });
    try {
      if (!await _service.openBatterySettings() && mounted) {
        setState(
          () => _error = 'Open your device Settings to review battery options.',
        );
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Couldn’t open battery settings.');
    } finally {
      if (mounted) setState(() => _openingSettings = false);
    }
  }

  void _continue() {
    if (!_trackingPermissionsReady) return;
    final showBattery = _service.supportsSetup && !_batteryReady;
    context.go(showBattery ? AppRoutes.setupBattery : AppRoutes.setupDone);
  }

  @override
  Widget build(BuildContext context) {
    final flow = context.watch<FirstRunController>();
    return switch (widget.step) {
      DeviceSetupStep.checklist => _checklist(),
      DeviceSetupStep.battery => _battery(),
      DeviceSetupStep.done => _done(flow),
    };
  }

  Widget _checklist() => FirstRunScaffold(
    footer: FirstRunButton(
      label: 'Continue',
      showArrow: false,
      onPressed: _loading || _requesting != null || !_trackingPermissionsReady
          ? null
          : _continue,
    ),
    child: ListView(
      padding: const EdgeInsets.fromLTRB(20, 15, 20, 20),
      children: [
        const Text(
          'Step 2 of 2',
          style: TextStyle(
            color: FirstRunColors.blue,
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 14),
        const _SetupTitle('Set up field tracking'),
        const SizedBox(height: 7),
        const _SetupDescription(
          'Teklyn HR needs a few permissions to record attendance and visits accurately.',
        ),
        if (_service.isAndroid && !_loading && !_trackingPermissionsReady)
          const _SetupDescription(
            'Allow location, precise location, camera and notifications to continue.',
          ),
        if (!_loading && _statuses.isEmpty)
          TextButton(onPressed: _refresh, child: const Text('Check again')),
        ..._statusNotes(),
        const SizedBox(height: 15),
        if (_loading) const LinearProgressIndicator(),
        for (final permission in SetupPermission.values)
          _permissionTile(permission),
        const SizedBox(height: 11),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFEEF2FF),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.shield_outlined, color: FirstRunColors.blue, size: 18),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Location is used during work sessions and visits. You can change permissions anytime in Settings.',
                  style: TextStyle(color: Color(0xFF3548A3), fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _permissionTile(SetupPermission permission) {
    final status = _statuses[permission];
    final allowed = status == SetupPermissionStatus.allowed;
    final canRequest =
        status == SetupPermissionStatus.request ||
        status == SetupPermissionStatus.settings;
    final settings =
        status == SetupPermissionStatus.settings ||
        (_requested.contains(permission) &&
            permission != SetupPermission.location);
    final tint = allowed ? FirstRunColors.success : FirstRunColors.blue;
    final warm = permission == SetupPermission.battery && !allowed;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: FirstRunColors.border),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              _PermissionIcon(
                icon: _permissionIcon(permission),
                color: warm ? const Color(0xFFAE560C) : tint,
                surface: warm
                    ? const Color(0xFFFFF2E3)
                    : allowed
                    ? FirstRunColors.successSurface
                    : const Color(0xFFEEF2FF),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _permissionLabel(
                        permission,
                        isAndroid: _service.isAndroid,
                      ),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      _permissionHint(permission),
                      style: const TextStyle(
                        color: FirstRunColors.secondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              if (allowed)
                const _PermissionBadge('Allowed')
              else if (canRequest)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: warm
                        ? const Color(0xFFAE560C)
                        : FirstRunColors.blue,
                    backgroundColor: warm
                        ? const Color(0xFFFFF2E3)
                        : const Color(0xFFEEF2FF),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: _requesting != null
                      ? null
                      : () {
                          if (permission == SetupPermission.battery) {
                            context.go(AppRoutes.setupBattery);
                          } else {
                            unawaited(_ask(permission));
                          }
                        },
                  child: Text(
                    _requesting == permission
                        ? 'Waiting…'
                        : warm
                        ? 'Fix'
                        : settings
                        ? 'Settings'
                        : 'Allow',
                  ),
                )
              else if (status != null)
                Text(
                  status == SetupPermissionStatus.restricted
                      ? 'Restricted'
                      : 'Unavailable',
                  style: const TextStyle(
                    fontSize: 11,
                    color: FirstRunColors.secondary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _statusNotes() => [
    if ((widget.step == DeviceSetupStep.checklist &&
            !_loading &&
            _statuses.isNotEmpty &&
            !_trackingPermissionsReady) ||
        _requested.any(
          (permission) =>
              _statuses[permission] != SetupPermissionStatus.allowed,
        )) ...[
      const SizedBox(height: 10),
      _SetupDescription(
        _service.isAndroid
            ? 'Some permissions are still off. Enable them in Settings to continue.'
            : 'Some permissions are still off. You can change them in Settings.',
      ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          onPressed: _requesting != null
              ? null
              : () async {
                  try {
                    if (!await _service.openSettings() && mounted) {
                      setState(
                        () => _error =
                            'Open the app’s permissions from device Settings.',
                      );
                    }
                  } catch (_) {
                    if (mounted) {
                      setState(() => _error = 'Couldn’t open Settings.');
                    }
                  }
                },
          child: const Text('Open settings'),
        ),
      ),
    ],
    if (_error case final error?) ...[
      const SizedBox(height: 8),
      Semantics(
        liveRegion: true,
        child: Text(error, style: const TextStyle(color: FirstRunColors.error)),
      ),
    ],
  ];

  Widget _battery() {
    final isAndroid = _service.isAndroid;
    final steps = isAndroid
        ? [
            'Open battery settings and switch to All apps if needed.',
            'Select Teklyn HR and choose Don’t optimize.',
            'Return to Teklyn HR to check the setting.',
          ]
        : [
            'Open Settings and turn off Low Power Mode under Battery.',
            'Go to General, then Background App Refresh.',
            'Turn on Background App Refresh for Teklyn HR when available.',
          ];
    final ready = _batteryReady;
    return FirstRunScaffold(
      footer: Column(
        children: [
          SizedBox(
            width: double.infinity,
            child: FirstRunButton(
              label: ready ? 'Continue' : 'Open battery settings',
              loading: _openingSettings,
              showArrow: false,
              onPressed: _loading
                  ? null
                  : ready
                  ? () => context.go(
                      _trackingPermissionsReady
                          ? AppRoutes.setupDone
                          : AppRoutes.setupPermissions,
                    )
                  : _openBattery,
            ),
          ),
          if (!_service.isAndroid)
            TextButton(
              onPressed: () => context.go(AppRoutes.setupDone),
              child: const Text('Continue without changing settings'),
            ),
        ],
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        children: [
          Row(
            children: [
              BackButton(
                onPressed: () => context.go(AppRoutes.setupPermissions),
              ),
              const Expanded(
                child: Text(
                  'Battery settings',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 48),
            ],
          ),
          const SizedBox(height: 12),
          const Center(
            child: FlowMedallion(
              icon: Icons.speed_rounded,
              color: Color(0xFFD77712),
              surface: Color(0xFFFFF2E3),
            ),
          ),
          const SizedBox(height: 16),
          const _SetupTitle('Keep tracking reliable', centered: true),
          const SizedBox(height: 8),
          const _SetupDescription(
            'Battery restrictions can interrupt tracking during an active work session.',
            centered: true,
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: FirstRunColors.quiet,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                for (var i = 0; i < steps.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 12,
                          backgroundColor: FirstRunColors.blue,
                          child: Text(
                            (i + 1).toString(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            steps[i],
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (ready)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: _PermissionBadge('Battery settings checked'),
            ),
          ..._statusNotes(),
        ],
      ),
    );
  }

  Widget _done(FirstRunController flow) {
    if (_service.isAndroid &&
        (_loading || !_trackingPermissionsReady || !_batteryReady)) {
      return _checklist();
    }
    final hasMissing = _statuses.values.any(
      (status) => status != SetupPermissionStatus.allowed,
    );
    return FirstRunScaffold(
      footer: FirstRunButton(
        label: 'Go to home',
        loading: flow.saving,
        showArrow: false,
        onPressed: _loading ? null : flow.finishDeviceSetup,
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 65, 20, 20),
        children: [
          const Center(
            child: FlowMedallion(
              icon: Icons.check_rounded,
              color: FirstRunColors.success,
              surface: FirstRunColors.successSurface,
              filled: true,
            ),
          ),
          const SizedBox(height: 18),
          const _SetupTitle('You’re all set!', centered: true),
          const SizedBox(height: 8),
          _SetupDescription(
            hasMissing
                ? 'You can start using Teklyn HR. Features that need additional access may be limited.'
                : 'Your device is ready for attendance and visits.',
            centered: true,
          ),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: FirstRunColors.quiet,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                for (final permission in SetupPermission.values)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Icon(
                          _permissionIcon(permission),
                          size: 17,
                          color: FirstRunColors.secondary,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            _permissionLabel(
                              permission,
                              isAndroid: _service.isAndroid,
                            ),
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                        if (_statuses[permission] ==
                            SetupPermissionStatus.allowed)
                          const Icon(
                            Icons.check_circle_outline,
                            color: FirstRunColors.success,
                            size: 17,
                          )
                        else
                          Text(
                            _statuses[permission] ==
                                    SetupPermissionStatus.unavailable
                                ? 'Unavailable'
                                : 'Not enabled',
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
          if (flow.saveFailed)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text(
                'Couldn’t save setup. Try again.',
                style: TextStyle(color: FirstRunColors.error),
              ),
            ),
          ..._statusNotes(),
        ],
      ),
    );
  }
}

String _permissionLabel(
  SetupPermission permission, {
  required bool isAndroid,
}) => switch (permission) {
  SetupPermission.location => 'Location — all the time',
  SetupPermission.preciseLocation => 'Precise location',
  SetupPermission.camera => 'Camera',
  SetupPermission.notifications => 'Notifications',
  SetupPermission.battery =>
    isAndroid ? 'Battery optimization' : 'Background refresh',
};

String _permissionHint(SetupPermission permission) => switch (permission) {
  SetupPermission.location => 'For tracking during an active work session.',
  SetupPermission.preciseLocation => 'For accurate check-ins and visits.',
  SetupPermission.camera => 'For check-in selfies and visit photos.',
  SetupPermission.notifications => 'For approvals, alerts and reminders.',
  SetupPermission.battery => 'Helps avoid interruptions during tracking.',
};

IconData _permissionIcon(SetupPermission permission) => switch (permission) {
  SetupPermission.location => Icons.location_on_outlined,
  SetupPermission.preciseLocation => Icons.my_location_rounded,
  SetupPermission.camera => Icons.photo_camera_outlined,
  SetupPermission.notifications => Icons.notifications_none_rounded,
  SetupPermission.battery => Icons.battery_charging_full_rounded,
};

class _PermissionIcon extends StatelessWidget {
  const _PermissionIcon({
    required this.icon,
    required this.color,
    required this.surface,
  });

  final IconData icon;
  final Color color;
  final Color surface;

  @override
  Widget build(BuildContext context) => Container(
    width: 35,
    height: 35,
    decoration: BoxDecoration(
      color: surface,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Icon(icon, color: color, size: 18),
  );
}

class _PermissionBadge extends StatelessWidget {
  const _PermissionBadge(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(
      color: FirstRunColors.successSurface,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: const TextStyle(
        fontSize: 11,
        color: FirstRunColors.success,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _SetupTitle extends StatelessWidget {
  const _SetupTitle(this.title, {this.centered = false});
  final String title;
  final bool centered;
  @override
  Widget build(BuildContext context) => Text(
    title,
    textAlign: centered ? TextAlign.center : null,
    style: const TextStyle(
      fontSize: 25,
      height: 1.18,
      fontWeight: FontWeight.w800,
      letterSpacing: -.5,
    ),
  );
}

class _SetupDescription extends StatelessWidget {
  const _SetupDescription(this.description, {this.centered = false});
  final String description;
  final bool centered;
  @override
  Widget build(BuildContext context) => Text(
    description,
    textAlign: centered ? TextAlign.center : null,
    style: const TextStyle(
      color: FirstRunColors.secondary,
      fontSize: 14,
      height: 1.4,
    ),
  );
}
