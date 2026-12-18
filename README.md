# Teklyn HR (`attendence_poc`)

Teklyn HR is a multi-platform Flutter employee attendance, field visit tracking, and HR self-service application built with **Clerk** authentication, **Supabase** (PostgreSQL, Row Level Security, `SECURITY DEFINER` RPCs, Storage, Edge Functions), and **Google Maps / Routes**.

---

## Project Overview

The application provides an employee workspace experience starting from first-run onboarding and company workspace selection through Clerk sign-in, device permission readiness, geofenced daily check-in with face-detected selfie capture, break and checkout tracking, background GPS route recording, customer field visits, leave/expense/mileage requests, and an employee profile/document/notification center.

> **Security note**: Never commit `.env.json`, `env.json`, `env.example.json` (which may hold local/project values), `android/local.properties`, `key.properties`, keystores, service-role keys, or Clerk secret keys. Only `.env.example.json` (sanitized placeholders) belongs in version control.

---

## Feature Status: Implemented vs. Under Development

### Implemented & Available in Codebase

- **First-Run, Localization & Workspace Join** ([`lib/screens/first_run/`](lib/screens/first_run/), [`lib/l10n/`](lib/l10n/))
  - Splash routing, onboarding walkthrough, language selection (English, Hindi, Arabic translations with English fallback), manual company-code entry, and QR code scanning (`teklynhr://join?code=<company-code>` via `mobile_scanner`).
- **Clerk Authentication, OAuth & Recovery** ([`lib/screens/login_page.dart`](lib/screens/login_page.dart), [`lib/screens/registration_page.dart`](lib/screens/registration_page.dart), [`lib/screens/forgot_password_page.dart`](lib/screens/forgot_password_page.dart), [`lib/config/clerk_config.dart`](lib/config/clerk_config.dart))
  - Password sign-in, Email OTP sign-in, second-factor verification, Google OAuth (Android/Web) and Apple Sign-In (iOS) via `attendencepoc://oauth-callback`, **"Keep me signed in"** session retention, employee registration with availability RPC checks, and six-digit email code password recovery (`reset_password_email_code`).
  - Patched local [`third_party/clerk_auth`](third_party/clerk_auth/TEKLYN.md) timeout/token-polling handling plus [`SignInStartup`](lib/widgets/supabase_clerk_initializer.dart) diagnostics (`[ClerkStartup]` / `[SignInStartup]`).
- **Mobile Permissions & Readiness Checklist** ([`lib/screens/device_setup_page.dart`](lib/screens/device_setup_page.dart))
  - Guided runtime checks for precise location, background location, camera, notifications, and battery optimization exemptions, re-checked on app resume.
- **Geofenced Check-In, Google Maps & Remote Work Requests** ([`lib/screens/attendance/check_in_page.dart`](lib/screens/attendance/check_in_page.dart), [`lib/screens/attendance/office_map.dart`](lib/screens/attendance/office_map.dart), [`lib/screens/attendance/selfie_camera_page.dart`](lib/screens/attendance/selfie_camera_page.dart))
  - Live GPS coordinate & accuracy verification against the workspace's active worksite (with optional compile-time geofence overrides in [`OfficeGeofenceConfig`](lib/config/office_geofence_config.dart)).
  - Interactive Google Maps view (falling back to a schematic geofence card when platform Maps keys are absent).
  - Outside-geofence actions: **Go to Office** driving polyline & ETA via the `office-route` Supabase Edge Function + external Google Maps navigation launch, and **Request Remote Work Permission** with live status inspection (`remote-request-status` Edge Function).
  - Mandatory check-in selfie capture (`202612120001_mandatory_attendance_selfies.sql`) with on-device face detection (Google ML Kit on Android, Apple Vision on iOS) and private upload to the `attendance-selfies` bucket.
- **Workday Breaks, Attendance History, Corrections & Reports** ([`lib/screens/attendance_home_page.dart`](lib/screens/attendance_home_page.dart), [`lib/screens/attendance/attendance_history_page.dart`](lib/screens/attendance/attendance_history_page.dart), [`lib/screens/attendance/attendance_day_page.dart`](lib/screens/attendance/attendance_day_page.dart), [`lib/services/attendance_report.dart`](lib/services/attendance_report.dart))
  - Break selection (`Lunch`, `Tea`, `Personal`) and resume, end-of-day checkout summary, monthly attendance calendar, workday timeline, shift/holiday details, missed-checkout recovery / regularisation requests with private proof attachments (`attendance-correction-proofs`), and PDF / Excel (`.xlsx`) export.
- **Field Journey Tracking & Customer Visits** ([`lib/screens/journey/`](lib/screens/journey/), [`lib/screens/field/`](lib/screens/field/))
  - Active-duty GPS route recording synced to `attendance_journey_points`, break-aware pausing, encrypted offline point queue (`hive_ce` + `flutter_secure_storage`) with idempotent retries, and 90-day route playback.
  - Shared workspace customer directory with map pinning (`flutter_map`), radius-checked visit start/completion, exception reasons for out-of-radius starts, and geotagged visit photo evidence (`customer-visit-photos`, up to 10 JPEGs per visit).
- **Leave, Mileage & Expense Requests** ([`lib/screens/requests/requests_page.dart`](lib/screens/requests/requests_page.dart))
  - Leave balance quotes (half-day units), full/half-day leave requests, pending leave withdrawal, distance-based mileage claims linked to synced journeys, expense claims with on-device OCR receipt scanning (`platform_text_recognition`), and private file evidence (`employee-request-files`).
- **Employee Profile, Documents, Support & Notifications Inbox** ([`lib/screens/employee_profile_page.dart`](lib/screens/employee_profile_page.dart), [`lib/screens/employee_inbox.dart`](lib/screens/employee_inbox.dart), [`lib/services/employee_centre_service.dart`](lib/services/employee_centre_service.dart))
  - Editable employee contact & emergency fields with private avatar upload (`employee-avatars`), HR support channels, private PDF/image document viewing/download (`employee-documents`, including `pdfx`), and in-app notification inbox fed by approval/visit triggers (`employee_notifications`).

### Under Development / External Provisioning Required

- **HR Admin & Manager Review UI**: Database tables, RLS, and reviewer RPCs (`pending_attendance_corrections`, `decide_attendance_correction`, `pending_employee_requests`, `change_employee_request`, `attendance_worksites`, `attendance_shifts`, `employee_details`, `employee_documents`) exist in Supabase migrations, but **in-app manager/HR review and provisioning screens are not yet built**. Administrative approvals and data provisioning currently rely on Supabase SQL Editor / external server tooling.
- **Server-Side Biometric Face Matching**: Check-in selfies validate on-device face presence via ML Kit / Vision only; no face-recognition provider or automated profile-photo comparison is integrated yet.
- **Hosted Email Reset Links (`email_link`)**: Password reset uses six-digit Clerk email codes; hosted recovery link routing with Android App Links and iOS Universal Links is not yet implemented.
- **Push Notifications & Remote-Request Alerts**: Notifications currently operate as an in-app pull-to-refresh inbox; FCM/APNs push delivery and manager alert webhooks are not implemented.
- **Storage Retention Jobs & Release Signing**: Automated cleanup of orphaned storage uploads and production Android release signing (`key.properties` / upload keystore) remain to be configured before store distribution.

---

## Technology Stack

| Layer | Technology / Package |
|---|---|
| Framework | Flutter (`uses-material-design: true`, Dart SDK `^3.13.5`) |
| State & Routing | `provider`, `go_router`, `flutter_localizations`, `intl` |
| Authentication | `clerk_flutter: 0.0.18-beta`, local `third_party/clerk_auth` override, `app_links` |
| Backend & Database | `supabase_flutter`, PostgreSQL (RLS + `SECURITY DEFINER` RPCs), Supabase Storage, Deno Edge Functions |
| Maps & Location | `google_maps_flutter`, `geolocator`, `flutter_map`, `latlong2`, `url_launcher`, Google Routes API (server-side) |
| Camera, OCR & Scanning | `camera`, `image_picker`, `mobile_scanner`, `platform_text_recognition`, Android ML Kit `face-detection:16.1.7`, iOS Vision |
| Storage & Reporting | `hive_ce`, `flutter_secure_storage`, `shared_preferences`, `pdf`, `excel`, `pdfx`, `file_selector`, `file_saver` |
| Testing | `flutter_test`, `flutter_lints`, `camera_platform_interface`, Node.js / `@electric-sql/pglite` (optional local SQL tests) |

---

## Project Architecture

```text
lib/
├── config/           # Router (app_router.dart), theme/colors, ClerkConfig, SupabaseConfig,
│                     # EnvConfig (--dart-define validation), OfficeGeofenceConfig
├── controllers/      # ChangeNotifiers: Login, Registration, ForgotPassword, FirstRun,
│                     # AttendanceController, JourneyController
├── l10n/             # ARB files (en, hi, ar) and generated localizations
├── models/           # Typed models for attendance, history/breaks, journey, field work, workspace
├── screens/
│   ├── first_run/    # Splash, language, onboarding, workspace join & QR scanner, access gate
│   ├── attendance/   # Check-in, Google/schematic office map, selfie camera, history, day detail, sheets
│   ├── field/        # Customers catalog, map picker, visit check-in, visit camera, visit history
│   ├── journey/      # Live GPS journey map, route replay, stops & timeline
│   ├── requests/     # Leave, expense, and mileage request views & OCR composer
│   └── ...           # Home dashboard, EmployeeShell, Profile, Inbox, Device Setup, Auth screens
├── services/         # Supabase RPC/Storage clients, Clerk auth wrappers, PDF/Excel reports, device bridges
├── utils/            # Validators, auth error mapper, responsive helpers
└── widgets/          # Shared auth/first-run UI components & SupabaseClerkInitializer
supabase/
├── functions/        # Edge Functions: office-route, remote-request-status
├── migrations/       # Ordered PostgreSQL schema, RLS, RPC & storage migrations (20261205..20261214)
└── tests/            # Read-only SQL verification scripts for SQL Editor
third_party/
└── clerk_auth/       # Local patched fork of clerk_auth 0.0.18-beta (see TEKLYN.md)
test/                 # Widget, controller, layout, Edge function (.mjs) & PGlite SQL (.cjs) tests
```

**Auth & Backend Security Flow**:
1. Clerk authenticates the employee (`ClerkConfig.initialize()`) and issues short-lived session JWTs containing the `"authenticated"` role claim and `"sub": "user_..."`.
2. [`SupabaseConfig`](lib/config/supabase_config.dart) passes Clerk's `accessToken` callback into `Supabase.initialize(...)`.
3. Direct table mutations from `anon`/`authenticated` clients remain revoked; mobile requests call `SECURITY DEFINER` RPCs guarded by `verified_workspace_member(p_workspace_id)` which verifies `auth.jwt() ->> 'sub'` against `public.workspace_memberships`.
4. Private files use member- or reviewer-scoped storage RLS policies across `employee-photos`, `attendance-selfies`, `attendance-correction-proofs`, `customer-visit-photos`, `employee-request-files`, `employee-documents`, and `employee-avatars`.

---

## Installation Instructions

1. **Prerequisites**
   - Flutter SDK supporting **Dart `^3.13.5`** (ensure `flutter` is on `PATH`).
   - **Android**: Android Studio / SDK with **Android SDK Platform 37** (`compileSdk` in `android/app/build.gradle.kts` uses `maxOf(flutter.compileSdkVersion, 37)`) and `minSdk 24`.
   - **iOS (macOS only)**: Xcode + Swift Package Manager (`permission_handler` / `Info.plist`).
   - **Optional local SQL / Edge tests**: Node.js `22.13+`.
2. **Fetch dependencies** (also resolves the `third_party/clerk_auth` override):
   ```powershell
   flutter pub get
   ```

---

## Environment Configuration

1. **Create `.env.json` from the sanitized template** (do not commit `.env.json`):
   ```powershell
   Copy-Item .env.example.json .env.json
   ```
2. **Fill in `.env.json` values**:
   - `CLERK_PUBLISHABLE_KEY`: Client-safe Clerk publishable key (`pk_test_...` or `pk_live_...`).
   - `SUPABASE_URL`: Target Supabase project URL (`https://<project-ref>.supabase.co`).
   - `SUPABASE_PUBLISHABLE_KEY`: Supabase publishable / anon key (`sb_publishable_...` or anon JWT).
   - `OAUTH_REDIRECT_URL`: Native OAuth redirect (`attendencepoc://oauth-callback`).
   - Optional keys: `HR_SUPPORT_EMAIL`, `JOURNEY_TILE_URL`, `JOURNEY_TILE_ATTRIBUTION`, and local geofence test overrides (`OFFICE_LATITUDE`, `OFFICE_LONGITUDE`, `OFFICE_GEOFENCE_RADIUS_M`, `OFFICE_NAME`, `OFFICE_ADDRESS`, `OFFICE_MAX_ACCURACY_M`, `OFFICE_MAX_FIX_AGE_SECONDS`).
   > [`EnvConfig`](lib/config/env_config.dart) explicitly blocks Clerk secret keys (`sk_test_`, `sk_live_`) and Supabase `service_role` / `sb_secret_` keys at runtime and in unit tests.
3. **Platform Maps & Routing Keys**:
   - **Android**: Set `OFFICE_MAPS_ANDROID_KEY` (or `GOOGLE_MAPS_API_KEY`) in ignored `android/local.properties` or Gradle environment variables (enable **Maps SDK for Android** and restrict to package ID + SHA-1).
   - **iOS**: Set `OFFICE_MAPS_IOS_KEY` in Xcode Runner build settings (enable **Maps SDK for iOS**).
   - **Web**: Pass `--dart-define=OFFICE_MAPS_WEB_KEY=<key>` (enable **Maps JavaScript API**).
   - **Server Routes Edge Function**: Add `GOOGLE_ROUTES_API_KEY` as a Supabase Edge Function secret (enable **Routes API**) and deploy Edge Functions:
     ```bash
     supabase functions deploy office-route --no-verify-jwt
     supabase functions deploy remote-request-status --no-verify-jwt
     ```
     Both functions internally enforce Bearer JWT validation against Supabase RPCs.
4. **Clerk Configuration**:
   - Enable Clerk's Supabase third-party integration so JWTs include `"role": "authenticated"`.
   - Allowlist `attendencepoc://oauth-callback` for native OAuth / Google Sign-In.

---

## Supabase Migration Instructions

Check existing deployed objects before applying migrations, then apply **chronologically** via `supabase db push` or Supabase SQL Editor:

1. [`202612050001_create_employee_profiles_and_storage.sql`](supabase/migrations/202612050001_create_employee_profiles_and_storage.sql) — `employee_profiles` & `employee-photos` bucket
2. [`202612050002_registration_checks_and_activation.sql`](supabase/migrations/202612050002_registration_checks_and_activation.sql) — registration availability RPC & activation guards
3. [`202612080001_create_workspaces_and_memberships.sql`](supabase/migrations/202612080001_create_workspaces_and_memberships.sql) — `workspaces`, `workspace_memberships`, `lookup_workspace_by_code`, `verified_workspace_member`
4. [`202612080002_lookup_selected_workspace.sql`](supabase/migrations/202612080002_lookup_selected_workspace.sql) — `lookup_workspace_selection`
5. [`202612090001_attendance_check_in.sql`](supabase/migrations/202612090001_attendance_check_in.sql) — `attendance_worksites`, `attendance_sessions`, `remote_check_in_requests`, `attendance-selfies`
6. [`202612090002_attendance_workday_and_history.sql`](supabase/migrations/202612090002_attendance_workday_and_history.sql) — shifts, holidays, breaks, corrections, `attendance_dashboard` v2, `attendance_month`, `mutate_attendance_workday`
7. [`202612090003_attendance_journey.sql`](supabase/migrations/202612090003_attendance_journey.sql) — tracking policies, `attendance_journey_points`, `attendance_journey`
8. [`202612100001_customers_and_visits.sql`](supabase/migrations/202612100001_customers_and_visits.sql) — `customers`, `customer_visits`, `customer-visit-photos`
9. [`202612100002_employee_requests.sql`](supabase/migrations/202612100002_employee_requests.sql) — leave types/entitlements, expenses, mileage rates, `employee-request-files`
10. [`202612120001_mandatory_attendance_selfies.sql`](supabase/migrations/202612120001_mandatory_attendance_selfies.sql) — enforces `selfie_required = true` & selfie ETag uniqueness on new check-ins
11. [`202612140001_employee_centre.sql`](supabase/migrations/202612140001_employee_centre.sql) — `employee_details`, `workspace_support`, `employee_documents`, `employee_notifications`

**Verify & Seed Workspace**:
- Run read-only checks in Supabase SQL Editor:
  - [`supabase/tests/requests_read_only.sql`](supabase/tests/requests_read_only.sql) (27 checks)
  - [`supabase/tests/documents_read_only.sql`](supabase/tests/documents_read_only.sql) (9 checks)
  - [`supabase/tests/mandatory_attendance_selfies.sql`](supabase/tests/mandatory_attendance_selfies.sql) (run in test DB/transaction; rolls back automatically)
- If PostgREST returns `PGRST202` / `PGRST205` after applying migrations, run:
  ```sql
  NOTIFY pgrst, 'reload schema';
  ```
- Seed an active workspace row in `public.workspaces` (uppercase `company_code`), add employee `clerk_user_id` (`user_...`) rows in `public.workspace_memberships`, and configure an active worksite row in `public.attendance_worksites`.

---

## Flutter Execution Commands

```powershell
# Run app with local public compile-time config
flutter run --dart-define-from-file=.env.json

# Run on a specific device (list devices with `flutter devices`)
flutter run -d <DEVICE_ID> --dart-define-from-file=.env.json

# Static analysis
flutter analyze

# Full unit & widget test suite
flutter test

# Targeted suites
flutter test --no-pub test/phone_layout_test.dart
flutter test --no-pub test/startup_test.dart
flutter test --no-pub test/documents_test.dart test/employee_centre_test.dart

# Edge function unit tests (Node 22+)
node --experimental-strip-types --test test/office_edge_test.mjs

# Optional isolated PostgreSQL/PGlite SQL checks (after installing @electric-sql/pglite in a temp dir)
node test/workday_sql.cjs
node test/employee_centre_sql.cjs
```

*(On Windows setups with local HTTP proxies interfering with localhost Dart analysis/test sockets, prepend `$env:NO_PROXY="127.0.0.1,localhost"`.)*

---

## Known Issues

1. **Remote Supabase Migration Alignment Required**: As noted in [`FLOW_REVIEW.md`](FLOW_REVIEW.md), the currently configured Supabase REST instance was observed returning `PGRST202` for newer RPCs (`customer_catalog`, `employee_requests_overview`, `employee_centre`) when migrations `202612100001`, `202612100002`, `202612120001`, and `202612140001` are not yet applied—and if `attendance_dashboard` on the remote instance still reflects the `202612090001` schema (`day`/`active_day` omitted), Home status after breaks/checkout can revert to `On duty` / `Not checked in` until `202612090002` is cleanly applied and PostgREST schema cache is reloaded.
2. **Offline / DNS Startup Behavior**: Launching offline or on networks that fail DNS resolution for `*.clerk.accounts.dev` stops Clerk startup with `"Unable to connect to sign-in. Check your connection and try again."` until connectivity returns and the user taps **Retry**.
3. **Maps Key Dependency**: Without `OFFICE_MAPS_ANDROID_KEY` / `OFFICE_MAPS_IOS_KEY` / `OFFICE_MAPS_WEB_KEY`, interactive Google Maps tiles do not load on Check-in and a schematic fallback view is displayed instead.
4. **Patched `clerk_auth` Dependency Override**: `pubspec.yaml` pins `clerk_auth` via `path: third_party/clerk_auth` to raise startup stage deadlines and keep token polling demand-driven; upgrading `clerk_flutter` requires re-verifying against `test/startup_test.dart`.
5. **Android Build & Release Configuration**: `android/gradle.properties` sets `kotlin.incremental=false` to avoid Kotlin 2.4.0 cross-drive cache failures on Windows (`C:` Pub Cache vs `D:` project). Android `release` builds currently reference `debug` signing config in `android/app/build.gradle.kts`.
6. **Hardware / Device Verification Pending**: Physical GPS background reliability under OEM battery savers, real front-camera ML Kit / Vision face capture, receipt OCR accuracy, private PDF downloads, and remaining native keyboard form scrolling still require testing on target Android and iOS devices (see [`FLOW_REVIEW.md`](FLOW_REVIEW.md)).

---

## Upcoming HR Module Development

- **In-App HR Manager / Admin Portal**: Screens for reviewing and approving pending remote work check-ins, attendance regularisations, leave requests, and expense/mileage claims, plus workspace setup (worksites, shifts, holidays, leave entitlements, mileage rates, and HR document publishing).
- **Push Notifications**: FCM (Android) and APNs (iOS) dispatch for request approvals, shift reminders, and manager alerts.
- **Biometric Face Verification**: Server-side identity comparison between check-in selfies and registered employee profile photos.
- **Deep-Link Password Recovery (`email_link`)**: Custom recovery domain + Android App Links and iOS Universal Links integration.
- **Production Release Hardening**: Release signing keystore setup, automated private bucket cleanup policies, and CI build/test automation.
