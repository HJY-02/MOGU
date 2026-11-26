package com.mogu;

import java.security.SecureRandom;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.*;
import org.springframework.stereotype.Service;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

@Service
public class GameService {
 static final Duration ROUND_LIMIT=Duration.ofSeconds(30);
 /** A queued player whose app stopped polling for this long is dropped so nobody gets matched with a closed app. */
 static final Duration QUEUE_STALE=Duration.ofSeconds(15);
 /** Finished games stay readable this long so both players can load the final result. */
 static final Duration FINISHED_RETENTION=Duration.ofMinutes(10);
 private final JdbcTemplate db; private final TransactionTemplate tx,readSnapshot; private final Clock clock; private final SecureRandom random=new SecureRandom();
 private final Map<String,Match> games=new HashMap<>(); private final Map<String,String> active=new HashMap<>();
 private final LinkedHashMap<String,Instant> queue=new LinkedHashMap<>(); // user -> last poll, in arrival order
 static final class Match {
  String id=UUID.randomUUID().toString(),mode,a,b,status="PLAYING",winner="",reason="";
  int wa,wb,draws; Instant deadline,endedAt;
  Map<String,Rules.Move> pending=new HashMap<>(); List<Map<String,Object>> rounds=new ArrayList<>();
  Match(String mode,String a,String b){this.mode=mode;this.a=a;this.b=b;}
 }
 GameService(JdbcTemplate db,TransactionTemplate tx,Clock clock){
  this.db=db;this.tx=tx;this.clock=clock;
  // Read-only snapshot so the ranking list, my row and my game count all see the same committed results.
  readSnapshot=new TransactionTemplate(tx.getTransactionManager());readSnapshot.setIsolationLevel(TransactionDefinition.ISOLATION_REPEATABLE_READ);readSnapshot.setReadOnly(true);
 }
 private Instant now(){return clock.instant();}
 private ResponseStatusException bad(String message){return new ResponseStatusException(HttpStatus.CONFLICT,message);}
 public synchronized Map<String,Object> join(String user){
  sweep(); var current=active.get(user);
  if(current!=null){if(games.get(current).mode.equals("PVP"))return snapshot(games.get(current),user);throw bad("진행 중인 서바이벌을 먼저 마쳐주세요.");}
  queue.put(user,now());
  if(queue.size()>=2){var it=queue.keySet().iterator();String a=it.next(),b=it.next();queue.remove(a);queue.remove(b);create(new Match("PVP",a,b));}
  return state(user);
 }
 public synchronized void cancel(String user){queue.remove(user);}
 public synchronized Map<String,Object> survival(String user){
  sweep(); var current=active.get(user);
  if(current!=null){if(games.get(current).mode.equals("SURVIVAL"))return snapshot(games.get(current),user);throw bad("진행 중인 PVP 경기를 먼저 마쳐주세요.");}
  queue.remove(user);create(new Match("SURVIVAL",user,"BOT"));return state(user);
 }
 private void create(Match m){m.deadline=now().plus(ROUND_LIMIT);games.put(m.id,m);active.put(m.a,m.id);if(!m.b.equals("BOT"))active.put(m.b,m.id);}
 public synchronized Map<String,Object> move(String user,String id,int round,Rules.Move move){
  sweep(); Match m=owned(user,id);
  if(!m.status.equals("PLAYING"))return snapshot(m,user);
  if(round!=m.rounds.size()+1)throw bad("라운드가 변경되었습니다.");
  if(m.pending.containsKey(user))return snapshot(m,user);
  m.pending.put(user,move);
  if(m.mode.equals("SURVIVAL"))m.pending.put("BOT",Rules.Move.values()[random.nextInt(3)]);
  if(m.pending.size()==2){
   var a=m.pending.get(m.a);var b=m.pending.get(m.b);int result=Rules.outcome(a,b);
   if(result>0)m.wa++;else if(result<0)m.wb++;else m.draws++;
   m.rounds.add(Map.of("number",round,"a",a.name(),"b",b.name(),"result",result));m.pending.clear();m.deadline=now().plus(ROUND_LIMIT);
   if(m.mode.equals("SURVIVAL")?result<0:Rules.finished(round,m.wa,m.wb))finish(m,m.mode.equals("SURVIVAL")?"BOT":m.wa>m.wb?m.a:m.b,"FINISHED","COMPLETED");
  }
  return snapshot(m,user);
 }
 public synchronized Map<String,Object> state(String user){
  sweep();var id=active.get(user);if(id!=null)return snapshot(games.get(id),user);
  if(queue.containsKey(user)){queue.put(user,now());return Map.of("status","QUEUED");}
  return Map.of("status","IDLE");
 }
 public synchronized Map<String,Object> get(String user,String id){sweep();return snapshot(owned(user,id),user);}
 public synchronized Map<String,Object> leave(String user,String id){
  // A round whose limit already passed is settled by the timeout rule first, so leaving cannot turn a void game into a forfeit.
  sweep();var m=owned(user,id);if(m.status.equals("PLAYING"))finish(m,m.a.equals(user)?m.b:m.a,m.mode.equals("PVP")?"FINISHED":"ABANDONED","LEFT");return snapshot(m,user);}
 private Match owned(String user,String id){
  var m=games.get(id);
  if(m==null||(!m.a.equals(user)&&!m.b.equals(user)))throw new ResponseStatusException(HttpStatus.NOT_FOUND,"경기를 찾을 수 없어요. 서버가 다시 시작되었거나 오래전에 끝난 경기예요.");
  return m;
 }
 private Map<String,Object> snapshot(Match m,String user){
  boolean first=m.a.equals(user);List<Map<String,Object>> history=new ArrayList<>();
  for(var r:m.rounds)history.add(Map.of("number",r.get("number"),"mine",r.get(first?"a":"b"),"theirs",r.get(first?"b":"a"),"result",((int)r.get("result"))*(first?1:-1)));
  long remaining=m.status.equals("PLAYING")?Math.max(0,Duration.between(now(),m.deadline).toMillis()):0;
  return Map.ofEntries(Map.entry("id",m.id),Map.entry("status",m.status),Map.entry("mode",m.mode),Map.entry("wins",first?m.wa:m.wb),Map.entry("losses",first?m.wb:m.wa),Map.entry("draws",m.draws),Map.entry("score",(first?m.wa:m.wb)*2+m.draws),Map.entry("round",m.rounds.size()+1),Map.entry("submitted",m.pending.containsKey(user)),Map.entry("history",history),Map.entry("won",m.winner.equals(user)),Map.entry("deadline",m.deadline.toString()),Map.entry("remainingMillis",remaining),Map.entry("endReason",m.reason),Map.entry("survivalRounds",m.wa+m.draws));
 }
 /** Runs even when no app is polling, so timeouts are recorded and memory stays bounded. */
 @Scheduled(fixedDelay=1000) public synchronized void scheduledSweep(){sweep();}
 private void sweep(){
  var now=now();
  for(var m:games.values())if(m.status.equals("PLAYING")&&!m.deadline.isAfter(now)){
   if(m.mode.equals("SURVIVAL"))finish(m,"BOT","FINISHED","TIMEOUT");
   else if(m.pending.size()==1)finish(m,m.pending.keySet().iterator().next(),"FINISHED","TIMEOUT");
   else finish(m,"","VOID","TIMEOUT");
  }
  games.values().removeIf(m->m.endedAt!=null&&m.endedAt.plus(FINISHED_RETENTION).isBefore(now));
  queue.values().removeIf(seen->seen.plus(QUEUE_STALE).isBefore(now));
 }
 private void finish(Match m,String winner,String status,String reason){
  if(!status.equals("VOID")&&!status.equals("ABANDONED"))tx.executeWithoutResult(t->{save(m,m.a,winner);if(m.mode.equals("PVP"))save(m,m.b,winner);});
  m.winner=winner;m.status=status;m.reason=reason;m.endedAt=now();active.remove(m.a);active.remove(m.b);
 }
 private void save(Match m,String user,String winner){
  boolean first=m.a.equals(user);String moves=String.join(",",m.rounds.stream().map(r->(String)r.get(first?"a":"b")).toList());
  db.update("INSERT INTO game_results(id,player_id,mode,outcome,wins,draws,rounds,moves) VALUES(?,?,?,?,?,?,?,?)",UUID.nameUUIDFromBytes((m.id+user).getBytes(java.nio.charset.StandardCharsets.UTF_8)),UUID.fromString(user),m.mode,winner.equals(user)?"WIN":"LOSS",first?m.wa:m.wb,m.draws,m.mode.equals("SURVIVAL")?m.wa+m.draws:m.rounds.size(),moves);
 }
 static final int RANKING_SIZE=50, PVP_MIN_GAMES=10;
 // Ranked views shared by the list and the caller's own row, so both always use the same order (docs/DECISIONS.md).
 private static final String PVP_RANKED="WITH s AS (SELECT p.id,p.nickname,COUNT(*) AS games,COUNT(*) FILTER(WHERE outcome='WIN') AS wins,ROUND(100.0*COUNT(*) FILTER(WHERE outcome='WIN')/COUNT(*),1) AS rate FROM game_results r JOIN players p ON p.id=r.player_id WHERE mode='PVP' GROUP BY p.id,p.nickname HAVING COUNT(*)>="+PVP_MIN_GAMES+") SELECT id,nickname,games,wins,rate,ROW_NUMBER() OVER(ORDER BY rate DESC,wins DESC,id) AS rank FROM s";
 private static final String SURVIVAL_RANKED="WITH b AS (SELECT DISTINCT ON(player_id) player_id,rounds,wins,draws,created_at FROM game_results WHERE mode='SURVIVAL' ORDER BY player_id,rounds DESC,wins DESC,created_at) SELECT p.id,p.nickname,b.rounds,b.wins,b.draws,b.wins*2+b.draws AS score,ROW_NUMBER() OVER(ORDER BY b.rounds DESC,b.wins DESC,b.created_at,p.id) AS rank FROM b JOIN players p ON p.id=b.player_id";
 /** Top entries plus the caller's own standing, which may be outside the top list or not ranked yet. */
 public Map<String,Object> ranking(String mode,String user){
  return readSnapshot.execute(t->rankingSnapshot(mode,user));
 }
 private Map<String,Object> rankingSnapshot(String mode,String user){
  boolean survival=mode.equals("SURVIVAL");String ranked=survival?SURVIVAL_RANKED:PVP_RANKED;var me=UUID.fromString(user);
  var entries=db.queryForList("SELECT * FROM ("+ranked+") x WHERE rank<=? ORDER BY rank",RANKING_SIZE).stream().map(r->entry(r,me)).toList();
  var mine=db.queryForList("SELECT * FROM ("+ranked+") x WHERE id=?",me).stream().map(r->entry(r,me)).findFirst().orElse(null);
  Map<String,Object> result=new LinkedHashMap<>();
  result.put("mode",survival?"SURVIVAL":"PVP");result.put("entries",entries);result.put("me",mine);result.put("limit",RANKING_SIZE);
  if(!survival){result.put("minGames",PVP_MIN_GAMES);result.put("myGames",db.queryForObject("SELECT COUNT(*) FROM game_results WHERE player_id=? AND mode='PVP'",Long.class,me));}
  return result;
 }
 private static Map<String,Object> entry(Map<String,Object> row,UUID me){
  Map<String,Object> e=new LinkedHashMap<>(row);e.put("mine",me.equals(e.remove("id")));return e; // never expose other players' ids
 }
 public Map<String,Object> profile(String user){
  var rows=db.queryForList("SELECT mode,outcome,wins,draws,rounds,moves FROM game_results WHERE player_id=?",UUID.fromString(user));
  long wins=rows.stream().filter(r->r.get("mode").equals("PVP")&&r.get("outcome").equals("WIN")).count();long count=rows.stream().filter(r->r.get("mode").equals("PVP")).count();
  Map<String,Integer> distribution=new LinkedHashMap<>();for(var v:Rules.Move.values())distribution.put(v.name(),0);
  for(var r:rows)for(String s:r.get("moves").toString().split(","))if(distribution.containsKey(s))distribution.compute(s,(k,v)->v+1);
  // Best survival run is one real game chosen by the ranking order, so rounds and score always belong together.
  var best=db.queryForList("SELECT rounds,wins,draws,wins*2+draws AS score FROM game_results WHERE player_id=? AND mode='SURVIVAL' ORDER BY rounds DESC,wins DESC,created_at LIMIT 1",UUID.fromString(user)).stream().findFirst().orElse(null);
  Map<String,Object> result=new LinkedHashMap<>();
  result.put("games",count);result.put("wins",wins);result.put("losses",count-wins);result.put("bestSurvival",best);result.put("distribution",distribution);
  return result;
 }
}
