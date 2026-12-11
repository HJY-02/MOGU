package com.mogu;
import java.util.*;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.*;
@RestController @RequestMapping("/api")
public class GameController {
 private final GameService games; private final EventSocket events;
 GameController(GameService games,EventSocket events){this.games=games;this.events=events;}
 record Submission(@Min(1) int round,@NotNull Rules.Move move){}
 @PostMapping("/queue") Object join(@AuthenticationPrincipal Jwt jwt){var state=games.join(jwt.getSubject());events.changed();return state;}
 @DeleteMapping("/queue") void cancel(@AuthenticationPrincipal Jwt jwt){games.cancel(jwt.getSubject());}
 record RoomCode(String code){}
 @PostMapping("/rooms") Object createRoom(@AuthenticationPrincipal Jwt jwt){return games.createRoom(jwt.getSubject());}
 @PostMapping("/rooms/join") Object joinRoom(@AuthenticationPrincipal Jwt jwt,@RequestBody RoomCode body){var state=games.joinRoom(jwt.getSubject(),body.code());events.changed();return state;}
 @DeleteMapping("/rooms") void closeRoom(@AuthenticationPrincipal Jwt jwt){games.closeRoom(jwt.getSubject());}
 @GetMapping("/games/current") Object current(@AuthenticationPrincipal Jwt jwt){return games.state(jwt.getSubject());}
 @PostMapping("/survival") Object survival(@AuthenticationPrincipal Jwt jwt){return games.survival(jwt.getSubject());}
 @GetMapping("/games/{id}") Object get(@AuthenticationPrincipal Jwt jwt,@PathVariable String id){return games.get(jwt.getSubject(),id);}
 @PostMapping("/games/{id}/moves") Object move(@AuthenticationPrincipal Jwt jwt,@PathVariable String id,@Valid @RequestBody Submission s){var state=games.move(jwt.getSubject(),id,s.round(),s.move());events.changed();return state;}
 record EmoteBody(GameService.Emote emote){}
 @PostMapping("/games/{id}/emotes") Object emote(@AuthenticationPrincipal Jwt jwt,@PathVariable String id,@RequestBody EmoteBody body){
  if(body.emote()==null)throw new org.springframework.web.server.ResponseStatusException(org.springframework.http.HttpStatus.BAD_REQUEST,"보낼 수 없는 리액션이에요.");
  var state=games.emote(jwt.getSubject(),id,body.emote());events.changed();return state;}
 @PostMapping("/games/{id}/leave") Object leave(@AuthenticationPrincipal Jwt jwt,@PathVariable String id){var state=games.leave(jwt.getSubject(),id);events.changed();return state;}
 @GetMapping("/rankings") Object ranking(@AuthenticationPrincipal Jwt jwt,@RequestParam(defaultValue="PVP") String mode){return games.ranking(mode,jwt.getSubject());}
 @GetMapping("/me") Object me(@AuthenticationPrincipal Jwt jwt){return games.profile(jwt.getSubject());}
}
