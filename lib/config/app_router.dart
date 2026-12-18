import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../controllers/first_run_controller.dart';
import '../controllers/login_controller.dart';
import '../screens/attendance/attendance_history_page.dart';
import '../screens/attendance_home_page.dart';
import '../screens/device_setup_page.dart';
import '../screens/employee_shell.dart';
import '../screens/employee_profile_page.dart';
import '../screens/employee_inbox.dart';
import '../screens/field/customer_detail_page.dart';
import '../screens/field/customer_form_page.dart';
import '../screens/field/customers_page.dart';
import '../screens/field/field_components.dart';
import '../screens/field/visit_page.dart';
import '../screens/first_run/language_page.dart';
import '../screens/first_run/onboarding_page.dart';
import '../screens/first_run/splash_page.dart';
import '../screens/first_run/workspace_access_page.dart';
import '../screens/first_run/workspace_page.dart';
import '../screens/first_run/workspace_scanner_page.dart';
import '../screens/forgot_password_page.dart';
import '../screens/journey/journey_page.dart';
import '../screens/login_page.dart';
import '../screens/registration_page.dart';
import '../screens/requests/requests_page.dart';
import '../services/forgot_password_service.dart';
import '../services/registration_service.dart';

abstract final class AppRoutes {
  static const String splash = '/';
  static const String language = '/language';
  static const String onboarding = '/onboarding';
  static const String workspace = '/join-workspace';
  static const String scanWorkspace = '$workspace/scan';
  static const String workspaceAccess = '/workspace-access';
  static const String login = '/login';
  static const String register = '/register';
  static const String forgotPassword = '/forgot-password';
  static const String setupPermissions = '/setup/permissions';
  static const String setupBattery = '/setup/battery';
  static const String setupDone = '/setup/all-set';
  static const notifications = '/profile/notifications';
  static const String home = '/home';
  static const String customers = '/visits/customers';
  static const String newCustomer = '$customers/new';
  static const String visitHistory = '/visits/history';
  static String customer(String id, {bool saved = false}) =>
      '$customers/${Uri.encodeComponent(id)}${saved ? '?saved=1' : ''}';
  static String visit(String id) => '$visitHistory/${Uri.encodeComponent(id)}';
  static String visitHistoryFor(String customer) => Uri(
    path: visitHistory,
    queryParameters: {'customer': customer},
  ).toString();
}

GoRouter createAppRouter({
  required LoginController loginController,
  required FirstRunController firstRun,
  RegistrationService? registrationService,
  ForgotPasswordService? forgotPasswordService,
}) {
  final root = GlobalKey<NavigatorState>();
  return GoRouter(
    navigatorKey: root,
    initialLocation: AppRoutes.splash,
    refreshListenable: Listenable.merge([loginController, firstRun]),
    redirect: (context, state) {
      final location = state.matchedLocation;
      final isAuthRoute =
          location == AppRoutes.login ||
          location == AppRoutes.register ||
          location == AppRoutes.forgotPassword;
      final isSetupRoute =
          location == AppRoutes.setupPermissions ||
          location == AppRoutes.setupBattery ||
          location == AppRoutes.setupDone;

      final String destination;
      if (!firstRun.ready) {
        destination = AppRoutes.splash;
      } else if (firstRun.language == null) {
        destination = AppRoutes.language;
      } else if (!firstRun.completedOnboarding) {
        destination = AppRoutes.onboarding;
      } else if (firstRun.workspaceId == null) {
        destination = location == AppRoutes.scanWorkspace
            ? location
            : AppRoutes.workspace;
      } else if (!loginController.isAuthenticated) {
        destination = isAuthRoute ? location : AppRoutes.login;
      } else if (firstRun.access != WorkspaceAccess.allowed) {
        destination = AppRoutes.workspaceAccess;
      } else if (!firstRun.deviceSetupComplete &&
          !(firstRun.canReviewJourney &&
              (location == EmployeeTab.visits.path ||
                  location.startsWith('${EmployeeTab.visits.path}/')))) {
        destination = isSetupRoute ? location : AppRoutes.setupPermissions;
      } else {
        final isEmployeeRoute = EmployeeTab.values.any(
          (tab) => location == tab.path || location.startsWith('${tab.path}/'),
        );
        destination = isEmployeeRoute ? location : AppRoutes.home;
      }
      return destination == location ? null : destination;
    },
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        builder: (context, state) => const SplashPage(),
      ),
      GoRoute(
        path: AppRoutes.language,
        builder: (context, state) => const LanguagePage(),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (context, state) => const OnboardingPage(),
      ),
      GoRoute(
        path: AppRoutes.workspace,
        builder: (context, state) => const WorkspacePage(),
        routes: [
          GoRoute(
            path: 'scan',
            builder: (context, state) => const WorkspaceScannerPage(),
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.workspaceAccess,
        builder: (context, state) => const WorkspaceAccessPage(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginPage(),
      ),
      GoRoute(
        path: AppRoutes.register,
        builder: (context, state) =>
            RegistrationPage(registrationService: registrationService),
      ),
      GoRoute(
        path: AppRoutes.forgotPassword,
        builder: (context, state) => ForgotPasswordPage(
          service: forgotPasswordService,
          initialEmail: state.extra is String ? state.extra as String : null,
        ),
      ),
      GoRoute(
        path: AppRoutes.setupPermissions,
        builder: (context, state) =>
            const DeviceSetupPage(step: DeviceSetupStep.checklist),
      ),
      GoRoute(
        path: AppRoutes.setupBattery,
        builder: (context, state) =>
            const DeviceSetupPage(step: DeviceSetupStep.battery),
      ),
      GoRoute(
        path: AppRoutes.setupDone,
        builder: (context, state) =>
            const DeviceSetupPage(step: DeviceSetupStep.done),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigation) =>
            EmployeeShell(navigation: navigation),
        branches: [
          for (final tab in EmployeeTab.values)
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: tab.path,
                  builder: (context, state) => switch (tab) {
                    EmployeeTab.home => const AttendanceHomePage(),
                    EmployeeTab.attendance => const AttendanceHistoryPage(),
                    EmployeeTab.visits => JourneyPage(
                      initialDate: DateTime.tryParse(
                        state.uri.queryParameters['date'] ?? '',
                      ),
                    ),
                    EmployeeTab.profile => fieldScope(
                      context,
                      (member) => EmployeeProfilePage(member: member),
                    ),
                    EmployeeTab.requests => fieldScope(
                      context,
                      (member) => RequestsPage(
                        member: member,
                        expenses:
                            state.uri.queryParameters['tab'] == 'expenses',
                      ),
                    ),
                  },
                  routes: tab == EmployeeTab.profile
                      ? [
                          GoRoute(
                            path: 'notifications',
                            parentNavigatorKey: root,
                            builder: (context, state) => fieldScope(
                              context,
                              (member) => EmployeeInbox(member: member),
                            ),
                          ),
                        ]
                      : tab == EmployeeTab.visits
                      ? [
                          GoRoute(
                            path: 'customers',
                            builder: (context, state) => fieldScope(
                              context,
                              (member) => CustomersPage(member: member),
                            ),
                            routes: [
                              GoRoute(
                                path: 'new',
                                parentNavigatorKey: root,
                                builder: (context, state) => fieldScope(
                                  context,
                                  (member) => CustomerFormPage(member: member),
                                ),
                              ),
                              GoRoute(
                                path: ':customerId',
                                parentNavigatorKey: root,
                                builder: (context, state) => fieldScope(
                                  context,
                                  (member) => CustomerDetailPage(
                                    member: member,
                                    customerId:
                                        state.pathParameters['customerId']!,
                                    saved:
                                        state.uri.queryParameters['saved'] ==
                                        '1',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          GoRoute(
                            path: 'history',
                            builder: (context, state) => fieldScope(
                              context,
                              (member) => VisitHistoryPage(
                                key: ValueKey(
                                  state.uri.queryParameters['customer'],
                                ),
                                member: member,
                                customerId:
                                    state.uri.queryParameters['customer'],
                              ),
                            ),
                            routes: [
                              GoRoute(
                                path: ':visitId',
                                parentNavigatorKey: root,
                                builder: (context, state) => fieldScope(
                                  context,
                                  (member) => VisitPage(
                                    member: member,
                                    visitId: state.pathParameters['visitId']!,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ]
                      : const [],
                ),
              ],
            ),
        ],
      ),
    ],
  );
}
