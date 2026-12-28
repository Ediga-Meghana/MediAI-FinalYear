CREATE TABLE medical_documents (
    id VARCHAR(36) PRIMARY KEY,
    patient_id VARCHAR(36) NOT NULL,
    original_name VARCHAR(180) NOT NULL,
    document_type VARCHAR(24) NOT NULL,
    mime_type VARCHAR(32) NOT NULL,
    size_bytes BIGINT NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_medical_document_patient
        FOREIGN KEY (patient_id)
        REFERENCES app_users(id),

    CONSTRAINT chk_medical_document_type
        CHECK (
            document_type IN (
                'PRESCRIPTION',
                'REPORT',
                'MEDICINE_PHOTO',
                'OTHER'
            )
        ),

    CONSTRAINT chk_medical_document_size
        CHECK (size_bytes BETWEEN 1 AND 5242880),

    INDEX idx_medical_documents_patient (
        patient_id,
        created_at
    )
);