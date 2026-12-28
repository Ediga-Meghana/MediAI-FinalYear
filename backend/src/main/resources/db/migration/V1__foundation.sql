CREATE TABLE app_users (
 id VARCHAR(36) PRIMARY KEY,
 name VARCHAR(100) NOT NULL,
 email VARCHAR(254) NOT NULL UNIQUE,
 password_hash VARCHAR(100) NOT NULL,
 role VARCHAR(12) NOT NULL CHECK (role IN ('PATIENT','CAREGIVER'))
);
CREATE TABLE medications (
 id VARCHAR(36) PRIMARY KEY,
 patient_id VARCHAR(36) NOT NULL,
 name VARCHAR(120) NOT NULL,
 dose_label VARCHAR(120) NOT NULL,
 instructions VARCHAR(500) NOT NULL,
 active BOOLEAN NOT NULL DEFAULT TRUE,
 created_on DATE NOT NULL,
 FOREIGN KEY (patient_id) REFERENCES app_users(id)
);
CREATE TABLE medication_schedules (
 id VARCHAR(36) PRIMARY KEY,
 medication_id VARCHAR(36) NOT NULL,
 scheduled_time TIME NOT NULL,
 UNIQUE (medication_id, scheduled_time),
 FOREIGN KEY (medication_id) REFERENCES medications(id)
);
CREATE TABLE dose_logs (
 schedule_id VARCHAR(36) NOT NULL,
 dose_date DATE NOT NULL,
 status VARCHAR(12) NOT NULL CHECK (status IN ('TAKEN','MISSED')),
 recorded_at TIMESTAMP NOT NULL,
 PRIMARY KEY (schedule_id, dose_date),
 FOREIGN KEY (schedule_id) REFERENCES medication_schedules(id)
);
CREATE TABLE caregiver_invites (
 code_hash VARCHAR(64) PRIMARY KEY,
 patient_id VARCHAR(36) NOT NULL,
 expires_at TIMESTAMP NOT NULL,
 FOREIGN KEY (patient_id) REFERENCES app_users(id)
);
CREATE TABLE caregiver_connections (
 patient_id VARCHAR(36) NOT NULL,
 caregiver_id VARCHAR(36) NOT NULL,
 PRIMARY KEY (patient_id, caregiver_id),
 FOREIGN KEY (patient_id) REFERENCES app_users(id),
 FOREIGN KEY (caregiver_id) REFERENCES app_users(id)
);
