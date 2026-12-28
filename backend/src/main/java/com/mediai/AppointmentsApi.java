package com.mediai;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.format.DateTimeParseException;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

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
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

/**
 * Patient-owned appointment records. The date/time is IST wall-clock time,
 * consistent with MediAI's existing medication schedules.
 */
@RestController
@RequestMapping("/api/appointments")
public class AppointmentsApi {
    private final JdbcTemplate db;
    private static final Set<String> STATUSES =
            Set.of("SCHEDULED", "COMPLETED", "CANCELLED");
    private static final String ROWS = """
            SELECT id, doctor_name AS doctorName, clinic_name AS clinicName,
                   DATE_FORMAT(appointment_at, '%Y-%m-%dT%H:%i') AS appointmentAt,
                   visit_reason AS visitReason, notes,
                   DATE_FORMAT(follow_up_date, '%Y-%m-%d') AS followUpDate,
                   status
            FROM patient_appointments
            WHERE patient_id = ?
            """;

    public AppointmentsApi(JdbcTemplate db) {
        this.db = db;
    }

    public record AppointmentRequest(
            String doctorName, String clinicName, String appointmentAt,
            String visitReason, String notes, String followUpDate, String status) {}

    private record Input(String doctor, String clinic, LocalDateTime at,
                         String reason, String notes, LocalDate followUp, String status) {}

    private ResponseStatusException error(HttpStatus status, String message) {
        return new ResponseStatusException(status, message);
    }

    private String patient(Jwt jwt) {
        if (jwt == null || jwt.getSubject() == null) {
            throw error(HttpStatus.UNAUTHORIZED, "Please sign in.");
        }
        String id = jwt.getSubject();
        Integer count = db.queryForObject(
                "SELECT COUNT(*) FROM app_users WHERE id=? AND role='PATIENT'",
                Integer.class, id);
        if (count == null || count != 1) {
            throw error(HttpStatus.FORBIDDEN, "Patient access required.");
        }
        return id;
    }

    private String text(String value, String label, int max, boolean required) {
        String clean = value == null ? "" : value.trim();
        if ((required && clean.isBlank()) || clean.length() > max) {
            throw error(HttpStatus.BAD_REQUEST,
                    label + (required ? " is required and must be at most " : " must be at most ") + max + " characters.");
        }
        return clean;
    }

    private Input validate(AppointmentRequest request, boolean creating) {
        if (request == null) throw error(HttpStatus.BAD_REQUEST, "Appointment details required.");
        String doctor = text(request.doctorName(), "Doctor name", 120, true);
        String clinic = text(request.clinicName(), "Clinic name", 160, false);
        String reason = text(request.visitReason(), "Visit reason", 250, false);
        String notes = text(request.notes(), "Notes", 1000, false);
        LocalDateTime at;
        LocalDate follow = null;
        try {
            if (request.appointmentAt() == null ||
                    !request.appointmentAt().matches("\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}")) {
                throw new DateTimeParseException("Invalid appointment time", "", 0);
            }
            at = LocalDateTime.parse(request.appointmentAt());
            if (request.followUpDate() != null && !request.followUpDate().isBlank()) {
                if (!request.followUpDate().matches("\\d{4}-\\d{2}-\\d{2}")) {
                    throw new DateTimeParseException("Invalid follow-up date", "", 0);
                }
                follow = LocalDate.parse(request.followUpDate());
            }
        } catch (DateTimeParseException e) {
            throw error(HttpStatus.BAD_REQUEST, "Choose a valid appointment date and time (IST).");
        }
        if (at.getYear() < 2000 || at.getYear() > 2100 ||
                (follow != null && (follow.isBefore(at.toLocalDate()) || follow.getYear() > 2100))) {
            throw error(HttpStatus.BAD_REQUEST,
                    "Choose dates between 2000 and 2100. Follow-up cannot precede the appointment.");
        }
        String status = request.status() == null && creating ? "SCHEDULED" : request.status();
        if (status == null || !STATUSES.contains(status)) {
            throw error(HttpStatus.BAD_REQUEST, "Invalid appointment status.");
        }
        return new Input(doctor, clinic, at, reason, notes, follow, status);
    }

    private Map<String, Object> owned(String patient, String id) {
        var rows = db.queryForList(ROWS + " AND id = ?", patient, id);
        if (rows.isEmpty()) throw error(HttpStatus.NOT_FOUND, "Appointment not found.");
        return rows.get(0);
    }

    @GetMapping
    public List<Map<String, Object>> list(@AuthenticationPrincipal Jwt jwt) {
        return db.queryForList(ROWS + " ORDER BY appointment_at DESC, id", patient(jwt));
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    @Transactional
    public Map<String, Object> create(@AuthenticationPrincipal Jwt jwt,
                                       @RequestBody AppointmentRequest request) {
        String patient = patient(jwt);
        Input input = validate(request, true);
        String id = UUID.randomUUID().toString();
        db.update("""
                INSERT INTO patient_appointments
                  (id, patient_id, doctor_name, clinic_name, appointment_at,
                   visit_reason, notes, follow_up_date, status)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, id, patient, input.doctor(), input.clinic(), input.at(),
                input.reason(), input.notes(), input.followUp(), input.status());
        return owned(patient, id);
    }

    @PutMapping("/{id}")
    @Transactional
    public Map<String, Object> update(@AuthenticationPrincipal Jwt jwt,
                                       @PathVariable String id,
                                       @RequestBody AppointmentRequest request) {
        String patient = patient(jwt);
        Input input = validate(request, false);
        db.update("""
                UPDATE patient_appointments
                SET doctor_name=?, clinic_name=?, appointment_at=?, visit_reason=?,
                    notes=?, follow_up_date=?, status=?
                WHERE patient_id=? AND id=?
                """, input.doctor(), input.clinic(), input.at(), input.reason(),
                input.notes(), input.followUp(), input.status(), patient, id);
        return owned(patient, id);
    }

    @DeleteMapping("/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    @Transactional
    public void delete(@AuthenticationPrincipal Jwt jwt, @PathVariable String id) {
        int changed = db.update("DELETE FROM patient_appointments WHERE patient_id=? AND id=?",
                patient(jwt), id);
        if (changed == 0) throw error(HttpStatus.NOT_FOUND, "Appointment not found.");
    }
}
