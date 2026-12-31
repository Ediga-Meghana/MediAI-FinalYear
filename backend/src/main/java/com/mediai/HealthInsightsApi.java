package com.mediai;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/insights")
public class HealthInsightsApi {

    private final JdbcTemplate db;

    private static final ZoneId ZONE =
            ZoneId.of("Asia/Kolkata");

    public HealthInsightsApi(JdbcTemplate db) {
        this.db = db;
    }

    // ================= SECURITY =================

    private String requirePatient(Jwt jwt) {

        if (jwt == null || jwt.getSubject() == null) {

            throw new ResponseStatusException(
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

            throw new ResponseStatusException(
                    HttpStatus.UNAUTHORIZED,
                    "Account unavailable."
            );
        }

        if (!"PATIENT".equals(roles.get(0))) {

            throw new ResponseStatusException(
                    HttpStatus.FORBIDDEN,
                    "Only patients can view their personal insights."
            );
        }

        return userId;
    }

    // ================= RESPONSE MODELS =================

    public record DoseSummary(
            long taken,
            long missed,
            long totalRecorded,
            Integer reportedTakenPercentage
    ) {}

    public record TodaySummary(
            long scheduled,
            long taken,
            long missed,
            long unconfirmed,
            long upcoming
    ) {}

    public record LifestyleSummary(
            long loggedDays,
            long sleepRecordedDays,
            BigDecimal averageSleepHours,
            long waterRecordedDays,
            BigDecimal averageWaterMl,
            long activityRecordedDays,
            BigDecimal averageActivityMinutes
    ) {}

    public record MeasurementSummary(
            String measurementType,
            BigDecimal primaryValue,
            BigDecimal secondaryValue,
            String measurementContext,
            LocalDateTime measuredAt,
            String unit,
            long totalReadings
    ) {}

    public record MedicineSupply(
            String medicationId,
            String name,
            BigDecimal stockQuantity,
            String stockUnit,
            BigDecimal lowStockThreshold
    ) {}

    public record Insight(
            String category,
            String title,
            String message
    ) {}

    // ================= HELPER =================

    private BigDecimal round(BigDecimal value) {

        if (value == null) {
            return null;
        }

        return value.setScale(
                1,
                RoundingMode.HALF_UP
        );
    }

    private String unit(String type) {

        return switch (type) {

            case "BLOOD_PRESSURE" -> "mmHg";

            case "BLOOD_GLUCOSE" -> "mg/dL";

            case "HEART_RATE" -> "bpm";

            case "WEIGHT" -> "kg";

            default -> "";
        };
    }

    // ================= MEDICATION HISTORY ANALYSIS =================

    private DoseSummary analyzeDoses(
            String patientId,
            LocalDate start,
            LocalDate end
    ) {

        return db.query(
                """
                SELECT

                    COALESCE(
                        SUM(
                            CASE WHEN d.status = 'TAKEN'
                            THEN 1 ELSE 0 END
                        ), 0
                    ) AS taken,

                    COALESCE(
                        SUM(
                            CASE WHEN d.status = 'MISSED'
                            THEN 1 ELSE 0 END
                        ), 0
                    ) AS missed

                FROM dose_logs d

                JOIN medication_schedules s
                    ON s.id = d.schedule_id

                JOIN medications m
                    ON m.id = s.medication_id

                WHERE m.patient_id = ?

                AND d.dose_date BETWEEN ? AND ?
                """,

                (rs, n) -> {

                    long taken = rs.getLong("taken");

                    long missed = rs.getLong("missed");

                    long recorded = taken + missed;

                    Integer percentage = recorded == 0
                            ? null
                            : (int) Math.round(
                                    taken * 100.0 / recorded
                            );

                    return new DoseSummary(
                            taken,
                            missed,
                            recorded,
                            percentage
                    );
                },

                patientId,
                start,
                end

        ).get(0);
    }

    // ================= TODAY'S MEDICATION ANALYSIS =================

    private TodaySummary analyzeToday(
            String patientId,
            LocalDateTime now
    ) {

        LocalDate date = now.toLocalDate();

        return db.query(
                """
                SELECT

                    COUNT(*) AS scheduled,

                    COALESCE(SUM(
                        CASE WHEN d.status = 'TAKEN'
                        THEN 1 ELSE 0 END
                    ), 0) AS taken,

                    COALESCE(SUM(
                        CASE WHEN d.status = 'MISSED'
                        THEN 1 ELSE 0 END
                    ), 0) AS missed,

                    COALESCE(SUM(
                        CASE
                            WHEN d.status IS NULL
                            AND s.scheduled_time <= ?
                            THEN 1 ELSE 0
                        END
                    ), 0) AS unconfirmed,

                    COALESCE(SUM(
                        CASE
                            WHEN d.status IS NULL
                            AND s.scheduled_time > ?
                            THEN 1 ELSE 0
                        END
                    ), 0) AS upcoming

                FROM medications m

                JOIN medication_schedules s
                    ON s.medication_id = m.id
                    AND s.effective_from <= ?
                    AND (s.effective_until IS NULL OR s.effective_until > ?)

                LEFT JOIN dose_logs d
                    ON d.schedule_id = s.id
                    AND d.dose_date = ?

                WHERE m.patient_id = ?
                    AND m.active = TRUE
                    AND m.created_on <= ?
                """,

                (rs, n) -> new TodaySummary(
                        rs.getLong("scheduled"),
                        rs.getLong("taken"),
                        rs.getLong("missed"),
                        rs.getLong("unconfirmed"),
                        rs.getLong("upcoming")
                ),

                now.toLocalTime(),
                now.toLocalTime(),
                date,
                date,
                date,
                patientId,
                date

        ).get(0);
    }

    // ================= LIFESTYLE ANALYSIS =================

    private LifestyleSummary analyzeLifestyle(
            String patientId,
            LocalDate start,
            LocalDate end
    ) {

        return db.query(
                """
                SELECT

                    COUNT(*) AS logged_days,

                    COUNT(sleep_hours)
                        AS sleep_recorded_days,

                    AVG(sleep_hours)
                        AS average_sleep,

                    COUNT(water_ml)
                        AS water_recorded_days,

                    AVG(water_ml)
                        AS average_water,

                    COUNT(activity_minutes)
                        AS activity_recorded_days,

                    AVG(activity_minutes)
                        AS average_activity

                FROM daily_health_logs

                WHERE patient_id = ?

                AND log_date BETWEEN ? AND ?
                """,

                (rs, n) -> new LifestyleSummary(

                        rs.getLong("logged_days"),

                        rs.getLong("sleep_recorded_days"),

                        round(rs.getBigDecimal(
                                "average_sleep"
                        )),

                        rs.getLong("water_recorded_days"),

                        round(rs.getBigDecimal(
                                "average_water"
                        )),

                        rs.getLong("activity_recorded_days"),

                        round(rs.getBigDecimal(
                                "average_activity"
                        ))
                ),

                patientId,
                start,
                end

        ).get(0);
    }

    // ================= HEALTH MEASUREMENT ANALYSIS =================

    private List<MeasurementSummary> analyzeMeasurements(

            String patientId,

            LocalDate start,

            LocalDate end

    ) {

        return db.query(
                """
                SELECT *

                FROM (

                    SELECT

                        measurement_type,

                        primary_value,

                        secondary_value,

                        measurement_context,

                        measured_at,

                        COUNT(*) OVER (
                            PARTITION BY measurement_type
                        ) AS total_readings,

                        ROW_NUMBER() OVER (

                            PARTITION BY measurement_type

                            ORDER BY measured_at DESC, id DESC

                        ) AS row_number_value

                    FROM health_measurements

                    WHERE patient_id = ?

                    AND measured_at >= ?

                    AND measured_at < ?

                ) latest

                WHERE row_number_value = 1

                ORDER BY measurement_type
                """,

                (rs, n) -> new MeasurementSummary(

                        rs.getString("measurement_type"),

                        rs.getBigDecimal("primary_value"),

                        rs.getBigDecimal("secondary_value"),

                        rs.getString("measurement_context"),

                        rs.getObject(
                                "measured_at",
                                LocalDateTime.class
                        ),

                        unit(
                                rs.getString("measurement_type")
                        ),

                        rs.getLong("total_readings")
                ),

                patientId,

                start.atStartOfDay(),

                end.plusDays(1).atStartOfDay()
        );
    }

    // ================= MEDICINE SUPPLY ANALYSIS =================

    private List<MedicineSupply> analyzeMedicineSupply(
            String patientId
    ) {

        return db.query(
                """
                SELECT

                    m.id,

                    m.name,

                    i.stock_quantity,

                    i.stock_unit,

                    i.low_stock_threshold

                FROM medication_inventory i

                JOIN medications m
                    ON m.id = i.medication_id

                WHERE m.patient_id = ?

                AND m.active = TRUE

                AND i.stock_quantity <= i.low_stock_threshold

                ORDER BY m.name
                """,

                (rs, n) -> new MedicineSupply(

                        rs.getString("id"),

                        rs.getString("name"),

                        rs.getBigDecimal("stock_quantity"),

                        rs.getString("stock_unit"),

                        rs.getBigDecimal("low_stock_threshold")
                ),

                patientId
        );
    }

    // ================= PERSONALIZED INSIGHTS =================

    private List<Insight> generateInsights(

            DoseSummary medication,

            TodaySummary today,

            LifestyleSummary lifestyle,

            List<MeasurementSummary> measurements,

            List<MedicineSupply> lowStock

    ) {

        List<Insight> insights = new ArrayList<>();

        // Medication records.

        if (medication.totalRecorded() == 0) {

            insights.add(new Insight(
                    "MEDICATION",
                    "Your medicine records",
                    "No medicine intake has been recorded "
                    + "during the selected period. "
                    + "You can confirm your intake from Today's schedule."
            ));

        } else {

            insights.add(new Insight(
                    "MEDICATION",
                    "Your medicine routine",
                    "You reported taking "
                    + medication.taken()
                    + " doses and missing "
                    + medication.missed()
                    + " doses during the selected period."
            ));
        }

        if (medication.missed() > 0) {

            insights.add(new Insight(
                    "MEDICATION",
                    "Review your reminders",
                    "If you are forgetting medicines, "
                    + "review your reminder settings and daily routine. "
                    + "Ask a healthcare professional if you are "
                    + "unsure what to do after a missed dose."
            ));
        }

        // Unconfirmed doses.

        if (today.unconfirmed() > 0) {

            insights.add(new Insight(
                    "REMINDER",
                    "Update today's medicine records",
                    today.unconfirmed()
                    + " scheduled doses have no confirmation yet. "
                    + "Open Today's schedule to record what happened."
            ));
        }

        // Sleep records.

        if (lifestyle.sleepRecordedDays() > 0) {

            insights.add(new Insight(
                    "LIFESTYLE",
                    "Your sleep routine",
                    "You recorded sleep information on "
                    + lifestyle.sleepRecordedDays()
                    + " days. Your average recorded sleep was "
                    + lifestyle.averageSleepHours()
                    + " hours. Consider keeping a consistent daily routine."
            ));
        }

        // Water records.

        if (lifestyle.waterRecordedDays() > 0) {

            insights.add(new Insight(
                    "LIFESTYLE",
                    "Your water records",
                    "Your average recorded water intake was "
                    + lifestyle.averageWaterMl()
                    + " mL across "
                    + lifestyle.waterRecordedDays()
                    + " logged days. Follow any personalized "
                    + "fluid instructions given by your healthcare professional."
            ));
        }

        // Physical activity records.

        if (lifestyle.activityRecordedDays() > 0) {

            insights.add(new Insight(
                    "LIFESTYLE",
                    "Your activity records",
                    "You recorded physical activity on "
                    + lifestyle.activityRecordedDays()
                    + " days, averaging "
                    + lifestyle.averageActivityMinutes()
                    + " minutes per recorded day."
            ));
        }

        // Health readings.

        if (!measurements.isEmpty()) {

            insights.add(new Insight(
                    "HEALTH",
                    "Review your health readings",
                    "You have recorded "
                    + measurements.size()
                    + " different types of health measurements. "
                    + "Open Health Monitoring to review your history."
            ));
        }

        // Medicine supply.

        if (!lowStock.isEmpty()) {

            insights.add(new Insight(
                    "SUPPLY",
                    "Check your medicine supply",
                    lowStock.size()
                    + " medicines have reached your chosen "
                    + "low-supply alert level. "
                    + "Check your actual medicine supply "
                    + "and buy more if needed."
            ));
        }

        return insights;
    }

    // ================= PROFILE AVAILABILITY =================

    private boolean hasHealthProfile(String patientId) {

        Integer count = db.queryForObject(
                """
                SELECT COUNT(*)
                FROM health_profiles
                WHERE patient_id = ?
                """,
                Integer.class,
                patientId
        );

        return count != null && count > 0;
    }

    // ================= MAIN PERSONALIZED INSIGHTS API =================

    @GetMapping
    @Transactional(readOnly = true)
    public Map<String, Object> getInsights(

            @AuthenticationPrincipal Jwt jwt,

            @RequestParam(
                    name = "days",
                    defaultValue = "7"
            )
            int days

    ) {

        String patientId = requirePatient(jwt);

        if (days != 7 && days != 30) {

            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Choose 7 or 30 days."
            );
        }

        LocalDateTime now = LocalDateTime.now(ZONE);

        LocalDate end = now.toLocalDate();

        LocalDate start = end.minusDays(days - 1L);

        DoseSummary medication =
                analyzeDoses(patientId, start, end);

        TodaySummary today =
                analyzeToday(patientId, now);

        LifestyleSummary lifestyle =
                analyzeLifestyle(patientId, start, end);

        List<MeasurementSummary> measurements =
                analyzeMeasurements(
                        patientId,
                        start,
                        end
                );

        List<MedicineSupply> lowStock =
                analyzeMedicineSupply(patientId);

        List<Insight> insights =
                generateInsights(
                        medication,
                        today,
                        lifestyle,
                        measurements,
                        lowStock
                );

        Map<String, Object> response =
                new LinkedHashMap<>();

        response.put("days", days);

        response.put("startDate", start);

        response.put("endDate", end);

        response.put("healthProfileAvailable",
                hasHealthProfile(patientId));

        response.put("medication", medication);

        response.put("today", today);

        response.put("lifestyle", lifestyle);

        response.put("measurements", measurements);

        response.put("lowStockMedicines", lowStock);

        response.put("insights", insights);

        response.put(
                "disclaimer",
                "These insights are based on your recorded "
                + "information and do not provide a medical diagnosis."
        );

        return response;
    }
}
