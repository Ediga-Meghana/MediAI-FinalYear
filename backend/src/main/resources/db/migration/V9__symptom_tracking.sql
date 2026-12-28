CREATE TABLE patient_symptoms (

    id VARCHAR(36) PRIMARY KEY,

    patient_id VARCHAR(36) NOT NULL,

    symptom_name VARCHAR(120) NOT NULL,

    severity VARCHAR(12) NOT NULL,

    symptom_date DATE NOT NULL,

    notes VARCHAR(1000) NOT NULL DEFAULT '',

    wants_help BOOLEAN NOT NULL DEFAULT FALSE,

    recorded_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_symptom_patient
        FOREIGN KEY (patient_id)
        REFERENCES app_users(id),

    CONSTRAINT chk_symptom_severity
        CHECK (
            severity IN (
                'MILD',
                'MODERATE',
                'SEVERE'
            )
        ),

    INDEX idx_patient_symptoms_date (
        patient_id,
        symptom_date
    )
);