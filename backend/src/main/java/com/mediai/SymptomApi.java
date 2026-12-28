package com.mediai;

import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/symptoms")
public class SymptomApi {

    private final JdbcTemplate db;

    private static final ZoneId ZONE =
            ZoneId.of("Asia/Kolkata");

    private static final Set<String> SEVERITIES =
            Set.of("MILD", "MODERATE", "SEVERE");

    public SymptomApi(JdbcTemplate db) {
        this.db = db;
    }

    // ================= PATIENT SECURITY =================

    private String requirePatient(Jwt jwt) {

        if (jwt == null || jwt.getSubject() == null) {

            throw new ResponseStatusException(
                    HttpStatus.UNAUTHORIZED,
                    "Please sign in."
            );
        }

        String patientId = jwt.getSubject();

        Integer count = db.queryForObject(
                """
                SELECT COUNT(*)
                FROM app_users
                WHERE id = ?
                  AND role = 'PATIENT'
                """,
                Integer.class,
                patientId
        );

        if (count == null || count != 1) {

            throw new ResponseStatusException(
                    HttpStatus.FORBIDDEN,
                    "Patient access required."
            );
        }

        return patientId;
    }

    // ================= REQUEST STRUCTURE =================

    public record SymptomRequest(

            String symptomName,

            String severity,

            LocalDate symptomDate,

            String notes,

            Boolean wantsHelp

    ) {}

    // ================= VALIDATE INPUT =================

    private void validate(SymptomRequest request) {

        if (request.symptomName() == null ||
                request.symptomName().isBlank() ||
                request.symptomName().trim().length() > 120) {

            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Enter a valid symptom name."
            );
        }

        if (request.severity() == null ||
                !SEVERITIES.contains(request.severity())) {

            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Choose mild, moderate or severe."
            );
        }

        if (request.symptomDate() == null ||
                request.symptomDate()
                        .isAfter(LocalDate.now(ZONE))) {

            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Choose today or an earlier date."
            );
        }

        if (request.notes() != null &&
                request.notes().length() > 1000) {

            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Notes must be within 1000 characters."
            );
        }
    }

    // ================= SAVE NEW SYMPTOM =================

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, Object> create(

            @AuthenticationPrincipal Jwt jwt,

            @RequestBody SymptomRequest request
    ) {

        String patientId = requirePatient(jwt);

        validate(request);

        String id = UUID.randomUUID().toString();

        String notes = request.notes() == null
                ? ""
                : request.notes().trim();

        boolean wantsHelp =
                Boolean.TRUE.equals(request.wantsHelp());

        db.update(
                """
                INSERT INTO patient_symptoms
                (
                    id,
                    patient_id,
                    symptom_name,
                    severity,
                    symptom_date,
                    notes,
                    wants_help
                )
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,

                id,
                patientId,
                request.symptomName().trim(),
                request.severity(),
                request.symptomDate(),
                notes,
                wantsHelp
        );

        return Map.of(
                "id", id,
                "message", "Symptom recorded successfully.",
                "wantsHelp", wantsHelp
        );
    }

    // ================= VIEW SYMPTOM HISTORY =================

    @GetMapping
    public ResponseEntity<List<Map<String, Object>>> history(

            @AuthenticationPrincipal Jwt jwt
    ) {

        String patientId = requirePatient(jwt);

        List<Map<String, Object>> records =
                db.queryForList(
                        """
                        SELECT
                            id,
                            symptom_name AS symptomName,
                            severity,
                            symptom_date AS symptomDate,
                            notes,
                            wants_help AS wantsHelp,
                            recorded_at AS recordedAt
                        FROM patient_symptoms
                        WHERE patient_id = ?
                        ORDER BY
                            symptom_date DESC,
                            recorded_at DESC
                        LIMIT 100
                        """,
                        patientId
                );

        return ResponseEntity.ok()
                .cacheControl(CacheControl.noStore())
                .body(records);
    }

    // ================= UPDATE SYMPTOM =================

    @PutMapping("/{id}")
    public Map<String, String> update(

            @AuthenticationPrincipal Jwt jwt,

            @PathVariable String id,

            @RequestBody SymptomRequest request
    ) {

        String patientId = requirePatient(jwt);

        validate(request);

        var owned = db.queryForList(
                """
                SELECT id
                FROM patient_symptoms
                WHERE id = ?
                  AND patient_id = ?
                """,
                id,
                patientId
        );

        if (owned.isEmpty()) {

            throw new ResponseStatusException(
                    HttpStatus.NOT_FOUND,
                    "Symptom record not found."
            );
        }

        db.update(
                """
                UPDATE patient_symptoms
                SET
                    symptom_name = ?,
                    severity = ?,
                    symptom_date = ?,
                    notes = ?,
                    wants_help = ?
                WHERE id = ?
                  AND patient_id = ?
                """,

                request.symptomName().trim(),

                request.severity(),

                request.symptomDate(),

                request.notes() == null
                        ? ""
                        : request.notes().trim(),

                Boolean.TRUE.equals(request.wantsHelp()),

                id,

                patientId
        );

        return Map.of(
                "message", "Symptom updated successfully."
        );
    }

    // ================= DELETE SYMPTOM =================

    @DeleteMapping("/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void delete(

            @AuthenticationPrincipal Jwt jwt,

            @PathVariable String id
    ) {

        String patientId = requirePatient(jwt);

        int deleted = db.update(
                """
                DELETE FROM patient_symptoms
                WHERE id = ?
                  AND patient_id = ?
                """,
                id,
                patientId
        );

        if (deleted == 0) {

            throw new ResponseStatusException(
                    HttpStatus.NOT_FOUND,
                    "Symptom record not found."
            );
        }
    }
}