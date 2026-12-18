# Teklyn HR review · 14 December 2026

All 104 numbered frames were compared with the implementation using the supplied overview images, source inspection and widget renders. The boards are reduced images. Sizes, font weights, margins, radii and colors are estimates. The results below distinguish automated coverage from device-only checks. Native views, transient states and every possible data combination were not all rendered.

## Coverage by frame

| Frames | Locally exercised | Remaining checks and visible differences |
|---|---|---|
| 01.1–01.7 | Clean preferences, language search, Skip, swipe, Next, relaunch, stale and invalid codes, QR cancel and lookup, membership gate | Install on clean device, scan real QR and check translated text. Slide illustrations are approximations. |
| 02.1–02.11 | Password, loading, lockout and expiry responses, OTP retry, conditional social buttons, reset, session preference and logout with test services | Clerk credentials, mail delivery, real lockout and platform OAuth. Recovery uses an email code. Link screens require the integration described in README. |
| 03.1–03.6 | Denial, settings guidance, grants, return with saved completion and revocation | Native prompts and battery restrictions vary by OS and manufacturer. |
| 04.1–04.10 | Loading, plan, permission and GPS errors, outside radius, remote request, cancelled capture, retry, double taps and restored duty | Live map, physical GPS, camera, private upload and identity service. Additional accuracy and directions information can change sheet height. Detection alone gives no identity result. |
| 05.1–05.8 | Break selection, restart, end break, checkout, duplicate requests, completed day, missed checkout recovery entry, holiday and approved leave | Check live shift boundaries, reminders and tracking cessation. Home and summary cards have different metric arrangements. |
| 06.1–06.6 | Month, day, report sheet, PDF and Excel values, pending correction, shifts and holidays | Review native file saving, proof upload and real reviewer approval. Platform date controls and timeline styling differ. |
| 07.1–07.5 | Before check-in, interrupted tracking, restoring queued events, lost acknowledgement with stable IDs, history and visit reconciliation | Verify background and screen-off delivery, real network loss, battery saver and process termination. Street detail depends on the tile service. |
| 08.1–08.10 | Customer search, map, filters, validation and pinned save with fixtures and local SQL | Live geocoding, directions and sync. Map pins, filters and quick actions depend on data and provider. |
| 09.1–09.10 | Near and far starts, required reason and outcome, photo reservation and access, retries, completion, history and Journey | Camera, geotagging, file transfer and manager comments with real records. Device preview and empty layouts can differ. |
| 10.1–10.11 | Insufficient balance, half-day, withdrawal, reservation, reviewer access and approved Home state | Check full approval and rejection displays against populated HR data. Pickers and approval history use actual events. |
| 11.1–11.11 | Receipt parsing, manual validation, categories, submission, mileage, rejection and resubmission | Live OCR, camera, receipt upload, reimbursement and reviewer account. Scanning and receipt layout depend on captured content. |
| 12.1–12.9 | Contact-only edits, document access policy and failure, notification filters, mark-all, exact links, configured support and sign-out routing | Real private PDF viewing, downloads, external contacts and active tracking logout on device. Document controls and page rendering are platform dependent. |

The combined run passed 214 cases including repeated tests in a temporary viewport harness. That harness used 390 × 844 and 320 × 640 logical pixels, simulated safe insets and scroll helpers. Test-only fallback glyphs can differ from the app. The durable phone_layout_test.dart suite has eight cases with 36 top and 24 bottom insets and a 280-pixel keyboard. It covers the customer form, long sheets, manual expenses and mileage. Other forms still need a native keyboard pass. These are functional layout checks, not pixel-level golden comparisons.

The isolated PostgreSQL fixture uses PGlite, simulated Clerk claims and storage metadata. The workday runs real migration functions and retries. To avoid waiting a shift, it sets persisted timestamps to a controlled 510-minute span with a 60-minute break. History, decoded Excel and extracted PDF text agreed on 7 h 30 min worked and 1 h 0 min break. This checks data consistency separately from the widget workday.

## Reproduce locally in PowerShell

```powershell
Set-Location 'D:\attendence_poc'
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter test --no-pub test/phone_layout_test.dart
node --experimental-strip-types --test test/office_edge_test.mjs
```

For the database and export cross-check use Node 22.13 or compatible. These commands use a local test database only.

```powershell
npm install --prefix .\build\field-sql --no-save @electric-sql/pglite@0.6.3
$env:NODE_PATH=(Resolve-Path .\build\field-sql\node_modules).Path
node test/workday_sql.cjs
node test/employee_centre_sql.cjs
$env:ATTENDANCE_SQL_FIXTURE=(Resolve-Path .\build\review-month.json).Path
$env:ATTENDANCE_REPORT_FIXTURES='build/review-reports'
flutter test --no-pub test/attendance_report_test.dart
Remove-Item Env:ATTENDANCE_SQL_FIXTURE, Env:ATTENDANCE_REPORT_FIXTURES
```

Open build/review-reports/attendance.pdf and attendance.xlsx. Find the date in build/review-month.json and compare the worked and break columns. The Flutter test decodes Excel and checks the PDF header. PDF text was independently checked during review.

## Run and inspect on a device

Use a test workspace and an employee account. The existing .env.json supplies public configuration. Never put service-role keys in the app. The configured Supabase REST interface returned PGRST202 for customer_catalog, employee_requests_overview and employee_centre. Check the deployed signatures, migration history and schema cache. Check outstanding migrations in chronological order, especially 202612100001, 202612100002, 202612120001 and 202612140001. Membership, dashboard, month and Journey checks without a signed-in token returned 42501. No live employee writes or schema changes were made.

Follow README.md for Clerk integration, worksite, shifts, leave entitlements, rates, private storage, workspace_support, maps and routes. Set OFFICE_MAPS_ANDROID_KEY in Gradle properties or the environment, OFFICE_MAPS_IOS_KEY in Xcode, and JOURNEY_TILE_URL and JOURNEY_TILE_ATTRIBUTION for street tiles.

```powershell
Set-Location 'D:\attendence_poc'
flutter devices
flutter run -d 10256313A9111470 --dart-define-from-file=.env.json
```

Replace the Android serial with the target from flutter devices. Use a clean emulator or separate test profile for first launch. Preserve any employee's pending writes. For iOS use a Mac with Xcode and the iPhone device ID.

1. On a clean install select language, skip or finish onboarding, cancel QR, try an invalid code, then select a valid workspace. Sign in, deny a grant, visit Settings, grant access and finish setup. Relaunch with persistence enabled. Expect Home after membership and permissions are rechecked. Revoke location and check setup again.
2. On Home try weak GPS and an outside location, then check in inside the site. Cancel once, retake and confirm. Relaunch on duty. Open Visits, disconnect networking while moving, background the app, reopen and reconnect. Check a single route with no duplicate points and verify the break policy.
3. Open Customers, save a pinned customer, test near and far starts, add a photo and outcome. Check history and Journey. Start a break, relaunch, end it, check out and compare Attendance day details with both downloads. Submit a correction and check totals before and after approval.
4. Under Requests try insufficient leave, withdrawal, a receipt, mileage and rejected resubmission. Use a reviewer account for decisions. Check approved leave on Home. Open notification targets, edit contact details, view a private document and try Help.
5. In a separate active test session cancel logout, then confirm with queued points. Expect tracking to detach, sign-in to open and the server session to remain active. Pending points should retry only for the same employee and workspace.
6. Repeat at 390 and 320 logical pixels with the keyboard open on the last field. Scroll to errors and submit controls, expand sheets, check cutouts and bottom gestures and try long translated labels.

## Changed files

- lib/main.dart, lib/config/app_theme.dart, pubspec.yaml, pubspec.lock and assets/fonts/ bundle Plus Jakarta Sans for offline use and use the light design and compact navigation.
- lib/controllers/first_run_controller.dart restores completed Android setup when current permissions allow it.
- lib/screens/login_page.dart, lib/screens/forgot_password_page.dart, lib/screens/employee_profile_page.dart, lib/screens/attendance/attendance_components.dart, lib/screens/attendance/office_map.dart, lib/screens/field/customer_form_page.dart, lib/screens/field/visit_page.dart and lib/screens/requests/requests_page.dart cover responsive layout, feedback, map fallback, keyboard access and Requests navigation and balances.
- test/phone_layout_test.dart, test/workday_sql.cjs, test/attendance_flow_test.dart, test/attendance_regressions_test.dart, test/auth_setup_test.dart, test/fixtures/workspace_fixture.dart, test/field_work_test.dart and test/requests_test.dart add regression coverage and isolate platform calls.

