package com.mogu;

import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.assertj.core.api.Assertions.assertThatCode;

import java.time.Duration;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.web.server.ResponseStatusException;

/** What happens when the limiter has no room left: active counts must never be dropped to make space. */
class AuthLimitCapacityTest {
 private final PvpFlowTest.MutableClock clock=new PvpFlowTest.MutableClock();
 private final AuthLimits limits=new AuthLimits(clock,3,6,1,"");

 @Test void newAddressesCannotPushOutASpentSignUpQuota(){
  limits.signUp(from(0));
  for(int i=1;i<AuthLimits.TRACKED_KEYS;i++)limits.signUp(from(i));
  assertThatThrownBy(()->limits.signUp(from(AuthLimits.TRACKED_KEYS))).isInstanceOf(ResponseStatusException.class);
  assertThatThrownBy(()->limits.signUp(from(0))).isInstanceOf(ResponseStatusException.class);
  clock.advance(Duration.ofHours(1).plusSeconds(1));
  assertThatCode(()->limits.signUp(from(AuthLimits.TRACKED_KEYS))).doesNotThrowAnyException();
 }

 @Test void aFullSignInTableDoesNotBlockSignUp(){
  for(int i=0;i<AuthLimits.TRACKED_KEYS;i++)limits.signIn(from(i),null);
  assertThatThrownBy(()->limits.signIn(from(AuthLimits.TRACKED_KEYS),null)).isInstanceOf(ResponseStatusException.class);
  assertThatCode(()->limits.signUp(from(0))).doesNotThrowAnyException();
  // An address that is already tracked keeps working.
  assertThatCode(()->limits.signIn(from(0),null)).doesNotThrowAnyException();
 }

 @Test void successfulSignInsGiveTheirRoomBack(){
  for(int i=0;i<=AuthLimits.TRACKED_KEYS;i++)limits.signIn(from(i),"owner@example.test").run();
 }

 private static MockHttpServletRequest from(int number){
  var request=new MockHttpServletRequest();
  request.setRemoteAddr("10."+(number>>16&255)+"."+(number>>8&255)+"."+(number&255));
  return request;
 }
}
