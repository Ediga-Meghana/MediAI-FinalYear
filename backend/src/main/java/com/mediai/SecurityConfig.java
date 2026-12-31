package com.mediai;
import javax.crypto.SecretKey;
import javax.crypto.spec.SecretKeySpec;
import java.util.Base64;
import com.nimbusds.jose.jwk.source.ImmutableSecret;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.*;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.oauth2.jwt.*;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.web.SecurityFilterChain;
@Configuration
public class SecurityConfig {
 @Bean SecretKey secretKey(@Value("${mediai.jwt.secret}") String value) {
  byte[] key=Base64.getDecoder().decode(value);
  if(key.length<32) throw new IllegalArgumentException("JWT secret must be base64 of at least 32 random bytes");
  return new SecretKeySpec(key,"HmacSHA256");
 }
 @Bean JwtEncoder jwtEncoder(SecretKey key) { return new NimbusJwtEncoder(new ImmutableSecret<>(key)); }
 @Bean JwtDecoder jwtDecoder(SecretKey key) {
  NimbusJwtDecoder decoder=NimbusJwtDecoder.withSecretKey(key).macAlgorithm(MacAlgorithm.HS256).build();
  decoder.setJwtValidator(JwtValidators.createDefaultWithIssuer("mediai-local"));
  return decoder;
 }
 @Bean PasswordEncoder passwordEncoder(){return new BCryptPasswordEncoder(12);}
 @Bean SecurityFilterChain chain(HttpSecurity http) throws Exception {
  org.springframework.security.web.AuthenticationEntryPoint unauthorized = (request, response, failure) -> {
   response.setStatus(401);
   response.setHeader("WWW-Authenticate", "Bearer");
   response.setContentType("application/json");
   response.getWriter().write("{\"message\":\"Sign in again.\"}");
  };
  return http.csrf(c->c.disable()).sessionManagement(s->s.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
   .exceptionHandling(e->e.authenticationEntryPoint(unauthorized))
   .authorizeHttpRequests(a->a.requestMatchers("/api/health","/api/auth/register","/api/auth/login").permitAll().anyRequest().authenticated())
   .oauth2ResourceServer(o->o.authenticationEntryPoint(unauthorized).jwt(j->{})).build();
 }
}
