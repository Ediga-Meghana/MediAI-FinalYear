package com.mediai;

import java.util.List;
import java.util.Map;

import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/activity")
public class ActivityAuditApi {

    private final JdbcTemplate db;

    public ActivityAuditApi(JdbcTemplate db) {
        this.db = db;
    }

    // ================= SUPPORTED EVENTS =================

    public enum Event {
        LOGIN_SUCCESS,
        ACCOUNT_CREATED,
        MEDICATION_ADDED,
        MEDICATION_UPDATED,
        MEDICATION_REMOVED,
        DOSE_RECORDED,
        OFFLINE_CONFIRMATION_SYNCED,
        CAREGIVER_CONNECTED,
        CAREGIVER_REMOVED
    }

    // ================= RECORD ACTIVITY =================

    public static void record(
            JdbcTemplate db,
            String userId,
            Event event
    ) {
        db.update(
                """
                INSERT INTO audit_events (
                    actor_user_id,
                    event_type
                )
                VALUES (?, ?)
                """,
                userId,
                event.name()
        );
    }

    // ================= VIEW OWN ACTIVITY =================

    @GetMapping
    public ResponseEntity<List<Map<String, String>>> history(
            @AuthenticationPrincipal Jwt jwt
    ) {
        if (jwt == null || jwt.getSubject() == null) {
            throw new ResponseStatusException(
                    HttpStatus.UNAUTHORIZED,
                    "Please sign in."
            );
        }

        String userId = jwt.getSubject();

        List<Map<String, String>> events = db.query(
                """
                SELECT event_type, occurred_at
                FROM audit_events
                WHERE actor_user_id = ?
                ORDER BY occurred_at DESC, id DESC
                LIMIT 100
                """,
                (rs, n) -> Map.of(
                        "eventType",
                        rs.getString("event_type"),

                        "occurredAt",
                        rs.getTimestamp("occurred_at")
                                .toInstant()
                                .toString()
                ),
                userId
        );

        return ResponseEntity.ok()
                .cacheControl(CacheControl.noStore())
                .body(events);
    }
}
