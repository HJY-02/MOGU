package com.mogu;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;

import com.jayway.jsonpath.JsonPath;
import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Primary;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

/** Two real accounts play through the HTTP API against PostgreSQL; time is controlled by a test clock. */
@SpringBootTest
@AutoConfigureMockMvc
class PvpFlowTest {
 @TestConfiguration static class Clocks {
  @Bean @Primary MutableClock testClock(){return new MutableClock();}
 }
 static final class MutableClock extends Clock {
  private volatile Instant now=Instant.parse("2026-01-01T00:00:00Z");
  void advance(Duration d){now=now.plus(d);}
  @Override public Instant instant(){return now;}
  @Override public ZoneId getZone(){return ZoneOffset.UTC;}
  @Override public Clock withZone(ZoneId zone){return this;}
 }
 record Player(String token,String id){}

 @Autowired MockMvc mvc; @Autowired JdbcTemplate db; @Autowired MutableClock clock;
 static final Duration PAST_LIMIT=GameService.ROUND_LIMIT.plusSeconds(1);

 @Test void matchingPairsTwoAccountsIntoTheSameGame()throws Exception{
  var a=register();var b=register();
  assertThat((String)read(call(a,post("/api/queue")),"$.status")).isEqualTo("QUEUED");
  String started=call(b,post("/api/queue"));
  assertThat((String)read(started,"$.status")).isEqualTo("PLAYING");
  String current=call(a,get("/api/games/current"));
  assertThat((String)read(current,"$.id")).isEqualTo(read(started,"$.id"));
  assertThat((String)read(current,"$.status")).isEqualTo("PLAYING");
  assertThat((Integer)read(current,"$.round")).isEqualTo(1);
  leaveAndForget(a,read(started,"$.id"));
 }

 @Test void movesStayHiddenUntilBothSubmitAndCannotBeChanged()throws Exception{
  var a=register();var b=register();String id=match(a,b);
  String mine=move(a,id,1,"ROCK");
  assertThat((Boolean)read(mine,"$.submitted")).isTrue();
  assertThat((List<?>)read(mine,"$.history")).isEmpty();
  String theirs=call(b,get("/api/games/"+id));
  assertThat((Boolean)read(theirs,"$.submitted")).isFalse();
  assertThat(theirs).doesNotContain("ROCK");
  move(a,id,1,"PAPER"); // resubmission is ignored
  String afterB=move(b,id,1,"SCISSORS");
  assertThat((String)read(afterB,"$.history[0].mine")).isEqualTo("SCISSORS");
  assertThat((String)read(afterB,"$.history[0].theirs")).isEqualTo("ROCK");
  assertThat((Integer)read(afterB,"$.history[0].result")).isEqualTo(-1);
  String viewA=call(a,get("/api/games/"+id));
  assertThat((String)read(viewA,"$.history[0].mine")).isEqualTo("ROCK");
  assertThat((Integer)read(viewA,"$.history[0].result")).isEqualTo(1);
  leaveAndForget(a,id);
 }

 @Test void threeWinsEndEarlyAndBothRecordsAreSaved()throws Exception{
  var a=register();var b=register();String id=match(a,b);
  for(int r=1;r<=3;r++){move(a,id,r,"ROCK");move(b,id,r,"SCISSORS");}
  String viewA=call(a,get("/api/games/"+id)),viewB=call(b,get("/api/games/"+id));
  assertThat((String)read(viewA,"$.status")).isEqualTo("FINISHED");
  assertThat((Boolean)read(viewA,"$.won")).isTrue();
  assertThat((Boolean)read(viewB,"$.won")).isFalse();
  assertThat((Integer)read(viewA,"$.score")).isEqualTo(6);
  assertThat((Integer)read(viewB,"$.score")).isZero();
  assertThat((Integer)read(viewB,"$.losses")).isEqualTo(3);
  assertThat((String)read(viewB,"$.endReason")).isEqualTo("COMPLETED");
  assertThat(result(a)).containsEntry("outcome","WIN").containsEntry("wins",3).containsEntry("rounds",3).containsEntry("moves","ROCK,ROCK,ROCK");
  assertThat(result(b)).containsEntry("outcome","LOSS").containsEntry("wins",0).containsEntry("rounds",3).containsEntry("moves","SCISSORS,SCISSORS,SCISSORS");
  assertThat((Integer)read(call(a,get("/api/me")),"$.wins")).isEqualTo(1);
  assertThat((Integer)read(call(b,get("/api/me")),"$.losses")).isEqualTo(1);
  assertThat((Integer)read(call(b,get("/api/me")),"$.games")).isEqualTo(1);
  assertThat((String)read(call(a,get("/api/games/current")),"$.status")).isEqualTo("IDLE");
 }

 @Test void fiveRoundsWithAWinGapFinishWithoutThreeWins()throws Exception{
  var a=register();var b=register();String id=match(a,b);
  play(a,b,id,1,new String[][]{{"ROCK","SCISSORS"},{"SCISSORS","ROCK"},{"PAPER","ROCK"},{"ROCK","ROCK"},{"PAPER","PAPER"}});
  String view=call(a,get("/api/games/"+id));
  assertThat((String)read(view,"$.status")).isEqualTo("FINISHED");
  assertThat((Boolean)read(view,"$.won")).isTrue();
  assertThat(result(a)).containsEntry("wins",2).containsEntry("draws",2).containsEntry("rounds",5);
 }

 @Test void regulationTieContinuesIntoSuddenDeathUntilFirstDecisiveRound()throws Exception{
  var a=register();var b=register();String id=match(a,b);
  play(a,b,id,1,new String[][]{{"ROCK","SCISSORS"},{"SCISSORS","ROCK"},{"ROCK","ROCK"},{"ROCK","ROCK"},{"ROCK","ROCK"}});
  assertThat((String)read(call(a,get("/api/games/"+id)),"$.status")).isEqualTo("PLAYING");
  play(a,b,id,6,new String[][]{{"PAPER","PAPER"}});
  assertThat((String)read(call(a,get("/api/games/"+id)),"$.status")).isEqualTo("PLAYING");
  play(a,b,id,7,new String[][]{{"SCISSORS","ROCK"}});
  String viewB=call(b,get("/api/games/"+id));
  assertThat((String)read(viewB,"$.status")).isEqualTo("FINISHED");
  assertThat((Boolean)read(viewB,"$.won")).isTrue();
  assertThat(result(b)).containsEntry("outcome","WIN").containsEntry("wins",2).containsEntry("rounds",7);
  assertThat(result(a)).containsEntry("outcome","LOSS").containsEntry("draws",4);
 }

 @Test void eachRoundGetsAFreshThirtySecondLimit()throws Exception{
  var a=register();var b=register();String id=match(a,b);
  clock.advance(Duration.ofSeconds(20));
  move(a,id,1,"ROCK");move(b,id,1,"ROCK");
  clock.advance(Duration.ofSeconds(20));
  assertThat((String)read(call(a,get("/api/games/"+id)),"$.status")).isEqualTo("PLAYING");
  leaveAndForget(a,id);
 }

 @Test void timeoutForfeitsOnlyThePlayerWhoDidNotSubmit()throws Exception{
  var a=register();var b=register();String id=match(a,b);
  move(a,id,1,"PAPER");
  clock.advance(PAST_LIMIT);
  String viewB=call(b,get("/api/games/"+id));
  assertThat((String)read(viewB,"$.status")).isEqualTo("FINISHED");
  assertThat((Boolean)read(viewB,"$.won")).isFalse();
  assertThat((String)read(viewB,"$.endReason")).isEqualTo("TIMEOUT");
  assertThat(result(a)).containsEntry("outcome","WIN");
  assertThat(result(b)).containsEntry("outcome","LOSS");
 }

 @Test void timeoutWithoutAnySubmissionVoidsTheGameWithoutRecords()throws Exception{
  var a=register();var b=register();String id=match(a,b);
  clock.advance(PAST_LIMIT);
  assertThat((String)read(call(a,get("/api/games/"+id)),"$.status")).isEqualTo("VOID");
  assertThat(results(a)).isEmpty();assertThat(results(b)).isEmpty();
 }

 @Test void leavingAfterTheLimitStillVoidsInsteadOfForfeiting()throws Exception{
  var a=register();var b=register();String id=match(a,b);
  clock.advance(PAST_LIMIT);
  String left=call(a,post("/api/games/"+id+"/leave"));
  assertThat((String)read(left,"$.status")).isEqualTo("VOID");
  assertThat(results(a)).isEmpty();assertThat(results(b)).isEmpty();
 }

 @Test void leavingDuringPlayGivesTheOpponentTheWin()throws Exception{
  var a=register();var b=register();String id=match(a,b);
  move(a,id,1,"ROCK");move(b,id,1,"SCISSORS");
  call(a,post("/api/games/"+id+"/leave"));
  String viewB=call(b,get("/api/games/"+id));
  assertThat((String)read(viewB,"$.status")).isEqualTo("FINISHED");
  assertThat((Boolean)read(viewB,"$.won")).isTrue();
  assertThat((String)read(viewB,"$.endReason")).isEqualTo("LEFT");
  assertThat(result(a)).containsEntry("outcome","LOSS").containsEntry("wins",1);
  assertThat(result(b)).containsEntry("outcome","WIN");
 }

 @Test void cancellingTheQueueKeepsAPlayerOutOfTheNextMatch()throws Exception{
  var a=register();var b=register();
  call(a,post("/api/queue"));
  call(a,delete("/api/queue"));
  assertThat((String)read(call(a,get("/api/games/current")),"$.status")).isEqualTo("IDLE");
  assertThat((String)read(call(b,post("/api/queue")),"$.status")).isEqualTo("QUEUED");
  call(b,delete("/api/queue"));
 }

 @Test void staleRoundsAndForeignGamesAreRejected()throws Exception{
  var a=register();var b=register();var outsider=register();String id=match(a,b);
  assertThat(mvc.perform(auth(a,post("/api/games/"+id+"/moves")).contentType(MediaType.APPLICATION_JSON).content("{\"round\":2,\"move\":\"ROCK\"}")).andReturn().getResponse().getStatus()).isEqualTo(409);
  assertThat(mvc.perform(auth(outsider,get("/api/games/"+id))).andReturn().getResponse().getStatus()).isEqualTo(404);
  assertThat(mvc.perform(get("/api/games/current")).andReturn().getResponse().getStatus()).isEqualTo(401);
  leaveAndForget(a,id);
 }

 @Test void survivalRecordsRoundsBeforeTheLosingRound()throws Exception{
  var p=register();
  String state=call(p,post("/api/survival"));String id=read(state,"$.id");
  for(int r=1;r<=500&&read(state,"$.status").equals("PLAYING");r++)state=move(p,id,r,"ROCK");
  assertThat((String)read(state,"$.status")).isEqualTo("FINISHED");
  List<Integer> outcomes=read(state,"$.history[*].result");
  assertThat(outcomes.getLast()).isEqualTo(-1);
  assertThat(outcomes.subList(0,outcomes.size()-1)).doesNotContain(-1);
  int survived=outcomes.size()-1;
  assertThat((Integer)read(state,"$.survivalRounds")).isEqualTo(survived);
  assertThat(result(p)).containsEntry("mode","SURVIVAL").containsEntry("outcome","LOSS").containsEntry("rounds",survived);
 }

 // --- stage 2: disconnects and recovery ---
 @Test void serverReportsRemainingTimeSoDeviceClocksDoNotMatter()throws Exception{
  var a=register();var b=register();String id=match(a,b);
  assertThat(((Number)read(call(a,get("/api/games/"+id)),"$.remainingMillis")).longValue()).isEqualTo(30_000);
  clock.advance(Duration.ofSeconds(12));
  assertThat(((Number)read(call(b,get("/api/games/"+id)),"$.remainingMillis")).longValue()).isEqualTo(18_000);
  leaveAndForget(a,id);
 }

 @Test void timeoutsAreRecordedEvenWhenNoAppIsPolling()throws Exception{
  var a=register();var b=register();String id=match(a,b);
  move(a,id,1,"ROCK");
  clock.advance(PAST_LIMIT);
  for(int i=0;i<40&&results(a).isEmpty();i++)Thread.sleep(100); // the scheduled sweep runs every second
  assertThat(result(a)).containsEntry("outcome","WIN");
  assertThat(result(b)).containsEntry("outcome","LOSS");
 }

 @Test void reopeningTheAppResumesTheActiveGameInEachMode()throws Exception{
  var a=register();var b=register();String id=match(a,b);
  assertThat((String)read(call(a,post("/api/queue")),"$.id")).isEqualTo(id);
  assertThat(mvc.perform(auth(a,post("/api/survival"))).andReturn().getResponse().getStatus()).isEqualTo(409);
  leaveAndForget(a,id);
  var p=register();
  String survival=read(call(p,post("/api/survival")),"$.id");
  assertThat((String)read(call(p,post("/api/survival")),"$.id")).isEqualTo(survival);
  var res=mvc.perform(auth(p,post("/api/queue"))).andReturn();
  assertThat(res.getResponse().getStatus()).isEqualTo(409);
  assertThat(body(res)).contains("서바이벌");
  leaveAndForget(p,survival);
 }

 @Test void aQueuedPlayerWhoStopsPollingIsNotMatched()throws Exception{
  var ghost=register();var b=register();
  call(ghost,post("/api/queue"));
  clock.advance(GameService.QUEUE_STALE.plusSeconds(1));
  assertThat((String)read(call(b,post("/api/queue")),"$.status")).isEqualTo("QUEUED");
  assertThat((String)read(call(ghost,get("/api/games/current")),"$.status")).isEqualTo("IDLE");
  call(b,delete("/api/queue"));
 }

 @Test void aQueuedPlayerWhoKeepsPollingStaysInTheQueue()throws Exception{
  var a=register();var b=register();
  call(a,post("/api/queue"));
  for(int i=0;i<3;i++){clock.advance(Duration.ofSeconds(10));assertThat((String)read(call(a,get("/api/games/current")),"$.status")).isEqualTo("QUEUED");}
  assertThat((String)read(call(b,post("/api/queue")),"$.status")).isEqualTo("PLAYING");
  leaveAndForget(a,read(call(a,get("/api/games/current")),"$.id"));
 }

 @Test void finishedGamesStayReadableBrieflyThenReturnAClearNotFound()throws Exception{
  var a=register();var b=register();String id=match(a,b);
  leaveAndForget(a,id);
  assertThat((String)read(call(b,get("/api/games/"+id)),"$.status")).isEqualTo("FINISHED");
  clock.advance(GameService.FINISHED_RETENTION.plusSeconds(1));
  var res=mvc.perform(auth(b,get("/api/games/"+id))).andReturn();
  assertThat(res.getResponse().getStatus()).isEqualTo(404);
  assertThat(body(res)).contains("경기를 찾을 수 없어요");
 }

 @Test void repeatedRequestsAreHarmless()throws Exception{
  var a=register();var b=register();
  call(a,post("/api/queue"));call(a,post("/api/queue"));
  String id=read(call(b,post("/api/queue")),"$.id");
  move(a,id,1,"ROCK");move(a,id,1,"ROCK");move(b,id,1,"PAPER");
  assertThat((List<?>)read(call(a,get("/api/games/"+id)),"$.history")).hasSize(1);
  call(a,post("/api/games/"+id+"/leave"));call(a,post("/api/games/"+id+"/leave"));
  assertThat(result(a)).containsEntry("outcome","LOSS");assertThat(result(b)).containsEntry("outcome","WIN");
 }

 @Test void survivalTimeoutEndsTheRunAndKeepsTheRoundsSurvived()throws Exception{
  var p=register();String state=null;
  for(int attempt=0;attempt<50;attempt++){ // the bot is random: retry until the first round is not a loss
   state=call(p,post("/api/survival"));state=move(p,read(state,"$.id"),1,"ROCK");
   if(read(state,"$.status").equals("PLAYING"))break;
  }
  assertThat((String)read(state,"$.status")).isEqualTo("PLAYING");
  int survived=read(state,"$.survivalRounds");
  clock.advance(PAST_LIMIT);
  String ended=call(p,get("/api/games/"+read(state,"$.id")));
  assertThat((String)read(ended,"$.status")).isEqualTo("FINISHED");
  assertThat((String)read(ended,"$.endReason")).isEqualTo("TIMEOUT");
  var rows=results(p);
  assertThat(rows.getLast()).containsEntry("outcome","LOSS").containsEntry("rounds",survived);
 }

 @Test void leavingSurvivalIsNotRecorded()throws Exception{
  var p=register();String id=read(call(p,post("/api/survival")),"$.id");
  String left=call(p,post("/api/games/"+id+"/leave"));
  assertThat((String)read(left,"$.status")).isEqualTo("ABANDONED");
  assertThat(results(p)).isEmpty();
 }

 // --- stage 3: records and rankings ---
 @Test void bestSurvivalShowsRoundsAndScoreFromOneRealGame()throws Exception{
  var p=register();
  insertResult(p,"SURVIVAL","LOSS",1,8,9); // 9 rounds, 10 points
  insertResult(p,"SURVIVAL","LOSS",8,0,8); // 8 rounds, 16 points: higher score but fewer rounds
  String me=call(p,get("/api/me"));
  assertThat((Integer)read(me,"$.bestSurvival.rounds")).isEqualTo(9);
  assertThat((Integer)read(me,"$.bestSurvival.score")).isEqualTo(10); // not 16 from the other game
 }

 @Test void bestSurvivalBreaksRoundTiesByWins()throws Exception{
  var p=register();
  insertResult(p,"SURVIVAL","LOSS",2,4,6);
  insertResult(p,"SURVIVAL","LOSS",5,1,6);
  assertThat((Integer)read(call(p,get("/api/me")),"$.bestSurvival.wins")).isEqualTo(5);
 }

 @Test void profileWithoutSurvivalHasNoBestRecord()throws Exception{
  var p=register();
  String me=call(p,get("/api/me"));
  assertThat((Object)read(me,"$.bestSurvival")).isNull();
  assertThat((Integer)read(me,"$.games")).isZero();
 }

 @Test void pvpRankingShowsMyStandingOnlyAfterTheMinimumGames()throws Exception{
  var p=register();
  for(int i=0;i<9;i++)insertResult(p,"PVP",i<6?"WIN":"LOSS",3,0,3);
  String before=call(p,get("/api/rankings?mode=PVP"));
  assertThat((Object)read(before,"$.me")).isNull();
  assertThat((Integer)read(before,"$.myGames")).isEqualTo(9);
  assertThat((Integer)read(before,"$.minGames")).isEqualTo(10);
  insertResult(p,"PVP","WIN",3,0,3);
  String after=call(p,get("/api/rankings?mode=PVP"));
  assertThat((Boolean)read(after,"$.me.mine")).isTrue();
  assertThat((Integer)read(after,"$.me.games")).isEqualTo(10);
  assertThat((Integer)read(after,"$.me.wins")).isEqualTo(7);
  assertRankConsistent(after);
 }

 @Test void survivalRankingIncludesMyBestRunAndHidesPlayerIds()throws Exception{
  var p=register();
  insertResult(p,"SURVIVAL","LOSS",3,1,4);
  String body=call(p,get("/api/rankings?mode=SURVIVAL"));
  assertThat((Integer)read(body,"$.me.rounds")).isEqualTo(4);
  assertThat((Integer)read(body,"$.me.score")).isEqualTo(7);
  assertThat(body).doesNotContain(p.id());
  assertThat((List<?>)read(body,"$.entries[?(@.id)]")).isEmpty();
  assertRankConsistent(body);
 }

 void assertRankConsistent(String body){
  int rank=((Number)read(body,"$.me.rank")).intValue();
  List<Map<String,Object>> entries=read(body,"$.entries");
  assertThat(entries.size()).isLessThanOrEqualTo(50);
  for(int i=0;i<entries.size();i++)assertThat(((Number)entries.get(i).get("rank")).intValue()).isEqualTo(i+1);
  if(rank<=entries.size())assertThat(entries.get(rank-1)).containsEntry("mine",true);
 }

 // --- demo login lifetime ---
 @Test void loginTokensLastSevenDaysForTheDemo()throws Exception{
  String email="t-"+UUID.randomUUID()+"@test.mogu";
  var res=mvc.perform(post("/api/auth/register").contentType(MediaType.APPLICATION_JSON).content("{\"email\":\""+email+"\",\"password\":\"password1\",\"nickname\":\"tester\"}")).andReturn();
  assertThat(((Number)read(body(res),"$.expiresIn")).longValue()).isEqualTo(Duration.ofDays(7).toSeconds());
 }

 // --- helpers ---
 Player register()throws Exception{
  String email="t-"+UUID.randomUUID()+"@test.mogu";
  var res=mvc.perform(post("/api/auth/register").contentType(MediaType.APPLICATION_JSON).content("{\"email\":\""+email+"\",\"password\":\"password1\",\"nickname\":\"tester\"}")).andReturn();
  assertThat(res.getResponse().getStatus()).isEqualTo(200);
  String body=body(res);return new Player(read(body,"$.accessToken"),read(body,"$.userId"));
 }
 String match(Player a,Player b)throws Exception{call(a,post("/api/queue"));String s=call(b,post("/api/queue"));assertThat((String)read(s,"$.status")).isEqualTo("PLAYING");return read(s,"$.id");}
 String move(Player p,String id,int round,String move)throws Exception{
  return call(p,post("/api/games/"+id+"/moves").contentType(MediaType.APPLICATION_JSON).content("{\"round\":"+round+",\"move\":\""+move+"\"}"));
 }
 void play(Player a,Player b,String id,int first,String[][] rounds)throws Exception{for(int i=0;i<rounds.length;i++){move(a,id,first+i,rounds[i][0]);move(b,id,first+i,rounds[i][1]);}}
 void leaveAndForget(Player p,String id)throws Exception{call(p,post("/api/games/"+id+"/leave"));}
 MockHttpServletRequestBuilder auth(Player p,MockHttpServletRequestBuilder r){return r.header("Authorization","Bearer "+p.token());}
 String call(Player p,MockHttpServletRequestBuilder r)throws Exception{
  var res=mvc.perform(auth(p,r)).andReturn();
  assertThat(res.getResponse().getStatus()).as(body(res)).isEqualTo(200);
  return body(res);
 }
 static String body(MvcResult r)throws Exception{return r.getResponse().getContentAsString(StandardCharsets.UTF_8);}
 static <T> T read(String json,String path){return JsonPath.read(json,path);}
 void insertResult(Player p,String mode,String outcome,int wins,int draws,int rounds){
  db.update("INSERT INTO game_results(id,player_id,mode,outcome,wins,draws,rounds,moves) VALUES(?,?,?,?,?,?,?,?)",UUID.randomUUID(),UUID.fromString(p.id()),mode,outcome,wins,draws,rounds,"ROCK");
 }
 List<Map<String,Object>> results(Player p){return db.queryForList("SELECT mode,outcome,wins,draws,rounds,moves FROM game_results WHERE player_id=? ORDER BY created_at",UUID.fromString(p.id()));}
 Map<String,Object> result(Player p){var rows=results(p);assertThat(rows).hasSize(1);return rows.getFirst();}
}
