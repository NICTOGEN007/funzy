# Funzy

Online multiplayer mini-games. The player who creates a room hosts it: their phone runs the authoritative game logic and everyone else connects to it.

```
packages/funzy_core    pure Dart: protocol, transports (loopback, LAN WebSocket), RoomHost/RoomClient, game contract
packages/funzy_games   pure Dart: per-game rules (GameLogic + GameDefinition)
app                    Flutter app: lobby UI, LAN discovery (mDNS), per-game views
```

## Add a game
1. `packages/funzy_games/lib/<id>/`: a `GameLogic` and a `GameDefinition`, export it from `funzy_games.dart`, add tests.
2. `app/lib/games/<id>/view.dart`: the Flutter view, which receives a `GameSession`.
3. One entry in `app/lib/games/registry.dart`: besides the definition and view it takes the lobby card's flat `cardColor`, a title `accent` colour that reads on it and a `buildArt` painter (`app/lib/games/<id>/card_art.dart`, driven by a 0..1 looping animation; see the existing ones). An optional `badge` puts a sticker like `NEW!` on the card.

Optional hooks on a `GameDefinition`: `acceptsPlayerCount` / `playerCountHint` (e.g. only 2 or 4 players), `pauseWhenDisconnected` (real-time games freeze while someone reconnects), and lobby options: the host sets values with `RoomClient.setOptions`, they reach `createLogic(players, seed, options)`, and a `GameModule.buildLobbyOptions` widget can show them in the lobby.

## Glow Hockey
Air hockey for 2 (1v1) or 4 (2v2) players. The host runs the physics in `packages/funzy_games/lib/hockey/` (120 Hz steps, snapshots at 30 Hz). Each player's snapshot is rotated so their own goal is at the bottom, and a player's own mallet is predicted on their screen with the same speed limit the host uses. In 2v2 the host assigns seats in the lobby (defender / attacker zones). Tuning knobs (puck speed, friction, mallet and goal sizes) are the constants at the top of `hockey/logic.dart`.

## Funzy Fighters
A 1v1 street-fighter style game (`packages/funzy_games/lib/fighter/`). The host simulates at 60 Hz and sends snapshots at 30 Hz. Players send what they are holding (`input`: l/r/d/b) and buttons they tap (`press`: punch/kick/jump/special); the host buffers presses for 0.18 s. Moves and their timing/damage live in `moves.dart` (a table, easy to tune); chains (P-P-P, P-K, K-K, K-P) only continue after a hit or block lands. Combo damage scales down to 50%, knockdown moves make the victim untouchable while down, and the meter (+8 on hit, +5 when hit) pays for the fireball. Best of 1/3/5 rounds, 60 s clock. Touch controls are in `app/lib/games/fighter/controls.dart`; on desktop use A/D move, W jump, S crouch, J punch, K kick, L block, U special (arrows, Space, Z, X, C, V also work). Fighters are drawn as posed stick figures in `painter.dart`. On a phone the fight turns the screen sideways (`landscape: true` on its `GameModule`, handled by `LandscapeLock`), with the d-pad left of the stage and the buttons right of it; it goes back to rotating freely when you return to the lobby.

## Snake Battle
Real-time snake for 2-6 players (`packages/funzy_games/lib/snakebattle/`). The host moves every snake one cell per step on a 20x28 grid (0.18 / 0.14 / 0.11 s a step for the Chill / Normal / Fast lobby setting) and sends snapshots at the default 20 Hz; players only send `{type: 'turn', dir: 'u'|'d'|'l'|'r'}`. The host keeps up to two queued turns per snake, so a quick double-turn works and a U-turn into your own neck is ignored. A snake that hits a wall or any body (its own too) is out; two heads in one cell, or heads swapping places, take both out; a tail that is stepping away is safe to follow unless that snake just ate. Apples add two cells. Last snake alive wins the round, or the longest when the 90 s clock runs out (equal lengths, or everyone crashing together, is a draw round); first to 1/2/3 rounds wins the match. Each snapshot carries how far through the current step it is plus the direction each head will take next, so the screen slides heads and tails between cells (`app/lib/games/snakebattle/view.dart`). Steer by swiping anywhere below the scoreboard, or with arrow keys / WASD. Starting spots are in `_spawns` at the top of `logic.dart`; the other knobs (round length, growth per apple, arena size) are the constants next to it and in `SnakeArena`.

## Connect 4, Dots & Boxes, Memory Match, Ludo
Four easy-to-learn games, each in `packages/funzy_games/lib/<id>/` with views under `app/lib/games/<id>/`. Shared bits (the name chips and the "rebuild on every host state" helper) are in `app/lib/games/shared/`.
- **Connect 4** (2 players, turn-based). Action `{col: 0..6}`; the host drops the disc and reports the winning four. Touch a column to see a ghost disc above it, lift to drop.
- **Dots & Boxes** (2-4 players, turn-based). 5x5 boxes, so two players can never tie. Action `{line: 0..59}` (numbering in `DotsBoard`); closing a box scores and keeps your turn. Tap near a line to draw it.
- **Memory Match** (2-6 players). 24 cards, 12 pairs. Action `{card: 0..23}`; the host never sends a card's face until it is flipped. A wrong pair stays up for 1.3 s and then the host's clock turns it back and passes the turn, which is why this one is `SyncMode.realtime` at 10 Hz even though it plays like a turn game.
- **Ludo** (2-4 players, turn-based). Actions `{type: 'roll'}` then `{type: 'move', token: 0..3}`; a lone legal move is played for you and no legal move passes the turn. A 6 leaves the yard, 6s / captures / reaching home roll again, three 6s in a row forfeit, and home needs the exact number. Board geometry (52-cell ring, home columns, yards, safe squares) is in `ludo/board.dart` and is shared by the rules and the painter; two players sit in opposite corners. Dice are `Random.secure()`, so clients can't predict them from the room seed.

## Checkers, Chess, Battleship, Tug of War
- **Checkers** (2 players, turn-based, `checkers/`). American rules on 8x8: jumping is compulsory, a jump must be continued with the same piece (each hop is its own `{from, to}` action), a man that reaches the far row becomes a king and stops, and 80 quiet plies is a draw. The host sends the list of legal `moves`, so the view only has to show them. Each player sees their own pieces at the bottom.
- **Chess** (2 players, turn-based, `chess/`). Every rule: check, checkmate, stalemate, castling, en passant, promotion (the view asks which piece), plus draws by insufficient material, the fifty-move rule and threefold repetition. The engine (`chess/rules.dart`) is checked against the standard perft node counts for four well-known test positions. Actions are `{from, to, promo?}` and `{type: 'resign'}`. Pieces are drawn with paths (`app/lib/games/chess/pieces.dart`) so no font or image is needed.
- **Battleship** (2 players, turn-based, `battleship/`). 10x10, fleet 5-4-3-3-2. Both players place a fleet in secret (tap to place, "Across/Down" to turn, Random, Ready!); the host keeps both fleets to itself and only reveals a ship once it is sunk (or everything when the game ends). Pick a target, then press FIRE!. Every shot passes the turn.
- **Tug of War** (2-8 players, `tugofwar/`, real-time at 20 Hz). Players are split into two teams (alternating through a shuffled order, so at most one apart). Everyone taps (`{type: 'tap'}`); a tap moves the rope `pull / team size`, so a team of one pulls as hard overall as a team of four. The host caps each player at 9 taps a second and ignores taps outside the "go" phase. Best of 3 rounds, 30 s each; at the buzzer the rope's side wins. Your team is always drawn on the left. The rope's constants are in `TugOfWar` at the top of `tugofwar/logic.dart`.

## Look and feel
Everything is rounded: cards, chips, buttons (fully round) and dialogs share the radii in `app/lib/ui/theme.dart`. Titles, buttons and banners use Lilita One (`assets/fonts/`, SIL Open Font License, copy in `OFL-LilitaOne.txt`), exposed as `funzyDisplay(...)`; it has a single weight, so don't ask for bold. Anything tappable can be wrapped in `Bounce` (`app/lib/ui/bounce.dart`): it squishes while pressed, springs back with an overshoot and plays a sound on a real tap (not when a drag turns into a scroll); `FunzyCard` with an `onTap`, the game cards, the app bar buttons and the lobby chips already are. The lobby's game picker is a two-column grid of `GameTile`s (`app/lib/lobby/game_tile.dart`) that pop in one after another and whose art loops gently; with the system's reduced-motion setting on they hold a still frame instead.

## Sound effects
WAVs in `app/assets/sfx/` are synthesised by `python3 tools/gen_sfx.py` (edit the script to tweak a sound, then rerun it; add new sounds at the end of its list so the existing files come out unchanged). Played through `flutter_soloud`; the game screen has a mute button. If the audio engine can't start, the game just stays silent. Besides the in-game sounds there are UI ones: `tap` (any press), `select` (picking a game or option), `back`, `ready`, `join` (someone entered the room) and `start` (a game or rematch begins; `RoomController` plays the last two).

## Test
```
(cd packages/funzy_core && dart test)
(cd packages/funzy_games && dart test)
(cd app && flutter test)
```

## Scope
Version 1 is **LAN only**: players on the same Wi-Fi find rooms by mDNS or join with a room code. Accounts, friends and internet play (Supabase + WebRTC) are deferred until after v1.

## Status
Games: Tic-Tac-Toe (2 players), Snakes & Ladders (2-8 players), Glow Hockey (2 or 4 players), Funzy Fighters (2 players), Snake Battle (2-6 players), Connect 4 (2), Dots & Boxes (2-4), Memory Match (2-6), Ludo (2-4), Checkers (2), Chess (2), Battleship (2), Tug of War (2-8).
Done: LAN play, host rematch, running win tally per room, themed UI, reconnects (a dropped guest keeps their seat for 20s and rejoins with a private token; the host and guests see a banner meanwhile).
v1 still to do: feel-testing Glow Hockey and Snake Battle on real phones (puck speed, friction, lag; snake speed and swipe feel), testing on real devices.
