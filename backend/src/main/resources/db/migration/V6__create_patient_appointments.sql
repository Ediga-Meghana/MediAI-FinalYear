CREATE TABLE patient_appointments (
    id VARCHAR(36) PRIMARY KEY,
    patient_id VARCHAR(36) NOT NULL,
    doctor_name VARCHAR(120) NOT NULL,
    clinic_name VARCHAR(160) NOT NULL,
    appointment_at DATETIME NOT NULL,
    visit_reason VARCHAR(250) NOT NULL,
    notes VARCHAR(1000) NOT NULL,
    follow_up_date DATE NULL,
    status VARCHAR(12) NOT NULL DEFAULT 'SCHEDULED',

    CONSTRAINT chk_patient_appointment_status
        CHECK (
            status IN ('SCHEDULED', 'COMPLETED', 'CANCELLED')
        ),

    CONSTRAINT fk_patient_appointments_user
        FOREIGN KEY (patient_id)
        REFERENCES app_users(id),

    INDEX idx_patient_appointment_date (
        patient_id,
        appointment_at
    )
);