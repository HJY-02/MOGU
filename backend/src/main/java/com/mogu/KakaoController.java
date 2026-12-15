package com.mogu;
import java.util.*;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.web.client.RestClient;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;

@RestController
public class KakaoController {
 private final JdbcTemplate db;private final AuthController auth;private final AuthLimits limits;private final long appId;
 KakaoController(JdbcTemplate db,AuthController auth,AuthLimits limits,@Value("${KAKAO_APP_ID:0}") long appId){this.db=db;this.auth=auth;this.limits=limits;this.appId=appId;}
 record KakaoToken(@NotBlank @Size(max=4096) String accessToken){}
 @PostMapping("/api/auth/kakao") Object login(@Valid @RequestBody KakaoToken body,HttpServletRequest request){
  if(appId==0)throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,"카카오 앱 설정이 아직 등록되지 않았어요.");
  var succeeded=limits.signIn(request,null);
  Map<?,?> info;
  try{info=RestClient.create("https://kapi.kakao.com").get().uri("/v1/user/access_token_info").header("Authorization","Bearer "+body.accessToken()).retrieve().body(Map.class);}
  catch(Exception e){throw new ResponseStatusException(HttpStatus.UNAUTHORIZED,"카카오 인증을 확인할 수 없어요.");}
  if(info==null||!(info.get("app_id") instanceof Number app)||app.longValue()!=appId||!(info.get("id") instanceof Number kakao))throw new ResponseStatusException(HttpStatus.UNAUTHORIZED,"카카오 앱 정보가 일치하지 않아요.");
  succeeded.run();
  return join(kakao.longValue(),request);
 }

 /** Signs in the player behind a verified Kakao identity, creating one on the first visit. */
 Object join(long kakaoId,HttpServletRequest request){
  if(db.queryForList("SELECT 1 FROM players WHERE kakao_id=?",kakaoId).isEmpty())limits.signUp(request);
  db.update("INSERT INTO players(id,nickname,kakao_id) VALUES(?,?,?) ON CONFLICT(kakao_id) DO NOTHING",UUID.randomUUID(),"모구친구",kakaoId);
  var player=db.queryForMap("SELECT id,nickname FROM players WHERE kakao_id=?",kakaoId);
  return auth.token(player.get("id").toString(),player.get("nickname").toString());
 }
}
