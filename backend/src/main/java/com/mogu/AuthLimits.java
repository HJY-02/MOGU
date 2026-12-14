package com.mogu;

import jakarta.servlet.http.HttpServletRequest;
import java.net.Inet6Address;
import java.net.InetAddress;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.*;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;
import org.springframework.web.server.ResponseStatusException;

/**
 * Limits password guessing and bulk sign-up (docs/DECISIONS.md). Counts live in memory, like matches do.
 * An attempt is counted before it is checked, so parallel requests cannot slip past a limit; a successful sign-in takes it back.
 */
@Component
class AuthLimits {
 static final Duration LOGIN_WINDOW=Duration.ofMinutes(5), REGISTER_WINDOW=Duration.ofHours(1);
 static final int TRACKED_KEYS=10_000;
 private final Clock clock; private final int perAccount,perAddress,signUps; private final String addressHeader;
 // Kept apart so that filling one table cannot stop the other.
 private final Map<String,Deque<Instant>> signIns=new HashMap<>(),registrations=new HashMap<>();

 AuthLimits(Clock clock,@Value("${mogu.limit.login-per-account}") int perAccount,@Value("${mogu.limit.login-per-ip}") int perAddress,
   @Value("${mogu.limit.register-per-ip}") int signUps,@Value("${mogu.limit.client-ip-header}") String addressHeader){
  this.clock=clock;this.perAccount=perAccount;this.perAddress=perAddress;this.signUps=signUps;this.addressHeader=addressHeader.strip();
 }

 /** Counts a sign-in attempt and returns what to run once it succeeds. Pass a null email when there is no account name to guess. */
 synchronized Runnable signIn(HttpServletRequest request,String email){
  var address=address(request);
  var account=email==null?null:"account "+address+" "+email;
  var keys=account==null?new String[]{address}:new String[]{address,account};
  check(signIns,address,LOGIN_WINDOW,perAddress);
  if(account!=null)check(signIns,account,LOGIN_WINDOW,perAccount);
  var now=clock.instant();
  record(signIns,LOGIN_WINDOW,now,keys);
  // Only this attempt is taken back: other attempts on the same key may still be waiting for their password check.
  return ()->{synchronized(this){
   for(var key:keys)signIns.computeIfPresent(key,(k,times)->{times.remove(now);return times.isEmpty()?null:times;});
  }};
 }

 synchronized void signUp(HttpServletRequest request){
  var address=address(request);
  check(registrations,address,REGISTER_WINDOW,signUps);
  record(registrations,REGISTER_WINDOW,clock.instant(),address);
 }

 private void check(Map<String,Deque<Instant>> table,String key,Duration window,int limit){
  var times=table.get(key);
  if(times==null)return;
  var since=clock.instant().minus(window);
  while(!times.isEmpty()&&!times.peekFirst().isAfter(since))times.pollFirst();
  if(times.size()>=limit)throw tooMany();
 }

 /** A full table refuses new keys once expired ones are gone; dropping a live count would lift that limit early. */
 private void record(Map<String,Deque<Instant>> table,Duration window,Instant now,String... keys){
  var added=Arrays.stream(keys).filter(key->!table.containsKey(key)).count();
  if(table.size()+added>TRACKED_KEYS){
   var since=now.minus(window);
   table.values().removeIf(times->times.isEmpty()||!times.peekLast().isAfter(since));
   added=Arrays.stream(keys).filter(key->!table.containsKey(key)).count();
   if(table.size()+added>TRACKED_KEYS)throw tooMany();
  }
  for(var key:keys)table.computeIfAbsent(key,k->new ArrayDeque<>()).add(now);
 }

 private static ResponseStatusException tooMany(){
  return new ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS,"시도가 너무 많아요. 잠시 후 다시 해주세요.");
 }

 /** The caller's address. The configured header is believed only when the request arrives from a proxy on this machine. */
 private String address(HttpServletRequest request){
  var remote=InetAddress.ofLiteral(request.getRemoteAddr());
  var forwarded=addressHeader.isEmpty()||!remote.isLoopbackAddress()?null:request.getHeader(addressHeader);
  if(forwarded!=null){
   try{return block(InetAddress.ofLiteral(forwarded.strip()));}
   catch(IllegalArgumentException e){return block(remote);}
  }
  return block(remote);
 }

 /** One IPv6 user usually holds a whole /64, so the block counts as one address. */
 private static String block(InetAddress address){
  return address instanceof Inet6Address?HexFormat.of().formatHex(address.getAddress(),0,8)+"/64":address.getHostAddress();
 }
}
