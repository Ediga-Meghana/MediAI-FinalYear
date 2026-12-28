-- ================= MEDICATION INVENTORY =================

CREATE TABLE medication_inventory (

    medication_id VARCHAR(36) PRIMARY KEY,

    stock_quantity DECIMAL(12, 3) NOT NULL DEFAULT 0,

    dose_quantity DECIMAL(12, 3) NOT NULL,

    stock_unit VARCHAR(30) NOT NULL,

    low_stock_threshold DECIMAL(12, 3) NOT NULL DEFAULT 0,

    created_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP,

    FOREIGN KEY (medication_id)
        REFERENCES medications(id)
        ON DELETE CASCADE,

    CONSTRAINT chk_inventory_stock
        CHECK (stock_quantity >= 0),

    CONSTRAINT chk_inventory_dose
        CHECK (dose_quantity > 0),

    CONSTRAINT chk_inventory_threshold
        CHECK (low_stock_threshold >= 0)
);


-- ================= INVENTORY MOVEMENT HISTORY =================

CREATE TABLE inventory_movements (

    id VARCHAR(36) PRIMARY KEY,

    medication_id VARCHAR(36) NOT NULL,

    movement_type VARCHAR(30) NOT NULL,

    quantity_change DECIMAL(12, 3) NOT NULL,

    stock_after DECIMAL(12, 3) NOT NULL,

    expected_dose_quantity DECIMAL(12, 3),

    schedule_id VARCHAR(36),

    dose_date DATE,

    notes VARCHAR(500),

    created_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP,

    FOREIGN KEY (medication_id)
        REFERENCES medication_inventory(medication_id)
        ON DELETE CASCADE,

    FOREIGN KEY (schedule_id)
        REFERENCES medication_schedules(id),

    CONSTRAINT chk_inventory_movement_type
        CHECK (
            movement_type IN (
                'INITIAL',
                'REFILL',
                'ADJUSTMENT',
                'DOSE_TAKEN',
                'DOSE_REVERSED'
            )
        ),

    CONSTRAINT chk_movement_stock_after
        CHECK (stock_after >= 0),

    CONSTRAINT chk_expected_dose_quantity
        CHECK (
            expected_dose_quantity IS NULL
            OR expected_dose_quantity > 0
        ),

    CONSTRAINT chk_movement_dose_reference
        CHECK (
            (
                schedule_id IS NULL
                AND dose_date IS NULL
            )
            OR
            (
                schedule_id IS NOT NULL
                AND dose_date IS NOT NULL
            )
        ),

    INDEX idx_inventory_movement_history (
        medication_id,
        created_at
    )
);


-- ================= DOSE INVENTORY EFFECTS =================

CREATE TABLE inventory_dose_effects (

    schedule_id VARCHAR(36) NOT NULL,

    dose_date DATE NOT NULL,

    medication_id VARCHAR(36) NOT NULL,

    expected_quantity DECIMAL(12, 3) NOT NULL,

    deducted_quantity DECIMAL(12, 3) NOT NULL,

    created_at TIMESTAMP NOT NULL
        DEFAULT CURRENT_TIMESTAMP,

    PRIMARY KEY (
        schedule_id,
        dose_date
    ),

    FOREIGN KEY (
        schedule_id,
        dose_date
    )
        REFERENCES dose_logs (
            schedule_id,
            dose_date
        ),

    FOREIGN KEY (medication_id)
        REFERENCES medication_inventory(medication_id)
        ON DELETE CASCADE,

    CONSTRAINT chk_effect_expected_quantity
        CHECK (expected_quantity > 0),

    CONSTRAINT chk_effect_deducted_quantity
        CHECK (
            deducted_quantity >= 0
            AND deducted_quantity <= expected_quantity
        )
);