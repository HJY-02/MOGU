package com.mogu;

import java.util.concurrent.ConcurrentHashMap;
import java.util.Map;
import org.springframework.context.annotation.Configuration;
import org.springframework.scheduling.annotation.EnableScheduling;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.web.socket.*;
import org.springframework.web.socket.handler.TextWebSocketHandler;
import org.springframework.web.socket.config.annotation.*;

@Configuration @EnableWebSocket @EnableScheduling
public class EventSocket extends TextWebSocketHandler implements WebSocketConfigurer {
 private final JwtDecoder decoder; private final Map<WebSocketSession,java.time.Instant> sessions=new ConcurrentHashMap<>();
 EventSocket(JwtDecoder decoder){this.decoder=decoder;}
 @Override public void registerWebSocketHandlers(WebSocketHandlerRegistry registry){registry.addHandler(this,"/events");}
 @Override protected void handleTextMessage(WebSocketSession session,TextMessage message)throws Exception{
  try{var jwt=decoder.decode(message.getPayload());sessions.put(session,jwt.getExpiresAt());session.sendMessage(new TextMessage("{\"type\":\"ready\"}"));}
  catch(Exception e){session.close(CloseStatus.POLICY_VIOLATION);}
 }
 @Override public void afterConnectionClosed(WebSocketSession session,CloseStatus status){sessions.remove(session);}
 public void changed(){tick();}
 @Scheduled(fixedDelay=1000) synchronized void tick(){
  for(var entry:sessions.entrySet())try{
   if(entry.getValue().isBefore(java.time.Instant.now())){entry.getKey().close(CloseStatus.POLICY_VIOLATION);sessions.remove(entry.getKey());continue;}
   synchronized(entry.getKey()){entry.getKey().sendMessage(new TextMessage("{\"type\":\"sync\"}"));}
  }catch(Exception e){sessions.remove(entry.getKey());}
 }
}
