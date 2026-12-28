package com.mediai;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.CacheControl;
import org.springframework.http.ContentDisposition;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.web.server.ResponseStatusException;

import jakarta.servlet.MultipartConfigElement;

@RestController
@RequestMapping("/api/documents")
public class MedicalDocumentsApi {

    static final long LIMIT = 5L * 1024 * 1024;

    private static final Set<String> TYPES = Set.of(
            "PRESCRIPTION",
            "REPORT",
            "MEDICINE_PHOTO",
            "OTHER"
    );

    private static final Set<String> MIMES = Set.of(
            "application/pdf",
            "image/png",
            "image/jpeg"
    );

    private final Path root = Path.of(
            System.getProperty("user.home"),
            ".mediai",
            "sprint_documents"
    ).toAbsolutePath().normalize();

    private final JdbcTemplate db;

    private static final String SELECT = """
            SELECT
                id,
                original_name AS name,
                document_type AS documentType,
                mime_type AS mimeType,
                size_bytes AS sizeBytes,
                created_at AS createdAt
            FROM medical_documents
            WHERE patient_id = ?
            """;

    public MedicalDocumentsApi(JdbcTemplate db) {
        this.db = db;
    }

    private ResponseStatusException problem(
            HttpStatus status,
            String text) {

        return new ResponseStatusException(status, text);
    }

    // ================= PATIENT SECURITY =================

    private String patient(Jwt jwt) {

        if (jwt == null || jwt.getSubject() == null) {
            throw problem(
                    HttpStatus.UNAUTHORIZED,
                    "Please sign in."
            );
        }

        String id = jwt.getSubject();

        Integer count = db.queryForObject(
                """
                SELECT COUNT(*)
                FROM app_users
                WHERE id = ?
                AND role = 'PATIENT'
                """,
                Integer.class,
                id
        );

        if (count == null || count != 1) {

            throw problem(
                    HttpStatus.FORBIDDEN,
                    "Patient access required."
            );
        }

        return id;
    }

    private Map<String, Object> owned(
            String patient,
            String id) {

        var rows = db.queryForList(
                SELECT + " AND id = ?",
                patient,
                id
        );

        if (rows.isEmpty()) {

            throw problem(
                    HttpStatus.NOT_FOUND,
                    "Document not found."
            );
        }

        return rows.get(0);
    }

    // ================= FILE VALIDATION =================

    private Path file(String id) {

        try {
            if (!UUID.fromString(id).toString().equals(id)) {
                throw new IllegalArgumentException();
            }
        } catch (IllegalArgumentException e) {

            throw problem(
                    HttpStatus.NOT_FOUND,
                    "Document not found."
            );
        }

        return root.resolve(id + ".bin");
    }

    private String name(MultipartFile file) {

        String name = file.getOriginalFilename();

        if (name == null || name.isBlank()) {

            throw problem(
                    HttpStatus.BAD_REQUEST,
                    "Choose a named file."
            );
        }

        name = name.replace('\\', '/');

        name = name.substring(
                name.lastIndexOf('/') + 1
        ).strip();

        if (name.isBlank()
                || name.length() > 180
                || name.chars().anyMatch(
                        Character::isISOControl)) {

            throw problem(
                    HttpStatus.BAD_REQUEST,
                    "Use a valid file name."
            );
        }

        return name;
    }

    private String mime(String name, byte[] data) {

        String lower = name.toLowerCase(Locale.ROOT);

        // PDF signature

        if (lower.endsWith(".pdf")
                && data.length >= 5
                && new String(
                        data,
                        0,
                        5,
                        StandardCharsets.US_ASCII
                ).equals("%PDF-")) {

            return "application/pdf";
        }

        // JPEG signature

        if ((lower.endsWith(".jpg")
                || lower.endsWith(".jpeg"))
                && data.length >= 3
                && (data[0] & 255) == 255
                && (data[1] & 255) == 216
                && (data[2] & 255) == 255) {

            return "image/jpeg";
        }

        // PNG signature

        int[] png = {
                137, 80, 78, 71,
                13, 10, 26, 10
        };

        if (lower.endsWith(".png")
                && data.length >= png.length) {

            boolean matches = true;

            for (int i = 0; i < png.length; i++) {

                if ((data[i] & 255) != png[i]) {
                    matches = false;
                }
            }

            if (matches) {
                return "image/png";
            }
        }

        throw problem(
                HttpStatus.BAD_REQUEST,
                "Choose a valid PDF, JPG or PNG file."
        );
    }

    // ================= LIST DOCUMENTS =================

    @GetMapping
    public List<Map<String, Object>> list(
            @AuthenticationPrincipal Jwt jwt) {

        return db.queryForList(
                SELECT + " ORDER BY created_at DESC, id",
                patient(jwt)
        );
    }

    // ================= UPLOAD DOCUMENT =================

    @PostMapping(
            consumes = MediaType.MULTIPART_FORM_DATA_VALUE
    )
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, Object> upload(
            @AuthenticationPrincipal Jwt jwt,
            @RequestParam("documentType") String type,
            @RequestParam("file") MultipartFile upload) {

        String patient = patient(jwt);

        if (!TYPES.contains(type)) {

            throw problem(
                    HttpStatus.BAD_REQUEST,
                    "Choose a document type."
            );
        }

        if (upload.isEmpty() || upload.getSize() > LIMIT) {

            throw problem(
                    HttpStatus.BAD_REQUEST,
                    "Choose a non-empty file up to 5 MB."
            );
        }

        Integer count = db.queryForObject(
                """
                SELECT COUNT(*)
                FROM medical_documents
                WHERE patient_id = ?
                """,
                Integer.class,
                patient
        );

        if (count != null && count >= 100) {

            throw problem(
                    HttpStatus.BAD_REQUEST,
                    "Maximum 100 documents allowed."
            );
        }

        String id = UUID.randomUUID().toString();

        String original = name(upload);

        Path target = file(id);

        byte[] bytes;

        try {

            bytes = upload.getBytes();

        } catch (IOException e) {

            throw problem(
                    HttpStatus.BAD_REQUEST,
                    "Could not read the uploaded file."
            );
        }

        if (bytes.length == 0 || bytes.length > LIMIT) {

            throw problem(
                    HttpStatus.BAD_REQUEST,
                    "Choose a file up to 5 MB."
            );
        }

        String mime = mime(original, bytes);

        if ("MEDICINE_PHOTO".equals(type)
                && !mime.startsWith("image/")) {

            throw problem(
                    HttpStatus.BAD_REQUEST,
                    "Choose JPG or PNG for medicine photos."
            );
        }

        try {

            Files.createDirectories(root);

            Files.write(
                    target,
                    bytes,
                    StandardOpenOption.CREATE_NEW,
                    StandardOpenOption.WRITE
            );

        } catch (IOException e) {

            throw problem(
                    HttpStatus.INTERNAL_SERVER_ERROR,
                    "Could not save the document."
            );
        }

        try {

            db.update(
                    """
                    INSERT INTO medical_documents
                    (
                        id,
                        patient_id,
                        original_name,
                        document_type,
                        mime_type,
                        size_bytes
                    )
                    VALUES (?, ?, ?, ?, ?, ?)
                    """,
                    id,
                    patient,
                    original,
                    type,
                    mime,
                    bytes.length
            );

        } catch (RuntimeException e) {

            try {
                Files.deleteIfExists(target);
            } catch (IOException ignored) {
            }

            throw e;
        }

        return owned(patient, id);
    }

    // ================= VIEW DOCUMENT =================

    @GetMapping("/{id}/content")
    public ResponseEntity<byte[]> content(
            @AuthenticationPrincipal Jwt jwt,
            @PathVariable String id) {

        Map<String, Object> row = owned(
                patient(jwt),
                id
        );

        Path path = file(id);

        String mime = row.get("mimeType").toString();

        if (!MIMES.contains(mime)) {

            throw problem(
                    HttpStatus.NOT_FOUND,
                    "Unsupported document."
            );
        }

        try {

            if (!Files.isRegularFile(path)
                    || Files.size(path) > LIMIT) {

                throw problem(
                        HttpStatus.NOT_FOUND,
                        "Document file is unavailable."
                );
            }

            byte[] bytes = Files.readAllBytes(path);

            if (bytes.length == 0 || bytes.length > LIMIT) {

                throw problem(
                        HttpStatus.NOT_FOUND,
                        "Document file is unavailable."
                );
            }

            return ResponseEntity.ok()

                    .contentType(
                            MediaType.parseMediaType(mime)
                    )

                    .cacheControl(CacheControl.noStore())

                    .header(
                            "X-Content-Type-Options",
                            "nosniff"
                    )

                    .header(
                            HttpHeaders.CONTENT_DISPOSITION,
                            ContentDisposition.attachment()
                                    .filename(
                                            row.get("name").toString(),
                                            StandardCharsets.UTF_8
                                    )
                                    .build()
                                    .toString()
                    )

                    .body(bytes);

        } catch (IOException e) {

            throw problem(
                    HttpStatus.NOT_FOUND,
                    "Document file is unavailable."
            );
        }
    }

    // ================= DELETE DOCUMENT =================

    @DeleteMapping("/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void delete(
            @AuthenticationPrincipal Jwt jwt,
            @PathVariable String id) {

        String patient = patient(jwt);

        owned(patient, id);

        try {

            Files.deleteIfExists(file(id));

        } catch (IOException e) {

            throw problem(
                    HttpStatus.INTERNAL_SERVER_ERROR,
                    "Could not delete stored file. Try again."
            );
        }

        db.update(
                """
                DELETE FROM medical_documents
                WHERE patient_id = ?
                AND id = ?
                """,
                patient,
                id
        );
    }
}

// ================= UPLOAD SIZE CONFIGURATION =================

@Configuration(proxyBeanMethods = false)
class MedicalDocumentMultipartConfig {

    @Bean
    MultipartConfigElement mediaiMultipartConfig() {

        return new MultipartConfigElement(
                "",
                MedicalDocumentsApi.LIMIT,
                6L * 1024 * 1024,
                0
        );
    }
}