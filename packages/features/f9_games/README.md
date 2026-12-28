# Games (`f9_games`)

Short dichoptic mini-games that reuse the engine, with a performance-aware difficulty policy, offered alongside video for children of seven and up.

Status: Dart logic built, tested and integrated with the Core kernel (see `docs/gates/F9.md`). The Flame scenes that draw the games, the touch input, and the efficacy study every game needs before it counts as proven therapy are open.

| Field | Value |
|---|---|
| Extension points | uiFlow, uiSlotSessionEnd, eventSubscribe, stageHandle |
| Publishes | none (dose is the Core's, ledgered exactly as for video) |
| Subscribes | SessionStarted (the session's fellow contrast), SessionEnded (close any game) |
| Stages | vignette (narrowed during a round) |
| Provides | none |
| Requires | none |
| Network | False |
| Camera | False |
| Stores personal data | True (game levels and per-session results) |
| Child facing | True |
| Storage schema | 1: key-value `level.<gameId>`, `history` |

## Modules

| File | What it does |
|---|---|
| `lib/f9_games.dart` | Entry point: manifest, age gate, `startGame` and `endGame` inside a Core session, the session-end card, history |
| `lib/src/games.dart` | `GameSpec` and `GameElement`, the binocular construction rule `checkConstruction`, the built-in games, efficacy status |
| `lib/src/difficulty.dart` | Level parameters, `RoundResult`, the performance staircase and the struggle flag |
| `lib/src/play.dart` | `GamePlay`: rounds of placed elements per eye at the right contrast and pixel size, the vignette, summaries |

## Rules it keeps

- **Unwinnable with one eye, by construction.** Every game draws something the player needs to the amblyopic eye at full contrast and something they need to the fellow eye at the Core's fellow-eye contrast, and nothing essential to both. The rule is code, every built-in game is held to it in tests, and a game that fails it is never offered or started.
- **Same contrast as video.** The fellow-eye contrast comes from the session's own `SessionStarted` event. The game adapts size, speed and counts to performance; it never touches contrast. Three poor rounds at the easiest level make it point the parent to the Core's difficulty report, the one path that lowers the dose within the clinician's ramp rules.
- **Seven and up.** Below seven no game is offered (D6).
- **Inside the session.** A game runs only while a Core block runs; the Core ledgers every second as dose exactly as for video, and ends the game when the block ends.
- **Unvalidated until studied.** Every built-in game is marked unvalidated and the session-end card says so until an efficacy study reports.

Exit gate: the generic feature gate in the design document, section 11.5, plus the addition in section 6: separate efficacy plan.
