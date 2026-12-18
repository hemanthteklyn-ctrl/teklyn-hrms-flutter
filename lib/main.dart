import 'dart:async';

import 'package:clerk_flutter/clerk_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'config/app_router.dart';
import 'config/app_theme.dart';
import 'config/clerk_config.dart';
import 'config/env_config.dart';
import 'config/supabase_config.dart';
import 'controllers/first_run_controller.dart';
import 'controllers/journey_controller.dart';
import 'controllers/login_controller.dart';
import 'l10n/app_languages.dart';
import 'models/workspace.dart';
import 'services/attendance_device.dart';
import 'services/attendance_service.dart';
import 'services/auth_service.dart';
import 'services/device_permission_service.dart';
import 'services/field_service.dart';
import 'services/request_service.dart';
import 'services/employee_centre_service.dart';
import 'services/forgot_password_service.dart';
import 'services/journey_device.dart';
import 'services/journey_store.dart';
import 'services/local_prefs_service.dart';
import 'services/profile_sync_service.dart';
import 'services/registration_service.dart';
import 'services/workspace_service.dart';
import 'widgets/supabase_clerk_initializer.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SignInStartup(initialize: _initializeSignIn));
}

Future<String?> _initializeSignIn() async {
  await ClerkConfig.initialize();
  return ClerkConfig.isInitialized
      ? null
      : ClerkConfig.initializationError ?? ClerkConfig.connectionMessage;
}

class SignInStartup extends StatefulWidget {
  const SignInStartup({super.key, required this.initialize});

  final Future<String?> Function() initialize;

  @override
  State<SignInStartup> createState() => _StartupState();
}

class _StartupState extends State<SignInStartup> {
  Timer? _deadline;
  bool _pending = false;
  bool _retryQueued = false;
  bool _ready = false;
  String? _message;

  void _start() {
    _deadline?.cancel();
    // The deadline changes the UI only. Keep listening for a late success.
    _deadline = Timer(const Duration(seconds: 12), () {
      debugPrint('[SignInStartup] UI timeout, SDK still pending');
      setState(() => _message = ClerkConfig.connectionMessage);
    });
    if (_pending) {
      _retryQueued = true;
      return;
    }
    _pending = true;
    unawaited(_run());
  }

  Future<void> _run() async {
    String? error;
    try {
      error = await widget.initialize();
    } catch (_) {
      error = ClerkConfig.connectionMessage;
    }
    if (!mounted) return;
    _deadline?.cancel();
    _pending = false;
    final retry = _retryQueued;
    _retryQueued = false;
    if (error != null && retry) {
      // Consume one Retry tap after the previous owner has released Clerk.
      setState(() => _message = null);
      _start();
      return;
    }
    setState(() {
      _ready = error == null;
      _message = error;
    });
  }

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _deadline?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return const AttendancePocApp();
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: _message != null
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_message!, textAlign: TextAlign.center),
                      FilledButton(
                        onPressed: () {
                          if (_message == null) return;
                          setState(() => _message = null);
                          _start();
                        },
                        child: const Text('Retry'),
                      ),
                    ],
                  )
                : const CircularProgressIndicator(
                    semanticsLabel: 'Starting Teklyn HR',
                  ),
          ),
        ),
      ),
    );
  }
}

/// App root for the first-run flow, Clerk authentication and employee routes.
class AttendancePocApp extends StatefulWidget {
  const AttendancePocApp({
    super.key,
    this.authService,
    this.prefsService,
    this.registrationService,
    this.forgotPasswordService,
    this.profileSyncService,
    this.clerkAuthState,
    this.workspaceService,
    this.devicePermissionService,
    this.attendanceService,
    this.attendanceDevice,
    this.journeyStore,
    this.journeyDevice,
    this.fieldService,
    this.requestService,
    this.employeeCentreService,
  });

  final AuthService? authService;
  final LocalPrefsService? prefsService;
  final RegistrationService? registrationService;
  final ForgotPasswordService? forgotPasswordService;
  final ProfileSyncService? profileSyncService;
  final ClerkAuthState? clerkAuthState;
  final WorkspaceService? workspaceService;
  final DevicePermissionService? devicePermissionService;
  final AttendanceService? attendanceService;
  final AttendanceDevice? attendanceDevice;
  final JourneyStore? journeyStore;
  final JourneyDevice? journeyDevice;
  final FieldService? fieldService;
  final RequestService? requestService;
  final EmployeeCentreService? employeeCentreService;

  @override
  State<AttendancePocApp> createState() => _AttendancePocAppState();
}

class _AttendancePocAppState extends State<AttendancePocApp>
    with WidgetsBindingObserver {
  late final GoRouter _router;
  late final LoginController _loginController;
  late final FirstRunController _firstRun;
  late final WorkspaceService _workspaces;
  late final DevicePermissionService _permissions;
  late final JourneyController _journey;
  bool _journeySetupReady = false;

  bool get _useSupabase =>
      widget.profileSyncService == null ||
      widget.workspaceService == null ||
      widget.attendanceService == null;

  @override
  void initState() {
    super.initState();
    final prefs = widget.prefsService ?? const LocalPrefsService();
    _workspaces = widget.workspaceService ?? const WorkspaceService();
    _loginController = LoginController(
      authService: widget.authService,
      prefsService: prefs,
      profileSyncService: widget.profileSyncService,
    );
    _permissions =
        widget.devicePermissionService ?? const DevicePermissionService();
    _firstRun = FirstRunController(
      prefs,
      _workspaces,
      _loginController,
      _permissions,
    );
    _journey = JourneyController(
      widget.attendanceService ?? const AttendanceService(),
      widget.journeyStore ?? SecureJourneyStore(),
      widget.journeyDevice ?? const JourneyDevice(),
    );
    if (EnvConfig.isSupabaseConfigured || widget.journeyStore != null) {
      _firstRun.addListener(_bindJourney);
    }
    _router = createAppRouter(
      loginController: _loginController,
      firstRun: _firstRun,
      registrationService: widget.registrationService,
      forgotPasswordService: widget.forgotPasswordService,
    );
    if (_useSupabase &&
        widget.clerkAuthState == null &&
        ClerkConfig.authStateOrNull == null &&
        EnvConfig.isSupabaseConfigured) {
      unawaited(SupabaseConfig.initialize());
    }
    unawaited(_firstRun.initialize());
    WidgetsBinding.instance.addObserver(this);
  }

  void _bindJourney() {
    final verified = _firstRun.membership;
    final user = _loginController.authenticatedUser;
    final workspace = _firstRun.workspaceId;
    final offline =
        _firstRun.access == WorkspaceAccess.unavailable &&
            !_loginController.isSigningOut &&
            user != null &&
            workspace != null
        ? WorkspaceMembership(workspaceId: workspace, clerkUserId: user.id)
        : null;
    _journey.bind(verified ?? offline, verified: verified != null);
    final setupReady = _firstRun.deviceSetupComplete;
    if (setupReady && !_journeySetupReady && verified != null) {
      unawaited(_journey.refresh());
    }
    _journeySetupReady = setupReady;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_firstRun.recheckDeviceSetup());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router.dispose();
    _firstRun.removeListener(_bindJourney);
    _journey.dispose();
    _firstRun.dispose();
    _loginController.dispose();
    if (widget.clerkAuthState == null && ClerkConfig.isInitialized) {
      ClerkConfig.dispose();
    }
    if (_useSupabase && SupabaseConfig.isInitialized) {
      SupabaseConfig.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = MultiProvider(
      providers: [
        ChangeNotifierProvider<LoginController>.value(value: _loginController),
        ChangeNotifierProvider<FirstRunController>.value(value: _firstRun),
        ChangeNotifierProvider<JourneyController>.value(value: _journey),
        Provider<WorkspaceService>.value(value: _workspaces),
        Provider<DevicePermissionService>.value(value: _permissions),
        Provider<FieldService>.value(
          value: widget.fieldService ?? const FieldService(),
        ),
        Provider<EmployeeCentreService>.value(
          value: widget.employeeCentreService ?? const EmployeeCentreService(),
        ),
        Provider<RequestService>.value(
          value: widget.requestService ?? const RequestService(),
        ),
        Provider<AttendanceService>.value(
          value: widget.attendanceService ?? const AttendanceService(),
        ),
        Provider<AttendanceDevice>.value(
          value: widget.attendanceDevice ?? const AttendanceDevice(),
        ),
      ],
      child: Selector<FirstRunController, String?>(
        selector: (_, flow) => flow.language,
        builder: (context, language, _) => MaterialApp.router(
          title: 'Teklyn HR',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          // The supplied employee surfaces and illustrations use a light palette.
          themeMode: ThemeMode.light,
          routerConfig: _router,
          locale: Locale(language ?? 'en'),
          supportedLocales: appLanguages.map((language) => language.locale),
          localizationsDelegates: const [
            AppCopyDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
        ),
      ),
    );

    final authState = widget.clerkAuthState ?? ClerkConfig.authStateOrNull;
    if (authState != null) {
      return ClerkAuth(
        authState: authState,
        child: SupabaseClerkInitializer(
          enableSupabaseInit: _useSupabase,
          child: app,
        ),
      );
    }

    return app;
  }
}
