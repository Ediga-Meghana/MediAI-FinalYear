# REST API map

Base: http://127.0.0.1:8080/api in local debug mode only.
All authenticated routes require Authorization: Bearer TOKEN.
Roles are resolved from database per request, not trusted from client input.

| Method | Route | Who | Body / response |
|---|---|---|---|
| GET | /health | Public local | status and database |
| POST | /auth/register | Public local | name, email, password, role (PATIENT or CAREGIVER); token + user |
| POST | /auth/login | Public local | email, password; token + user |
| GET | /me | Authenticated | current identity |
| POST | /medications | Patient | name, doseLabel, instructions, times array (HH:mm:ss, whole minutes) |
| GET | /medications | Patient | schedule rows for own meds |
| DELETE | /medications/{id} | Patient | archive, 204 |
| GET | /today | Patient | date + doses |
| PUT | /doses/{scheduleId} | Patient | date (today), status (TAKEN or MISSED) |
| POST | /caregiver/invites | Patient | returns random single-use code + expiry |
| POST | /caregiver/claim | Caregiver | code |
| GET | /caregiver/connections | Either | connected IDs and names |
| DELETE | /caregiver/connections/{caregiverId} | Patient | revoke, 204 |
| GET | /caregiver/patients/{patientId}/today | Linked caregiver | read-only date + doses |

Errors: 400 invalid input, 401 absent/invalid token or bad credentials, 403 forbidden, 404 missing resource/invalid invite, 409 duplicate account, 500 unexpected error. Login errors do not reveal whether an email exists in the message. Role changes are not supported. No admin self-registration. IDs are UUID strings. Date is server-calculated Asia/Kolkata; daily schedule times are local wall-clock minutes. Dose recordedAt is server timestamp in UTC.

## Relationships

app_users (PATIENT) 1—N medications 1—N medication_schedules 1—N dose_logs
dose_logs has compound primary key (schedule_id, dose_date).

app_users (PATIENT) 1—N caregiver_invites; each invite is hashed, expires in 15 minutes and is consumed once.
app_users (PATIENT) N—N app_users (CAREGIVER) via caregiver_connections. Revocation deletes only the link.

Backend is local, not a deployed clinical service. Unconfirmed doses are PENDING. No automatic alerts or dose recommendations. An invite is a bearer capability; share privately. Creating a new code invalidates the patient's previous unused codes. Rate limiting, persistent/revocable sessions, TLS, audit logging, consent review, encrypted health storage and data retention policies are required before public use.
