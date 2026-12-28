
-- ============================================
-- MediAI V2: Comprehensive Health Profile
-- ============================================

-- 1. PERSONAL AND MEDICAL PROFILE

CREATE TABLE health_profiles (

    patient_id VARCHAR(36) PRIMARY KEY,

    age_group VARCHAR(20),

    gender VARCHAR(40),

    occupation VARCHAR(100),

    medical_conditions VARCHAR(1000),

    medication_allergies VARCHAR(1000),

    food_allergies VARCHAR(1000),

    medical_history VARCHAR(2000),

    doctor_instructions VARCHAR(2000),

    medication_difficulties VARCHAR(1000),

    created_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP,

    FOREIGN KEY (patient_id)
        REFERENCES app_users(id)
        ON DELETE CASCADE
);


-- 2. HEALTH AND LIFESTYLE INFORMATION

CREATE TABLE health_lifestyle (

    patient_id VARCHAR(36) PRIMARY KEY,

    activity_level VARCHAR(30),

    sleep_hours DECIMAL(4,1),

    wake_up_time TIME,

    bedtime TIME,

    dietary_preference VARCHAR(60),

    water_intake_habit VARCHAR(120),

    smoking_status VARCHAR(50),

    alcohol_status VARCHAR(50),

    daily_routine VARCHAR(1000),

    lifestyle_notes VARCHAR(1000),

    created_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP,

    CHECK (
        sleep_hours IS NULL
        OR sleep_hours BETWEEN 0 AND 24
    ),

    FOREIGN KEY (patient_id)
        REFERENCES app_users(id)
        ON DELETE CASCADE
);


-- 3. USER PREFERENCES AND ACCESSIBILITY

CREATE TABLE user_preferences (

    user_id VARCHAR(36) PRIMARY KEY,

    preferred_language VARCHAR(40)
        NOT NULL DEFAULT 'English',

    reminder_language VARCHAR(40)
        NOT NULL DEFAULT 'English',

    reminder_sound BOOLEAN
        NOT NULL DEFAULT TRUE,

    reminder_vibration BOOLEAN
        NOT NULL DEFAULT TRUE,

    large_text_mode BOOLEAN
        NOT NULL DEFAULT FALSE,

    simple_interface_mode BOOLEAN
        NOT NULL DEFAULT FALSE,

    time_format VARCHAR(10)
        NOT NULL DEFAULT '24H',

    created_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP,

    CHECK (time_format IN ('12H', '24H')),

    FOREIGN KEY (user_id)
        REFERENCES app_users(id)
        ON DELETE CASCADE
);


-- 4. EMERGENCY CONTACT MANAGEMENT

CREATE TABLE emergency_contacts (

    id VARCHAR(36) PRIMARY KEY,

    patient_id VARCHAR(36) NOT NULL,

    contact_name VARCHAR(100) NOT NULL,

    relationship VARCHAR(60),

    phone_number VARCHAR(32) NOT NULL,

    alternate_phone VARCHAR(32),

    primary_contact BOOLEAN
        NOT NULL DEFAULT FALSE,

    created_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP,

    FOREIGN KEY (patient_id)
        REFERENCES app_users(id)
        ON DELETE CASCADE
);


-- Improve emergency contact retrieval.

CREATE INDEX idx_emergency_contacts_patient
ON emergency_contacts(patient_id);
