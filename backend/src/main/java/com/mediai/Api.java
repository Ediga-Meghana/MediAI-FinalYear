package com.mediai;
import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.sql.Timestamp;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.Clock;
import java.time.ZoneId;
import java.time.ZonedDateTime;
import java.util.ArrayList;
import java.util.Base64;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.JwsHeader;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.jwt.JwtClaimsSet;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtEncoderParameters;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

@RestController
@RequestMapping("/api")
public class Api {

    private final JdbcTemplate db;
    private final PasswordEncoder passwords;
    private final JwtEncoder encoder;
    private final Clock doseClock;
    private final RequestLimits limits;
    private final String dummyPasswordHash;

    private static final ZoneId ZONE =
            ZoneId.of("Asia/Kolkata");

    private static final SecureRandom RANDOM =
            new SecureRandom();

    // Demonstration grace period.
    private static final int OVERDUE_GRACE_MINUTES = 2;

    public Api(
            JdbcTemplate db,
            PasswordEncoder passwords,
            JwtEncoder encoder,
            Clock doseClock, RequestLimits limits) {

        this.db = db;
        this.passwords = passwords;
        this.encoder = encoder;
        this.doseClock = doseClock.withZone(ZONE);
        this.limits = limits;
        this.dummyPasswordHash = passwords.encode(java.util.UUID.randomUUID().toString());
    }

    // ================= API RECORD TYPES =================

    public record Register(
            @NotBlank @Size(max = 100) String name,
            @NotBlank @Email @Size(max = 254) String email,
            @NotBlank @Size(min = 8, max = 64) String password,
            @NotBlank String role) {
    }

    public record Login(
            @NotBlank @Email @Size(max = 254) String email,
            @NotBlank @Size(max = 64) String password) {
    }

    public record Medicine(
            @NotBlank @Size(max = 120) String name,
            @NotBlank @Size(max = 120) String doseLabel,
            @NotNull @Size(max = 500) String instructions,
            @NotEmpty @Size(max = 8)
            List<@NotNull LocalTime> times) {
    }

    public record Dose(
            @NotNull LocalDate date,
            @NotBlank String status) {
    }

    public record Claim(
            @NotBlank @Size(max = 60) String code) {
    }

    public record User(
            String id,
            String name,
            String email,
            String role) {
    }

    public record Session(
            String token,
            User user) {
    }

    // ================= HELPER METHODS =================

    private static String id() {
        return UUID.randomUUID().toString();
    }

    private static LocalDate localDate(Object value) {
        if (value instanceof LocalDate date) return date;
        if (value instanceof java.sql.Date date) return date.toLocalDate();
        return LocalDate.parse(value.toString());
    }

    private static LocalTime localTime(Object value) {
        if (value instanceof LocalTime time) return time;
        if (value instanceof java.sql.Time time) return time.toLocalTime();
        return LocalTime.parse(value.toString());
    }

    private static String email(String s) {
        return s.trim().toLowerCase(Locale.ROOT);
    }

    private LocalDate today() {
        return LocalDate.now(doseClock);
    }

    private static ResponseStatusException error(
            HttpStatus status,
            String message) {

        return new ResponseStatusException(status, message);
    }

    private User user(String uid) {
        return db.query(
                "SELECT id,name,email,role FROM app_users WHERE id=?",
                (r, n) -> new User(
                        r.getString(1),
                        r.getString(2),
                        r.getString(3),
                        r.getString(4)),
                uid)
                .stream()
                .findFirst()
                .orElseThrow(() -> error(
                        HttpStatus.UNAUTHORIZED,
                        "Account unavailable"));
    }

    private User actor(Jwt jwt) {
        return user(jwt.getSubject());
    }

    private User require(Jwt jwt, String role) {

        User u = actor(jwt);

        if (!u.role().equals(role)) {
            throw error(
                    HttpStatus.FORBIDDEN,
                    "Role not permitted");
        }

        return u;
    }

    private Session session(User u) {

        Instant now = Instant.now();

        JwtClaimsSet claims = JwtClaimsSet.builder()
                .issuer("mediai-local")
                .subject(u.id())
                .issuedAt(now)
                .expiresAt(now.plusSeconds(3600))
                .build();

        String token = encoder.encode(
                JwtEncoderParameters.from(
                        JwsHeader.with(MacAlgorithm.HS256).build(),
                        claims))
                .getTokenValue();

        return new Session(token, u);
    }

    // ================= HEALTH CHECK =================

    @GetMapping("/health")
    public Map<String, Object> health() {

        db.queryForObject("SELECT 1", Integer.class);

        return Map.of(
                "status", "UP",
                "database", "UP");
    }

    // ================= REGISTRATION =================

    @PostMapping("/auth/register")
    @Transactional
    @ResponseStatus(HttpStatus.CREATED)
    public Session register(
            @Valid @RequestBody Register r) {

        if (!Set.of("PATIENT", "CAREGIVER").contains(r.role())) {
            throw error(
                    HttpStatus.BAD_REQUEST,
                    "Choose patient or caregiver");
        }

        if (r.password().getBytes(StandardCharsets.UTF_8).length > 72) {
            throw error(
                    HttpStatus.BAD_REQUEST,
                    "Password too long in bytes");
        }

        String uid = id();

        try {

            db.update(
                    """
                    INSERT INTO app_users
                    (id,name,email,password_hash,role)
                    VALUES(?,?,?,?,?)
                    """,
                    uid,
                    r.name().trim(),
                    email(r.email()),
                    passwords.encode(r.password()),
                    r.role());

        } catch (DuplicateKeyException e) {

            throw error(
                    HttpStatus.CONFLICT,
                    "Account already exists");
        }

        Session result = session(user(uid));

        ActivityAuditApi.record(
                db,
                uid,
                ActivityAuditApi.Event.ACCOUNT_CREATED
        );

        return result;
    }

    // ================= LOGIN =================

    @PostMapping("/auth/login")
    public Session login(
            @Valid @RequestBody Login r, jakarta.servlet.http.HttpServletRequest request) {

        limits.check("login-ip:" + hash(request.getRemoteAddr()), 60);
        limits.check("login-user:" + hash(email(r.email())), 10);

        if (r.password().getBytes(StandardCharsets.UTF_8).length > 72) {
            throw error(
                    HttpStatus.UNAUTHORIZED,
                    "Invalid credentials");
        }

        var rows = db.queryForList(
                """
                SELECT id,password_hash
                FROM app_users
                WHERE email=?
                """,
                email(r.email()));

        String encoded = rows.isEmpty() ? dummyPasswordHash : (String) rows.get(0).get("password_hash");
        if (!passwords.matches(r.password(), encoded) || rows.isEmpty()) {

            throw error(
                    HttpStatus.UNAUTHORIZED,
                    "Invalid credentials");
        }

        String uid = (String) rows.get(0).get("id");
        Session result = session(user(uid));

        ActivityAuditApi.record(
                db,
                uid,
                ActivityAuditApi.Event.LOGIN_SUCCESS
        );

        return result;
    }

    @GetMapping("/me")
    public User me(
            @AuthenticationPrincipal Jwt jwt) {

        return actor(jwt);
    }

    // ================= ADD MEDICATION =================

    @PostMapping("/medications")
    @Transactional
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, String> add(
            @AuthenticationPrincipal Jwt jwt,
            @Valid @RequestBody Medicine m) {

        User u = require(jwt, "PATIENT");

        String mid = id();

        Set<LocalTime> times = new LinkedHashSet<>();

        for (LocalTime t : m.times()) {

            if (t.getSecond() != 0 || t.getNano() != 0) {
                throw error(
                        HttpStatus.BAD_REQUEST,
                        "Use whole minutes");
            }

            if (!times.add(t)) {
                throw error(
                        HttpStatus.BAD_REQUEST,
                        "Duplicate schedule time");
            }
        }

        db.update(
                """
                INSERT INTO medications
                (id,patient_id,name,dose_label,instructions,created_on)
                VALUES(?,?,?,?,?,?)
                """,
                mid,
                u.id(),
                m.name().trim(),
                m.doseLabel().trim(),
                m.instructions().trim(),
                today());

        db.update(
                """
                INSERT INTO medication_detail_versions
                    (id, medication_id, name, dose_label, instructions, effective_from)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                id(), mid, m.name().trim(), m.doseLabel().trim(),
                m.instructions().trim(), today());

        for (LocalTime t : times) {

            db.update(
                    """
                    INSERT INTO medication_schedules
                    (id,medication_id,scheduled_time,effective_from)
                    VALUES(?,?,?,?)
                    """,
                    id(),
                    mid,
                    t,
                    today());
        }

        ActivityAuditApi.record(
                db,
                u.id(),
                ActivityAuditApi.Event.MEDICATION_ADDED
        );

        return Map.of("id", mid);
    }

    // ================= GET MEDICATIONS =================

    @GetMapping("/medications")
    public List<Map<String, Object>> medications(
            @AuthenticationPrincipal Jwt jwt) {

        User u = require(jwt, "PATIENT");

        return db.query(
                """
                SELECT m.id,m.name,m.dose_label,
                       m.instructions,m.active,
                       s.id,s.scheduled_time,s.effective_from
                FROM medications m
                JOIN medication_schedules s
                    ON s.medication_id=m.id
                   AND s.effective_until IS NULL
                WHERE m.patient_id=?
                ORDER BY m.name,s.scheduled_time
                """,
                (r, n) -> Map.of(
                        "id", r.getString(1),
                        "name", r.getString(2),
                        "doseLabel", r.getString(3),
                        "instructions", r.getString(4),
                        "active", r.getBoolean(5),
                        "scheduleId", r.getString(6),
                        "time", r.getObject(
                                7, LocalTime.class).toString(),
                        "effectiveFrom", r.getObject(
                                8, LocalDate.class).toString()),
                u.id());
    }

    // ================= EDIT MEDICATION =================

    @PutMapping("/medications/{mid}")
    @Transactional
    public Map<String, String> updateMedication(
            @AuthenticationPrincipal Jwt jwt,
            @PathVariable String mid,
            @Valid @RequestBody Medicine medicine) {

        User patient = require(jwt, "PATIENT");
        List<Map<String, Object>> owned = db.queryForList(
                "SELECT id FROM medications WHERE id=? AND patient_id=? AND active=TRUE FOR UPDATE",
                mid, patient.id());
        if (owned.isEmpty()) {
            throw error(HttpStatus.NOT_FOUND, "Medication not found");
        }

        Set<LocalTime> times = new LinkedHashSet<>();
        for (LocalTime time : medicine.times()) {
            if (time.getSecond() != 0 || time.getNano() != 0) {
                throw error(HttpStatus.BAD_REQUEST, "Use whole minutes");
            }
            if (!times.add(time)) {
                throw error(HttpStatus.BAD_REQUEST, "Duplicate schedule time");
            }
        }

        LocalDate effectiveDate = today().plusDays(1);
        List<Map<String, Object>> currentRows = db.queryForList(
                """
                SELECT id, scheduled_time, effective_from
                FROM medication_schedules
                WHERE medication_id=? AND effective_until IS NULL
                FOR UPDATE
                """, mid);
        Map<LocalTime, String> existing = new LinkedHashMap<>();
        for (Map<String, Object> row : currentRows) {
            LocalTime time = localTime(row.get("scheduled_time"));
            existing.put(time, row.get("id").toString());
        }

        // Changes made today begin tomorrow. Today's dose slots and any queued
        // offline confirmation remain attached to their original schedule IDs.
        LocalDate versionDate = effectiveDate;
        List<Map<String, Object>> latestVersion = db.queryForList(
                """
                SELECT id, effective_from
                FROM medication_detail_versions
                WHERE medication_id=? AND effective_until IS NULL
                ORDER BY effective_from DESC
                FOR UPDATE
                """, mid);
        if (latestVersion.isEmpty()) {
            throw error(HttpStatus.CONFLICT, "Medication history is unavailable");
        }
        String versionId = latestVersion.get(0).get("id").toString();
        LocalDate latestFrom = localDate(latestVersion.get(0).get("effective_from"));
        if (!latestFrom.isBefore(versionDate)) {
            db.update(
                    """
                    UPDATE medication_detail_versions
                    SET name=?, dose_label=?, instructions=?
                    WHERE id=? AND medication_id=?
                    """,
                    medicine.name().trim(), medicine.doseLabel().trim(),
                    medicine.instructions().trim(), versionId, mid);
        } else {
            db.update(
                    "UPDATE medication_detail_versions SET effective_until=? WHERE id=?",
                    versionDate, versionId);
            db.update(
                    """
                    INSERT INTO medication_detail_versions
                        (id, medication_id, name, dose_label, instructions, effective_from)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """,
                    id(), mid, medicine.name().trim(), medicine.doseLabel().trim(),
                    medicine.instructions().trim(), versionDate);
        }

        db.update(
                "UPDATE medications SET name=?, dose_label=?, instructions=? WHERE id=? AND patient_id=?",
                medicine.name().trim(), medicine.doseLabel().trim(),
                medicine.instructions().trim(), mid, patient.id());

        for (var entry : existing.entrySet()) {
            if (!times.contains(entry.getKey())) {
                db.update(
                        "UPDATE medication_schedules SET effective_until=? WHERE id=? AND effective_until IS NULL",
                        versionDate, entry.getValue());
            }
        }
        for (LocalTime time : times) {
            if (!existing.containsKey(time)) {
                db.update(
                        """
                        INSERT INTO medication_schedules
                            (id, medication_id, scheduled_time, effective_from)
                        VALUES (?, ?, ?, ?)
                        """,
                        id(), mid, time, versionDate);
            }
        }

        ActivityAuditApi.record(db, patient.id(),
                ActivityAuditApi.Event.MEDICATION_UPDATED);
        return Map.of("id", mid, "effectiveFrom", versionDate.toString());
    }

    // ================= ARCHIVE MEDICATION =================

    @DeleteMapping("/medications/{mid}")
    @Transactional
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void archive(
            @AuthenticationPrincipal Jwt jwt,
            @PathVariable String mid) {

        User u = require(jwt, "PATIENT");

        int changed = db.update(
                """
                UPDATE medications
                SET active=FALSE, archived_on=?
                WHERE id=? AND patient_id=? AND active=TRUE
                """,
                today(),
                mid,
                u.id());

        if (changed == 0) {
            Integer owned = db.queryForObject(
                    "SELECT COUNT(*) FROM medications WHERE id=? AND patient_id=?",
                    Integer.class,
                    mid,
                    u.id());
            if (owned == null || owned == 0) {
                throw error(HttpStatus.NOT_FOUND, "Medication not found");
            }
            return;
        }

        ActivityAuditApi.record(
                db,
                u.id(),
                ActivityAuditApi.Event.MEDICATION_REMOVED
        );
    }

    // ================= AUTOMATIC OVERDUE DETECTION =================

    private String calculateDoseStatus(
            String recordedStatus,
            LocalDate date,
            LocalTime scheduledTime,
            ZonedDateTime currentTime) {

        // Preserve manually reported statuses.
        if (recordedStatus != null) {
            return recordedStatus;
        }

        ZonedDateTime scheduledDateTime =
                date.atTime(scheduledTime).atZone(ZONE);

        ZonedDateTime graceDeadline =
                scheduledDateTime.plusMinutes(
                        OVERDUE_GRACE_MINUTES);

        // No confirmation received before the deadline.
        if (!currentTime.isBefore(graceDeadline)) {
            return "OVERDUE";
        }

        return "PENDING";
    }

    // ================= DAILY SCHEDULE =================

    private List<Map<String, Object>> daily(
            String patient,
            LocalDate date) {

        ZonedDateTime currentTime =
                ZonedDateTime.now(doseClock);

        return db.query(
                """
                SELECT v.name,
                       v.dose_label,
                       v.instructions,
                       s.id,
                       s.scheduled_time,
                       d.status,
                       d.recorded_at
                FROM medications m
                JOIN medication_detail_versions v
                    ON v.medication_id=m.id
                    AND v.effective_from<=?
                    AND (v.effective_until IS NULL OR v.effective_until>?)
                JOIN medication_schedules s
                    ON s.medication_id=m.id
                    AND s.effective_from<=?
                    AND (s.effective_until IS NULL OR s.effective_until>?)
                LEFT JOIN dose_logs d
                    ON d.schedule_id=s.id
                    AND d.dose_date=?
                WHERE m.patient_id=?
                    AND m.created_on<=?
                    AND (
                        m.active=TRUE
                        OR d.status IS NOT NULL
                    )
                ORDER BY s.scheduled_time,m.name
                """,
                (r, n) -> {

                    Map<String, Object> row =
                            new LinkedHashMap<>();

                    LocalTime scheduledTime =
                            r.getObject(5, LocalTime.class);

                    String recordedStatus =
                            r.getString(6);

                    String calculatedStatus =
                            calculateDoseStatus(
                                    recordedStatus,
                                    date,
                                    scheduledTime,
                                    currentTime);

                    row.put("name", r.getString(1));
                    row.put("doseLabel", r.getString(2));
                    row.put("instructions", r.getString(3));
                    row.put("scheduleId", r.getString(4));
                    row.put("time", scheduledTime.toString());
                    row.put("status", calculatedStatus);

                    row.put(
                            "overdue",
                            "OVERDUE".equals(calculatedStatus));

                    Timestamp stamp = r.getTimestamp(7);

                    row.put(
                            "recordedAt",
                            stamp == null
                                    ? null
                                    : stamp.toInstant().toString());

                    return row;
                },
                date,
                date,
                date,
                date,
                date,
                patient,
                date);
    }

    @GetMapping("/today")
    public Map<String, Object> schedule(
            @AuthenticationPrincipal Jwt jwt) {

        User u = require(jwt, "PATIENT");

        LocalDate date = today();

        return Map.of(
                "date", date,
                "doses", daily(u.id(), date));
    }

    // ================= RECORD MEDICATION DOSE =================

@PutMapping("/doses/{sid}")
@Transactional
public Map<String, String> record(
        @AuthenticationPrincipal Jwt jwt,
        @PathVariable String sid,
        @Valid @RequestBody Dose d,
        @RequestParam(name = "offlineSync", defaultValue = "false")
        boolean offlineSync) {

    User u = require(jwt, "PATIENT");

    if (!d.date().equals(today())
            || !Set.of("TAKEN", "MISSED").contains(d.status())) {

        throw error(
                HttpStatus.BAD_REQUEST,
                "Record today only; choose taken or missed");
    }

    // Lock medication and verify patient ownership.

    var owned = db.queryForList(
            """
            SELECT m.id
            FROM medications m
            JOIN medication_schedules s
                ON s.medication_id = m.id
            WHERE s.id = ?
                AND m.patient_id = ?
                AND (m.active = TRUE OR (? = TRUE AND m.archived_on = ?))
                AND m.created_on <= ?
                AND s.effective_from <= ?
                AND (s.effective_until IS NULL OR s.effective_until > ?)
            FOR UPDATE
            """,
            sid,
            u.id(),
            offlineSync,
            d.date(),
            d.date(),
            d.date(),
            d.date());

    if (owned.isEmpty()) {

        throw error(
                HttpStatus.NOT_FOUND,
                "Schedule not found");
    }

    String medicationId =
            owned.get(0).get("id").toString();

    // Find the previously recorded dose status.

    List<String> previousRows = db.query(
            """
            SELECT status
            FROM dose_logs
            WHERE schedule_id = ?
            AND dose_date = ?
            FOR UPDATE
            """,
            (rs, n) -> rs.getString("status"),
            sid,
            d.date()
    );

    String previousStatus = previousRows.isEmpty()
            ? null
            : previousRows.get(0);

    // Prevent duplicate confirmations and stock deductions.

    if (d.status().equals(previousStatus)) {

        return Map.of(
                "status",
                d.status());
    }

    // An offline retry may not overwrite a different saved confirmation.
    if (offlineSync && previousStatus != null) {
        throw error(
                HttpStatus.CONFLICT,
                "A different confirmation already exists. "
                + "Refresh your schedule before making changes.");
    }

    Timestamp now = Timestamp.from(Instant.now());

    // Save or update the dose log.

    if (previousStatus == null) {

        db.update(
                """
                INSERT INTO dose_logs (
                    schedule_id,
                    dose_date,
                    status,
                    recorded_at
                )
                VALUES (?, ?, ?, ?)
                """,
                sid,
                d.date(),
                d.status(),
                now
        );

    } else {

        db.update(
                """
                UPDATE dose_logs
                SET status = ?,
                    recorded_at = ?
                WHERE schedule_id = ?
                AND dose_date = ?
                """,
                d.status(),
                now,
                sid,
                d.date()
        );
    }

    // Update medication inventory in the same transaction.

    applyDoseInventoryChange(
            medicationId,
            sid,
            d.date(),
            previousStatus,
            d.status()
    );

    ActivityAuditApi.record(
            db,
            u.id(),
            offlineSync
                    ? ActivityAuditApi.Event.OFFLINE_CONFIRMATION_SYNCED
                    : ActivityAuditApi.Event.DOSE_RECORDED
    );

    return Map.of(
            "status",
            d.status());
}


// ================= INVENTORY HELPER MODELS =================

private record InventoryDoseStock(
        BigDecimal stockQuantity,
        BigDecimal doseQuantity
) {}

private record InventoryDoseEffect(
        BigDecimal expectedQuantity,
        BigDecimal deductedQuantity
) {}


// ================= AUTOMATIC INVENTORY UPDATE =================

private void applyDoseInventoryChange(

        String medicationId,
        String scheduleId,
        LocalDate doseDate,
        String previousStatus,
        String newStatus

) {

    // Do nothing when the status has not changed.

    if (newStatus.equals(previousStatus)) {
        return;
    }

    // Lock the inventory record.

    List<InventoryDoseStock> inventory = db.query(
            """
            SELECT stock_quantity, dose_quantity
            FROM medication_inventory
            WHERE medication_id = ?
            FOR UPDATE
            """,
            (rs, n) -> new InventoryDoseStock(
                    rs.getBigDecimal("stock_quantity"),
                    rs.getBigDecimal("dose_quantity")
            ),
            medicationId
    );

    // Medication intake still works if inventory is not configured.

    if (inventory.isEmpty()) {
        return;
    }

    InventoryDoseStock current = inventory.get(0);

    BigDecimal stock = current.stockQuantity();

    // Find any existing deduction for this scheduled dose.

    List<InventoryDoseEffect> effects = db.query(
            """
            SELECT expected_quantity, deducted_quantity
            FROM inventory_dose_effects
            WHERE schedule_id = ?
            AND dose_date = ?
            AND medication_id = ?
            FOR UPDATE
            """,
            (rs, n) -> new InventoryDoseEffect(
                    rs.getBigDecimal("expected_quantity"),
                    rs.getBigDecimal("deducted_quantity")
            ),
            scheduleId,
            doseDate,
            medicationId
    );

    // ================= DOSE MARKED TAKEN =================

    if ("TAKEN".equals(newStatus)) {

        // Extra protection against duplicate deduction.

        if (!effects.isEmpty()) {
            return;
        }

        BigDecimal expected =
                current.doseQuantity();

        // Never allow the displayed stock to become negative.

        BigDecimal deducted =
                stock.min(expected);

        BigDecimal remaining =
                stock.subtract(deducted);

        db.update(
                """
                UPDATE medication_inventory
                SET stock_quantity = ?
                WHERE medication_id = ?
                """,
                remaining,
                medicationId
        );

        // Remember the exact quantity deducted for this dose.

        db.update(
                """
                INSERT INTO inventory_dose_effects (
                    schedule_id,
                    dose_date,
                    medication_id,
                    expected_quantity,
                    deducted_quantity
                )
                VALUES (?, ?, ?, ?, ?)
                """,
                scheduleId,
                doseDate,
                medicationId,
                expected,
                deducted
        );

        String notes;

        if (deducted.compareTo(expected) < 0) {

            notes = "Recorded stock was insufficient. "
                    + "Review the physical medicine quantity.";

        } else {

            notes = "Dose confirmed as taken.";
        }

        recordDoseInventoryMovement(
                medicationId,
                scheduleId,
                doseDate,
                "DOSE_TAKEN",
                deducted.negate(),
                remaining,
                expected,
                notes
        );

        return;
    }

    // ================= TAKEN CORRECTED TO MISSED =================

    if ("TAKEN".equals(previousStatus)
            && "MISSED".equals(newStatus)
            && !effects.isEmpty()) {

        InventoryDoseEffect effect = effects.get(0);

        // Reverse the original deducted quantity, not the
        // patient's currently configured quantity per intake.

        BigDecimal restored =
                effect.deductedQuantity();

        BigDecimal remaining =
                stock.add(restored);

        BigDecimal maximum =
                new BigDecimal("999999999.999");

        if (remaining.compareTo(maximum) > 0) {

            throw error(
                    HttpStatus.BAD_REQUEST,
                    "Stock quantity exceeds the supported limit. "
                    + "Please correct your inventory count first.");
        }

        db.update(
                """
                UPDATE medication_inventory
                SET stock_quantity = ?
                WHERE medication_id = ?
                """,
                remaining,
                medicationId
        );

        db.update(
                """
                DELETE FROM inventory_dose_effects
                WHERE schedule_id = ?
                AND dose_date = ?
                AND medication_id = ?
                """,
                scheduleId,
                doseDate,
                medicationId
        );

        recordDoseInventoryMovement(
                medicationId,
                scheduleId,
                doseDate,
                "DOSE_REVERSED",
                restored,
                remaining,
                effect.expectedQuantity(),
                "Dose status corrected from taken to missed."
        );
    }
}


// ================= RECORD DOSE STOCK HISTORY =================

private void recordDoseInventoryMovement(

        String medicationId,
        String scheduleId,
        LocalDate doseDate,
        String movementType,
        BigDecimal quantityChange,
        BigDecimal stockAfter,
        BigDecimal expectedDoseQuantity,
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
                expected_dose_quantity,
                schedule_id,
                dose_date,
                notes
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            UUID.randomUUID().toString(),
            medicationId,
            movementType,
            quantityChange,
            stockAfter,
            expectedDoseQuantity,
            scheduleId,
            doseDate,
            notes
    );
}

    // ================= INVITATION SECURITY =================

    private static String hash(String s) {

        try {

            return HexFormat.of().formatHex(
                    MessageDigest.getInstance("SHA-256")
                            .digest(s.getBytes(StandardCharsets.UTF_8)));

        } catch (NoSuchAlgorithmException e) {

            throw new IllegalStateException(e);
        }
    }

    // ================= CAREGIVER INVITATIONS =================

    @PostMapping("/caregiver/invites")
    @Transactional
    public Map<String, Object> invite(
            @AuthenticationPrincipal Jwt jwt) {

        User u = require(jwt, "PATIENT");

        limits.check("invite:" + u.id(), 5);
        byte[] bytes = new byte[24];

        RANDOM.nextBytes(bytes);

        String code = Base64.getUrlEncoder()
                .withoutPadding()
                .encodeToString(bytes);

        Instant expiry =
                Instant.now().plusSeconds(900);

        db.update(
                """
                DELETE FROM caregiver_invites
                WHERE patient_id=?
                """,
                u.id());

        db.update(
                """
                INSERT INTO caregiver_invites
                (code_hash,patient_id,expires_at)
                VALUES(?,?,?)
                """,
                hash(code),
                u.id(),
                Timestamp.from(expiry));

        return Map.of(
                "code", code,
                "expiresAt", expiry.toString());
    }

    // ================= CONNECT CAREGIVER =================

    @PostMapping("/caregiver/claim")
    @Transactional
    public Map<String, String> claim(
            @AuthenticationPrincipal Jwt jwt,
            @Valid @RequestBody Claim c) {

        User u = require(jwt, "CAREGIVER");

        limits.check("claim:" + u.id(), 10);
        String codeHash = hash(c.code().trim());

        List<String> patients = db.query(
                """
                SELECT patient_id
                FROM caregiver_invites
                WHERE code_hash=?
                    AND expires_at>?
                FOR UPDATE
                """,
                (r, n) -> r.getString(1),
                codeHash,
                Timestamp.from(Instant.now()));

        if (patients.isEmpty()) {

            throw error(
                    HttpStatus.NOT_FOUND,
                    "Invite invalid or expired");
        }

        String patientId = patients.get(0);

        Integer existing = db.queryForObject(
                """
                SELECT COUNT(*)
                FROM caregiver_connections
                WHERE patient_id=?
                    AND caregiver_id=?
                """,
                Integer.class,
                patientId,
                u.id());

        if (existing != null && existing == 0) {

            db.update(
                    """
                    INSERT INTO caregiver_connections
                    (patient_id,caregiver_id)
                    VALUES(?,?)
                    """,
                    patientId,
                    u.id());

            ActivityAuditApi.record(
                    db,
                    u.id(),
                    ActivityAuditApi.Event.CAREGIVER_CONNECTED
            );
        }

        db.update(
                """
                DELETE FROM caregiver_invites
                WHERE code_hash=?
                """,
                codeHash);

        return Map.of(
                "patientId", patientId);
    }

    // ================= LIST CONNECTIONS =================

    @GetMapping("/caregiver/connections")
    public List<Map<String, String>> connections(
            @AuthenticationPrincipal Jwt jwt) {

        User u = actor(jwt);

        String sql = u.role().equals("PATIENT")
                ? """
                  SELECT a.id,a.name
                  FROM caregiver_connections c
                  JOIN app_users a
                      ON a.id=c.caregiver_id
                  WHERE c.patient_id=?
                  """
                : """
                  SELECT a.id,a.name
                  FROM caregiver_connections c
                  JOIN app_users a
                      ON a.id=c.patient_id
                  WHERE c.caregiver_id=?
                  """;

        return db.query(
                sql,
                (r, n) -> Map.of(
                        "id", r.getString(1),
                        "name", r.getString(2)),
                u.id());
    }

    // ================= REVOKE CAREGIVER ACCESS =================

    @DeleteMapping("/caregiver/connections/{cid}")
    @Transactional
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void revoke(
            @AuthenticationPrincipal Jwt jwt,
            @PathVariable String cid) {

        User u = require(jwt, "PATIENT");

        int changed = db.update(
                """
                DELETE FROM caregiver_connections
                WHERE patient_id=?
                    AND caregiver_id=?
                """,
                u.id(),
                cid);

        if (changed > 0) {
            ActivityAuditApi.record(
                    db,
                    u.id(),
                    ActivityAuditApi.Event.CAREGIVER_REMOVED
            );
        }
    }

    // ================= CAREGIVER PATIENT SCHEDULE =================

    
    
// ================= CAREGIVER ALERTS =================



// ================= MEDICATION HISTORY =================

@GetMapping("/history")
@Transactional(readOnly = true)
public Map<String, Object> medicationHistory(
        @AuthenticationPrincipal Jwt jwt,
        @RequestParam(defaultValue = "7") int days) {

    User patient = require(jwt, "PATIENT");

    if (days != 7 && days != 30) {
        throw error(
                HttpStatus.BAD_REQUEST,
                "Choose 7 or 30 days");
    }

    LocalDate endDate = today();

    LocalDate startDate =
            endDate.minusDays(days - 1);

    // Retrieve recorded doses belonging to this patient.

    List<Map<String, Object>> records = db.query(
            """
            SELECT d.dose_date,
                   v.name,
                   v.dose_label,
                   s.scheduled_time,
                   d.status,
                   d.recorded_at,
                   s.id
            FROM dose_logs d
            JOIN medication_schedules s
                ON s.id=d.schedule_id
            JOIN medications m
                ON m.id=s.medication_id
            JOIN medication_detail_versions v
                ON v.medication_id=m.id
                AND v.effective_from<=d.dose_date
                AND (v.effective_until IS NULL OR v.effective_until>d.dose_date)
            WHERE m.patient_id=?
                AND d.dose_date BETWEEN ? AND ?
            ORDER BY d.dose_date DESC,
                     s.scheduled_time DESC
            """,
            (r, n) -> {

                Map<String, Object> record =
                        new LinkedHashMap<>();

                record.put(
                        "date",
                        r.getObject(
                                1, LocalDate.class).toString());

                record.put(
                        "medicationName",
                        r.getString(2));

                record.put(
                        "doseLabel",
                        r.getString(3));

                record.put(
                        "scheduledTime",
                        r.getObject(
                                4, LocalTime.class).toString());

                record.put(
                        "status",
                        r.getString(5));

                Timestamp recordedAt =
                        r.getTimestamp(6);

                record.put(
                        "recordedAt",
                        recordedAt == null
                                ? null
                                : recordedAt.toInstant().toString());

                record.put(
                        "scheduleId",
                        r.getString(7));

                return record;
            },
            patient.id(),
            startDate,
            endDate);

    // Calculate totals using recorded confirmations.

    int taken = 0;
    int missed = 0;

    Map<String, int[]> dailyCounts =
            new LinkedHashMap<>();

    // Include days with no recorded confirmations.

    for (int i = 0; i < days; i++) {

        String date =
                startDate.plusDays(i).toString();

        dailyCounts.put(
                date,
                new int[]{0, 0});
    }

    for (Map<String, Object> record : records) {

        String status =
                String.valueOf(record.get("status"));

        String date =
                String.valueOf(record.get("date"));

        int[] counts = dailyCounts.get(date);

        if ("TAKEN".equals(status)) {

            taken++;

            if (counts != null) {
                counts[0]++;
            }

        } else if ("MISSED".equals(status)) {

            missed++;

            if (counts != null) {
                counts[1]++;
            }
        }
    }

    int totalReported = taken + missed;

    Double reportedTakenPercentage =
            totalReported == 0
                    ? null
                    : Math.round(
                            taken * 1000.0 / totalReported
                      ) / 10.0;

    List<Map<String, Object>> dailySummary =
            new ArrayList<>();

    for (Map.Entry<String, int[]> entry
            : dailyCounts.entrySet()) {

        dailySummary.add(
                Map.of(
                        "date", entry.getKey(),
                        "taken", entry.getValue()[0],
                        "missed", entry.getValue()[1]));
    }

    Map<String, Object> response =
            new LinkedHashMap<>();

    response.put("days", days);
    response.put("startDate", startDate.toString());
    response.put("endDate", endDate.toString());
    response.put("totalReported", totalReported);
    response.put("taken", taken);
    response.put("missed", missed);

    response.put(
            "reportedTakenPercentage",
            reportedTakenPercentage);

    response.put(
            "dailySummary",
            dailySummary);

    response.put(
            "records",
            records);

    return response;
}

@Transactional(readOnly = true)
public Map<String, Object> caregiverAlerts(
        @AuthenticationPrincipal Jwt jwt) {

    User caregiver = require(jwt, "CAREGIVER");

    LocalDate date = today();

    // Retrieve only patients who authorized this caregiver.

    List<Map<String, String>> patients = db.query(
            """
            SELECT a.id,a.name
            FROM caregiver_connections c
            JOIN app_users a
                ON a.id=c.patient_id
            WHERE c.caregiver_id=?
                AND a.role='PATIENT'
            """,
            (r, n) -> Map.of(
                    "id", r.getString(1),
                    "name", r.getString(2)),
            caregiver.id());

    List<Map<String, Object>> alerts =
            new ArrayList<>();

    // Check each authorized patient's daily schedule.

    for (Map<String, String> patient : patients) {

        String patientId = patient.get("id");
        String patientName = patient.get("name");

        List<Map<String, Object>> doses =
                daily(patientId, date);

        for (Map<String, Object> dose : doses) {

            String status =
                    String.valueOf(dose.get("status"));

            // Only overdue confirmations and
            // self-reported missed doses generate alerts.

            if (!"OVERDUE".equals(status)
                    && !"MISSED".equals(status)) {
                continue;
            }

            Map<String, Object> alert =
                    new LinkedHashMap<>();

            alert.put(
                    "id",
                    patientId + ":"
                    + dose.get("scheduleId") + ":"
                    + date);

            alert.put(
                    "patientId", patientId);

            alert.put(
                    "patientName", patientName);

            alert.put(
                    "medicationName", dose.get("name"));

            alert.put(
                    "scheduleId", dose.get("scheduleId"));

            alert.put(
                    "scheduledTime", dose.get("time"));

            alert.put(
                    "date", date.toString());

            alert.put(
                    "status", status);

            if ("OVERDUE".equals(status)) {

                alert.put(
                        "message",
                        "A scheduled medication has "
                        + "not been confirmed.");

            } else {

                alert.put(
                        "message",
                        "The patient reported "
                        + "a missed medication.");
            }

            alerts.add(alert);
        }
    }

    return Map.of(
            "date", date.toString(),
            "totalAlerts", alerts.size(),
            "alerts", alerts);
}

    @GetMapping("/caregiver/patients/{pid}/today")
    @Transactional(readOnly = true)
    public Map<String, Object> caregiverToday(
            @AuthenticationPrincipal Jwt jwt,
            @PathVariable String pid) {

        User u = require(jwt, "CAREGIVER");

        Integer access = db.queryForObject(
                """
                SELECT COUNT(*)
                FROM caregiver_connections
                WHERE patient_id=?
                    AND caregiver_id=?
                """,
                Integer.class,
                pid,
                u.id());

        if (access == null || access == 0) {

            throw error(
                    HttpStatus.FORBIDDEN,
                    "Patient has not granted access");
        }

        LocalDate date = today();

        return Map.of(
                "date", date,
                "doses", daily(pid, date));
    }
}
