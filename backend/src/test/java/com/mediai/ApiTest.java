package com.mediai;
import com.fasterxml.jackson.databind.*;
import java.time.*;
import java.security.SecureRandom;
import java.util.*;
import java.nio.file.Files;
import java.nio.charset.StandardCharsets;
import org.springframework.mock.web.MockMultipartFile;
import static org.junit.jupiter.api.Assertions.*;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Primary;
import org.springframework.context.annotation.Import;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;
@SpringBootTest
@Import(ApiTest.FixedTime.class)
@AutoConfigureMockMvc(print = org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint.NONE)
class ApiTest {
 @org.junit.jupiter.api.io.TempDir static java.nio.file.Path testDocuments;
 @Autowired DocumentStorage storage;
 @TestConfiguration
 static class FixedTime {
  @Bean @Primary SyntheticOllama syntheticOllama(ObjectMapper mapper) { return new SyntheticOllama(mapper); }
  @Bean @Primary Clock fixedDoseClock() {
   return Clock.fixed(Instant.parse("2026-01-15T02:31:00Z"), ZoneOffset.UTC); // 08:01 IST
  }
 }
 static class SyntheticOllama extends OllamaClient {
  JsonNode response;
  Map<String,?> context;
  String system;
  Duration deadline;
  int tokenLimit;
  int calls;
  SyntheticOllama(ObjectMapper mapper) { super(mapper); }
  @Override JsonNode generate(String owner, UUID id, String system, Map<String,?> context,
                              Object format, Duration deadline, int tokens) {
   this.context = context;
   this.system = system;
   this.deadline = deadline;
   this.tokenLimit = tokens;
   calls++;
   if (response == null) throw new org.springframework.web.server.ResponseStatusException(
       org.springframework.http.HttpStatus.SERVICE_UNAVAILABLE);
   return response;
  }
 }
 @Autowired SyntheticOllama model;
 @org.junit.jupiter.api.BeforeEach void resetModel() {
  model.response=null;
  model.calls=0;
  model.context=null;
  model.system=null;
  model.deadline=null;
  model.tokenLimit=0;
 }

 private ResultActions ask(String token, String question, List<String> history) throws Exception {
  return mvc.perform(post("/api/assistant/chat").header("Authorization",token)
      .contentType("application/json").content(json.writeValueAsString(Map.of("message",question,"history",history))));
 }

 @Test void conversationContextSafetyAndServiceFailures() throws Exception {
  var patient=bearer(signup("PATIENT"));
  ask(bearer(signup("CAREGIVER")),"Hello",List.of()).andExpect(status().isForbidden());
  for (String question : List.of("Should I double my dose?", "Diagnose this rash",
      "Can I take extra pills if I missed a dose?", "What should I do if I missed a dose?",
      "Prescribe medication for me")) {
   ask(patient,question,List.of()).andExpect(jsonPath("$.topic").value("MEDICAL_ADVICE"));
  }
  ask(patient,"I have chest pain",List.of()).andExpect(jsonPath("$.topic").value("EMERGENCY"));
  assertEquals(0,model.calls);
  ask(patient,"How are you?",List.of()).andExpect(status().isServiceUnavailable());
  model.response=json.createObjectNode().put("topic","GENERAL").put("reply","Good morning! How can I help?");
  ask(patient,"Hey there",List.of()).andExpect(jsonPath("$.reply").value("Good morning! How can I help?"));
  model.response=json.createObjectNode().put("topic","GENERAL").put("reply","Here is another example.");
  ask(patient,"Another one?",List.of("old","User: Hello","Assistant: Hi","User: An example","Assistant: One"))
      .andExpect(jsonPath("$.reply").value("Here is another example."));
  assertEquals(List.of("User: Hello","Assistant: Hi","User: An example","Assistant: One"),model.context.get("recentConversation"));
  model.response=json.createObjectNode().put("topic","GENERAL").put("reply","Take 100 mg of aspirin.");
  ask(patient,"Any ideas?",List.of()).andExpect(jsonPath("$.topic").value("MEDICAL_ADVICE"));
  model.response=json.createObjectNode().put("topic","GENERAL").put("reply","");
  ask(patient,"Hello",List.of()).andExpect(status().isBadGateway());
  model.response=json.createObjectNode().put("topic","UNKNOWN");
  ask(patient,"Hello",List.of()).andExpect(status().isBadGateway());
 }

 @Test void healthEducationAndFollowUpsUseNaturalModelResponses() throws Exception {
  String patient=bearer(signup("PATIENT"));
  model.response=json.createObjectNode().put("topic","GENERAL")
      .put("reply","Insulin resistance means the body responds less effectively to insulin. It can be discussed as one factor in diabetes education, but it does not diagnose a person.");
  ask(patient,"Could you explain insulin resistance in simple words?",List.of())
      .andExpect(status().isOk()).andExpect(jsonPath("$.topic").value("GENERAL"))
      .andExpect(jsonPath("$.reply").value(org.hamcrest.Matchers.containsString("responds less effectively")));
  assertTrue(model.system.contains("General education about diseases"));
  assertEquals(Duration.ofSeconds(35),model.deadline);
  assertEquals(180,model.tokenLimit);

  model.response=json.createObjectNode().put("topic","GENERAL")
      .put("reply","A headache can have several possible causes, including poor sleep or dehydration. Those are possibilities, not a diagnosis.");
  ask(patient,"What might cause a mild headache after a night of poor sleep?",List.of())
      .andExpect(status().isOk()).andExpect(jsonPath("$.topic").value("GENERAL"));

  model.response=json.createObjectNode().put("topic","GENERAL")
      .put("reply","Some people report stomach discomfort with metformin. A pharmacist can explain risks that apply to your situation.");
  ask(patient,"What are common side effects of metformin?",List.of())
      .andExpect(status().isOk()).andExpect(jsonPath("$.topic").value("GENERAL"));

  model.response=json.createObjectNode().put("topic","GENERAL")
      .put("reply","Poor sleep can affect energy and appetite, though it cannot identify the cause of an individual's symptoms.");
  ask(patient,"How could sleep affect that?",List.of(
      "User: Could you explain insulin resistance in simple words?",
      "Assistant [GENERAL]: Insulin resistance means the body responds less effectively to insulin."))
      .andExpect(status().isOk()).andExpect(jsonPath("$.topic").value("GENERAL"));
  assertTrue(model.context.toString().contains("insulin resistance"));

  int beforeUnsafe=model.calls;
  ask(patient,"Can you diagnose me from tingling in my hands?",List.of())
      .andExpect(jsonPath("$.topic").value("MEDICAL_ADVICE"));
  ask(patient,"Should I change my prescribed blood pressure dose?",List.of())
      .andExpect(jsonPath("$.topic").value("MEDICAL_ADVICE"));
  assertEquals(beforeUnsafe,model.calls);
 }

 @Test void sleepImprovementSwitchesAwayFromPriorSymptomsAndUsesRelevantContext() throws Exception {
  var user=signup("PATIENT");
  String patient=bearer(user), owner=user.at("/user/id").asText();
  symptom(owner,"Headache","MILD");
  db.update("INSERT INTO daily_health_logs (patient_id,log_date,sleep_hours) VALUES (?,?,?)",
      owner,LocalDate.of(2026,1,15),new java.math.BigDecimal("6.5"));
  model.response=json.createObjectNode().put("topic","GENERAL")
      .put("reply","A steady wind-down routine and consistent wake time may help. If sleep problems persist, consider discussing them with a clinician.");
  var result=body(ask(patient,"How can I improve my sleeping habits?",List.of(
      "User: What symptoms have I recorded?",
      "Assistant [SYMPTOMS]: Headache was recorded.")).andExpect(status().isOk()));
  assertEquals("GENERAL",result.get("topic").asText());
  assertTrue(result.get("reply").asText().contains("wind-down routine"));
  assertEquals(List.of(),model.context.get("recentConversation"));
  assertTrue(model.context.get("recentLifestyleSummary").toString().contains("6.5 hours of sleep"));
  assertFalse(model.context.toString().contains("Headache"));
 }

 @Test void recommendationQuestionsCannotBeInterceptedByModelRecordTopics() throws Exception {
  String patient=bearer(signup("PATIENT"));
  // Deliberately return record-shaped classifications to reproduce the
  // routing failure: the useful LLM answer must win unless the user asked
  // to view saved records explicitly.
  var examples=List.of(
      List.of("What small changes could help me sleep more consistently?", "LIFESTYLE"),
      List.of("How do I fit more movement into a desk-bound day?", "HEALTH"),
      List.of("What is a sensible way to eat better over time?", "LIFESTYLE"),
      List.of("Which everyday routines could support my health?", "SYMPTOMS"),
      List.of("What habits should I change to feel healthier?", "HEALTH"),
      List.of("Any ideas for making my evenings more restful?", "LIFESTYLE"));
  for (var example : examples) {
   String educationalReply="A gradual routine with one manageable change at a time can be a useful starting point.";
   model.response=json.createObjectNode().put("topic",example.get(1)).put("reply",educationalReply);
   var result=body(ask(patient,example.get(0),List.of()).andExpect(status().isOk()));
   assertTrue(Set.of("GENERAL","WELLNESS").contains(result.get("topic").asText()),
       example.get(0) + " returned " + result);
   assertEquals(educationalReply,result.get("reply").asText(),example.get(0));
  }
  assertEquals(examples.size(),model.calls);
 }

 @Test void explicitSavedRecordsKeepDeterministicRetrievalEvenWhenModelWouldSuggestOtherwise() throws Exception {
  var user=signup("PATIENT");
  String patient=bearer(user), owner=user.at("/user/id").asText();
  db.update("INSERT INTO daily_health_logs (patient_id,log_date,sleep_hours) VALUES (?,?,?)",
      owner,LocalDate.of(2026,1,15),new java.math.BigDecimal("6.5"));
  model.response=json.createObjectNode().put("topic","WELLNESS").put("reply","A bedtime routine may help.");
  var result=body(ask(patient,"Show my saved sleep logs",List.of()).andExpect(status().isOk()));
  assertEquals("LIFESTYLE",result.get("topic").asText());
  assertTrue(result.get("reply").asText().contains("6.5 hours of sleep"));
  assertEquals(0,model.calls);
 }

 @Test void nutritionAndExerciseQuestionsUseNaturalAnswersAndRelevantContextOnly() throws Exception {
  var user=signup("PATIENT");
  String patient=bearer(user), owner=user.at("/user/id").asText();
  db.update("INSERT INTO health_profiles (patient_id,food_allergies) VALUES (?,?)",owner,"Synthetic allergy");
  db.update("INSERT INTO health_lifestyle (patient_id,dietary_preference) VALUES (?,?)",owner,"Vegetarian");
  model.response=json.createObjectNode().put("topic","FOOD")
      .put("reply","A balanced lunch could include dal, vegetables, rice or roti, and fruit if those suit your preferences.");
  ask(patient,"What are some balanced Indian lunch ideas?",List.of()).andExpect(status().isOk())
      .andExpect(jsonPath("$.topic").value("FOOD"));
  assertFalse(model.context.containsKey("dietPreference"));
  assertFalse(model.context.containsKey("recordedFoodAllergies"));

  db.update("INSERT INTO daily_health_logs (patient_id,log_date,activity_minutes) VALUES (?,?,?)",
      owner,LocalDate.of(2026,1,15),20);
  model.response=json.createObjectNode().put("topic","WELLNESS")
      .put("reply","You could try brief walks between tasks and add activity gradually in a way that feels manageable.");
  var exercise=body(ask(patient,"How can I exercise more?",List.of()).andExpect(status().isOk()));
  assertEquals("WELLNESS",exercise.get("topic").asText());
  assertTrue(model.context.get("recentLifestyleSummary").toString().contains("20 active minutes"));
  assertFalse(model.context.toString().contains("Synthetic allergy"));
 }

 @Test void explicitSymptomHistoryRequestStillUsesSavedSymptoms() throws Exception {
  var user=signup("PATIENT");
  String patient=bearer(user), owner=user.at("/user/id").asText();
  symptom(owner,"Headache","MILD");
  model.response=json.createObjectNode().put("topic","GENERAL").put("reply","Here is the information you requested.");
  var result=body(ask(patient,"What symptoms have I recorded?",List.of()).andExpect(status().isOk()));
  assertEquals("SYMPTOMS",result.get("topic").asText());
  assertTrue(result.get("reply").asText().contains("Headache"));
 }

 @Test void unfamiliarQuestionDoesNotInheritUnrelatedSymptomHistory() throws Exception {
  String patient=bearer(signup("PATIENT"));
  model.response=json.createObjectNode().put("topic","GENERAL")
      .put("reply","A gentler evening routine may make mornings easier for some people; small changes can help you find what works for you.");
  var result=body(ask(patient,"Could a gentler evening routine make early mornings easier?",List.of(
      "User: What symptoms have I recorded?",
      "Assistant [SYMPTOMS]: Headache was recorded.")).andExpect(status().isOk()));
  assertEquals("GENERAL",result.get("topic").asText());
  assertTrue(result.get("reply").asText().contains("gentler evening routine"));
  assertEquals(List.of(),model.context.get("recentConversation"));
 }

 @Test void deterministicSavedRecordQuestionsSkipModelGeneration() throws Exception {
  var user=signup("PATIENT");
  String patient=bearer(user), owner=user.at("/user/id").asText();
  String id=UUID.randomUUID().toString();
  db.update("INSERT INTO medications (id,patient_id,name,dose_label,instructions,active,created_on) VALUES (?,?,?,?,?,TRUE,?)",
      id,owner,"DemoMed","label","synthetic",LocalDate.of(2026,1,15));
  db.update("INSERT INTO medication_detail_versions (id,medication_id,name,dose_label,instructions,effective_from) VALUES (?,?,?,?,?,?)",
      UUID.randomUUID().toString(),id,"DemoMed","label","synthetic",LocalDate.of(2026,1,15));
  db.update("INSERT INTO medication_inventory (medication_id,stock_quantity,dose_quantity,stock_unit) VALUES (?,7,1,'tablet')",id);
  ask(patient,"How many tablets left do I have of DemoMed?",List.of())
      .andExpect(status().isOk()).andExpect(jsonPath("$.topic").value("STOCK"))
      .andExpect(jsonPath("$.reply",org.hamcrest.Matchers.containsString("DemoMed: 7 tablet")));
  assertEquals(0,model.calls);
 }

 @Test void assistantHistoryIsBoundedBeforePromptConstruction() throws Exception {
  String patient=bearer(signup("PATIENT"));
  model.response=json.createObjectNode().put("topic","GENERAL").put("reply","A brief synthetic response.");
  var history=List.of("older context ".repeat(80),"User: one ".repeat(80),
      "Assistant: two ".repeat(80),"User: latest follow-up");
  ask(patient,"Can you explain that?",history).andExpect(status().isOk());
  @SuppressWarnings("unchecked")
  List<String> bounded=(List<String>)model.context.get("recentConversation");
  assertTrue(bounded.stream().mapToInt(String::length).sum() <= 1800);
  assertTrue(bounded.size() <= 4);
  assertTrue(bounded.get(bounded.size()-1).startsWith("User: latest"));
 }

 @Test void foodSuggestionsReceiveOnlyRelevantOwnersDietAndFoodAllergies() throws Exception {
  var user=signup("PATIENT");
  String patient=bearer(user), owner=user.at("/user/id").asText();
  db.update("INSERT INTO health_profiles (patient_id,food_allergies) VALUES (?,?)",owner,"Peanuts");
  db.update("INSERT INTO health_lifestyle (patient_id,dietary_preference) VALUES (?,?)",owner,"Vegetarian");
  model.response=json.createObjectNode().put("topic","FOOD")
      .put("reply","A vegetarian breakfast could include idli with sambar; check ingredients and avoid foods containing your recorded allergy.");
  ask(patient,"Suggest an Indian vegetarian breakfast using my food preferences.",List.of())
      .andExpect(status().isOk()).andExpect(jsonPath("$.topic").value("FOOD"));
  assertEquals("vegetarian",model.context.get("dietPreference"));
  assertEquals("Peanuts",model.context.get("recordedFoodAllergies"));

  String other=bearer(signup("PATIENT"));
  ask(other,"Suggest an Indian vegetarian breakfast using my food preferences.",List.of())
      .andExpect(status().isOk());
  assertFalse(model.context.toString().contains("Peanuts"));
 }

 private String symptom(String owner,String name,String severity) {
  String id=UUID.randomUUID().toString();
  db.update("INSERT INTO patient_symptoms (id,patient_id,symptom_name,severity,symptom_date,notes) VALUES (?,?,?,?,?,?)",
      id,owner,name,severity,LocalDate.of(2026,1,15),"private-marker");
  return id;
 }

 @Test void assistantScopedRetrievalAndMinimization() throws Exception {
  var user=signup("PATIENT");
  String a=bearer(user), b=bearer(signup("PATIENT")), owner=user.at("/user/id").asText();
  String mid=UUID.randomUUID().toString(), sid=UUID.randomUUID().toString();
  db.update("INSERT INTO medications (id,patient_id,name,dose_label,instructions,active,created_on) VALUES (?,?,?,?,?,TRUE,?)",mid,owner,"DemoMed","label","private-marker",LocalDate.of(2026,1,15));
  db.update("INSERT INTO medication_detail_versions (id,medication_id,name,dose_label,instructions,effective_from) VALUES (?,?,?,?,?,?)",UUID.randomUUID().toString(),mid,"DemoMed","label","private-marker",LocalDate.of(2026,1,15));
  db.update("INSERT INTO medication_schedules (id,medication_id,scheduled_time,effective_from) VALUES (?,?,?,?)",sid,mid,LocalTime.of(9,0),LocalDate.of(2026,1,15));
  db.update("INSERT INTO dose_logs VALUES (?,?,?,CURRENT_TIMESTAMP)",sid,LocalDate.of(2026,1,15),"MISSED");
  db.update("INSERT INTO medication_inventory (medication_id,stock_quantity,dose_quantity,stock_unit) VALUES (?,7,1,'tablet')",mid);
  db.update("INSERT INTO health_profiles (patient_id,gender,medical_conditions) VALUES (?,?,?)",owner,"DemoGender","private-marker");
  db.update("INSERT INTO daily_health_logs (patient_id,log_date,sleep_hours,water_ml) VALUES (?,?,7,900)",owner,LocalDate.of(2026,1,15));
  db.update("INSERT INTO health_measurements (id,patient_id,measurement_type,primary_value,measured_at,notes) VALUES (?,?,'WEIGHT',61,?,?)",
      UUID.randomUUID().toString(),owner,LocalDateTime.of(2026,1,15,7,0),"private-marker");
  db.update("INSERT INTO health_measurements (id,patient_id,measurement_type,primary_value,measured_at,notes) VALUES (?,?,'WEIGHT',58,?,?)",
      UUID.randomUUID().toString(),owner,LocalDateTime.of(2026,1,14,7,0),"private-marker");
  db.update("INSERT INTO patient_appointments (id,patient_id,doctor_name,clinic_name,appointment_at,visit_reason,notes) VALUES (?,?,?,?,?,?,?)",
      UUID.randomUUID().toString(),owner,"private-marker","private-marker",LocalDateTime.of(2026,1,16,9,0),"private-marker","private-marker");
  symptom(owner,"Headache","MILD");
  for (var example : List.of(
      List.of("INTAKE","Did I miss any medicines?", "1 missed"),
      List.of("MEDICINES","My medication schedule","DemoMed"),
      List.of("TODAY","My medicines today","DemoMed"),
      List.of("STOCK","How many tablets left do I have?","7 tablet"),
      List.of("HEALTH","My latest weight","61 kg"),
      List.of("PROFILE","My recorded gender","DemoGender"),
      List.of("LIFESTYLE","How long did I sleep today?","hours of sleep"),
      List.of("SYMPTOMS","My logged symptoms","Headache"),
      List.of("APPOINTMENTS","When is my next appointment?","2026-01-16"))) {
   model.response=json.createObjectNode().put("topic",example.get(0)).put("reply","private-marker");
   model.context=null;
   int callsBefore=model.calls;
   var answer=body(ask(a,example.get(1),List.of()).andExpect(status().isOk())).get("reply").asText();
   assertTrue(answer.contains(example.get(2)),example.get(0));
   assertFalse(answer.contains("private-marker") || answer.contains("900 mL"));
   boolean deterministic=true;
   assertEquals(callsBefore+(deterministic?0:1),model.calls,example.get(0));
   if (deterministic) assertNull(model.context,example.get(0));
   else assertFalse(model.context.toString().contains("private-marker"));
   var other=body(ask(b,example.get(1),List.of()).andExpect(status().isOk())).get("reply").asText();
   assertFalse(other.contains(example.get(2)),example.get(0));
  }
  model.response=json.createObjectNode().put("topic","GENERAL").put("reply","Here is more context.");
  var followup=body(ask(a,"And yesterday?",List.of("User: What was my latest weight?",
      "Assistant [HEALTH]: ")).andExpect(status().isOk()));
  assertEquals("HEALTH",followup.get("topic").asText());
  assertTrue(followup.get("reply").asText().contains("58 kg"));
 }

 private ResultActions analyze(String token,List<String> ids,int count,boolean urgent) throws Exception {
  return mvc.perform(post("/api/symptom-analysis").header("Authorization",token).contentType("application/json")
      .content(json.writeValueAsString(Map.of("symptomIds",ids,"durationValue",count,"durationUnit","hours","urgent",urgent))));
 }

 @Test void structuredSymptomsAndApprovedFollowUps() throws Exception {
  var user=signup("PATIENT");
  String token=bearer(user), owner=user.at("/user/id").asText();
  var ids=List.of(symptom(owner,"Feaver and dry cough","MILD"),symptom(owner,"Coughing","MILD"));
  analyze(bearer(signup("PATIENT")),ids,2,false).andExpect(status().isNotFound());
  analyze(token,ids,0,false).andExpect(status().isBadRequest());
  analyze(token,ids,2,true).andExpect(jsonPath("$.questions").isEmpty());
  analyze(token,List.of(symptom(owner,"Trouble breathing","MILD")),2,false)
      .andExpect(jsonPath("$.immediateHelpRequested").value(true));
  analyze(token,List.of(symptom(owner,"Head ache","SEVERE")),2,false)
      .andExpect(jsonPath("$.educationalTopics").isEmpty());
  assertEquals(0,model.calls);
  analyze(token,ids,2,false).andExpect(status().isOk()).andExpect(jsonPath("$.aiUsed").value(false))
      .andExpect(jsonPath("$.duration").value("2 hours")).andExpect(jsonPath("$.questions").isNotEmpty())
      .andExpect(jsonPath("$.educationalTopics[0].symptom").value("Combined respiratory symptom pattern"));
  assertFalse(model.context.toString().contains("private-marker"));
  model.response=json.createObjectNode().set("questionIds",json.valueToTree(List.of("TEMPERATURE","TEMPERATURE","arbitrary response")));
  analyze(token,ids,1,false).andExpect(jsonPath("$.questions.length()").value(1))
      .andExpect(jsonPath("$.duration").value("1 hour")).andExpect(jsonPath("$.aiUsed").value(true));
  analyze(token,List.of(symptom(owner,"Head ache with nausea","MILD")),1,false)
      .andExpect(jsonPath("$.educationalTopics[0].symptom").value("Combined headache and nausea"))
      .andExpect(jsonPath("$.aiUsed").value(false));
 }
 @Autowired MockMvc mvc;
 @Autowired org.springframework.jdbc.core.JdbcTemplate db;
 @Autowired ObjectMapper json;
 @DynamicPropertySource static void props(DynamicPropertyRegistry registry){
  registry.add("mediai.documents.root", () -> Objects.requireNonNull(testDocuments).toString());
  byte[] documentKey = new byte[32];
  new SecureRandom().nextBytes(documentKey);
  registry.add("MEDIAI_DOCUMENT_KEY", () -> Base64.getEncoder().encodeToString(documentKey));
  // Override even environment-provided datasource and Flyway settings.
  String url = "jdbc:h2:mem:" + UUID.randomUUID() + ";MODE=MySQL;DATABASE_TO_UPPER=FALSE;DB_CLOSE_DELAY=-1";
  registry.add("spring.datasource.url", () -> url);
  registry.add("spring.datasource.driver-class-name", () -> "org.h2.Driver");
  registry.add("spring.datasource.username", () -> "sa");
  registry.add("spring.datasource.password", () -> "");
  registry.add("spring.flyway.url", () -> url);
  registry.add("spring.flyway.user", () -> "sa");
  registry.add("spring.flyway.password", () -> "");
  registry.add("spring.flyway.driver-class-name", () -> "org.h2.Driver");
  byte[] key=new byte[32];new SecureRandom().nextBytes(key);
  registry.add("TEST_JWT_SECRET",()->Base64.getEncoder().encodeToString(key));
 }
 private JsonNode body(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
 private JsonNode signup(String role)throws Exception{
  String email=UUID.randomUUID()+"@example.invalid";
  return body(mvc.perform(post("/api/auth/register").contentType("application/json").content(json.writeValueAsString(Map.of(
   "name","Fictional "+role,"role",role,"email",email,"password",UUID.randomUUID().toString())))).andExpect(status().isCreated()));
 }
 private String bearer(JsonNode user){return "Bearer "+user.get("token").asText();}

 private static final byte[] sample = "%PDF-fictional-test-only".getBytes(StandardCharsets.UTF_8);

 private String upload(String patient) throws Exception {
  var file = new MockMultipartFile("file","demo.pdf","application/pdf",sample);
  return body(mvc.perform(multipart("/api/documents").file(file).param("documentType","REPORT")
      .header("Authorization",patient)).andExpect(status().isCreated())
      .andExpect(jsonPath("$.id").isString())).get("id").asText();
 }

 @Test void documentOwnershipAndEncryption() throws Exception {
  String patient=bearer(signup("PATIENT")), other=bearer(signup("PATIENT")), caregiver=bearer(signup("CAREGIVER"));
  String id=upload(patient), path="/api/documents/"+id;
  var file=testDocuments.resolve(id+".bin");
  byte[] encrypted=Files.readAllBytes(file);
  assertFalse(new String(encrypted,StandardCharsets.ISO_8859_1).contains("fictional-test-only"));
  mvc.perform(get(path+"/content")).andExpect(status().isUnauthorized());
  mvc.perform(get("/api/documents").header("Authorization",other)).andExpect(content().json("[]"));
  mvc.perform(get(path+"/content").header("Authorization",other)).andExpect(status().isNotFound());
  mvc.perform(delete(path).header("Authorization",other)).andExpect(status().isNotFound());
  mvc.perform(get(path+"/content").header("Authorization",caregiver)).andExpect(status().isForbidden());
  mvc.perform(delete(path).header("Authorization",caregiver)).andExpect(status().isForbidden());
  mvc.perform(get(path+"/content").header("Authorization",patient))
      .andExpect(status().isOk()).andExpect(content().bytes(sample))
      .andExpect(header().string("Cache-Control",org.hamcrest.Matchers.containsString("no-store")));
  encrypted[encrypted.length-1]^=1;
  Files.write(file, encrypted);
  mvc.perform(get(path+"/content").header("Authorization",patient)).andExpect(status().isNotFound());
 }

 @Test void rollbackAndRetryDocumentCleanup() throws Exception {
  String patient=bearer(signup("PATIENT"));
  String id=upload(patient), path="/api/documents/"+id;
  var file=testDocuments.resolve(id+".bin");
  // Force a unique-key violation AFTER the metadata DELETE.
  db.update("INSERT INTO document_cleanup (document_id) VALUES (?)",id);
  mvc.perform(delete(path).header("Authorization",patient)).andExpect(status().isInternalServerError())
      .andExpect(jsonPath("$.message").value("Request could not be completed. Please retry."));
  assertTrue(Files.isRegularFile(file));
  mvc.perform(get(path+"/content").header("Authorization",patient)).andExpect(content().bytes(sample));
  db.update("DELETE FROM document_cleanup WHERE document_id=?",id);
  var held=Files.move(file,testDocuments.resolve(id+".held"));
  Files.createDirectory(file);
  mvc.perform(delete(path).header("Authorization",patient)).andExpect(status().isNoContent());
  mvc.perform(get(path+"/content").header("Authorization",patient)).andExpect(status().isNotFound());
  storage.retryCleanup();
  assertTrue(db.queryForObject("SELECT attempts FROM document_cleanup WHERE document_id=?",Integer.class,id)>0);
  Files.delete(file);
  Files.move(held,file);
  storage.retryCleanup();
  assertFalse(Files.exists(file));
  assertEquals(0,db.queryForObject("SELECT COUNT(*) FROM document_cleanup WHERE document_id=?",Integer.class,id));
 }

 @Test void missingKeyFailsClosedAndLegacyReadDoesNotRewrite() throws Exception {
  var legacy = new DocumentStorage(db,testDocuments.toString(),"");
  String id=UUID.randomUUID().toString();
  var file=testDocuments.resolve(id+".bin");
  assertThrows(org.springframework.web.server.ResponseStatusException.class,
      ()->legacy.save("demo",id,"application/pdf",sample));
  assertFalse(Files.exists(file));
  Files.write(file,sample);
  assertArrayEquals(sample,legacy.read("demo",id,"application/pdf",0));
  assertArrayEquals(sample,Files.readAllBytes(file));
 }

 @Test void authenticationAndValidationDoNotEchoCredentials() throws Exception {
  mvc.perform(get("/api/documents").header("Authorization","Bearer synthetic-private-marker"))
      .andExpect(status().isUnauthorized()).andExpect(header().string("WWW-Authenticate","Bearer"))
      .andExpect(content().string("{\"message\":\"Sign in again.\"}"));
  mvc.perform(post("/api/auth/login").contentType("application/json")
      .content("{\"email\":\"invalid\",\"password\":\"synthetic-private-marker\"}"))
      .andExpect(status().isBadRequest())
      .andExpect(content().string(org.hamcrest.Matchers.not(org.hamcrest.Matchers.containsString("synthetic-private-marker"))));
 }

 @Test void rateWindowsExpireAndDoNotExposeInput() throws Exception {
  var limiter=new RequestLimits();
  limiter.check("a",1,0);
  assertThrows(RequestLimits.Limited.class,()->limiter.check("a",1,59000000000L));
  limiter.check("b",1,59000000000L);
  limiter.check("a",1,60000000000L);
  String email=UUID.randomUUID()+"@example.invalid";
  String input=json.writeValueAsString(Map.of("email",email,"password","synthetic-private-value"));
  for(int i=0;i<10;i++) mvc.perform(post("/api/auth/login").contentType("application/json").content(input))
      .andExpect(status().isUnauthorized()).andExpect(jsonPath("$.message").value("Invalid credentials"));
  mvc.perform(post("/api/auth/login").contentType("application/json").content(input))
      .andExpect(status().isTooManyRequests()).andExpect(header().exists("Retry-After"))
      .andExpect(content().string(org.hamcrest.Matchers.not(org.hamcrest.Matchers.containsString("synthetic-private-value"))));
  String patient=bearer(signup("PATIENT")), caregiver=bearer(signup("CAREGIVER"));
  for(int i=0;i<5;i++) mvc.perform(post("/api/caregiver/invites").header("Authorization",patient)).andExpect(status().isOk());
  mvc.perform(post("/api/caregiver/invites").header("Authorization",patient)).andExpect(status().isTooManyRequests());
  for(int i=0;i<11;i++) mvc.perform(post("/api/caregiver/claim").header("Authorization",caregiver)
      .contentType("application/json").content("{\"code\":\"synthetic-invalid\"}"))
      .andExpect(i==10 ? status().isTooManyRequests() : status().isNotFound());
 }
 @Test void pendingWithinGracePeriod() throws Exception {
  assertDoseStatus("08:00:00", "PENDING");
 }

 @Test void overdueAtGraceDeadline() throws Exception {
  assertDoseStatus("07:59:00", "OVERDUE");
 }

 private void assertDoseStatus(String time, String expected) throws Exception {
  String patient = bearer(signup("PATIENT"));
  String med = json.writeValueAsString(Map.of("name", "Demo item", "doseLabel", "Demo label",
      "instructions", "Fictional only", "times", List.of(time)));
  mvc.perform(post("/api/medications").header("Authorization", patient)
      .contentType("application/json").content(med)).andExpect(status().isCreated());
  mvc.perform(get("/api/today").header("Authorization", patient))
      .andExpect(status().isOk())
      .andExpect(jsonPath("$.date").value("2026-01-15"))
      .andExpect(jsonPath("$.doses[0].status").value(expected));
 }

 @Test void offlineRetryCannotOverwriteOrDeductTwice() throws Exception {
  String patient = bearer(signup("PATIENT"));
  String med = json.writeValueAsString(Map.of("name", "Demo item", "doseLabel", "Demo label",
      "instructions", "Fictional only", "times", List.of("08:00:00")));
  mvc.perform(post("/api/medications").header("Authorization", patient)
      .contentType("application/json").content(med)).andExpect(status().isCreated());
  JsonNode day = body(mvc.perform(get("/api/today").header("Authorization", patient))
      .andExpect(status().isOk()));
  String sid = day.at("/doses/0/scheduleId").asText();
  String mid = db.queryForObject("SELECT medication_id FROM medication_schedules WHERE id=?",
      String.class, sid);
  db.update("INSERT INTO medication_inventory (medication_id,stock_quantity,dose_quantity,stock_unit) VALUES (?,10,1,'tablet')", mid);
  String path = "/api/doses/" + sid + "?offlineSync=true";
  for (int i=0; i<2; i++) {
   mvc.perform(put(path).header("Authorization",patient).contentType("application/json")
       .content(json.writeValueAsString(Map.of("date","2026-01-15","status","TAKEN"))))
       .andExpect(status().isOk()).andExpect(jsonPath("$.status").value("TAKEN"));
  }
  mvc.perform(put(path).header("Authorization",patient).contentType("application/json")
      .content(json.writeValueAsString(Map.of("date","2026-01-15","status","MISSED"))))
      .andExpect(status().isConflict());
  mvc.perform(put(path).header("Authorization",patient).contentType("application/json")
      .content(json.writeValueAsString(Map.of("date","2026-01-14","status","TAKEN"))))
      .andExpect(status().isBadRequest());
  org.junit.jupiter.api.Assertions.assertEquals(9, db.queryForObject(
      "SELECT stock_quantity FROM medication_inventory WHERE medication_id=?",Integer.class,mid));
  mvc.perform(get("/api/today").header("Authorization",patient))
      .andExpect(jsonPath("$.doses[0].status").value("TAKEN"));
 }

 @Test void wholeWorkflow()throws Exception{
  mvc.perform(get("/api/health")).andExpect(status().isOk());
  mvc.perform(get("/api/today")).andExpect(status().isUnauthorized());
  JsonNode p=signup("PATIENT"),other=signup("PATIENT"),c=signup("CAREGIVER"),unconnectedCaregiver=signup("CAREGIVER");
  String patient=bearer(p),caregiver=bearer(c),pid=p.get("user").get("id").asText();
  mvc.perform(get("/api/caregiver/alerts").header("Authorization",patient)).andExpect(status().isForbidden());
  String med=json.writeValueAsString(Map.of("name","Demo item","doseLabel","Demo label","instructions","Fictional only","times",List.of("08:00:00")));
  mvc.perform(post("/api/medications").header("Authorization",caregiver).contentType("application/json").content(med)).andExpect(status().isForbidden());
  mvc.perform(post("/api/medications").header("Authorization",patient).contentType("application/json").content(med)).andExpect(status().isCreated());
  JsonNode day=body(mvc.perform(get("/api/today").header("Authorization",patient)).andExpect(status().isOk()).andExpect(jsonPath("$.doses[0].status").value("PENDING")));
  String sid=day.get("doses").get(0).get("scheduleId").asText(),date=day.get("date").asText();
  String mid=db.queryForObject("SELECT medication_id FROM medication_schedules WHERE id=?",String.class,sid);
  mvc.perform(delete("/api/medications/"+mid).header("Authorization",bearer(other))).andExpect(status().isNotFound());
  mvc.perform(get("/api/today").header("Authorization",bearer(other))).andExpect(jsonPath("$.doses").isEmpty());
  mvc.perform(get("/api/caregiver/patients/"+pid+"/today").header("Authorization",patient)).andExpect(status().isForbidden());
  String log=json.writeValueAsString(Map.of("date",date,"status","TAKEN"));
  mvc.perform(put("/api/doses/"+sid).header("Authorization",bearer(other)).contentType("application/json").content(log)).andExpect(status().isNotFound());
  for(int i=0;i<2;i++) mvc.perform(put("/api/doses/"+sid).header("Authorization",patient).contentType("application/json").content(log)).andExpect(status().isOk());
  mvc.perform(get("/api/caregiver/patients/"+pid+"/today").header("Authorization",caregiver)).andExpect(status().isForbidden());
  String code=body(mvc.perform(post("/api/caregiver/invites").header("Authorization",patient)).andExpect(status().isOk())).get("code").asText();
  String claim=json.writeValueAsString(Map.of("code",code));
  mvc.perform(post("/api/caregiver/claim").header("Authorization",caregiver).contentType("application/json").content(claim)).andExpect(status().isOk());
  mvc.perform(post("/api/caregiver/claim").header("Authorization",caregiver).contentType("application/json").content(claim)).andExpect(status().isNotFound());
  db.update("INSERT INTO medication_inventory (medication_id,stock_quantity,dose_quantity,stock_unit,low_stock_threshold) VALUES (?,?,?,?,?)",mid,0,1,"tablet",1);
  mvc.perform(get("/api/caregiver/patients/"+pid+"/today").header("Authorization",caregiver)).andExpect(status().isOk()).andExpect(jsonPath("$.doses[0].status").value("TAKEN"));
  mvc.perform(get("/api/documents").header("Authorization",caregiver)).andExpect(status().isForbidden());
  mvc.perform(get("/api/caregiver/alerts").header("Authorization",caregiver))
      .andExpect(status().isOk()).andExpect(jsonPath("$.connectedPatients").value(1))
      .andExpect(jsonPath("$.lowStockMedicines[0].patientId").value(pid))
      .andExpect(jsonPath("$.lowStockMedicines[0].patientName").value(p.get("user").get("name").asText()));
  mvc.perform(get("/api/caregiver/alerts").header("Authorization",bearer(unconnectedCaregiver)))
      .andExpect(status().isOk()).andExpect(jsonPath("$.connectedPatients").value(0))
      .andExpect(jsonPath("$.totalAlerts").value(0)).andExpect(jsonPath("$.lowStockMedicines").isEmpty());
  mvc.perform(delete("/api/caregiver/connections/"+c.get("user").get("id").asText()).header("Authorization",patient)).andExpect(status().isNoContent());
  mvc.perform(get("/api/caregiver/alerts").header("Authorization",caregiver))
      .andExpect(jsonPath("$.connectedPatients").value(0)).andExpect(jsonPath("$.totalAlerts").value(0))
      .andExpect(jsonPath("$.lowStockMedicines").isEmpty());
  mvc.perform(get("/api/caregiver/patients/"+pid+"/today").header("Authorization",caregiver)).andExpect(status().isForbidden());
 }

 @Test void emergencyContactPhoneValidationRejectsMalformedNumbersAndNormalizesIndianMobile() throws Exception {
  String patient=bearer(signup("PATIENT"));
  String path="/api/profile/emergency-contacts";
  for (String phone : List.of("", "987654321", "98765432101", "9876543210123456", "98AB543210")) {
   mvc.perform(post(path).header("Authorization",patient).contentType("application/json")
       .content(json.writeValueAsString(Map.of("contactName","Synthetic Contact","relationship","Friend",
           "phoneNumber",phone,"alternatePhone","","primaryContact",true))))
       .andExpect(status().isBadRequest());
  }

  var saved=body(mvc.perform(post(path).header("Authorization",patient).contentType("application/json")
      .content(json.writeValueAsString(Map.of("contactName","Synthetic Contact","relationship","Friend",
          "phoneNumber","987 654-3210","alternatePhone","+1 (202) 555-0123","primaryContact",true))))
      .andExpect(status().isCreated()));
  String id=saved.get("id").asText();
  assertEquals("+919876543210",db.queryForObject(
      "SELECT phone_number FROM emergency_contacts WHERE id=?",String.class,id));
  assertEquals("+12025550123",db.queryForObject(
      "SELECT alternate_phone FROM emergency_contacts WHERE id=?",String.class,id));

  mvc.perform(put(path+"/"+id).header("Authorization",patient).contentType("application/json")
      .content(json.writeValueAsString(Map.of("contactName","Synthetic Contact","relationship","Friend",
          "phoneNumber","+91 98765-43210","alternatePhone","","primaryContact",true))))
      .andExpect(status().isOk());
  mvc.perform(put(path+"/"+id).header("Authorization",patient).contentType("application/json")
      .content(json.writeValueAsString(Map.of("contactName","Synthetic Contact","relationship","Friend",
          "phoneNumber","987654321","alternatePhone","","primaryContact",true))))
      .andExpect(status().isBadRequest());
  assertEquals("+919876543210",db.queryForObject(
      "SELECT phone_number FROM emergency_contacts WHERE id=?",String.class,id));
 }

 @Test void medicationEditVersionsSchedulesAndKeepsHistoryAndInventory() throws Exception {
  String patient=bearer(signup("PATIENT")), other=bearer(signup("PATIENT"));
  String original=json.writeValueAsString(Map.of("name","Example (500 mg)","doseLabel","1 tablet",
      "instructions","Original directions","times",List.of("08:00:00","20:00:00")));
  mvc.perform(post("/api/medications").header("Authorization",patient)
      .contentType("application/json").content(original)).andExpect(status().isCreated());

  JsonNode saved=body(mvc.perform(get("/api/medications").header("Authorization",patient))
      .andExpect(status().isOk()));
  String medicationId=saved.get(0).get("id").asText();
  String morning=saved.get(0).get("scheduleId").asText();
  String evening=saved.get(1).get("scheduleId").asText();
  String edit=json.writeValueAsString(Map.of("name","Example (250 mg)","doseLabel","2 tablet",
      "instructions","Updated directions","times",List.of("08:00:00","09:30:00")));

  mvc.perform(put("/api/medications/"+medicationId).header("Authorization",other)
      .contentType("application/json").content(edit)).andExpect(status().isNotFound());
  mvc.perform(put("/api/medications/"+medicationId).header("Authorization",patient)
      .contentType("application/json").content(edit)).andExpect(status().isOk())
      .andExpect(jsonPath("$.effectiveFrom").value("2026-01-16"));

  JsonNode active=body(mvc.perform(get("/api/medications").header("Authorization",patient))
      .andExpect(status().isOk()));
  assertEquals(2,active.size());
  assertEquals(morning,active.get(0).get("scheduleId").asText());
  assertNotEquals(evening,active.get(1).get("scheduleId").asText());
  assertEquals("09:30",active.get(1).get("time").asText());
  assertEquals("Example (250 mg)",active.get(0).get("name").asText());

  String mid=medicationId;
  db.update("INSERT INTO medication_inventory (medication_id,stock_quantity,dose_quantity,stock_unit) VALUES (?,10,1,'tablet')",mid);
  mvc.perform(put("/api/doses/"+morning).header("Authorization",patient)
      .contentType("application/json").content(json.writeValueAsString(Map.of("date","2026-01-15","status","TAKEN"))))
      .andExpect(status().isOk());
  db.update("INSERT INTO dose_photos(schedule_id,dose_date,image_bytes,mime_type) VALUES (?,?,?,'image/jpeg')",
      morning,LocalDate.of(2026,1,15),new byte[]{1,2,3});
  String offlinePath="/api/doses/"+evening+"?offlineSync=true";
  String offline=json.writeValueAsString(Map.of("date","2026-01-15","status","TAKEN"));
  mvc.perform(put(offlinePath).header("Authorization",patient).contentType("application/json").content(offline))
      .andExpect(status().isOk());
  mvc.perform(put(offlinePath).header("Authorization",patient).contentType("application/json").content(offline))
      .andExpect(status().isOk());
  mvc.perform(put(offlinePath).header("Authorization",patient).contentType("application/json")
      .content(json.writeValueAsString(Map.of("date","2026-01-15","status","MISSED"))))
      .andExpect(status().isConflict());
  assertEquals(8,db.queryForObject("SELECT stock_quantity FROM medication_inventory WHERE medication_id=?",Integer.class,mid));
  assertEquals(2,db.queryForObject("SELECT COUNT(*) FROM inventory_dose_effects WHERE medication_id=?",Integer.class,mid));
  assertEquals(1,db.queryForObject("SELECT COUNT(*) FROM dose_photos WHERE schedule_id=?",Integer.class,morning));

  JsonNode history=body(mvc.perform(get("/api/history?days=7").header("Authorization",patient))
      .andExpect(status().isOk()));
  assertEquals(2,history.get("records").size());
  assertEquals("Example (500 mg)",history.at("/records/0/medicationName").asText());
  assertEquals("Original directions",db.queryForObject(
      "SELECT instructions FROM medication_detail_versions WHERE medication_id=? AND effective_from=?",
      String.class,mid,LocalDate.of(2026,1,15)));

  String changedBack=json.writeValueAsString(Map.of("name","Example (250 mg)","doseLabel","2 tablet",
      "instructions","Updated directions","times",List.of("08:00:00","20:00:00")));
  mvc.perform(put("/api/medications/"+medicationId).header("Authorization",patient)
      .contentType("application/json").content(changedBack)).andExpect(status().isOk());
  JsonNode restored=body(mvc.perform(get("/api/medications").header("Authorization",patient))
      .andExpect(status().isOk()));
  assertEquals(2,restored.size());
  assertNotEquals(evening,restored.get(1).get("scheduleId").asText());
  assertEquals(2,db.queryForObject("SELECT COUNT(*) FROM medication_schedules WHERE medication_id=? AND scheduled_time='20:00:00'",Integer.class,mid));

  mvc.perform(delete("/api/medications/"+medicationId).header("Authorization",patient))
      .andExpect(status().isNoContent());
  mvc.perform(get("/api/history?days=7").header("Authorization",patient))
      .andExpect(status().isOk()).andExpect(jsonPath("$.records.length()").value(2));
  mvc.perform(put(offlinePath).header("Authorization",patient).contentType("application/json").content(offline))
      .andExpect(status().isOk());
 }

 @Test void concurrentMedicationEditsLeaveUniqueActiveReminderTimes() throws Exception {
  String patient=bearer(signup("PATIENT"));
  mvc.perform(post("/api/medications").header("Authorization",patient)
      .contentType("application/json").content(json.writeValueAsString(Map.of(
          "name","Concurrent demo","doseLabel","1 tablet","instructions","Synthetic",
          "times",List.of("08:00:00")))))
      .andExpect(status().isCreated());
  String medicationId=body(mvc.perform(get("/api/medications").header("Authorization",patient))
      .andExpect(status().isOk())).get(0).get("id").asText();
  String first=json.writeValueAsString(Map.of("name","Concurrent demo","doseLabel","1 tablet",
      "instructions","First synthetic edit","times",List.of("08:00:00","09:00:00")));
  String second=json.writeValueAsString(Map.of("name","Concurrent demo","doseLabel","1 tablet",
      "instructions","Second synthetic edit","times",List.of("08:00:00","10:00:00")));
  var ready=new java.util.concurrent.CountDownLatch(1);
  var pool=java.util.concurrent.Executors.newFixedThreadPool(2);
  try {
   var one=pool.submit(() -> {
    ready.await();
    return mvc.perform(put("/api/medications/"+medicationId).header("Authorization",patient)
        .contentType("application/json").content(first)).andReturn().getResponse().getStatus();
   });
   var two=pool.submit(() -> {
    ready.await();
    return mvc.perform(put("/api/medications/"+medicationId).header("Authorization",patient)
        .contentType("application/json").content(second)).andReturn().getResponse().getStatus();
   });
   ready.countDown();
   assertEquals(200,one.get(10,java.util.concurrent.TimeUnit.SECONDS));
   assertEquals(200,two.get(10,java.util.concurrent.TimeUnit.SECONDS));
  } finally {
   pool.shutdownNow();
  }
  Integer activeCount=db.queryForObject("SELECT COUNT(*) FROM medication_schedules WHERE medication_id=? AND effective_until IS NULL",Integer.class,medicationId);
  Integer distinctTimes=db.queryForObject("SELECT COUNT(DISTINCT scheduled_time) FROM medication_schedules WHERE medication_id=? AND effective_until IS NULL",Integer.class,medicationId);
  assertEquals(activeCount,distinctTimes);
  assertEquals(2,activeCount);
 }
}
