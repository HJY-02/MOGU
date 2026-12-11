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
 /** A friend room waits this long for the guest. */
 static final Duration ROOM_LIFETIME=Duration.ofMinutes(10);
 /** Joining needs the host's app to have polled this recently; long enough to hop to a messenger and send the code. */
 static final Duration HOST_AWAY=Duration.ofSeconds(60);
 /** Limits guessing of 6-digit room codes. */
 static final int MAX_WRONG_CODES=10; static final Duration WRONG_CODE_WINDOW=Duration.ofMinutes(1);
 private final JdbcTemplate db; private final TransactionTemplate tx,readSnapshot; private final Clock clock; private final SecureRandom random=new SecureRandom();
 private final Map<String,Match> games=new HashMap<>(); private final Map<String,String> active=new HashMap<>();
 private final LinkedHashMap<String,Instant> queue=new LinkedHashMap<>(); // user -> last poll, in arrival order
 static final class Room {
  final String code,host; final Instant created; Instant hostSeen;
  Room(String code,String host,Instant now){this.code=code;this.host=host;this.created=now;this.hostSeen=now;}
 }
 private final Map<String,Room> rooms=new HashMap<>(); private final Map<String,String> hosting=new HashMap<>(); // code -> room, host -> code
 private final Map<String,Deque<Instant>> wrongCodes=new HashMap<>();
 /** Fixed reactions only, no free chat (docs/DECISIONS.md). The app maps each to its label. */
 public enum Emote { LOL, WOW, NICE, OOPS, GG }
 /** A player may send this many reactions per window; the match keeps only the latest few. */
 static final int EMOTE_BURST=3; static final Duration EMOTE_WINDOW=Duration.ofSeconds(10); static final int EMOTES_KEPT=10;
 private final Map<String,Deque<Instant>> emoteTimes=new HashMap<>();
 /** Player -> friend match their app has not opened by id yet. If the match ends before that (a lost reply, a friend who leaves at once), its result is still handed over. */
 private final Map<String,String> unseen=new HashMap<>();
 static final class Match {
  String id=UUID.randomUUID().toString(),mode,a,b,status="PLAYING",winner="",reason="";
  int wa,wb,draws,emoteSeq; Instant deadline,endedAt; final Deque<Map<String,Object>> emotes=new ArrayDeque<>();
  Map<String,Rules.Move> pending=new HashMap<>(); List<Map<String,Object>> rounds=new ArrayList<>();
  Match(String mode,String a,String b){this.mode=mode;this.a=a;this.b=b;}
  /** Two people play each other (random PVP or a friend room); survival plays the bot. */
  boolean versus(){return !mode.equals("SURVIVAL");}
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
  if(current!=null){var mode=games.get(current).mode;if(mode.equals("PVP"))return snapshot(games.get(current),user);throw bad(mode.equals("FRIEND")?"진행 중인 친구 대전을 먼저 마쳐주세요.":"진행 중인 서바이벌을 먼저 마쳐주세요.");}
  unseen.remove(user);closeRoom(user);queue.put(user,now());
  if(queue.size()>=2){var it=queue.keySet().iterator();String a=it.next(),b=it.next();queue.remove(a);queue.remove(b);create(new Match("PVP",a,b));}
  return state(user);
 }
 public synchronized void cancel(String user){queue.remove(user);}
 public synchronized Map<String,Object> survival(String user){
  sweep(); var current=active.get(user);
  if(current!=null){if(games.get(current).mode.equals("SURVIVAL"))return snapshot(games.get(current),user);throw bad("진행 중인 PVP 경기를 먼저 마쳐주세요.");}
  unseen.remove(user);queue.remove(user);closeRoom(user);create(new Match("SURVIVAL",user,"BOT"));return state(user);
 }
 /** Opens a friend room and returns its code; asking again returns the same room. */
 public synchronized Map<String,Object> createRoom(String user){
  sweep();if(active.containsKey(user))throw bad("진행 중인 게임을 먼저 마쳐주세요.");
  unseen.remove(user);queue.remove(user);
  if(!hosting.containsKey(user)){
   String code;do code=String.format("%06d",random.nextInt(1_000_000));while(rooms.containsKey(code));
   rooms.put(code,new Room(code,user,now()));hosting.put(user,code);
  }
  return state(user);
 }
 /** Joining a friend's room starts the match at once. Friend matches are never ranked. */
 public synchronized Map<String,Object> joinRoom(String user,String code){
  sweep();var current=active.get(user);
  if(current!=null){if(games.get(current).mode.equals("FRIEND"))return snapshot(games.get(current),user);throw bad("진행 중인 게임을 먼저 마쳐주세요.");}
  if(code==null||!code.matches("[0-9]{6}"))throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"방 코드는 숫자 6자리예요.");
  var wrong=wrongCodes.get(user);
  if(wrong!=null&&wrong.size()>=MAX_WRONG_CODES)throw new ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS,"코드를 여러 번 틀렸어요. 잠시 후 다시 시도해주세요.");
  var room=rooms.get(code);
  if(room==null){wrongCodes.computeIfAbsent(user,k->new ArrayDeque<>()).add(now());throw new ResponseStatusException(HttpStatus.NOT_FOUND,"그 코드의 방이 없어요. 코드를 다시 확인해주세요.");}
  if(room.host.equals(user))throw bad("내가 만든 방이에요. 친구에게 코드를 알려주세요.");
  if(room.hostSeen.plus(HOST_AWAY).isBefore(now()))throw bad("방장이 잠시 자리를 비웠어요. 친구에게 방 화면을 열어달라고 해주세요.");
  closeRoom(room.host);closeRoom(user);queue.remove(user);queue.remove(room.host);unseen.remove(user);
  var m=new Match("FRIEND",room.host,user);create(m);unseen.put(room.host,m.id);unseen.put(user,m.id);return state(user);
 }
 public synchronized void closeRoom(String user){var code=hosting.remove(user);if(code!=null)rooms.remove(code);}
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
  // My friend match ended before my app opened it. Kept until the app loads it by id, so a lost reply cannot hide it.
  var missed=unseen.get(user);if(missed!=null&&games.containsKey(missed))return snapshot(games.get(missed),user);
  var code=hosting.get(user);
  if(code!=null){var room=rooms.get(code);room.hostSeen=now();return Map.of("status","ROOM","code",code,"expiresInMillis",Math.max(0,Duration.between(now(),room.created.plus(ROOM_LIFETIME)).toMillis()));}
  if(queue.containsKey(user)){queue.put(user,now());return Map.of("status","QUEUED");}
  return Map.of("status","IDLE");
 }
 public synchronized Map<String,Object> get(String user,String id){sweep();var m=owned(user,id);unseen.remove(user,id);return snapshot(m,user);}
 public synchronized Map<String,Object> leave(String user,String id){
  // A round whose limit already passed is settled by the timeout rule first, so leaving cannot turn a void game into a forfeit.
  sweep();var m=owned(user,id);unseen.remove(user,id);if(m.status.equals("PLAYING"))finish(m,m.a.equals(user)?m.b:m.a,m.versus()?"FINISHED":"ABANDONED","LEFT");return snapshot(m,user);}
 /** Sends a reaction to the opponent of a running two-player match. */
 public synchronized Map<String,Object> emote(String user,String id,Emote emote){
  sweep();var m=owned(user,id);
  if(!m.versus())throw bad("리액션은 사람과 하는 대결에서만 보낼 수 있어요.");
  if(!m.status.equals("PLAYING"))throw bad("끝난 경기에는 리액션을 보낼 수 없어요.");
  var times=emoteTimes.computeIfAbsent(user,k->new ArrayDeque<>());
  if(times.size()>=EMOTE_BURST)throw new ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS,"리액션을 너무 빨리 보냈어요. 잠시 후 다시 보내주세요.");
  times.add(now());
  m.emotes.addLast(Map.of("seq",++m.emoteSeq,"from",user,"emote",emote.name()));
  while(m.emotes.size()>EMOTES_KEPT)m.emotes.pollFirst();
  return snapshot(m,user);
 }
 private Match owned(String user,String id){
  var m=games.get(id);
  if(m==null||(!m.a.equals(user)&&!m.b.equals(user)))throw new ResponseStatusException(HttpStatus.NOT_FOUND,"경기를 찾을 수 없어요. 서버가 다시 시작되었거나 오래전에 끝난 경기예요.");
  return m;
 }
 private Map<String,Object> snapshot(Match m,String user){
  boolean first=m.a.equals(user);List<Map<String,Object>> history=new ArrayList<>();
  for(var r:m.rounds)history.add(Map.of("number",r.get("number"),"mine",r.get(first?"a":"b"),"theirs",r.get(first?"b":"a"),"result",((int)r.get("result"))*(first?1:-1)));
  List<Map<String,Object>> emotes=new ArrayList<>(); // sender ids stay on the server
  for(var e:m.emotes)emotes.add(Map.of("seq",e.get("seq"),"mine",e.get("from").equals(user),"emote",e.get("emote")));
  long remaining=m.status.equals("PLAYING")?Math.max(0,Duration.between(now(),m.deadline).toMillis()):0;
  return Map.ofEntries(Map.entry("id",m.id),Map.entry("status",m.status),Map.entry("mode",m.mode),Map.entry("wins",first?m.wa:m.wb),Map.entry("losses",first?m.wb:m.wa),Map.entry("draws",m.draws),Map.entry("score",(first?m.wa:m.wb)*2+m.draws),Map.entry("round",m.rounds.size()+1),Map.entry("submitted",m.pending.containsKey(user)),Map.entry("history",history),Map.entry("won",m.winner.equals(user)),Map.entry("deadline",m.deadline.toString()),Map.entry("remainingMillis",remaining),Map.entry("endReason",m.reason),Map.entry("survivalRounds",m.wa+m.draws),Map.entry("emotes",emotes));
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
  unseen.values().removeIf(id->!games.containsKey(id));
  queue.values().removeIf(seen->seen.plus(QUEUE_STALE).isBefore(now));
  for(var room:new ArrayList<>(rooms.values()))if(room.created.plus(ROOM_LIFETIME).isBefore(now))closeRoom(room.host);
  for(var times:wrongCodes.values())while(!times.isEmpty()&&times.peekFirst().plus(WRONG_CODE_WINDOW).isBefore(now))times.pollFirst();
  wrongCodes.values().removeIf(Deque::isEmpty);
  for(var times:emoteTimes.values())while(!times.isEmpty()&&times.peekFirst().plus(EMOTE_WINDOW).isBefore(now))times.pollFirst();
  emoteTimes.values().removeIf(Deque::isEmpty);
 }
 private void finish(Match m,String winner,String status,String reason){
  if(!status.equals("VOID")&&!status.equals("ABANDONED"))tx.executeWithoutResult(t->{save(m,m.a,winner);if(m.versus())save(m,m.b,winner);});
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
