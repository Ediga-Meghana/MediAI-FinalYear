# MediAI Phase 6A: test and device plan

Scope: verification and preparation only. Use synthetic accounts and records.
Do not use `mediai_db`, `mediai_sprint_dev`, real patient information, or a
public deployment. A checklist item marked **Pending** has not been verified
on a physical phone.

## Current automated verification

Run on 2026-12-29 from the `improvements` branch:

| Check | Result | Evidence / limitation |
|---|---|---|
| `flutter test --no-pub` | Pass, 33 tests | API configuration/errors, chat behavior, navigation, reminder failure handling, offline confirmation flows, login/registration and status labels. |
| `flutter analyze --no-pub` | Exit 1, 18 infos | All are `material.dart` import deprecations in 16 app files and 2 test files. No warnings or errors were reported. Details below. |
| Offline `mvn test` | Pass, 17 tests | 12 `ApiTest` and 5 `OllamaClientTest`; zero failures/errors/skips. Test log showed `jdbc:h2:mem:<UUID>` and Flyway v1–v11 ran there. No MySQL endpoint was used. |
| Android debug APK | Pass | `frontend/build/app/outputs/flutter-apk/app-debug.apk`; debug-only artifact, not a release-ready or signed production package. Build emitted the `flutter_tts` Kotlin Gradle Plugin compatibility warning. |
| `git diff --check` | Pass | Git reported only existing LF-to-CRLF normalization notices. |
| Physical device | Pending | No Moto G54 was connected during this run. |
| Disposable MySQL migration rehearsal | Pending | Not run. H2 migration execution is not proof of MySQL compatibility. Procedure below. |

The Maven tests use synthetic records. `ApiTest` overrides the datasource and
Flyway URL with a per-run in-memory H2 URL. The test resource also configures
H2. Still inspect test logs for `jdbc:h2:mem:` before accepting a future run;
abort if a MySQL URL appears.

### APK size review

The current debug APK is 229,977,532 bytes (about 219 MiB). This is a debug,
universal APK containing development/runtime assets and is not a useful measure
of the release download size. Do not optimize the debug APK by removing app
modules or dependencies. For an approved release-sizing pass, first configure
the required HTTPS `API_BASE` and release signing, then compare a release
App Bundle (`flutter build appbundle --release`) with ABI-specific APKs
(`flutter build apk --release --split-per-abi`). Record each artifact size and
run the complete tests plus install/feature checks on the relevant ABI. Inspect
Flutter's size-analysis output and Android dependency reports before changing
assets or Gradle shrink settings. Keep ML Kit, PDF/printing, notification,
voice, and other dependencies unless an approved feature audit proves they are
unused. Test R8/resource shrinking and icon tree shaking as separate changes;
verify scanner, PDF, voice/TTS and notification behavior afterward. No release
build, signing setup, or size optimization was performed in Phase 6A.

## Module-by-module functional checklist

Use one synthetic patient and one synthetic caregiver with no real name, email,
health measurements, or document. Record date/time and build version next to
each result. Mark Pass / Fail / Blocked / Not run and capture only redacted
screenshots. Backend checks below are functional scenarios; the test suite
does not automate every UI/device path.

| # | Module / area | Functional checks |
|---:|---|---|
| 1 | Login and session | Valid synthetic patient and caregiver sign-in; invalid credentials give a generic error; no password/token in UI, logs, or error response; app works after session expiry with a sign-in prompt. |
| 2 | Registration and roles | Register both roles with valid/invalid fields; verify backend validation, role-specific landing screens, and no unexpected access during account transition. |
| 3 | Patient/caregiver navigation | Patient bottom bar is Home, Medicines, AI Assistant, More; caregiver destinations and More items open and return correctly. Check direct route/API attempts remain role and ownership protected. |
| 4 | Patient dashboard | With synthetic data, compare today’s progress, next dose, pending confirmations, low stock, appointments, and measurements to the backend. Check empty and unavailable states without fabricated values. |
| 5 | Medication create/manage | Add, view, and archive a synthetic medication and schedule. Check validation, refresh behavior, and reminder synchronization after changes. |
| 6 | Prescription scanner | Use a synthetic label/image; inspect extracted text, edit before saving, cancel, deny camera/gallery permission, and verify no scan is treated as a clinician-verified prescription. |
| 7 | Today schedule | Check local date/time-zone presentation, several scheduled times, pending/taken/missed/overdue states, and empty schedule. Confirm overdue status at the configured grace boundary. |
| 8 | Dose confirmation and history | Confirm taken/missed, revisit history, retry the same operation, and submit a conflicting second confirmation. Verify no overwrite or second inventory deduction. |
| 9 | Inventory/refills | Set synthetic stock, adjust stock, record refill, inspect history and low-stock alert. Confirm duplicate dose retries do not decrement twice. |
| 10 | Reminder permissions/sync | Test notification and exact-alarm allowed/denied, new schedule, replacement failure, unaffected schedules, app restart, device reboot, and permission revoked after setup. Observe whether warning text accurately reports reliability. |
| 11 | Encrypted offline queue | With network disabled, confirm a synthetic dose and verify durable saved-offline status. Restart app, sign back in as same patient, and confirm recovery. Sign in as another patient/caregiver and confirm records are inaccessible. |
| 12 | Sync, conflict, logout | Restore network; test retry, interruption, duplicate retry, server conflict, midnight rollover, session expiry, and logout choices (sync, retain, discard). Previous-day items should remain for manual review; logout must cover the old screen promptly. |
| 13 | Health profile and emergency contacts | Read/create/update/delete synthetic profile fields and contacts. Check ownership restrictions, validation, empty states, and removal confirmation. |
| 14 | Health measurements | Add/edit/delete synthetic measurements and verify date/range filtering and dashboard summary. Ensure another account cannot read or change them. |
| 15 | Lifestyle tracking | Save and retrieve synthetic daily lifestyle data, including empty and date-change cases. Verify displayed values come from backend data. |
| 16 | Symptom tracker | Create, edit, list, and delete synthetic symptom entries. Check date/time and account ownership. |
| 17 | Symptom analysis | Try common spellings/synonyms and combinations, duration, approved follow-up, timeout/fallback, and emergency phrases. Verify educational wording, no diagnosis/prescription, and existing emergency guidance. |
| 18 | AI text assistant | Test greeting, casual/general question, patient-relevant question, follow-up, unsafe medication request, unavailable Ollama, invalid response, retry, and cancellation. Confirm retrieval is relevant/minimized and no invented facts or fake AI success. |
| 19 | AI voice | Test speech input and spoken response on device, permission denial, no speech service, interruption/cancel, and readable text fallback. Voice output must preserve the same safety limits. |
| 20 | Invitation creation/sharing | Create an invitation from patient account, copy/share it, check clipboard clearing/privacy behavior, expiry and rate-limit response, and verify no token appears in logs/screenshots. |
| 21 | Invitation claim/revoke | Claim with a synthetic caregiver; verify only that linked caregiver can access permitted views. Revoke; immediately retry caregiver routes and document access, expecting denial. |
| 22 | Caregiver dashboard/alerts | Load connected patient’s allowed today schedule and alerts; verify no unrelated patient data, read-only boundaries, loading/error state, and revoked-access behavior. |
| 23 | Appointments and reports/activity | Create/update/delete synthetic appointment; inspect generated health report and activity entries, share/export only synthetic output, cancel share, and verify account isolation. |
| 24 | Medical documents | Upload a synthetic PDF/image, list, retrieve and compare, inspect on-disk file is ciphertext, deny cross-account/caregiver access, delete, and verify database deletion commits before asynchronous file cleanup. Simulate cleanup failure and confirm retry queue remains. |

Also check Settings/display controls (light/dark, text scale), back behavior,
screen-reader labels, empty/error/loading states, and all More-page entries while
walking through rows 1–24. Run with Android font scaling at default and 1.5x;
look for clipped controls, horizontal scrolling, keyboard obscuring buttons,
and contrast issues. `navigation_test.dart` already covers core navigation and
large text in widget tests, not device rendering for every page.

### Existing automated regression coverage

- Flutter: `api_test.dart`, `assistant_page_test.dart`, `navigation_test.dart`,
  `notification_service_test.dart`, `offline_service_test.dart`, and
  `widget_test.dart` (33 tests total in this run).
- Backend: `ApiTest` (12 tests, including access, document storage/cleanup,
  offline duplicate/conflict and deterministic overdue boundaries) and
  `OllamaClientTest` (5 tests for unavailable/malformed/timeout/cancellation).
- Gaps to cover manually or in future approved test work: full live Flutter ↔
  Spring Boot flows; physical notification behavior through reboot and vendor
  battery management; exact-alarm permission changes; actual Moto speech/TTS;
  MySQL-specific migration semantics; and real-device document filesystem
  permission/backup recovery. Do not use production records to fill these gaps.

## Safe disposable MySQL migration rehearsal

This has **not** been run. It is a future operator procedure, not authorization
to connect to or mutate an existing database. H2 test results above are isolated
and do not replace this rehearsal.

1. Start a separate local MySQL instance on a dedicated port (for example 3307)
   or use an approved disposable isolated instance. Do not point it at a server
   containing `mediai_db` or `mediai_sprint_dev`. Create a brand-new empty schema
   named something unmistakably disposable, such as
   `mediai_phase6a_disposable_20261229`.
2. Create a dedicated MySQL user granted only the privileges needed on that one
   disposable schema. Do not use root. Store credentials in a password manager
   and enter them using a secure prompt; do not put them in command arguments,
   terminal transcripts, `.env`, or Git.
3. Set the backend runtime environment for this one process explicitly:
   `SPRING_DATASOURCE_URL=jdbc:mysql://127.0.0.1:3307/mediai_phase6a_disposable_20261229?serverTimezone=UTC`,
   and set `SPRING_FLYWAY_URL` to that exact same URL. Set
   `SPRING_DATASOURCE_USERNAME`, `SPRING_DATASOURCE_PASSWORD`,
   `SPRING_FLYWAY_USER`, and `SPRING_FLYWAY_PASSWORD` to the scoped disposable
   account. Set a test-only `MEDIAI_JWT_SECRET` and `MEDIAI_DOCUMENT_KEY` from
   secure prompts / a test secret store. None of these values belong in source
   control. Do not use `scripts/start-backend.ps1` as-is for this rehearsal: it
   currently sets the `mediai_sprint` account and does not set the document key.
4. Before starting the backend, independently print/check only the target
   database name and port (never the password), then confirm both datasource
   and Flyway variables match the disposable target. Start the service with the
   normal Flyway startup path. Inspect startup output for that exact disposable
   schema and successful Flyway validation/application. Stop immediately if
   any other database name or host appears.
5. Using a client with password prompt (not `-pPASSWORD`), run read-only
   verification: `SELECT DATABASE();` and
   `SELECT version, description, success FROM flyway_schema_history ORDER BY installed_rank;`.
   Verify the selected database is the disposable schema, all expected
   migrations are present in order (currently v1 through v11), and all rows
   succeeded. Exercise only synthetic API data, if desired.
6. Keep the disposable database until its results are recorded. If it must be
   removed, first re-check the exact server, port, and schema in an interactive
   SQL session and have a second operator verify the identity. Drop only that
   exact disposable schema after it is confirmed empty of anything valuable.
   Never use wildcard cleanup, Flyway `clean`, or a generic reset against any
   existing database. No MySQL rehearsal or cleanup was performed in Phase 6A.

## Medical document encryption key: configuration and recovery

The backend expects `MEDIAI_DOCUMENT_KEY` to be standard Base64 for exactly 32
cryptographically random bytes (AES-256). Generate it with a reviewed password
manager's random-secret feature or approved OS cryptographic generator, then
store it in a restricted secret manager. Use separate keys per environment.
Never paste the key into chat, screenshots, logs, source, `.env.example`, a
Flutter define, APK, or a command-line argument. The key is not the JWT secret.

For local Windows development, enter the existing key at runtime from a
password-manager secure note using a secure prompt; do not save it in the
project. The existing `scripts/start-backend.ps1` does not prompt for or pass
this key, so a document upload/read fails closed with HTTP 503 unless the
parent PowerShell process supplies it. A safe process-scoped pattern is:

```powershell
$keyInput = Read-Host 'Enter MEDIAI_DOCUMENT_KEY from the secure vault' -AsSecureString
$keyPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($keyInput)
try {
# Configure MEDIAI_DOCUMENT_KEY in the local process using the secure startup procedure; never store its value in this document.
  & .\scripts\start-backend.ps1
} finally {
  Remove-Item Env:MEDIAI_DOCUMENT_KEY -ErrorAction SilentlyContinue
  [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($keyPointer)
  $keyInput.Dispose()
}
```

Do not type or echo the secret in the command itself. This limits persistence to
the process environment but does not protect against a privileged local process
or memory inspection; use an OS-backed secret manager for shared/production
hosts. `MEDIAI_DOCUMENT_KEY` is currently absent from `.env.example` by design.

Keep two separately controlled, encrypted recovery copies (for example, a team
vault with access audit plus an offline encrypted recovery medium). Restrict
access to the key, encrypted document directory, metadata DB and backups. The
database contains filenames/MIME metadata and encrypted file blobs are stored
outside it; back up both stores under the same retention plan, and back up the
key separately. Losing the key makes version-1 documents unreadable; replacing
it makes old ciphertext unreadable. There is no approved rotation/re-encryption
workflow yet. Before relying on a backup, rehearse with a synthetic upload:
restore DB and blob backup into an isolated environment, restore the same key
from the recovery copy, retrieve/compare the synthetic document, then destroy
only that isolated rehearsal copy. Do not copy or migrate real documents for
this drill.

## Flutter deprecations and `flutter_tts`

The current Flutter SDK reports 18 info-level deprecations for
`package:flutter/material.dart`: `activity_page.dart`, `appointments_page.dart`,
`assistant_page.dart`, `caregiver_alerts_page.dart`, `emergency_page.dart`,
`health_monitoring_page.dart`, `health_reports_page.dart`, `inventory_page.dart`,
`main.dart`, `medical_documents_page.dart`, `medicine_scanner_page.dart`,
`profile_page.dart`, `symptom_analysis_page.dart`, `symptom_page.dart`,
`ui_components.dart`, `voice_dialogs.dart`, `test/assistant_page_test.dart`, and
`test/navigation_test.dart`. Flutter 3.50 deprecates the framework import in
favor of standalone Material/Cupertino UI packages. This migration affects
many widget types and may conflict with plugins that still expose framework
Material types. Keep the current dependency set for this phase; do not mass
rewrite imports or suppress the infos. In a separate approved change, first
prototype the official migration on a disposable branch, inspect the complete
diff and package compatibility, then run all tests and device checks.

The debug build warning is from locked `flutter_tts` 4.2.5 applying its own
Kotlin Gradle Plugin while this app is on the newer built-in Kotlin path. Do
not flip `android.builtInKotlin` or update AGP/Kotlin/plugin versions blindly.
Monitor upstream `flutter_tts` releases and its compatibility issue; when an
upstream version explicitly supports built-in Kotlin, review changelog and
source, update only with approval, then run clean Android build and voice tests
on target devices. Until then, debug build succeeds but a future Flutter release
may reject the plugin's current Gradle setup.

## Moto G54 5G physical test procedure

Use only synthetic accounts/data and a trusted development computer.

1. On the phone, open **Settings → About phone** and tap **Build number** seven
   times; then open **Settings → System → Developer options** and enable USB
   debugging. Do not enable OEM unlocking. Connect a data-capable USB cable,
   unlock the phone and accept the computer RSA prompt only if it is your
   trusted machine. Check `adb devices -l`; use the serial shown, not a copied
   serial from an old setup.
2. Start the backend on the development computer with an isolated synthetic
   database/account and local Ollama model available. Keep it bound to loopback.
   Confirm its database target before use; do not use a profile configured for
   `mediai_db` or `mediai_sprint_dev`. Ollama is called by the backend on the
   computer; do not expose Ollama to the phone or public network.
3. Preserve the existing USB reverse workflow: run
   `adb -s <SERIAL> reverse tcp:8080 tcp:8080`, verify with
   `adb -s <SERIAL> reverse --list`, then install/run the debug app. Debug
   `API_BASE` should resolve to `http://127.0.0.1:8080/api`. Do not configure
   cleartext HTTP for a release build. For a LAN endpoint, use the computer's
   private address only on a trusted isolated network and only in debug. Do not
   expose the backend port publicly.
4. Test account roles and More navigation, 1.5x system font scaling, light/dark
   mode, rotation/window changes, keyboard behavior, and back navigation. Test
   backend unavailable, session expiry, offline sync, conflicting duplicate
   dose, logout with pending data, caregiver revoke, and cross-account document
   denial using synthetic records only.
5. For reminders, grant Android notification permission and the app's Alarms &
   reminders exact-alarm access if Android requests it. Check the app's
   notification channel, schedule a synthetic reminder several minutes ahead,
   and test foreground/background, screen locked, app restart, and device
   reboot. Repeat after denying and later granting permissions, and after
   revoking exact-alarm access. Android may deny exact alarms by default on
   recent Android releases; record the warning and observed delivery time. Do
   not rely on a reminder to make a clinical decision. Check Motorola battery
   optimization behavior; record any required user-visible settings without
   silently changing them.
6. For file storage, upload/retrieve/delete a synthetic PDF and verify the
   backend file is encrypted; do not take screenshots that include document
   contents or key material. For AI, test text and voice with Ollama available,
   then stop/restart Ollama on the computer and confirm the app reports
   unavailable/recovery truthfully and cancellation returns promptly.
7. Cleanup: stop the app/backend; remove USB reverse with
   `adb -s <SERIAL> reverse --remove tcp:8080`; disable USB debugging and revoke
   authorizations if the machine is shared; unplug the phone. Do not leave
   synthetic data on the phone if it is shared.

Record device model, Android version/build, app commit/tree identifier, test
date, permission state, network state, and result. Redact account identifiers,
tokens, document names/contents, and all secrets from reports.

## Secret/privacy scan and Git checkpoint plan

The Phase 6A review ran a pattern-based scan across changed/untracked text
files for private-key headers, JWT-shaped literals and credential assignments;
it found no high-confidence matches. No paths were staged. This is not a
guarantee: inspect new files and diffs manually, avoid binaries and generated
logs, and check screenshots/export files for private content before sharing.
Keep `.env` and key/certificate files ignored; `.env.example` should contain
only variable names or safe placeholders. Do not upload APKs if they contain
local data (this debug build does not embed document keys by design).

Checkpoint plan after separate approval:

1. Confirm branch `improvements`; confirm `main` and tag `mediai-mvp-v1` are
   unchanged. Review the complete tracked and untracked diff, test output,
   migration status and secret scan. Keep applied migration files untouched.
2. Resolve whether the pre-existing untracked V11 migration is already an
   approved Phase 3 change; include it only in the reviewed changeset and never
   rewrite it. Do not stage build outputs, local settings, secret stores, DB
   files, document blobs or logs.
3. After explicit approval to commit, stage only reviewed source/test/docs paths
   by exact path or interactively, inspect `git diff --cached --stat` and
   `git diff --cached`, run `git diff --cached --check` and the secret scan, and
   create a local checkpoint on `improvements`. Do not amend, reset, switch to,
   or change `main` or the backup tag. Do not push without separate approval.

No commit, push, deployment, schema operation, real-data access, source edit,
or device test was performed as part of this Phase 6A review.
