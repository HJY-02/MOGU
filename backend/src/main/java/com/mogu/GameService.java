package com.mogu;

import java.security.SecureRandom;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.*;
import org.springframework.stereotype.Service;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

@Service
public class GameService {
 static final Duration ROUND_LIMIT=Duration.ofSeconds(30);
 private final JdbcTemplate db; private final TransactionTemplate tx; private final Clock clock; private final SecureRandom random=new SecureRandom();
 private final Map<String,Match> games=new HashMap<>(); private final Map<String,String> active=new HashMap<>();
 private final LinkedHashSet<String> queue=new LinkedHashSet<>();
 static final class Match {
  String id=UUID.randomUUID().toString(),mode,a,b,status="PLAYING",winner="";
  int wa,wb,draws; Instant deadline;
  Map<String,Rules.Move> pending=new HashMap<>(); List<Map<String,Object>> rounds=new ArrayList<>();
  Match(String mode,String a,String b){this.mode=mode;this.a=a;this.b=b;}
 }
 GameService(JdbcTemplate db,TransactionTemplate tx,Clock clock){this.db=db;this.tx=tx;this.clock=clock;}
 private Instant now(){return clock.instant();}
 private ResponseStatusException bad(String message){return new ResponseStatusException(HttpStatus.CONFLICT,message);}
 public synchronized Map<String,Object> join(String user){
  expire(); if(active.containsKey(user))return state(user);
  queue.add(user);
  if(queue.size()>=2){var it=queue.iterator();String a=it.next(),b=it.next();queue.remove(a);queue.remove(b);create(new Match("PVP",a,b));}
  return state(user);
 }
 public synchronized void cancel(String user){queue.remove(user);}
 public synchronized Map<String,Object> survival(String user){
  expire();if(active.containsKey(user))throw bad("진행 중인 게임을 먼저 마쳐주세요.");
  queue.remove(user);create(new Match("SURVIVAL",user,"BOT"));return state(user);
 }
 private void create(Match m){m.deadline=now().plus(ROUND_LIMIT);games.put(m.id,m);active.put(m.a,m.id);if(!m.b.equals("BOT"))active.put(m.b,m.id);}
 public synchronized Map<String,Object> move(String user,String id,int round,Rules.Move move){
  expire(); Match m=owned(user,id);
  if(!m.status.equals("PLAYING"))return snapshot(m,user);
  if(round!=m.rounds.size()+1)throw bad("라운드가 변경되었습니다.");
  if(m.pending.containsKey(user))return snapshot(m,user);
  m.pending.put(user,move);
  if(m.mode.equals("SURVIVAL"))m.pending.put("BOT",Rules.Move.values()[random.nextInt(3)]);
  if(m.pending.size()==2){
   var a=m.pending.get(m.a);var b=m.pending.get(m.b);int result=Rules.outcome(a,b);
   if(result>0)m.wa++;else if(result<0)m.wb++;else m.draws++;
   m.rounds.add(Map.of("number",round,"a",a.name(),"b",b.name(),"result",result));m.pending.clear();m.deadline=now().plus(ROUND_LIMIT);
   if(m.mode.equals("SURVIVAL")?result<0:Rules.finished(round,m.wa,m.wb))finish(m,m.mode.equals("SURVIVAL")?"BOT":m.wa>m.wb?m.a:m.b,"FINISHED");
  }
  return snapshot(m,user);
 }
 public synchronized Map<String,Object> state(String user){expire();var id=active.get(user);return id==null?Map.of("status",queue.contains(user)?"QUEUED":"IDLE"):snapshot(games.get(id),user);}
 public synchronized Map<String,Object> get(String user,String id){expire();return snapshot(owned(user,id),user);}
 public synchronized Map<String,Object> leave(String user,String id){
  // A round whose limit already passed is settled by the timeout rule first, so leaving cannot turn a void game into a forfeit.
  expire();var m=owned(user,id);if(m.status.equals("PLAYING"))finish(m,m.a.equals(user)?m.b:m.a,m.mode.equals("PVP")?"FINISHED":"ABANDONED");return snapshot(m,user);}
 private Match owned(String user,String id){var m=games.get(id);if(m==null||(!m.a.equals(user)&&!m.b.equals(user)))throw new ResponseStatusException(HttpStatus.NOT_FOUND);return m;}
 private Map<String,Object> snapshot(Match m,String user){
  boolean first=m.a.equals(user);List<Map<String,Object>> history=new ArrayList<>();
  for(var r:m.rounds)history.add(Map.of("number",r.get("number"),"mine",r.get(first?"a":"b"),"theirs",r.get(first?"b":"a"),"result",((int)r.get("result"))*(first?1:-1)));
  return Map.ofEntries(Map.entry("id",m.id),Map.entry("status",m.status),Map.entry("mode",m.mode),Map.entry("wins",first?m.wa:m.wb),Map.entry("losses",first?m.wb:m.wa),Map.entry("draws",m.draws),Map.entry("score",(first?m.wa:m.wb)*2+m.draws),Map.entry("round",m.rounds.size()+1),Map.entry("submitted",m.pending.containsKey(user)),Map.entry("history",history),Map.entry("won",m.winner.equals(user)),Map.entry("deadline",m.deadline.toString()),Map.entry("survivalRounds",m.wa+m.draws));
 }
 private void expire(){
  for(var m:games.values())if(m.status.equals("PLAYING")&&!m.deadline.isAfter(now())&&m.mode.equals("PVP")){
   if(m.pending.size()==1)finish(m,m.pending.keySet().iterator().next(),"FINISHED");else finish(m,"","VOID");
  }
 }
 private void finish(Match m,String winner,String status){
  if(!status.equals("VOID")&&!status.equals("ABANDONED"))tx.executeWithoutResult(t->{save(m,m.a,winner);if(m.mode.equals("PVP"))save(m,m.b,winner);});
  m.winner=winner;m.status=status;active.remove(m.a);active.remove(m.b);
 }
 private void save(Match m,String user,String winner){
  boolean first=m.a.equals(user);String moves=String.join(",",m.rounds.stream().map(r->(String)r.get(first?"a":"b")).toList());
  db.update("INSERT INTO game_results(id,player_id,mode,outcome,wins,draws,rounds,moves) VALUES(?,?,?,?,?,?,?,?)",UUID.nameUUIDFromBytes((m.id+user).getBytes(java.nio.charset.StandardCharsets.UTF_8)),UUID.fromString(user),m.mode,winner.equals(user)?"WIN":"LOSS",first?m.wa:m.wb,m.draws,m.mode.equals("SURVIVAL")?m.wa+m.draws:m.rounds.size(),moves);
 }
 public List<Map<String,Object>> ranking(String mode){
  if(mode.equals("SURVIVAL"))return db.queryForList("SELECT nickname, rounds, wins, draws, wins * 2 + draws AS score FROM (SELECT DISTINCT ON(player_id) player_id,rounds,wins,draws,created_at FROM game_results WHERE mode='SURVIVAL' ORDER BY player_id,rounds DESC,(wins * 2 + draws) DESC,wins DESC,created_at) r JOIN players p ON p.id=r.player_id ORDER BY rounds DESC,(wins * 2 + draws) DESC,wins DESC,r.created_at,p.id LIMIT 30");
  return db.queryForList("SELECT nickname,COUNT(*) AS games,COUNT(*) FILTER(WHERE outcome='WIN') AS wins,ROUND(100.0*COUNT(*) FILTER(WHERE outcome='WIN')/COUNT(*),1) AS rate FROM game_results r JOIN players p ON p.id=r.player_id WHERE mode='PVP' GROUP BY p.id,nickname HAVING COUNT(*)>=10 ORDER BY rate DESC,wins DESC,p.id LIMIT 30");
 }
 public Map<String,Object> profile(String user){
  var rows=db.queryForList("SELECT mode,outcome,wins,draws,rounds,moves FROM game_results WHERE player_id=?",UUID.fromString(user));
  long wins=rows.stream().filter(r->r.get("mode").equals("PVP")&&r.get("outcome").equals("WIN")).count();long count=rows.stream().filter(r->r.get("mode").equals("PVP")).count();
  Map<String,Integer> distribution=new LinkedHashMap<>();for(var v:Rules.Move.values())distribution.put(v.name(),0);
  for(var r:rows)for(String s:r.get("moves").toString().split(","))if(distribution.containsKey(s))distribution.compute(s,(k,v)->v+1);
  int best=rows.stream().filter(r->r.get("mode").equals("SURVIVAL")).mapToInt(r->((Number)r.get("rounds")).intValue()).max().orElse(0);
  int bestScore=rows.stream().filter(r->r.get("mode").equals("SURVIVAL")).mapToInt(r->((Number)r.get("wins")).intValue()*2+((Number)r.get("draws")).intValue()).max().orElse(0);
  return Map.of("games",count,"wins",wins,"best",best,"bestScore",bestScore,"distribution",distribution);
 }
}
