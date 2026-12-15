package com.mogu;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Primary;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.web.server.ResponseStatusException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;

/** Sign-in and sign-up attempt limits through the HTTP API; time is controlled by a test clock. */
@SpringBootTest(properties={"mogu.limit.login-per-account=3","mogu.limit.login-per-ip=6","mogu.limit.register-per-ip=3","mogu.limit.client-ip-header=CF-Connecting-IP"})
@AutoConfigureMockMvc
class AuthLimitTest {
 @TestConfiguration static class Clocks {
  @Bean @Primary PvpFlowTest.MutableClock limitClock(){return new PvpFlowTest.MutableClock();}
 }

 @Autowired MockMvc mvc; @Autowired PvpFlowTest.MutableClock clock; @Autowired KakaoController kakaoController;

 @BeforeEach void forgetEarlierAttempts(){clock.advance(Duration.ofHours(2));}

 @Test void repeatedWrongPasswordsAreRefusedUntilTheWindowPasses()throws Exception{
  var email=email();register("10.0.0.1",email);
  for(int i=0;i<3;i++)assertThat(login("10.0.0.2",email,"wrongpass").getResponse().getStatus()).isEqualTo(401);
  var blocked=login("10.0.0.2",email,"password1");
  assertThat(blocked.getResponse().getStatus()).isEqualTo(429);
  assertThat(blocked.getResponse().getContentAsString(StandardCharsets.UTF_8)).contains("잠시 후");
  clock.advance(Duration.ofMinutes(5).plusSeconds(1));
  assertThat(login("10.0.0.2",email,"password1").getResponse().getStatus()).isEqualTo(200);
 }

 @Test void anotherAddressCannotLockTheOwnerOut()throws Exception{
  var email=email();register("10.0.1.1",email);
  for(int i=0;i<4;i++)login("10.0.1.2",email,"wrongpass");
  assertThat(login("10.0.1.3",email,"password1").getResponse().getStatus()).isEqualTo(200);
 }

 @Test void successfulSignInsDoNotCountButEarlierMistakesStay()throws Exception{
  var email=email();register("10.0.2.1",email);
  for(int i=0;i<8;i++)assertThat(login("10.0.2.3",email,"password1").getResponse().getStatus()).isEqualTo(200);
  for(int i=0;i<2;i++)assertThat(login("10.0.2.2",email,"wrongpass").getResponse().getStatus()).isEqualTo(401);
  assertThat(login("10.0.2.2",email,"password1").getResponse().getStatus()).isEqualTo(200);
  assertThat(login("10.0.2.2",email,"wrongpass").getResponse().getStatus()).isEqualTo(401);
  assertThat(login("10.0.2.2",email,"password1").getResponse().getStatus()).isEqualTo(429);
 }

 @Test void aSuccessGivesBackOnlyItsOwnAttemptWhileOthersAreStillBeingChecked(){
  var limits=new AuthLimits(clock,3,30,10,"");
  var request=from("10.0.7.1");
  var succeeding=limits.signIn(request,"owner@example.test");
  limits.signIn(request,"owner@example.test");
  limits.signIn(request,"owner@example.test");
  succeeding.run();
  limits.signIn(request,"owner@example.test");
  assertThatThrownBy(()->limits.signIn(request,"owner@example.test")).isInstanceOf(ResponseStatusException.class);
 }

 @Test void oneAddressGuessingManyAccountsIsRefused()throws Exception{
  for(int i=0;i<6;i++)assertThat(login("10.0.3.1",email(),"wrongpass").getResponse().getStatus()).isEqualTo(401);
  assertThat(login("10.0.3.1",email(),"wrongpass").getResponse().getStatus()).isEqualTo(429);
 }

 @Test void oneAddressCannotKeepCreatingAccounts()throws Exception{
  for(int i=0;i<3;i++)assertThat(register("10.0.4.1",email()).getResponse().getStatus()).isEqualTo(200);
  assertThat(register("10.0.4.1",email()).getResponse().getStatus()).isEqualTo(429);
  assertThat(register("10.0.4.2",email()).getResponse().getStatus()).isEqualTo(200);
  clock.advance(Duration.ofHours(1).plusSeconds(1));
  assertThat(register("10.0.4.1",email()).getResponse().getStatus()).isEqualTo(200);
 }

 @Test void addressesInTheSameIpv6BlockShareOneLimit()throws Exception{
  for(int i=1;i<=3;i++)register("2001:db8:1:2::"+i,email());
  assertThat(register("2001:db8:1:2:ffff::9",email()).getResponse().getStatus()).isEqualTo(429);
  assertThat(register("2001:db8:1:3::1",email()).getResponse().getStatus()).isEqualTo(200);
 }

 @Test void theAddressHeaderIsIgnoredWhenTheRequestDoesNotComeThroughTheLocalProxy()throws Exception{
  for(int i=0;i<3;i++)registerFrom("203.0.113.7","10.0.5."+i,email());
  assertThat(registerFrom("203.0.113.7","10.0.5.99",email()).getResponse().getStatus()).isEqualTo(429);
 }

 @Test void newKakaoAccountsCountAsSignUpsButReturningOnesDoNot(){
  long first=System.nanoTime();
  for(int i=0;i<3;i++)kakaoController.join(first+i,from("10.0.6.1"));
  assertThatThrownBy(()->kakaoController.join(first+3,from("10.0.6.1"))).isInstanceOf(ResponseStatusException.class);
  for(int i=0;i<5;i++)kakaoController.join(first,from("10.0.6.1"));
 }

 private static MockHttpServletRequest from(String address){
  var request=new MockHttpServletRequest();
  request.setRemoteAddr(address);
  return request;
 }

 static String email(){return"limit-"+UUID.randomUUID()+"@example.test";}
 /** A request forwarded by the proxy on this machine, which reports the caller in the header. */
 private MvcResult register(String caller,String email)throws Exception{return registerFrom("127.0.0.1",caller,email);}
 private MvcResult registerFrom(String remote,String header,String email)throws Exception{
  return send("/api/auth/register",remote,header,"{\"email\":\""+email+"\",\"password\":\"password1\",\"nickname\":\"tester\"}");
 }
 private MvcResult login(String caller,String email,String password)throws Exception{
  return send("/api/auth/login","127.0.0.1",caller,"{\"email\":\""+email+"\",\"password\":\""+password+"\"}");
 }
 private MvcResult send(String path,String remote,String header,String body)throws Exception{
  return mvc.perform(post(path).with(r->{r.setRemoteAddr(remote);return r;}).header("CF-Connecting-IP",header).contentType(MediaType.APPLICATION_JSON).content(body)).andReturn();
 }
}
