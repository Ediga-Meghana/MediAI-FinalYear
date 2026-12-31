-- Existing content stays in its original format until an approved migration.
ALTER TABLE medical_documents ADD COLUMN storage_version SMALLINT NOT NULL DEFAULT 0;

CREATE TABLE document_cleanup (
    document_id VARCHAR(36) PRIMARY KEY,
    requested_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    attempts INT NOT NULL DEFAULT 0
);
