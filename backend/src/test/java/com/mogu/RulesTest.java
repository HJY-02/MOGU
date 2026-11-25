package com.mogu;
import static org.junit.jupiter.api.Assertions.*;
import org.junit.jupiter.api.Test;
class RulesTest {
 @Test void allNineCombinations(){for(var a:Rules.Move.values())for(var b:Rules.Move.values()){
  assertEquals(-Rules.outcome(b,a),Rules.outcome(a,b));
  if(a==b)assertEquals(0,Rules.outcome(a,b));else assertNotEquals(0,Rules.outcome(a,b));
 }assertEquals(1,Rules.outcome(Rules.Move.SCISSORS,Rules.Move.PAPER));assertEquals(1,Rules.outcome(Rules.Move.ROCK,Rules.Move.SCISSORS));assertEquals(1,Rules.outcome(Rules.Move.PAPER,Rules.Move.ROCK));}
 @Test void suddenDeathDoesNotRequireThreeWins(){assertFalse(Rules.finished(5,1,1));assertFalse(Rules.finished(6,1,1));assertTrue(Rules.finished(7,2,1));}
 @Test void regulation(){assertTrue(Rules.finished(3,3,0));assertFalse(Rules.finished(4,2,1));assertTrue(Rules.finished(5,2,1));assertFalse(Rules.finished(5,2,2));assertFalse(Rules.finished(5,0,0));}
}
