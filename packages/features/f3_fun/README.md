# Fun (`f3_fun`)

Stickers, streak-free rewards and end-of-block celebrations that keep sessions pleasant without pressure or loss-aversion mechanics.

Status: Dart logic built, tested and integrated with the Core kernel (see `docs/gates/F3.md`). The in-session overlay, end-of-block panel and Home sticker book are thin views over `F3FunFeature` and arrive with the app shell. Default-on waits for the adherence study named in the gate.

| Field | Value |
|---|---|
| Extension points | uiSlotSessionEnd, uiSlotInSession, uiSlotHome, eventSubscribe |
| Publishes | none |
| Subscribes | SessionStarted, SessionTick, SessionEnded |
| Stages | none |
| Provides | none |
| Requires | prescription |
| Network | False |
| Camera | False |
| Stores personal data | False (sticker grants keyed by child id and session id, attentive seconds per day, the experiment arm) |
| Child facing | True |
| Storage schema | 1: key-value records `grants:<childId>`, `day:<childId>:<date>`, `experiment` |

## Modules

| File | What it does |
|---|---|
| `lib/f3_fun.dart` | Entry point: manifest, registration, event handling in delivery order, `cues` and `grants` streams, `book`, `experiment`, `grantFor`, `settle` |
| `lib/src/companion.dart` | `CompanionTracker`: greet, milestones at a quarter, half, three quarters and 90 percent of the block measured in attentive seconds, welcome back after a pause, finished or a kind goodbye; at most one cue per 60 attentive seconds; reduced-motion variants |
| `lib/src/stickers.dart` | The 24-sticker catalogue in four themes, `decideGrant` (finished blocks, one showed-up a day, nothing once the day's prescription was already met), deterministic `pickSticker` preferring uncollected stickers |
| `lib/src/sticker_book.dart` | `StickerBook`: grants per child and the Home counts (total, distinct, days this week, run) |
| `lib/src/experiment.dart` | `FunArm` off, stickersOnly, full; the stored assignment the adherence study reads |

## Rules the child experiences

- Rewards are for showing up and finishing. Once the day's prescribed minutes were met before a session began, the session earns nothing more; the block that crosses the target still earns its sticker.
- Nothing is ever taken away. The run of days is shown as suns collected, never as a streak that can break.
- Looking away changes nothing on screen. Progress is attentive seconds, so the companion cheers when therapy is done.
- No flashing: cues are spaced at least a minute of attentive time apart, and under Reduce Motion the overlay plays static poses.
- No purchases, no network: the catalogue is bundled.

Exit gate: the generic feature gate in the design document, section 11.5, plus the addition in section 6: flag A/B against logged adherence in at least 40 families for 4 weeks before default-on.
