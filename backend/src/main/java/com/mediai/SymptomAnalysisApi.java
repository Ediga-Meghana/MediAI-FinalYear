package com.mediai;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;

import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/symptom-analysis")
public class SymptomAnalysisApi {

    private final JdbcTemplate db;

    private final AiAssistantService assistant;

    public SymptomAnalysisApi(
            JdbcTemplate db,
            AiAssistantService assistant) {

        this.db = db;
        this.assistant = assistant;
    }

    // ================= SECURITY =================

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

    // ================= REQUEST =================

    public record AnalysisRequest(

            List<String> symptomIds,

            String duration,

            Boolean urgent, Integer durationValue, String durationUnit

    ) {}

    // ================= EDUCATIONAL INFORMATION =================

    private static String canonical(String term) {
        String name = AiAssistantService.normalize(term);
        return switch (name) {
            case "head ache", "head pain", "headach", "headaches", "headace", "headche" -> "headache";
            case "high temperature", "feverish", "temperature high", "feaver", "fevr" -> "fever";
            case "coughing", "dry cough", "wet cough", "chesty cough", "caugh", "coughs" -> "cough";
            case "stuffy nose", "nose blocked", "congested nose" -> "blocked nose";
            case "running nose", "runny noze", "rhinorrhea" -> "runny nose";
            case "throat pain", "sorethroat", "sore throut" -> "sore throat";
            case "dizzy", "feeling dizzy", "lightheaded", "light headed", "dizzyness" -> "dizziness";
            case "tired", "very tired", "tiredness", "low energy", "exhaustion", "fatige" -> "fatigue";
            case "feeling sick", "feeling nauseous", "nauseous", "nausia" -> "nausea";
            case "stomach ache", "stomachache", "abdominal pain", "belly ache", "tummy pain" -> "stomach pain";
            default -> name;
        };
    }

    private Map<String, Object> topic(

            String symptom,

            String url,

            String... causes
    ) {

        return Map.of(

                "symptom", symptom,

                "possibleCauses", List.of(causes),

                "sourceName", "NHS health information",

                "sourceUrl", url
        );
    }

    private Map<String, Object> educationalTopic(
            String symptom
    ) {

        String value = symptom.trim()
                .toLowerCase(Locale.ROOT);

        return switch (value) {

            case "headache" -> topic(

                    "Headache",

                    "https://www.nhs.uk/symptoms/headaches/",

                    "Cold or influenza",
                    "Dehydration",
                    "Stress",
                    "Migraine"
            );

            case "fever" -> topic(

                    "Fever",

                    "https://www.nhs.uk/symptoms/fever-in-adults/",

                    "Infection",
                    "Cold or influenza",
                    "Other causes requiring assessment"
            );

            case "cough" -> topic(

                    "Cough",

                    "https://www.nhs.uk/symptoms/cough/",

                    "Cold or influenza",
                    "Allergies",
                    "Bronchitis or other infections"
            );

            case "cold", "common cold", "runny nose", "blocked nose",
                    "nasal congestion", "sore throat" -> topic(
                    "Cold-like symptoms",
                    "https://www.nhs.uk/conditions/common-cold/",
                    "Common cold or other respiratory infection",
                    "Other causes that need assessment"
            );

            case "dizziness" -> topic(

                    "Dizziness",

                    "https://www.nhs.uk/symptoms/dizziness/",

                    "Dehydration",
                    "Inner-ear problems",
                    "Migraine",
                    "Anaemia"
            );

            case "fatigue", "tiredness" -> topic(

                    "Fatigue",

                    "https://www.nhs.uk/symptoms/tiredness-and-fatigue/",

                    "Insufficient sleep",
                    "Stress",
                    "Anaemia",
                    "Certain infections"
            );

            case "nausea" -> topic(

                    "Nausea",

                    "https://www.nhs.uk/symptoms/feeling-sick-nausea/",

                    "Digestive infection",
                    "Migraine",
                    "Acid reflux",
                    "Motion sickness"
            );

            case "stomach discomfort", "stomach pain" -> topic(

                    "Stomach discomfort",

                    "https://www.nhs.uk/symptoms/stomach-ache/",

                    "Indigestion",
                    "Constipation",
                    "Stomach infection"
            );

            default -> null;
        };
    }

    // ================= BOOLEAN HELPER =================

    private boolean truth(Object value) {

        return Boolean.TRUE.equals(value)

                || "1".equals(String.valueOf(value))

                || "true".equalsIgnoreCase(
                        String.valueOf(value)
                );
    }

    // ================= ANALYZE SYMPTOMS =================

    @PostMapping
    public ResponseEntity<Map<String, Object>> analyze(

            @AuthenticationPrincipal Jwt jwt,

            @RequestBody AnalysisRequest request
    ) {

        String patientId = requirePatient(jwt);

        if (request.symptomIds() == null

                || request.symptomIds().isEmpty()

                || request.symptomIds().size() > 10) {

            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Select between 1 and 10 symptoms."
            );
        }

        String duration = request.duration() == null

                ? ""

                : request.duration().trim();

        if (request.durationValue() != null || request.durationUnit() != null) {
            Integer count = request.durationValue();
            String unit = request.durationUnit();
            if (count == null || count < 1 || count > 999 || unit == null ||
                    !List.of("minutes","hours","days","weeks","months").contains(unit)) {
                throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Check the duration and unit.");
            }
            duration = count + " " + (count == 1 ? unit.substring(0,unit.length()-1) : unit);
        }
        if (duration.isBlank() || duration.length() > 120) {

            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Enter the symptom duration."
            );
        }

        if (request.urgent() == null) {

            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Answer the immediate help question."
            );
        }

        List<Map<String, Object>> selected =
                new ArrayList<>();

        List<Map<String, Object>> topics =
                new ArrayList<>();

        List<String> unsupported =
                new ArrayList<>();

        List<String> symptomNames =
                new ArrayList<>();

        boolean expressedConcern = false;

        boolean severeReported = false;

        // ================= GET SELECTED SYMPTOMS =================

        var normalizedSymptoms = new LinkedHashSet<String>();
        boolean urgentLanguage = AiAssistantService.urgent(duration);
        for (String id :
                new LinkedHashSet<>(request.symptomIds())) {

            if (id == null ||
                    id.isBlank() ||
                    id.length() > 36) {

                throw new ResponseStatusException(
                        HttpStatus.BAD_REQUEST,
                        "Invalid symptom record."
                );
            }

            List<Map<String, Object>> rows =
                    db.queryForList(
                            """
                            SELECT
                                symptom_name AS symptomName,
                                severity,

                                wants_help AS wantsHelp
                            FROM patient_symptoms
                            WHERE id = ?
                              AND patient_id = ?
                            """,
                            id,
                            patientId
                    );

            if (rows.isEmpty()) {

                throw new ResponseStatusException(
                        HttpStatus.NOT_FOUND,
                        "Symptom record not found."
                );
            }

            Map<String, Object> record = rows.get(0);

            String symptom =
                    record.get("symptomName").toString();

            String severity =
                    record.get("severity").toString();

            urgentLanguage |= AiAssistantService.urgent(symptom);
            severeReported |= "SEVERE".equals(severity);
            expressedConcern |= truth(record.get("wantsHelp"));
            for (String part : symptom.split("(?i)\\s*(?:[,;+&/]|\\band\\b|\\bwith\\b)\\s*")) {
                String term = canonical(part);
                if (term.isBlank() || !normalizedSymptoms.add(term)) continue;
                var information = educationalTopic(term);
                if (information == null) {
                    unsupported.add(part.trim());
                    symptomNames.add(part.trim());
                } else {
                    symptomNames.add(term);
                    selected.add(Map.of("symptomName",term,"severity",severity));
                    if (!topics.contains(information)) topics.add(information);
                }
            }
        }
        if (normalizedSymptoms.contains("headache") && normalizedSymptoms.contains("nausea")) {
            topics.add(0, topic("Combined headache and nausea",
                    "https://www.nhs.uk/conditions/migraine/",
                    "Migraine can involve both symptoms. Other causes are possible."));
        }

        boolean fever = normalizedSymptoms.contains("fever");
        boolean cough = normalizedSymptoms.contains("cough");
        boolean cold = normalizedSymptoms.contains("cold")
                || normalizedSymptoms.contains("common cold")
                || normalizedSymptoms.contains("runny nose")
                || normalizedSymptoms.contains("blocked nose")
                || normalizedSymptoms.contains("nasal congestion")
                || normalizedSymptoms.contains("sore throat");

        boolean respiratoryPattern = (fever && (cough || cold))
                || (cough && cold);

        if (respiratoryPattern) {
            topics.add(0, Map.of(
                    "symptom", "Combined respiratory symptom pattern",
                    "possibleCauses", List.of(
                            "Viral respiratory infection",
                            "Influenza",
                            "COVID-19",
                            "Other respiratory conditions"
                    ),
                    "sourceName", "CDC respiratory illness information",
                    "sourceUrl", "https://www.cdc.gov/flu/about/flu-vs-covid19.html"
            ));
        }

        Map<String, Object> result =
                new LinkedHashMap<>();

        result.put("symptoms", symptomNames);

        result.put("duration", duration);

        result.put(
                "disclaimer",
                "Possible causes are educational information, "
                + "not a confirmed diagnosis or personal "
                + "disease prediction."
        );

        // ================= IMMEDIATE HELP =================

        if (Boolean.TRUE.equals(request.urgent()) || urgentLanguage) {

            result.put("immediateHelpRequested", true);

            result.put("educationalTopics", List.of());

            result.put("questions", List.of());

            result.put("medications", List.of());

            result.put("aiUsed", false);

            result.put(
                    "guidance",
                    "Seek immediate medical or emergency "
                    + "assistance. Do not wait for AI. "
                    + "MediAI has not contacted emergency "
                    + "services."
            );

            result.put(
                    "medicationGuidance",
                    "Do not rely on this app to select "
                    + "emergency treatment."
            );

            return ResponseEntity.ok()
                    .cacheControl(CacheControl.noStore())
                    .body(result);
        }

        result.put("immediateHelpRequested", false);

        // ================= EXISTING MEDICATIONS =================

        List<Map<String, Object>> medicines =
                db.queryForList(
                        """
                        SELECT
                            name,
                            dose_label AS doseLabel,
                            instructions
                        FROM medications
                        WHERE patient_id = ?
                          AND active = TRUE
                        ORDER BY name
                        LIMIT 30
                        """,
                        patientId
                );

        result.put("medications", medicines);

        result.put("unsupportedSymptoms", unsupported);

        // ================= AI FOLLOW-UP =================

        if (severeReported || expressedConcern) {

            result.put("educationalTopics", List.of());

            result.put("questions", List.of());

            result.put("aiUsed", false);

            result.put(
                    "guidance",
                    "You reported severe discomfort or "
                    + "a health concern. Please contact "
                    + "a qualified healthcare professional "
                    + "promptly. If you believe it is "
                    + "an emergency, seek immediate help."
            );

        } else {

            Map<String, Object> aiReview =
                    assistant.symptomReview(

                            patientId,

                            selected,

                            duration
                    );

            result.put("educationalTopics", topics);

            result.put(
                    "questions",
                    aiReview.get("questions")
            );

            result.put(
                    "aiUsed",
                    aiReview.get("aiUsed")
            );

            result.put(
                    "guidance",
                    "Discuss your symptoms with a healthcare "
                    + "professional. These possible causes "
                    + "are not ranked by likelihood and "
                    + "do not rule out serious conditions. "
                    + "The app cannot determine whether "
                    + "your symptoms are safe to manage "
                    + "at home."
            );
        }

        // ================= GENERAL MEDICINE EDUCATION =================

        if (respiratoryPattern && !severeReported && !expressedConcern) {
            result.put(
                    "medicationGuidance",
                    "General medicine information:\n\n"
                    + "Paracetamol is used for fever and pain relief. "
                    + "This is information about the ingredient, not a recommendation to take it.\n\n"
                    + "Cough and cold products contain different active ingredients "
                    + "and are not suitable for everyone. A pharmacist can check suitability "
                    + "against age, health conditions, allergies and current medicines.\n\n"
                    + "Avoid using multiple products containing the same active ingredient. "
                    + "Check the label and ask a pharmacist if unsure.\n\n"
                    + "Your saved medicines are listed for reference only; they are "
                    + "not new treatment recommendations."
            );
        } else {
            result.put(
                    "medicationGuidance",
                    "Your saved medicines are listed for reference, not as treatment "
                    + "recommendations for these symptoms. Consult a qualified doctor "
                    + "or pharmacist before starting, stopping or changing a medicine."
            );
        }

        return ResponseEntity.ok()
                .cacheControl(CacheControl.noStore())
                .body(result);
    }
}
