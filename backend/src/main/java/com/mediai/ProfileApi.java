
package com.mediai;

import java.math.BigDecimal;
import java.time.LocalTime;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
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

import jakarta.validation.Valid;
import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

@RestController
@RequestMapping("/api/profile")
public class ProfileApi {

    private final JdbcTemplate db;

    public ProfileApi(JdbcTemplate db) {
        this.db = db;
    }

    // ================= PERSONAL AND MEDICAL PROFILE =================

    public record PersonalProfile(

            @Size(max = 20)
            String ageGroup,

            @Size(max = 40)
            String gender,

            @Size(max = 100)
            String occupation,

            @Size(max = 1000)
            String medicalConditions,

            @Size(max = 1000)
            String medicationAllergies,

            @Size(max = 1000)
            String foodAllergies,

            @Size(max = 2000)
            String medicalHistory,

            @Size(max = 2000)
            String doctorInstructions,

            @Size(max = 1000)
            String medicationDifficulties

    ) {
    }

    // ================= LIFESTYLE PROFILE =================

    public record LifestyleProfile(

            @Size(max = 30)
            String activityLevel,

            @DecimalMin("0.0")
            @DecimalMax("24.0")
            @Digits(integer = 2, fraction = 1)
            BigDecimal sleepHours,

            LocalTime wakeUpTime,

            LocalTime bedtime,

            @Size(max = 60)
            String dietaryPreference,

            @Size(max = 120)
            String waterIntakeHabit,

            @Size(max = 50)
            String smokingStatus,

            @Size(max = 50)
            String alcoholStatus,

            @Size(max = 1000)
            String dailyRoutine,

            @Size(max = 1000)
            String lifestyleNotes

    ) {
    }

    // ================= USER PREFERENCES =================

    public record Preferences(

            @NotBlank @Size(max = 40)
            String preferredLanguage,

            @NotBlank @Size(max = 40)
            String reminderLanguage,

            @NotNull
            Boolean reminderSound,

            @NotNull
            Boolean reminderVibration,

            @NotNull
            Boolean largeTextMode,

            @NotNull
            Boolean simpleInterfaceMode,

            @NotBlank
            @Pattern(regexp = "12H|24H")
            String timeFormat

    ) {
    }

    // ================= COMPLETE PROFILE REQUEST =================

    public record ProfileRequest(

            @NotNull @Valid
            PersonalProfile personal,

            @NotNull @Valid
            LifestyleProfile lifestyle,

            @NotNull @Valid
            Preferences preferences

    ) {
    }

    // ================= EMERGENCY CONTACT REQUEST =================

    public record EmergencyContact(

            @NotBlank @Size(max = 100)
            String contactName,

            @Size(max = 60)
            String relationship,

            @NotBlank @Size(max = 32)
            String phoneNumber,

            @Size(max = 32)
            String alternatePhone,

            @NotNull
            Boolean primaryContact

    ) {
    }

    private static String normalizeEmergencyPhone(String raw) {
        String compact = raw.replaceAll("[\\s()-]", "");
        if (!compact.matches("\\+?[0-9]+")) {
            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Invalid emergency contact phone number");
        }

        if (compact.startsWith("+")) {
            String digits = compact.substring(1);
            if (digits.startsWith("91")) {
                String national = digits.substring(2);
                if (national.length() == 10 && national.matches("^[6-9].*")) {
                    return "+91" + national;
                }
                if (national.matches("^(11|20|22|33|40|44|79|80)[0-9]{6,8}$")) {
                    return "+91" + national;
                }
                throw new ResponseStatusException(
                        HttpStatus.BAD_REQUEST,
                        "Invalid emergency contact phone number");
            }
            if (!digits.startsWith("0") && digits.length() >= 7 && digits.length() <= 15) {
                return "+" + digits;
            }
            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Invalid emergency contact phone number");
        }

        if (compact.length() == 10 && compact.matches("^[6-9].*")) {
            return "+91" + compact;
        }
        if (compact.matches("^0[1-9][0-9]{8,10}$")) {
            return compact;
        }
        throw new ResponseStatusException(
                HttpStatus.BAD_REQUEST,
                "Invalid emergency contact phone number");
    }

    private record Owner(
            String id,
            String name,
            String email
    ) {
    }

    // ================= AUTHENTICATION AND AUTHORIZATION =================

    private Owner requirePatient(Jwt jwt) {

        if (jwt == null) {
            throw new ResponseStatusException(
                    HttpStatus.UNAUTHORIZED,
                    "Authentication required");
        }

        var users = db.queryForList(
                """
                SELECT id,name,email,role
                FROM app_users
                WHERE id=?
                """,
                jwt.getSubject());

        if (users.isEmpty()) {
            throw new ResponseStatusException(
                    HttpStatus.UNAUTHORIZED,
                    "Account unavailable");
        }

        var user = users.get(0);

        if (!"PATIENT".equals(user.get("role"))) {
            throw new ResponseStatusException(
                    HttpStatus.FORBIDDEN,
                    "Only patients can access this profile");
        }

        return new Owner(
                user.get("id").toString(),
                user.get("name").toString(),
                user.get("email").toString());
    }

    // ================= HELPER METHODS =================

    private Map<String, Object> firstOrEmpty(
            List<Map<String, Object>> records) {

        if (records.isEmpty()) {
            return new LinkedHashMap<>();
        }

        return records.get(0);
    }

    private void lockOwner(String patientId) {

        db.queryForObject(
                """
                SELECT id
                FROM app_users
                WHERE id=?
                FOR UPDATE
                """,
                String.class,
                patientId);
    }

    // ================= GET COMPLETE PROFILE =================

    @GetMapping
    @Transactional(readOnly = true)
    public Map<String, Object> getProfile(
            @AuthenticationPrincipal Jwt jwt) {

        Owner patient = requirePatient(jwt);

        return loadProfile(patient);
    }

    private Map<String, Object> loadProfile(Owner patient) {

        String patientId = patient.id();

        // Personal and medical information.

        Map<String, Object> personal = firstOrEmpty(
                db.queryForList(
                        """
                        SELECT
                            age_group AS ageGroup,
                            gender,
                            occupation,
                            medical_conditions AS medicalConditions,
                            medication_allergies AS medicationAllergies,
                            food_allergies AS foodAllergies,
                            medical_history AS medicalHistory,
                            doctor_instructions AS doctorInstructions,
                            medication_difficulties AS medicationDifficulties
                        FROM health_profiles
                        WHERE patient_id=?
                        """,
                        patientId));

        // Lifestyle information.

        Map<String, Object> lifestyle = firstOrEmpty(
                db.queryForList(
                        """
                        SELECT
                            activity_level AS activityLevel,
                            sleep_hours AS sleepHours,
                            TIME_FORMAT(wake_up_time, '%H:%i')
                                AS wakeUpTime,
                            TIME_FORMAT(bedtime, '%H:%i')
                                AS bedtime,
                            dietary_preference AS dietaryPreference,
                            water_intake_habit AS waterIntakeHabit,
                            smoking_status AS smokingStatus,
                            alcohol_status AS alcoholStatus,
                            daily_routine AS dailyRoutine,
                            lifestyle_notes AS lifestyleNotes
                        FROM health_lifestyle
                        WHERE patient_id=?
                        """,
                        patientId));

        // User preferences.

        Map<String, Object> preferences = firstOrEmpty(
                db.queryForList(
                        """
                        SELECT
                            preferred_language AS preferredLanguage,
                            reminder_language AS reminderLanguage,
                            reminder_sound AS reminderSound,
                            reminder_vibration AS reminderVibration,
                            large_text_mode AS largeTextMode,
                            simple_interface_mode AS simpleInterfaceMode,
                            time_format AS timeFormat
                        FROM user_preferences
                        WHERE user_id=?
                        """,
                        patientId));

        // Default preferences for new users.

        if (preferences.isEmpty()) {

            preferences = new LinkedHashMap<>();

            preferences.put(
                    "preferredLanguage", "English");

            preferences.put(
                    "reminderLanguage", "English");

            preferences.put(
                    "reminderSound", true);

            preferences.put(
                    "reminderVibration", true);

            preferences.put(
                    "largeTextMode", false);

            preferences.put(
                    "simpleInterfaceMode", false);

            preferences.put(
                    "timeFormat", "24H");
        }

        // Emergency contacts.

        List<Map<String, Object>> contacts =
                db.queryForList(
                        """
                        SELECT
                            id,
                            contact_name AS contactName,
                            relationship,
                            phone_number AS phoneNumber,
                            alternate_phone AS alternatePhone,
                            primary_contact AS primaryContact
                        FROM emergency_contacts
                        WHERE patient_id=?
                        ORDER BY primary_contact DESC,
                                 contact_name
                        """,
                        patientId);

        return Map.of(
                "name", patient.name(),
                "email", patient.email(),
                "personal", personal,
                "lifestyle", lifestyle,
                "preferences", preferences,
                "emergencyContacts", contacts);
    }

    // ================= SAVE OR UPDATE PROFILE =================

    @PutMapping
    @Transactional
    public Map<String, Object> saveProfile(
            @AuthenticationPrincipal Jwt jwt,
            @Valid @RequestBody ProfileRequest request) {

        Owner patient = requirePatient(jwt);

        String patientId = patient.id();

        lockOwner(patientId);

        PersonalProfile p = request.personal();

        LifestyleProfile l = request.lifestyle();

        Preferences settings = request.preferences();

        // Save personal and medical information.

        db.update(
                """
                INSERT INTO health_profiles (
                    patient_id,
                    age_group,
                    gender,
                    occupation,
                    medical_conditions,
                    medication_allergies,
                    food_allergies,
                    medical_history,
                    doctor_instructions,
                    medication_difficulties
                )
                VALUES(?,?,?,?,?,?,?,?,?,?) AS incoming
                ON DUPLICATE KEY UPDATE
                    age_group=incoming.age_group,
                    gender=incoming.gender,
                    occupation=incoming.occupation,
                    medical_conditions=incoming.medical_conditions,
                    medication_allergies=incoming.medication_allergies,
                    food_allergies=incoming.food_allergies,
                    medical_history=incoming.medical_history,
                    doctor_instructions=incoming.doctor_instructions,
                    medication_difficulties=incoming.medication_difficulties
                """,
                patientId,
                p.ageGroup(),
                p.gender(),
                p.occupation(),
                p.medicalConditions(),
                p.medicationAllergies(),
                p.foodAllergies(),
                p.medicalHistory(),
                p.doctorInstructions(),
                p.medicationDifficulties());

        // Save lifestyle information.

        db.update(
                """
                INSERT INTO health_lifestyle (
                    patient_id,
                    activity_level,
                    sleep_hours,
                    wake_up_time,
                    bedtime,
                    dietary_preference,
                    water_intake_habit,
                    smoking_status,
                    alcohol_status,
                    daily_routine,
                    lifestyle_notes
                )
                VALUES(?,?,?,?,?,?,?,?,?,?,?) AS incoming
                ON DUPLICATE KEY UPDATE
                    activity_level=incoming.activity_level,
                    sleep_hours=incoming.sleep_hours,
                    wake_up_time=incoming.wake_up_time,
                    bedtime=incoming.bedtime,
                    dietary_preference=incoming.dietary_preference,
                    water_intake_habit=incoming.water_intake_habit,
                    smoking_status=incoming.smoking_status,
                    alcohol_status=incoming.alcohol_status,
                    daily_routine=incoming.daily_routine,
                    lifestyle_notes=incoming.lifestyle_notes
                """,
                patientId,
                l.activityLevel(),
                l.sleepHours(),
                l.wakeUpTime(),
                l.bedtime(),
                l.dietaryPreference(),
                l.waterIntakeHabit(),
                l.smokingStatus(),
                l.alcoholStatus(),
                l.dailyRoutine(),
                l.lifestyleNotes());

        // Save reminder and accessibility preferences.

        db.update(
                """
                INSERT INTO user_preferences (
                    user_id,
                    preferred_language,
                    reminder_language,
                    reminder_sound,
                    reminder_vibration,
                    large_text_mode,
                    simple_interface_mode,
                    time_format
                )
                VALUES(?,?,?,?,?,?,?,?) AS incoming
                ON DUPLICATE KEY UPDATE
                    preferred_language=incoming.preferred_language,
                    reminder_language=incoming.reminder_language,
                    reminder_sound=incoming.reminder_sound,
                    reminder_vibration=incoming.reminder_vibration,
                    large_text_mode=incoming.large_text_mode,
                    simple_interface_mode=incoming.simple_interface_mode,
                    time_format=incoming.time_format
                """,
                patientId,
                settings.preferredLanguage(),
                settings.reminderLanguage(),
                settings.reminderSound(),
                settings.reminderVibration(),
                settings.largeTextMode(),
                settings.simpleInterfaceMode(),
                settings.timeFormat());

        return loadProfile(patient);
    }

    // ================= ADD EMERGENCY CONTACT =================

    @PostMapping("/emergency-contacts")
    @Transactional
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, String> addContact(
            @AuthenticationPrincipal Jwt jwt,
            @Valid @RequestBody EmergencyContact contact) {

        Owner patient = requirePatient(jwt);

        String phoneNumber = normalizeEmergencyPhone(contact.phoneNumber());
        String alternatePhone = contact.alternatePhone() == null
                || contact.alternatePhone().isBlank()
                ? null
                : normalizeEmergencyPhone(contact.alternatePhone());

        lockOwner(patient.id());

        String contactId = UUID.randomUUID().toString();

        // Ensure only one contact is selected as primary.

        if (Boolean.TRUE.equals(contact.primaryContact())) {

            db.update(
                    """
                    UPDATE emergency_contacts
                    SET primary_contact=FALSE
                    WHERE patient_id=?
                    """,
                    patient.id());
        }

        db.update(
                """
                INSERT INTO emergency_contacts (
                    id,
                    patient_id,
                    contact_name,
                    relationship,
                    phone_number,
                    alternate_phone,
                    primary_contact
                )
                VALUES(?,?,?,?,?,?,?)
                """,
                contactId,
                patient.id(),
                contact.contactName().trim(),
                contact.relationship(),
                phoneNumber,
                alternatePhone,
                contact.primaryContact());

        return Map.of(
                "id", contactId,
                "message", "Emergency contact saved");
    }

    // ================= UPDATE EMERGENCY CONTACT =================

    @PutMapping("/emergency-contacts/{id}")
    @Transactional
    public Map<String, String> updateContact(
            @AuthenticationPrincipal Jwt jwt,
            @PathVariable String id,
            @Valid @RequestBody EmergencyContact contact) {

        Owner patient = requirePatient(jwt);

        String phoneNumber = normalizeEmergencyPhone(contact.phoneNumber());
        String alternatePhone = contact.alternatePhone() == null
                || contact.alternatePhone().isBlank()
                ? null
                : normalizeEmergencyPhone(contact.alternatePhone());

        lockOwner(patient.id());

        Integer exists = db.queryForObject(
                """
                SELECT COUNT(*)
                FROM emergency_contacts
                WHERE id=? AND patient_id=?
                """,
                Integer.class,
                id,
                patient.id());

        if (exists == null || exists == 0) {

            throw new ResponseStatusException(
                    HttpStatus.NOT_FOUND,
                    "Emergency contact not found");
        }

        if (Boolean.TRUE.equals(contact.primaryContact())) {

            db.update(
                    """
                    UPDATE emergency_contacts
                    SET primary_contact=FALSE
                    WHERE patient_id=?
                    """,
                    patient.id());
        }

        db.update(
                """
                UPDATE emergency_contacts
                SET contact_name=?,
                    relationship=?,
                    phone_number=?,
                    alternate_phone=?,
                    primary_contact=?
                WHERE id=? AND patient_id=?
                """,
                contact.contactName().trim(),
                contact.relationship(),
                phoneNumber,
                alternatePhone,
                contact.primaryContact(),
                id,
                patient.id());

        return Map.of(
                "message", "Emergency contact updated");
    }

    // ================= DELETE EMERGENCY CONTACT =================

    @DeleteMapping("/emergency-contacts/{id}")
    @Transactional
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void deleteContact(
            @AuthenticationPrincipal Jwt jwt,
            @PathVariable String id) {

        Owner patient = requirePatient(jwt);

        lockOwner(patient.id());

        int deleted = db.update(
                """
                DELETE FROM emergency_contacts
                WHERE id=? AND patient_id=?
                """,
                id,
                patient.id());

        if (deleted == 0) {

            throw new ResponseStatusException(
                    HttpStatus.NOT_FOUND,
                    "Emergency contact not found");
        }
    }
}
