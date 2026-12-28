-- ================= HEALTH MEASUREMENTS =================

CREATE TABLE health_measurements (
    id VARCHAR(36) PRIMARY KEY,

    patient_id VARCHAR(36) NOT NULL,

    measurement_type VARCHAR(30) NOT NULL,

    primary_value DECIMAL(9, 2) NOT NULL,

    secondary_value DECIMAL(9, 2),

    measurement_context VARCHAR(40),

    measured_at DATETIME NOT NULL,

    notes VARCHAR(1000),

    created_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP,

    FOREIGN KEY (patient_id)
        REFERENCES app_users(id)
        ON DELETE CASCADE,

    CONSTRAINT chk_measurement_type
        CHECK (
            measurement_type IN (
                'BLOOD_PRESSURE',
                'BLOOD_GLUCOSE',
                'HEART_RATE',
                'WEIGHT'
            )
        ),

    CONSTRAINT chk_primary_value
        CHECK (primary_value > 0),

    CONSTRAINT chk_secondary_value
        CHECK (
            (
                measurement_type = 'BLOOD_PRESSURE'
                AND secondary_value IS NOT NULL
                AND secondary_value > 0
            )
            OR
            (
                measurement_type <> 'BLOOD_PRESSURE'
                AND secondary_value IS NULL
            )
        ),

    CONSTRAINT chk_measurement_context
        CHECK (
            measurement_context IS NULL
            OR (
                measurement_type = 'BLOOD_GLUCOSE'
                AND measurement_context IN (
                    'FASTING',
                    'BEFORE_MEAL',
                    'AFTER_MEAL',
                    'RANDOM',
                    'BEDTIME'
                )
            )
        ),

    INDEX idx_measurement_patient_type_date (
        patient_id,
        measurement_type,
        measured_at
    )
);


-- ================= DAILY HEALTH LOGS =================

CREATE TABLE daily_health_logs (
    patient_id VARCHAR(36) NOT NULL,

    log_date DATE NOT NULL,

    sleep_hours DECIMAL(4, 1),

    water_ml INT,

    activity_minutes INT,

    activity_type VARCHAR(100),

    notes VARCHAR(1000),

    created_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP,

    PRIMARY KEY (patient_id, log_date),

    FOREIGN KEY (patient_id)
        REFERENCES app_users(id)
        ON DELETE CASCADE,

    CONSTRAINT chk_daily_sleep_hours
        CHECK (
            sleep_hours IS NULL
            OR sleep_hours BETWEEN 0 AND 24
        ),

    CONSTRAINT chk_daily_water
        CHECK (
            water_ml IS NULL
            OR water_ml >= 0
        ),

    CONSTRAINT chk_daily_activity
        CHECK (
            activity_minutes IS NULL
            OR activity_minutes BETWEEN 0 AND 1440
        )
);