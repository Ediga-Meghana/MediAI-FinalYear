package com.mediai;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;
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
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/caregiver")
public class CaregiverAlertsApi {

    private final JdbcTemplate db;

    private static final ZoneId ZONE =
            ZoneId.of("Asia/Kolkata");

    public CaregiverAlertsApi(JdbcTemplate db) {

        this.db = db;
    }

    // ================= SECURITY =================

    private String requireCaregiver(Jwt jwt) {

        if (jwt == null || jwt.getSubject() == null) {

            throw new ResponseStatusException(
                    HttpStatus.UNAUTHORIZED,
                    "Please sign in."
            );
        }

        String caregiverId = jwt.getSubject();

        Integer count = db.queryForObject(
                """
                SELECT COUNT(*)
                FROM app_users
                WHERE id = ?
                    AND role = 'CAREGIVER'
                """,
                Integer.class,
                caregiverId
        );

        if (count == null || count == 0) {

            throw new ResponseStatusException(
                    HttpStatus.FORBIDDEN,
                    "Caregiver access required."
            );
        }

        return caregiverId;
    }

    // ================= REPORTED MISSED DOSES =================

    private List<Map<String, Object>> missedDoses(
            String caregiverId,
            LocalDate today) {

        return db.queryForList(
                """
                SELECT
                    p.id AS patientId,
                    p.name AS patientName,

                    v.name AS medicationName,

                    CAST(d.dose_date AS CHAR(10)) AS doseDate,
                    SUBSTRING(CAST(s.scheduled_time AS CHAR(8)), 1, 5) AS scheduledTime,

                    'MISSED' AS alertType

                FROM caregiver_connections c

                JOIN app_users p
                    ON p.id = c.patient_id

                JOIN medications m
                    ON m.patient_id = p.id
                JOIN medication_schedules s
                    ON s.medication_id = m.id
                JOIN dose_logs d
                    ON d.schedule_id = s.id
                JOIN medication_detail_versions v
                    ON v.medication_id=m.id
                    AND v.effective_from<=d.dose_date
                    AND (v.effective_until IS NULL OR v.effective_until>d.dose_date)

                WHERE c.caregiver_id = ?

                    AND d.status = 'MISSED'

                    AND s.effective_from <= d.dose_date
                    AND (s.effective_until IS NULL OR s.effective_until > d.dose_date)

                    AND d.dose_date BETWEEN ? AND ?

                ORDER BY d.dose_date DESC,
                         s.scheduled_time DESC

                LIMIT 100
                """,

                caregiverId,
                today.minusDays(6),
                today
        );
    }

    // ================= UNCONFIRMED MEDICINES =================

    private List<Map<String, Object>> unconfirmedDoses(
            String caregiverId,
            LocalDateTime now) {

        LocalDate today = now.toLocalDate();

        return db.queryForList(
                """
                SELECT
                    p.id AS patientId,
                    p.name AS patientName,

                    m.name AS medicationName,

                    CAST(? AS CHAR(10)) AS doseDate,
                    SUBSTRING(CAST(s.scheduled_time AS CHAR(8)), 1, 5) AS scheduledTime,

                    'UNCONFIRMED' AS alertType

                FROM caregiver_connections c

                JOIN app_users p
                    ON p.id = c.patient_id

                JOIN medications m
                    ON m.patient_id = p.id

                JOIN medication_schedules s
                    ON s.medication_id = m.id
                    AND s.effective_from <= ?
                    AND (s.effective_until IS NULL OR s.effective_until > ?)

                LEFT JOIN dose_logs d
                    ON d.schedule_id = s.id
                    AND d.dose_date = ?

                WHERE c.caregiver_id = ?

                    AND m.active = TRUE

                    AND m.created_on <= ?

                    AND s.scheduled_time <= ?

                    AND d.status IS NULL

                ORDER BY s.scheduled_time DESC

                LIMIT 100
                """,

                today,
                today,
                today,
                today,
                caregiverId,
                today,
                now.toLocalTime()
        );
    }

    // ================= LOW MEDICINE SUPPLY =================

    private List<Map<String, Object>> lowStock(
            String caregiverId) {

        return db.queryForList(
                """
                SELECT
                    p.id AS patientId,
                    p.name AS patientName,

                    m.name AS medicationName,

                    i.stock_quantity AS remainingQuantity,

                    i.stock_unit AS stockUnit,

                    i.low_stock_threshold AS alertThreshold,

                    'LOW_STOCK' AS alertType

                FROM caregiver_connections c

                JOIN app_users p
                    ON p.id = c.patient_id

                JOIN medications m
                    ON m.patient_id = p.id

                JOIN medication_inventory i
                    ON i.medication_id = m.id

                WHERE c.caregiver_id = ?

                    AND m.active = TRUE

                    AND i.stock_quantity
                        <= i.low_stock_threshold

                ORDER BY i.stock_quantity ASC

                LIMIT 100
                """,

                caregiverId
        );
    }

    // ================= CONNECTED PATIENT COUNT =================

    private int connectedPatients(
            String caregiverId) {

        Integer count = db.queryForObject(
                """
                SELECT COUNT(*)
                FROM caregiver_connections
                WHERE caregiver_id = ?
                """,

                Integer.class,
                caregiverId
        );

        return count == null ? 0 : count;
    }

    // ================= CAREGIVER ALERTS ENDPOINT =================

    @GetMapping("/alerts")
    @Transactional(readOnly = true)
    public Map<String, Object> getAlerts(
            @AuthenticationPrincipal Jwt jwt) {

        String caregiverId = requireCaregiver(jwt);

        LocalDateTime now = LocalDateTime.now(ZONE);

        LocalDate today = now.toLocalDate();

        List<Map<String, Object>> missed =
                missedDoses(caregiverId, today);

        List<Map<String, Object>> unconfirmed =
                unconfirmedDoses(caregiverId, now);

        List<Map<String, Object>> low =
                lowStock(caregiverId);

        Map<String, Object> response =
                new LinkedHashMap<>();

        response.put(
                "connectedPatients",
                connectedPatients(caregiverId)
        );

        response.put("missedCount", missed.size());

        response.put(
                "unconfirmedCount",
                unconfirmed.size()
        );

        response.put("lowStockCount", low.size());

        response.put(
                "totalAlerts",
                missed.size()
                + unconfirmed.size()
                + low.size()
        );

        response.put("missedDoses", missed);

        response.put("unconfirmedDoses", unconfirmed);

        response.put("lowStockMedicines", low);

        response.put(
                "generatedAt",
                now.toString()
        );

        response.put(
                "message",
                "These alerts are based on saved patient records. "
                + "An unconfirmed dose does not necessarily "
                + "mean the medicine was missed."
        );

        return response;
    }
}
