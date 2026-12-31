package com.mediai;

import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.ArrayList;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.PathVariable;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/assistant")
public class AiAssistantApi {
    private static final Logger log = LoggerFactory.getLogger(AiAssistantApi.class);

    private final AiAssistantService service;
    private final JdbcTemplate db;
    private final OllamaClient ollama;

    public AiAssistantApi(
            AiAssistantService service,
            JdbcTemplate db, OllamaClient ollama) {

        this.service = service;
        this.db = db;
        this.ollama = ollama;
    }

    public record ChatRequest(
        String message,
        List<String> history,
        UUID requestId
) {}

    @DeleteMapping("/chat/{requestId}")
    public void cancel(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID requestId) {
        ollama.cancel(patient(jwt), requestId);
    }

    @PostMapping("/chat")
    public Map<String, String> chat(
            @AuthenticationPrincipal Jwt jwt,
            @RequestBody ChatRequest request) {
        long started = System.nanoTime();
        long authStarted = System.nanoTime();
        long authMs = -1;
        long serviceMs = -1;
        String outcome = "failed";
        try {
            String patientId = patient(jwt);
            authMs = elapsedMs(authStarted);
            if (request.message() == null || request.message().isBlank() || request.message().length() > 1000) {
                throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Enter 1 to 1000 characters.");
            }
            List<String> supplied = request.history() == null ? List.of() : request.history();
            var history = new ArrayList<String>();
            int historyChars = 0;
            for (String turn : supplied.stream().skip(Math.max(0, supplied.size() - 4)).toList()) {
                if (turn == null || turn.isBlank()) continue;
                String bounded = turn.length() > 650 ? turn.substring(0, 650) : turn;
                history.add(bounded);
                historyChars += bounded.length();
            }
            while (historyChars > 1800 && !history.isEmpty()) {
                historyChars -= history.remove(0).length();
            }
            long serviceStarted = System.nanoTime();
            var answer = service.chat(patientId, request.message().trim(), history,
                    request.requestId() == null ? UUID.randomUUID() : request.requestId());
            serviceMs = elapsedMs(serviceStarted);
            outcome = "success";
            return Map.of("reply", answer.reply(), "topic", answer.topic());
        } finally {
            log.info("assistant timing stage=api outcome={} total_ms={} auth_db_ms={} service_ms={}",
                    outcome, elapsedMs(started), authMs, serviceMs);
        }
    }

    private static long elapsedMs(long started) {
        return java.util.concurrent.TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - started);
    }

    private String patient(Jwt jwt) {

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

        if (count == null || count == 0) {

            throw new ResponseStatusException(
                    HttpStatus.FORBIDDEN,
                    "Patient access required."
            );
        }

        return patientId;
    }
}
