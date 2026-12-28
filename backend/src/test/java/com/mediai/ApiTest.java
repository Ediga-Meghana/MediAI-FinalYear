package com.mediai;
import com.fasterxml.jackson.databind.*;
import java.time.*;
import java.security.SecureRandom;
import java.util.*;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;
@SpringBootTest
@AutoConfigureMockMvc
class ApiTest {
 @Autowired MockMvc mvc;
 @Autowired ObjectMapper json;
 @DynamicPropertySource static void props(DynamicPropertyRegistry registry){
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
 @Test void wholeWorkflow()throws Exception{
  mvc.perform(get("/api/health")).andExpect(status().isOk());
  mvc.perform(get("/api/today")).andExpect(status().isUnauthorized());
  JsonNode p=signup("PATIENT"),other=signup("PATIENT"),c=signup("CAREGIVER");
  String patient=bearer(p),caregiver=bearer(c),pid=p.get("user").get("id").asText();
  String med=json.writeValueAsString(Map.of("name","Demo item","doseLabel","Demo label","instructions","Fictional only","times",List.of("08:00:00")));
  mvc.perform(post("/api/medications").header("Authorization",caregiver).contentType("application/json").content(med)).andExpect(status().isForbidden());
  mvc.perform(post("/api/medications").header("Authorization",patient).contentType("application/json").content(med)).andExpect(status().isCreated());
  JsonNode day=body(mvc.perform(get("/api/today").header("Authorization",patient)).andExpect(status().isOk()).andExpect(jsonPath("$.doses[0].status").value("PENDING")));
  String sid=day.get("doses").get(0).get("scheduleId").asText(),date=day.get("date").asText();
  String log=json.writeValueAsString(Map.of("date",date,"status","TAKEN"));
  mvc.perform(put("/api/doses/"+sid).header("Authorization",bearer(other)).contentType("application/json").content(log)).andExpect(status().isNotFound());
  for(int i=0;i<2;i++) mvc.perform(put("/api/doses/"+sid).header("Authorization",patient).contentType("application/json").content(log)).andExpect(status().isOk());
  mvc.perform(get("/api/caregiver/patients/"+pid+"/today").header("Authorization",caregiver)).andExpect(status().isForbidden());
  String code=body(mvc.perform(post("/api/caregiver/invites").header("Authorization",patient)).andExpect(status().isOk())).get("code").asText();
  String claim=json.writeValueAsString(Map.of("code",code));
  mvc.perform(post("/api/caregiver/claim").header("Authorization",caregiver).contentType("application/json").content(claim)).andExpect(status().isOk());
  mvc.perform(post("/api/caregiver/claim").header("Authorization",caregiver).contentType("application/json").content(claim)).andExpect(status().isNotFound());
  mvc.perform(get("/api/caregiver/patients/"+pid+"/today").header("Authorization",caregiver)).andExpect(status().isOk()).andExpect(jsonPath("$.doses[0].status").value("TAKEN"));
  mvc.perform(delete("/api/caregiver/connections/"+c.get("user").get("id").asText()).header("Authorization",patient)).andExpect(status().isNoContent());
  mvc.perform(get("/api/caregiver/patients/"+pid+"/today").header("Authorization",caregiver)).andExpect(status().isForbidden());
 }
}
