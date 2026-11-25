package com.mogu;

public final class Rules {
 public enum Move { SCISSORS, ROCK, PAPER }
 public static int outcome(Move a,Move b){
  if(a==b)return 0;
  return (a==Move.SCISSORS&&b==Move.PAPER)||(a==Move.ROCK&&b==Move.SCISSORS)||(a==Move.PAPER&&b==Move.ROCK)?1:-1;
 }
 public static boolean finished(int rounds,int a,int b){return a>=3||b>=3||(rounds>=5&&a!=b);}
 private Rules(){}
}
