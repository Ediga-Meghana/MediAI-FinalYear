# MediAI | seven-day sprint starter

**Start here.** This is a local Android + Java 17 + MySQL academic prototype, NOT a clinical or production service. Use fictional accounts, fictional medicine labels and synthetic data only. No app feature recommends doses or verifies swallowing.

## What is included

- Flutter source: registration/sign-in, patient daily dashboard, add/list/archive medication, multiple daily times, report taken/missed, caregiver invitations and read-only daily view, revoke access.
- Spring Boot Maven REST API with BCrypt, signed one-hour JWT, server-side role and ownership checks, JDBC and Flyway.
- Separate MySQL schema `mediai_sprint_dev`. Existing `mediai_db` is not touched.
- Automated backend integration test and Flutter widget tests (provided, not executed in the packaging environment).
- Android scaffold generator, Windows run scripts, API map, troubleshooting and progress tracker.

No Android APK or generated Android/Gradle scaffold is bundled: the script generates it using your own installed Flutter version. AI, voice, alarms, clinical alerts, health measurements, PDFs, notifications, offline sync and history UI are pending. See PROGRESS.md.

## 1. Extract safely

1. Keep `C:\Projects\MediAI` and its existing frontend unchanged.
2. Right-click this ZIP > Extract All. Choose `C:\Projects` (the archive contains a top-level `MediAI-Starter` folder). Confirm `C:\Projects\MediAI-Starter\README.md` exists.
3. Open VS Code > File > Open Folder > `C:\Projects\MediAI-Starter`. Open Terminal > New Terminal (PowerShell).
4. You can keep your phone unplugged until step 5.

Do not copy these files into the previous generated Flutter project. The starter is a separate workspace.

## 2. Set up the separate database (one time)

In PowerShell:
```powershell
mysql -u root -p
```
Enter your root password privately. At the `mysql>` prompt, run the following **one statement at a time**. Pick a new strong random password for the restricted database account; replace the placeholder before executing the CREATE USER statement. Never use the literal placeholder, your root password, or a real patient's password. Choose a strong password without single quotes or backslashes to simplify SQL entry. Do not paste your chosen password in chat.

```sql
CREATE DATABASE IF NOT EXISTS mediai_sprint_dev CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER 'mediai_sprint'@'localhost' IDENTIFIED BY 'REPLACE_WITH_YOUR_OWN_PASSWORD';
GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, ALTER, INDEX, REFERENCES, DROP ON mediai_sprint_dev.* TO 'mediai_sprint'@'localhost';
EXIT;
```

These are also in database/create_development_db.sql. Do NOT execute that file unchanged. If CREATE USER says it already exists, stop and inspect/confirm that account rather than deleting or changing it blindly. Privileges apply only to the new schema; Flyway clean is disabled. This setup needs MySQL listening on localhost:3306.

## 3. Run the backend (Terminal 1)

```powershell
cd C:\Projects\MediAI-Starter
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-backend.ps1
```
The Bypass applies only to this child PowerShell process; inspect this short script before running it. The script prompts for the restricted database password, generates a random JWT signing key for this server run, and calls Maven. The password is not saved in a file or printed. Environment variables are inherited by the child Java process. First build needs Maven Central internet access. Keep this terminal open.

In a second PowerShell terminal:
```powershell
Invoke-RestMethod http://127.0.0.1:8080/api/health
```
Expected: status UP, database UP. This is your backend + database checkpoint. If port 8080 is busy, stop the unrelated application only if you own it, or ask for help; do not kill random processes.

Optional verification in MySQL: `USE mediai_sprint_dev; SHOW TABLES;` should list the six application tables and Flyway's schema history. Flyway is responsible for creating tables. Do not run migrations manually or use mediai_db.

## 4. Prepare Android (one time)

First fix your existing NDK build failure; see docs/NDK.md. In a second VS Code terminal:
```powershell
cd C:\Projects\MediAI-Starter
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\init-android.ps1
cd frontend
flutter pub get
flutter analyze
flutter test
```
The script creates a temporary Flutter template using your SDK, copies only the Android scaffold and metadata, adds a debug-only HTTP permission, and leaves your supplied Dart files alone. Do not repeat if android already exists. If generation fails midway, inspect the printed error before retrying; no existing project is overwritten.

## 5. Run on Moto G54 5G

Connect the phone with a data USB cable, enable USB debugging, unlock and authorize your own laptop. Run in Terminal 2:

```powershell
cd C:\Projects\MediAI-Starter\frontend
flutter devices --device-timeout 30
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" -s ZD222FSL2N reverse tcp:8080 tcp:8080
flutter run -d ZD222FSL2N
```

If your device identifier changes, use the one printed by flutter devices. ADB reverse routes the phone's loopback port to the laptop's local API. **No firewall changes, IP changes or public server exposure are required.** The backend binds only to laptop loopback. The app uses http://127.0.0.1:8080/api by default on the phone, accessible via this reverse tunnel. This is debug-only HTTP; do not deploy it with real data. Keep the backend running and USB connected. Reapply adb reverse after disconnecting/reconnecting. If you previously installed a Flutter demo with the same app ID, this new debug app may replace that demo (do not uninstall any unrelated app).

## 6. Try the end-to-end demo

1. Patient: create account with fictional name and email (e.g. patient@example.invalid), choose role Patient and a new test password you remember. There is no email delivery/verification in this MVP.
2. Medicines > Add medication. Use "Demo medication" and "Demo label — fictional". Select one or two daily schedule times. Save.
3. Today: see the actual database-backed schedule and report taken/missed. Refresh; the record persists. Pending does not mean missed.
4. Caregiver tab: create invitation. Copy it and save temporarily for the demo.
5. Sign out. Create a separate caregiver account (e.g. caregiver@example.invalid) with a different password. Paste the invitation. Open linked patient, view their schedule. The caregiver cannot modify medication or dose records.
6. Sign out, return to patient account, revoke caregiver access. Sign back into caregiver, refresh: connection disappears.
7. Restart the backend: data persists, but JWTs expire on restart because a fresh key is generated. Sign in again.

Only today's schedule is displayed, in India time. Repeated dose reports update the existing record, not duplicate it. Archive stops displaying unreported future doses and retains existing dose records. Editing prescriptions and historical audit trail are pending.

## 7. Run automated backend tests

Stop the backend (Ctrl+C in Terminal 1) or open another terminal. Tests use H2 in memory, not MySQL:
```powershell
cd C:\Projects\MediAI-Starter\backend
mvn test
```
Tests cover role restrictions, unauthenticated access, ownership, dose reporting and caregiver invite/revoke workflow. A green test does not replace real MySQL testing. The supplied tests have not been run by the authoring environment.

## 8. Stop safely

Press q in flutter run. Then:
```powershell
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" -s ZD222FSL2N reverse --remove tcp:8080
```
Ctrl+C in the backend terminal. Unplug the phone. Disable USB debugging when finished. The app can be uninstalled like any other app.

## Common errors
- MySQL Access denied: confirm the restricted account password; do not change root credentials.
- Unknown database: run step 2. Never point this starter at mediai_db.
- Maven dependency download fails: check internet/Maven settings; send the first error.
- HTTP 401: sign out and sign back in (JWT expires after an hour or server restart).
- Cannot reach backend: check health on laptop, USB authorization, and adb reverse.
- NDK 28.2.13676358 missing: follow docs/NDK.md.
- App shows no medicines: sign in as the same patient who created them, and verify today's date.
- VS Code `code` command pointing to Cursor: open VS Code manually; no PATH change needed.
- Do not provide screenshots containing passwords, real health records or JWTs.

## Folder structure
```
MediAI-Starter/
  backend/             Java REST API, Flyway migrations, integration tests
  frontend/            Flutter source and widget tests
  database/            New database bootstrap SQL
  scripts/             Windows setup and startup scripts
  docs/                API, architecture, NDK fix and testing checklist
  README.md
  PROGRESS.md
  .env.example
  .gitignore
```
