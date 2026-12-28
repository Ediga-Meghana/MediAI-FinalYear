package com.mediai;

import java.math.BigDecimal;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

@RestController
@RequestMapping("/api/inventory")
public class InventoryApi {

    private final JdbcTemplate db;

    private static final BigDecimal MAX_QUANTITY =
            new BigDecimal("999999999.999");

    private static final Set<String> STOCK_UNITS = Set.of(
            "TABLET",
            "CAPSULE",
            "ML",
            "PUFF",
            "DROP",
            "UNIT",
            "OTHER"
    );

    public InventoryApi(JdbcTemplate db) {
        this.db = db;
    }

    // ================= REQUEST MODELS =================

    public record SetupRequest(

            @NotNull
            @PositiveOrZero
            @Digits(integer = 9, fraction = 3)
            BigDecimal initialStock,

            @NotNull
            @Positive
            @Digits(integer = 9, fraction = 3)
            BigDecimal doseQuantity,

            @NotBlank
            @Size(max = 30)
            String stockUnit,

            @NotNull
            @PositiveOrZero
            @Digits(integer = 9, fraction = 3)
            BigDecimal lowStockThreshold

    ) {}

    public record SettingsRequest(

            @NotNull
            @Positive
            @Digits(integer = 9, fraction = 3)
            BigDecimal doseQuantity,

            @NotNull
            @PositiveOrZero
            @Digits(integer = 9, fraction = 3)
            BigDecimal lowStockThreshold

    ) {}

    public record RefillRequest(

            @NotNull
            @Positive
            @Digits(integer = 9, fraction = 3)
            BigDecimal quantity,

            @Size(max = 500)
            String notes

    ) {}

    public record AdjustmentRequest(

            @NotNull
            @PositiveOrZero
            @Digits(integer = 9, fraction = 3)
            BigDecimal stockQuantity,

            @NotBlank
            @Size(max = 500)
            String notes

    ) {}

    // ================= RESPONSE MODEL =================

    public record InventoryResponse(
            String medicationId,
            String name,
            String doseLabel,
            boolean active,
            boolean configured,
            BigDecimal stockQuantity,
            BigDecimal doseQuantity,
            String stockUnit,
            BigDecimal lowStockThreshold,
            boolean lowStock
    ) {}

    // ================= ERROR HANDLING =================

    private ResponseStatusException error(
            HttpStatus status,
            String message
    ) {
        return new ResponseStatusException(status, message);
    }

    // ================= PATIENT SECURITY =================

    private String requirePatient(Jwt jwt) {

        if (jwt == null || jwt.getSubject() == null) {
            throw error(
                    HttpStatus.UNAUTHORIZED,
                    "Please sign in."
            );
        }

        String userId = jwt.getSubject();

        List<String> roles = db.query(
                """
                SELECT role
                FROM app_users
                WHERE id = ?
                """,
                (rs, n) -> rs.getString("role"),
                userId
        );

        if (roles.isEmpty()) {
            throw error(
                    HttpStatus.UNAUTHORIZED,
                    "Account unavailable."
            );
        }

        if (!"PATIENT".equals(roles.get(0))) {
            throw error(
                    HttpStatus.FORBIDDEN,
                    "Only patients can manage their inventory."
            );
        }

        return userId;
    }

    // ================= MEDICATION OWNERSHIP =================

    private void lockMedication(
            String patientId,
            String medicationId
    ) {

        List<String> medicines = db.query(
                """
                SELECT id
                FROM medications
                WHERE id = ?
                AND patient_id = ?
                AND active = TRUE
                FOR UPDATE
                """,
                (rs, n) -> rs.getString("id"),
                medicationId,
                patientId
        );

        if (medicines.isEmpty()) {
            throw error(
                    HttpStatus.NOT_FOUND,
                    "Active medication not found."
            );
        }
    }

    // ================= INVENTORY QUERY =================

    private static final String INVENTORY_SELECT = """
            SELECT
                m.id,
                m.name,
                m.dose_label,
                m.active,
                i.stock_quantity,
                i.dose_quantity,
                i.stock_unit,
                i.low_stock_threshold

            FROM medications m

            LEFT JOIN medication_inventory i
                ON i.medication_id = m.id
            """;

    private InventoryResponse mapInventory(
            java.sql.ResultSet rs,
            int rowNum
    ) throws java.sql.SQLException {

        BigDecimal stock =
                rs.getBigDecimal("stock_quantity");

        BigDecimal threshold =
                rs.getBigDecimal("low_stock_threshold");

        boolean configured = stock != null;

        boolean lowStock =
                configured &&
                threshold != null &&
                stock.compareTo(threshold) <= 0;

        return new InventoryResponse(
                rs.getString("id"),
                rs.getString("name"),
                rs.getString("dose_label"),
                rs.getBoolean("active"),
                configured,
                stock,
                rs.getBigDecimal("dose_quantity"),
                rs.getString("stock_unit"),
                threshold,
                lowStock
        );
    }

    private InventoryResponse getInventory(
            String patientId,
            String medicationId
    ) {

        return db.query(
                INVENTORY_SELECT + """
                WHERE m.patient_id = ?
                AND m.id = ?
                """,
                this::mapInventory,
                patientId,
                medicationId
        )
        .stream()
        .findFirst()
        .orElseThrow(() -> error(
                HttpStatus.NOT_FOUND,
                "Medication not found."
        ));
    }

    // ================= LOCK STOCK RECORD =================

    private BigDecimal lockStock(String medicationId) {

        List<BigDecimal> values = db.query(
                """
                SELECT stock_quantity
                FROM medication_inventory
                WHERE medication_id = ?
                FOR UPDATE
                """,
                (rs, n) -> rs.getBigDecimal(
                        "stock_quantity"
                ),
                medicationId
        );

        if (values.isEmpty()) {
            throw error(
                    HttpStatus.BAD_REQUEST,
                    "Set up medication inventory first."
            );
        }

        return values.get(0);
    }

    // ================= RECORD MOVEMENT =================

    private void recordMovement(
            String medicationId,
            String movementType,
            BigDecimal quantityChange,
            BigDecimal stockAfter,
            String notes
    ) {

        db.update(
                """
                INSERT INTO inventory_movements (
                    id,
                    medication_id,
                    movement_type,
                    quantity_change,
                    stock_after,
                    notes
                )
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                UUID.randomUUID().toString(),
                medicationId,
                movementType,
                quantityChange,
                stockAfter,
                notes
        );
    }

    // ================= VIEW ALL INVENTORY =================

    @GetMapping
    public List<InventoryResponse> getAll(

            @AuthenticationPrincipal Jwt jwt

    ) {

        String patientId = requirePatient(jwt);

        return db.query(
                INVENTORY_SELECT + """
                WHERE m.patient_id = ?
                AND m.active = TRUE
                ORDER BY m.name
                """,
                this::mapInventory,
                patientId
        );
    }

    // ================= SETUP INVENTORY =================

    @PostMapping("/{medicationId}/setup")
    @ResponseStatus(HttpStatus.CREATED)
    @Transactional
    public InventoryResponse setup(

            @AuthenticationPrincipal Jwt jwt,

            @PathVariable("medicationId")
            String medicationId,

            @Valid
            @RequestBody SetupRequest request

    ) {

        String patientId = requirePatient(jwt);

        lockMedication(patientId, medicationId);

        if (!STOCK_UNITS.contains(request.stockUnit())) {
            throw error(
                    HttpStatus.BAD_REQUEST,
                    "Invalid stock unit."
            );
        }

        InventoryResponse existing =
                getInventory(patientId, medicationId);

        if (existing.configured()) {
            throw error(
                    HttpStatus.CONFLICT,
                    "Inventory is already configured."
            );
        }

        db.update(
                """
                INSERT INTO medication_inventory (
                    medication_id,
                    stock_quantity,
                    dose_quantity,
                    stock_unit,
                    low_stock_threshold
                )
                VALUES (?, ?, ?, ?, ?)
                """,

                medicationId,
                request.initialStock(),
                request.doseQuantity(),
                request.stockUnit(),
                request.lowStockThreshold()
        );

        recordMovement(
                medicationId,
                "INITIAL",
                request.initialStock(),
                request.initialStock(),
                "Initial medication inventory"
        );

        return getInventory(patientId, medicationId);
    }

    // ================= UPDATE SETTINGS =================

    @PutMapping("/{medicationId}/settings")
    @Transactional
    public InventoryResponse updateSettings(

            @AuthenticationPrincipal Jwt jwt,

            @PathVariable("medicationId")
            String medicationId,

            @Valid
            @RequestBody SettingsRequest request

    ) {

        String patientId = requirePatient(jwt);

        lockMedication(patientId, medicationId);

        lockStock(medicationId);

        db.update(
                """
                UPDATE medication_inventory
                SET
                    dose_quantity = ?,
                    low_stock_threshold = ?
                WHERE medication_id = ?
                """,
                request.doseQuantity(),
                request.lowStockThreshold(),
                medicationId
        );

        return getInventory(patientId, medicationId);
    }

    // ================= ADD REFILL =================

    @PostMapping("/{medicationId}/refills")
    @Transactional
    public InventoryResponse refill(

            @AuthenticationPrincipal Jwt jwt,

            @PathVariable("medicationId")
            String medicationId,

            @Valid
            @RequestBody RefillRequest request

    ) {

        String patientId = requirePatient(jwt);

        lockMedication(patientId, medicationId);

        BigDecimal currentStock =
                lockStock(medicationId);

        BigDecimal newStock =
                currentStock.add(request.quantity());

        if (newStock.compareTo(MAX_QUANTITY) > 0) {
            throw error(
                    HttpStatus.BAD_REQUEST,
                    "Maximum stock quantity exceeded."
            );
        }

        db.update(
                """
                UPDATE medication_inventory
                SET stock_quantity = ?
                WHERE medication_id = ?
                """,
                newStock,
                medicationId
        );

        recordMovement(
                medicationId,
                "REFILL",
                request.quantity(),
                newStock,
                request.notes()
        );

        return getInventory(patientId, medicationId);
    }

    // ================= MANUAL STOCK CORRECTION =================

    @PutMapping("/{medicationId}/stock")
    @Transactional
    public InventoryResponse adjustStock(

            @AuthenticationPrincipal Jwt jwt,

            @PathVariable("medicationId")
            String medicationId,

            @Valid
            @RequestBody AdjustmentRequest request

    ) {

        String patientId = requirePatient(jwt);

        lockMedication(patientId, medicationId);

        BigDecimal currentStock =
                lockStock(medicationId);

        BigDecimal newStock =
                request.stockQuantity();

        BigDecimal change =
                newStock.subtract(currentStock);

        if (change.signum() != 0) {

            db.update(
                    """
                    UPDATE medication_inventory
                    SET stock_quantity = ?
                    WHERE medication_id = ?
                    """,
                    newStock,
                    medicationId
            );

            recordMovement(
                    medicationId,
                    "ADJUSTMENT",
                    change,
                    newStock,
                    request.notes().trim()
            );
        }

        return getInventory(patientId, medicationId);
    }

    // ================= VIEW MOVEMENT HISTORY =================

    @GetMapping("/{medicationId}/history")
    public List<Map<String, Object>> history(

            @AuthenticationPrincipal Jwt jwt,

            @PathVariable("medicationId")
            String medicationId

    ) {

        String patientId = requirePatient(jwt);

        getInventory(patientId, medicationId);

        return db.queryForList(
                """
                SELECT

                    v.id,
                    v.movement_type AS movementType,
                    v.quantity_change AS quantityChange,
                    v.stock_after AS stockAfter,
                    v.expected_dose_quantity
                        AS expectedDoseQuantity,
                    v.schedule_id AS scheduleId,
                    v.dose_date AS doseDate,
                    v.notes,

                    DATE_FORMAT(
                        CONVERT_TZ(
                            v.created_at,
                            @@session.time_zone,
                            '+05:30'
                        ),
                        '%Y-%m-%d %H:%i:%s'
                    ) AS createdAt

                FROM inventory_movements v

                JOIN medications m
                    ON m.id = v.medication_id

                WHERE v.medication_id = ?
                AND m.patient_id = ?

                ORDER BY v.created_at DESC, v.id DESC

                LIMIT 200
                """,
                medicationId,
                patientId
        );
    }
}