CREATE TABLE audit_events (
    id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,

    actor_user_id VARCHAR(36) NOT NULL,

    event_type VARCHAR(50) NOT NULL,

    occurred_at TIMESTAMP(6) NOT NULL
        DEFAULT CURRENT_TIMESTAMP(6),

    CONSTRAINT fk_audit_actor
        FOREIGN KEY (actor_user_id)
        REFERENCES app_users(id)
        ON DELETE CASCADE,

    INDEX idx_audit_user_time (
        actor_user_id,
        occurred_at
    )
);