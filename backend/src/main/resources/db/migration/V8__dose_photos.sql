CREATE TABLE dose_photos (
    schedule_id VARCHAR(36) NOT NULL,
    dose_date DATE NOT NULL,
    image_bytes MEDIUMBLOB NOT NULL,
    mime_type VARCHAR(16) NOT NULL,
    uploaded_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP,

    PRIMARY KEY (schedule_id, dose_date),

    FOREIGN KEY (schedule_id, dose_date)
        REFERENCES dose_logs(schedule_id, dose_date),

    CHECK (
        OCTET_LENGTH(image_bytes)
        BETWEEN 1 AND 1048576
    ),

    CHECK (
        mime_type IN ('image/jpeg', 'image/png')
    )
);