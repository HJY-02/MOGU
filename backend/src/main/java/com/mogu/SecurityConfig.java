package com.mogu;

import java.nio.charset.StandardCharsets;
import javax.crypto.spec.SecretKeySpec;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.*;
import org.springframework.security.web.SecurityFilterChain;
import com.nimbusds.jose.jwk.source.ImmutableSecret;

@Configuration
public class SecurityConfig {
 @Bean SecretKeySpec key(@Value("${mogu.jwt-secret}") String secret) {
  if(secret.length()<32) throw new IllegalArgumentException("JWT_SECRET requires 32+ characters");
  return new SecretKeySpec(secret.getBytes(StandardCharsets.UTF_8), "HmacSHA256");
 }
 @Bean JwtEncoder encoder(SecretKeySpec key) {return new NimbusJwtEncoder(new ImmutableSecret<>(key));}
 @Bean JwtDecoder decoder(SecretKeySpec key) {
  var decoder= NimbusJwtDecoder.withSecretKey(key).macAlgorithm(MacAlgorithm.HS256).build();
  decoder.setJwtValidator(JwtValidators.createDefaultWithIssuer("mogu-local"));
  return decoder;
 }
 @Bean BCryptPasswordEncoder passwords(){return new BCryptPasswordEncoder();}
 @Bean SecurityFilterChain security(HttpSecurity http) throws Exception {
  return http.csrf(c->c.disable()).sessionManagement(s->s.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
   .authorizeHttpRequests(a->a.requestMatchers("/api/auth/**","/actuator/health","/events").permitAll().anyRequest().authenticated())
   .oauth2ResourceServer(o->o.jwt(j->{})).build();
 }
}
