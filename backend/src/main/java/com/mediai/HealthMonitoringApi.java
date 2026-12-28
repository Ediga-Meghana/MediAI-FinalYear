package com.mediai;

import java.math.BigDecimal;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.util.List;
import java.util.Set;
import java.util.UUID;

import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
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
import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.Size;

@RestController
@RequestMapping("/api/health-monitoring")
public class HealthMonitoringApi {

    private final JdbcTemplate db;

    private static final ZoneId ZONE =
            ZoneId.of("Asia/Kolkata");

    private static final Set<String> MEASUREMENT_TYPES =
            Set.of(
                    "BLOOD_PRESSURE",
                    "BLOOD_GLUCOSE",
                    "HEART_RATE",
                    "WEIGHT"
            );

    private static final Set<String> GLUCOSE_CONTEXTS =
            Set.of(
                    "FASTING",
                    "BEFORE_MEAL",
                    "AFTER_MEAL",
                    "RANDOM",
                    "BEDTIME"
            );

    public HealthMonitoringApi(JdbcTemplate db) {
        this.db = db;
    }

    // ================= REQUEST MODELS =================

    public record MeasurementRequest(

            @NotBlank
            String measurementType,

            @NotNull
            @Positive
            @Digits(integer = 7, fraction = 2)
            BigDecimal primaryValue,

            @Positive
            @Digits(integer = 7, fraction = 2)
            BigDecimal secondaryValue,

            @Size(max = 40)
            String measurementContext,

            @NotNull
            LocalDateTime measuredAt,

            @Size(max = 1000)
            String notes

    ) {}

    public record DailyLogRequest(

            @DecimalMin("0.0")
            @DecimalMax("24.0")
            @Digits(integer = 2, fraction = 1)
            BigDecimal sleepHours,

            @Min(0)
            Integer waterMl,

            @Min(0)
            @Max(1440)
            Integer activityMinutes,

            @Size(max = 100)
            String activityType,

            @Size(max = 1000)
            String notes

    ) {}

    // ================= RESPONSE MODELS =================

    public record MeasurementResponse(
            String id,
            String measurementType,
            BigDecimal primaryValue,
            BigDecimal secondaryValue,
            String measurementContext,
            LocalDateTime measuredAt,
            String notes,
            String unit
    ) {}

    public record DailyLogResponse(
            LocalDate logDate,
            BigDecimal sleepHours,
            Integer waterMl,
            Integer activityMinutes,
            String activityType,
            String notes
    ) {}

    // ================= ERROR HANDLING =================

    private ResponseStatusException error(
            HttpStatus status,
            String message
    ) {
        return new ResponseStatusException(
                status,
                message
        );
    }

    // ================= PATIENT AUTHORIZATION =================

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
                (rs, rowNum) -> rs.getString("role"),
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
                    "Only patients can manage their health records."
            );
        }

        return userId;
    }

    // ================= HELPER METHODS =================

    private LocalDate today() {
        return LocalDate.now(ZONE);
    }

    private String optionalText(String value) {

        if (value == null || value.isBlank()) {
            return null;
        }

        return value.trim();
    }

    private static String unit(String type) {

        return switch (type) {
            case "BLOOD_PRESSURE" -> "mmHg";
            case "BLOOD_GLUCOSE" -> "mg/dL";
            case "HEART_RATE" -> "bpm";
            case "WEIGHT" -> "kg";
            default -> "";
        };
    }

    private void validateDays(int days) {

        if (days < 1 || days > 365) {
            throw error(
                    HttpStatus.BAD_REQUEST,
                    "Choose between 1 and 365 days."
            );
        }
    }

    // ================= MEASUREMENT VALIDATION =================

    private void validateMeasurement(
            MeasurementRequest request
    ) {

        String type = request.measurementType();

        if (!MEASUREMENT_TYPES.contains(type)) {
            throw error(
                    HttpStatus.BAD_REQUEST,
                    "Invalid measurement type."
            );
        }

        if (request.measuredAt().isAfter(
                LocalDateTime.now(ZONE).plusMinutes(1)
        )) {
            throw error(
                    HttpStatus.BAD_REQUEST,
                    "Measurement time cannot be in the future."
            );
        }

        if (request.measuredAt().toLocalDate().isBefore(
                LocalDate.of(1900, 1, 1)
        )) {
            throw error(
                    HttpStatus.BAD_REQUEST,
                    "Invalid measurement date."
            );
        }

        if ("BLOOD_PRESSURE".equals(type)) {

            if (request.secondaryValue() == null) {
                throw error(
                        HttpStatus.BAD_REQUEST,
                        "Enter both systolic and diastolic values."
                );
            }

        } else if (request.secondaryValue() != null) {

            throw error(
                    HttpStatus.BAD_REQUEST,
                    "Only blood pressure requires a second value."
            );
        }

        String context = optionalText(
                request.measurementContext()
        );

        if ("BLOOD_GLUCOSE".equals(type)) {

            if (context != null &&
                    !GLUCOSE_CONTEXTS.contains(context)) {

                throw error(
                        HttpStatus.BAD_REQUEST,
                        "Invalid glucose measurement context."
                );
            }

        } else if (context != null) {

            throw error(
                    HttpStatus.BAD_REQUEST,
                    "Measurement context is only supported for blood glucose."
            );
        }
    }

    // ================= DATABASE RESULT MAPPING =================

    private static MeasurementResponse mapMeasurement(
            ResultSet rs,
            int rowNum
    ) throws SQLException {

        String type = rs.getString("measurement_type");

        return new MeasurementResponse(
                rs.getString("id"),
                type,
                rs.getBigDecimal("primary_value"),
                rs.getBigDecimal("secondary_value"),
                rs.getString("measurement_context"),
                rs.getObject(
                        "measured_at",
                        LocalDateTime.class
                ),
                rs.getString("notes"),
                unit(type)
        );
    }

    private static DailyLogResponse mapDailyLog(
            ResultSet rs,
            int rowNum
    ) throws SQLException {

        return new DailyLogResponse(
                rs.getObject(
                        "log_date",
                        LocalDate.class
                ),
                rs.getBigDecimal("sleep_hours"),
                rs.getObject("water_ml", Integer.class),
                rs.getObject("activity_minutes", Integer.class),
                rs.getString("activity_type"),
                rs.getString("notes")
        );
    }

    private MeasurementResponse findMeasurement(
            String patientId,
            String measurementId
    ) {

        return db.query(
                """
                SELECT
                    id,
                    measurement_type,
                    primary_value,
                    secondary_value,
                    measurement_context,
                    measured_at,
                    notes
                FROM health_measurements
                WHERE id = ?
                AND patient_id = ?
                """,
                HealthMonitoringApi::mapMeasurement,
                measurementId,
                patientId
        )
        .stream()
        .findFirst()
        .orElseThrow(() -> error(
                HttpStatus.NOT_FOUND,
                "Health measurement not found."
        ));
    }

    // ================= ADD MEASUREMENT =================

    @PostMapping("/measurements")
    @ResponseStatus(HttpStatus.CREATED)
    @Transactional
    public MeasurementResponse addMeasurement(

            @AuthenticationPrincipal Jwt jwt,

            @Valid
            @RequestBody MeasurementRequest request

    ) {

        String patientId = requirePatient(jwt);

        validateMeasurement(request);

        String id = UUID.randomUUID().toString();

        db.update(
                """
                INSERT INTO health_measurements (
                    id,
                    patient_id,
                    measurement_type,
                    primary_value,
                    secondary_value,
                    measurement_context,
                    measured_at,
                    notes
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                id,
                patientId,
                request.measurementType(),
                request.primaryValue(),
                request.secondaryValue(),
                optionalText(request.measurementContext()),
                request.measuredAt().withNano(0),
                optionalText(request.notes())
        );

        return findMeasurement(patientId, id);
    }

    // ================= VIEW MEASUREMENT HISTORY =================

    @GetMapping("/measurements")
    public List<MeasurementResponse> getMeasurements(

            @AuthenticationPrincipal Jwt jwt,

            @RequestParam(
                    name = "type",
                    required = false
            )
            String type,

            @RequestParam(
                    name = "days",
                    defaultValue = "30"
            )
            int days

    ) {

        String patientId = requirePatient(jwt);

        validateDays(days);

        if (type != null &&
                !MEASUREMENT_TYPES.contains(type)) {

            throw error(
                    HttpStatus.BAD_REQUEST,
                    "Invalid measurement type."
            );
        }

        LocalDateTime start = today()
                .minusDays(days - 1L)
                .atStartOfDay();

        LocalDateTime end = today()
                .plusDays(1)
                .atStartOfDay();

        if (type == null) {

            return db.query(
                    """
                    SELECT
                        id,
                        measurement_type,
                        primary_value,
                        secondary_value,
                        measurement_context,
                        measured_at,
                        notes
                    FROM health_measurements
                    WHERE patient_id = ?
                    AND measured_at >= ?
                    AND measured_at < ?
                    ORDER BY measured_at DESC, id DESC
                    """,
                    HealthMonitoringApi::mapMeasurement,
                    patientId,
                    start,
                    end
            );
        }

        return db.query(
                """
                SELECT
                    id,
                    measurement_type,
                    primary_value,
                    secondary_value,
                    measurement_context,
                    measured_at,
                    notes
                FROM health_measurements
                WHERE patient_id = ?
                AND measurement_type = ?
                AND measured_at >= ?
                AND measured_at < ?
                ORDER BY measured_at DESC, id DESC
                """,
                HealthMonitoringApi::mapMeasurement,
                patientId,
                type,
                start,
                end
        );
    }

    // ================= EDIT MEASUREMENT =================

    @PutMapping("/measurements/{id}")
    @Transactional
    public MeasurementResponse updateMeasurement(

            @AuthenticationPrincipal Jwt jwt,

            @PathVariable("id")
            String id,

            @Valid
            @RequestBody MeasurementRequest request

    ) {

        String patientId = requirePatient(jwt);

        validateMeasurement(request);

        findMeasurement(patientId, id);

        db.update(
                """
                UPDATE health_measurements
                SET
                    measurement_type = ?,
                    primary_value = ?,
                    secondary_value = ?,
                    measurement_context = ?,
                    measured_at = ?,
                    notes = ?
                WHERE id = ?
                AND patient_id = ?
                """,
                request.measurementType(),
                request.primaryValue(),
                request.secondaryValue(),
                optionalText(request.measurementContext()),
                request.measuredAt().withNano(0),
                optionalText(request.notes()),
                id,
                patientId
        );

        return findMeasurement(patientId, id);
    }

    // ================= DELETE MEASUREMENT =================

    @DeleteMapping("/measurements/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    @Transactional
    public void deleteMeasurement(

            @AuthenticationPrincipal Jwt jwt,

            @PathVariable("id")
            String id

    ) {

        String patientId = requirePatient(jwt);

        int deleted = db.update(
                """
                DELETE FROM health_measurements
                WHERE id = ?
                AND patient_id = ?
                """,
                id,
                patientId
        );

        if (deleted == 0) {
            throw error(
                    HttpStatus.NOT_FOUND,
                    "Health measurement not found."
            );
        }
    }

    // ================= DAILY LOG VALIDATION =================

    private void validateDailyLog(
            LocalDate date,
            DailyLogRequest request
    ) {

        if (date.isAfter(today())) {

            throw error(
                    HttpStatus.BAD_REQUEST,
                    "Cannot record a future daily log."
            );
        }

        if (date.isBefore(LocalDate.of(1900, 1, 1))) {

            throw error(
                    HttpStatus.BAD_REQUEST,
                    "Invalid daily log date."
            );
        }

        if (request.sleepHours() == null &&
                request.waterMl() == null &&
                request.activityMinutes() == null &&
                optionalText(request.activityType()) == null &&
                optionalText(request.notes()) == null) {

            throw error(
                    HttpStatus.BAD_REQUEST,
                    "Enter at least one daily health detail."
            );
        }
    }

    // ================= SAVE OR UPDATE DAILY LOG =================

    @PutMapping("/daily-logs/{date}")
    @Transactional
    public DailyLogResponse saveDailyLog(

            @AuthenticationPrincipal Jwt jwt,

            @PathVariable("date")
            @DateTimeFormat(
                    iso = DateTimeFormat.ISO.DATE
            )
            LocalDate date,

            @Valid
            @RequestBody DailyLogRequest request

    ) {

        String patientId = requirePatient(jwt);

        validateDailyLog(date, request);

        String activityType = optionalText(
                request.activityType()
        );

        String notes = optionalText(
                request.notes()
        );

        db.update(
                """
                INSERT INTO daily_health_logs (
                    patient_id,
                    log_date,
                    sleep_hours,
                    water_ml,
                    activity_minutes,
                    activity_type,
                    notes
                )
                VALUES (?, ?, ?, ?, ?, ?, ?)
                ON DUPLICATE KEY UPDATE
                    sleep_hours = ?,
                    water_ml = ?,
                    activity_minutes = ?,
                    activity_type = ?,
                    notes = ?
                """,
                patientId,
                date,
                request.sleepHours(),
                request.waterMl(),
                request.activityMinutes(),
                activityType,
                notes,
                request.sleepHours(),
                request.waterMl(),
                request.activityMinutes(),
                activityType,
                notes
        );

        return new DailyLogResponse(
                date,
                request.sleepHours(),
                request.waterMl(),
                request.activityMinutes(),
                activityType,
                notes
        );
    }

    // ================= VIEW DAILY LOGS =================

    @GetMapping("/daily-logs")
    public List<DailyLogResponse> getDailyLogs(

            @AuthenticationPrincipal Jwt jwt,

            @RequestParam(
                    name = "days",
                    defaultValue = "30"
            )
            int days

    ) {

        String patientId = requirePatient(jwt);

        validateDays(days);

        LocalDate start = today()
                .minusDays(days - 1L);

        return db.query(
                """
                SELECT
                    log_date,
                    sleep_hours,
                    water_ml,
                    activity_minutes,
                    activity_type,
                    notes
                FROM daily_health_logs
                WHERE patient_id = ?
                AND log_date >= ?
                AND log_date <= ?
                ORDER BY log_date DESC
                """,
                HealthMonitoringApi::mapDailyLog,
                patientId,
                start,
                today()
        );
    }

    // ================= VIEW SINGLE DAILY LOG =================

    @GetMapping("/daily-logs/{date}")
    public DailyLogResponse getDailyLog(

            @AuthenticationPrincipal Jwt jwt,

            @PathVariable("date")
            @DateTimeFormat(
                    iso = DateTimeFormat.ISO.DATE
            )
            LocalDate date

    ) {

        String patientId = requirePatient(jwt);

        return db.query(
                """
                SELECT
                    log_date,
                    sleep_hours,
                    water_ml,
                    activity_minutes,
                    activity_type,
                    notes
                FROM daily_health_logs
                WHERE patient_id = ?
                AND log_date = ?
                """,
                HealthMonitoringApi::mapDailyLog,
                patientId,
                date
        )
        .stream()
        .findFirst()
        .orElseThrow(() -> error(
                HttpStatus.NOT_FOUND,
                "No daily health record for this date."
        ));
    }

    // ================= DELETE DAILY LOG =================

    @DeleteMapping("/daily-logs/{date}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    @Transactional
    public void deleteDailyLog(

            @AuthenticationPrincipal Jwt jwt,

            @PathVariable("date")
            @DateTimeFormat(
                    iso = DateTimeFormat.ISO.DATE
            )
            LocalDate date

    ) {

        String patientId = requirePatient(jwt);

        int deleted = db.update(
                """
                DELETE FROM daily_health_logs
                WHERE patient_id = ?
                AND log_date = ?
                """,
                patientId,
                date
        );

        if (deleted == 0) {

            throw error(
                    HttpStatus.NOT_FOUND,
                    "Daily health record not found."
            );
        }
    }
}