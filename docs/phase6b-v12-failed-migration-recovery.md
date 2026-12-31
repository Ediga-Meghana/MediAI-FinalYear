# Phase 6B V12 failed-migration inspection and recovery plan

This document is for the disposable Phase 6B MySQL database only. Keep the backend stopped while inspecting. Do not run `flyway repair`, restart Flyway, execute DDL, or apply recovery until the output has been reviewed and the operator has approved the next step.

## Read-only target and partial-schema inspection

Run these in the existing MySQL session. They inspect metadata and aggregate counts only; they do not select patient or medication contents.

```sql
SELECT DATABASE() AS selected_database,
       CURRENT_USER() AS account,
       @@port AS server_port;

SELECT installed_rank, version, description, success, installed_on
FROM flyway_schema_history
ORDER BY installed_rank;

SELECT table_name, column_name, column_type, is_nullable
FROM information_schema.columns
WHERE table_schema = DATABASE()
  AND table_name IN ('medications', 'medication_schedules', 'medication_detail_versions')
ORDER BY table_name, ordinal_position;

SELECT table_name, index_name, non_unique, seq_in_index, column_name
FROM information_schema.statistics
WHERE table_schema = DATABASE()
  AND table_name = 'medication_schedules'
ORDER BY index_name, seq_in_index;

SELECT kcu.table_name, kcu.constraint_name, kcu.column_name,
       kcu.referenced_table_name, kcu.referenced_column_name
FROM information_schema.key_column_usage kcu
WHERE kcu.table_schema = DATABASE()
  AND kcu.referenced_table_name IS NOT NULL
  AND kcu.table_name IN ('medication_schedules', 'dose_logs', 'inventory_movements',
                         'inventory_dose_effects', 'dose_photos')
ORDER BY kcu.table_name, kcu.constraint_name, kcu.ordinal_position;

SELECT 'medications' AS table_name, COUNT(*) AS row_count FROM medications
UNION ALL SELECT 'medication_schedules', COUNT(*) FROM medication_schedules
UNION ALL SELECT 'dose_logs', COUNT(*) FROM dose_logs
UNION ALL SELECT 'inventory_movements', COUNT(*) FROM inventory_movements
UNION ALL SELECT 'dose_photos', COUNT(*) FROM dose_photos;

-- Run only if information_schema.tables confirms this table exists.
SELECT COUNT(*) AS detail_version_rows FROM medication_detail_versions;
```

Expected target must remain `mediai_phase6b_disposable_20261229`, account `mediai_phase6b@localhost`, port `3307`. Stop if any value differs. Save the outputs locally without including private records.

## Backup before any recovery

Keep the backend stopped. From PowerShell, create a protected backup directory outside the Git repository and use `mysqldump` with an interactive password prompt. Do not put the password on the command line:

```powershell
$backupDir = Join-Path $env:USERPROFILE 'MediAI-Phase6B-Backups'
New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
$dumpPath = Join-Path $backupDir 'mediai_phase6b_disposable_20261229-before-v12-recovery.sql'
mysqldump --host=127.0.0.1 --port=3307 --user=mediai_phase6b --password --single-transaction --routines --triggers --events --result-file=$dumpPath mediai_phase6b_disposable_20261229
```

Enter the password only at the prompt. Confirm the dump exists, is non-empty, and is readable by the local MySQL client before considering recovery. Restrict access to the backup directory and keep the dump outside source control. No backup has been created by this change.

## Recovery decision sequence

1. Compare the read-only history, columns, indexes, foreign keys, and row counts with the pre-failure notes. V1-V11 must remain successful and the target must match exactly.
2. Confirm the `medication_schedules.medication_id -> medications.id` foreign key is still present. Confirm any schedule-linked dose/inventory/photo foreign keys remain present. Stop if any expected FK is absent.
3. Confirm whether V12 is absent or marked failed and identify which columns/indexes/tables committed. MySQL DDL can commit each statement independently.
4. Take and verify the protected logical backup above.
5. Only after explicit approval, use Flyway repair for a failed history record if needed. Repair only removes the failed history marker; it does not roll back partial DDL or restore data. Never use `clean`, drop tables, recreate the database, disable FK checks, or reset data.
6. After approval to continue, start the corrected application against this exact disposable target. The corrected V12 checks for already-added columns and indexes, creates a non-unique `medication_id` index before dropping only the legacy unique `(medication_id, scheduled_time)` key, preserves all foreign keys, and backfills missing initial detail versions without replacing existing rows.
7. Verify V12 success and compare aggregate row counts/history after migration. Run the schedule/history regression checks before mobile testing.

If the detail-version table exists but has an unexpected/partial column layout, stop and review the table definition and backup before any repair. The corrected migration intentionally fails closed in that case instead of altering an unknown table.
