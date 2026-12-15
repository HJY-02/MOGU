package com.mogu;

import java.time.Duration;
import java.time.Instant;
import java.util.*;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.oauth2.jwt.*;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController @RequestMapping("/api/auth")
public class AuthController {
 private final JdbcTemplate db; private final BCryptPasswordEncoder passwords; private final JwtEncoder encoder; private final Duration tokenTtl;
 private final AuthLimits limits;
 // Demo default is 7 days (docs/DECISIONS.md); a refresh token is required before any store release.
 AuthController(JdbcTemplate db, BCryptPasswordEncoder passwords, JwtEncoder encoder, AuthLimits limits, @Value("${mogu.token-ttl}") Duration tokenTtl){
  if(tokenTtl.isNegative()||tokenTtl.isZero()||tokenTtl.compareTo(Duration.ofDays(30))>0) throw new IllegalArgumentException("mogu.token-ttl must be between 1 second and 30 days");
  this.db=db;this.passwords=passwords;this.encoder=encoder;this.limits=limits;this.tokenTtl=tokenTtl;
 }
 record Credentials(@NotBlank @Email @Size(max=254) String email,@NotBlank @Size(min=8,max=16) String password,String nickname){}
 record PasswordResetRequest(@NotBlank @Email @Size(max=254) String email){}
 @PostMapping("/register") Map<String,Object> register(@Valid @RequestBody Credentials c,HttpServletRequest request){
  if(c.nickname()==null || c.nickname().strip().isEmpty() || c.nickname().strip().length()>24) throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"닉네임은 1~24자입니다.");
  limits.signUp(request);
  var id=UUID.randomUUID();
  try {db.update("INSERT INTO players(id,email,nickname,password_hash) VALUES(?,?,?,?)",id,c.email().strip().toLowerCase(Locale.ROOT),c.nickname().strip(),passwords.encode(c.password()));}
  catch(DuplicateKeyException e){throw new ResponseStatusException(HttpStatus.CONFLICT,"사용 중인 이메일입니다.");}
  return token(id.toString(),c.nickname().strip());
 }
 @PostMapping("/login") Map<String,Object> login(@Valid @RequestBody Credentials c,HttpServletRequest request){
  var email=c.email().strip().toLowerCase(Locale.ROOT);
  var succeeded=limits.signIn(request,email);
  var rows=db.queryForList("SELECT * FROM players WHERE email=?",email);
  if(rows.isEmpty() || rows.getFirst().get("password_hash")==null || !passwords.matches(c.password(),(String)rows.getFirst().get("password_hash"))) throw new ResponseStatusException(HttpStatus.UNAUTHORIZED,"이메일 또는 비밀번호를 확인해주세요.");
  succeeded.run();
  var row=rows.getFirst(); return token(row.get("id").toString(),(String)row.get("nickname"));
 }
 @PostMapping("/password-reset/request") Map<String,String> requestPasswordReset(@Valid @RequestBody PasswordResetRequest request){
  // Do not reveal whether an address owns an account; delivery is enabled with a mail provider at deployment time.
  return Map.of("message","재설정 안내를 요청했어요.");
 }
 Map<String,Object> token(String id,String nickname){
  var now=Instant.now(); var claims=JwtClaimsSet.builder().issuer("mogu-local").subject(id).issuedAt(now).expiresAt(now.plus(tokenTtl)).build();
  var jwt=encoder.encode(JwtEncoderParameters.from(JwsHeader.with(MacAlgorithm.HS256).build(),claims)).getTokenValue();
  return Map.of("accessToken",jwt,"nickname",nickname,"expiresIn",tokenTtl.toSeconds(),"userId",id);
 }
}
