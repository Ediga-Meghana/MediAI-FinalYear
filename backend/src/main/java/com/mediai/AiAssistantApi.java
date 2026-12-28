package com.mediai;

import java.util.List;
import java.util.Map;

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

    private final AiAssistantService service;
    private final JdbcTemplate db;

    public AiAssistantApi(
            AiAssistantService service,
            JdbcTemplate db) {

        this.service = service;
        this.db = db;
    }

    public record ChatRequest(
        String message,
        List<String> history
) {}

    @PostMapping("/chat")
    public Map<String, String> chat(
            @AuthenticationPrincipal Jwt jwt,
            @RequestBody ChatRequest request) {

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

        if (request.message() == null
                || request.message().isBlank()
                || request.message().length() > 1000) {

            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Enter a message between 1 and 1000 characters."
            );
        }

        List<String> supplied = request.history();

List<String> history = supplied == null
        ? List.of()
        : supplied.stream()
            .filter(text -> text != null
                    && !text.isBlank()
                    && text.length() <= 1000)
            .limit(4)
            .toList();

String reply = service.chat(
        patientId,
        request.message().trim(),
        history
);

        return Map.of(
                "reply", reply
        );
    }
}