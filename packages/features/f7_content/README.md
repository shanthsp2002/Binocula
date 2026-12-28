# Content Library (`f7_content`)

Licensed and curated children's video with age filters, downloads for offline play and parental selection.

Status: Dart logic built, tested and integrated with the Core kernel beside the Core's local-import source (see `docs/gates/F7.md`). The HTTPS catalogue transport, the platform downloader (with DRM licence fetch), the picker screens and the licensing deals themselves arrive with the app shell and the product.

| Field | Value |
|---|---|
| Extension points | contentProvider, uiFlow, uiSlotParentSettings, capabilityProvider, eventSubscribe |
| Publishes | none |
| Subscribes | SessionStarted, SessionTick, SessionEnded (which item played and how far, for resume and ranking) |
| Stages | none |
| Provides | contentLibrary (`ContentLibrary`: filtered, ranked picks and offline availability, on top of `ContentSource`) |
| Requires | none |
| Network | True (catalogue fetch, downloads, DRM licences) |
| Camera | False |
| Stores personal data | True (what the child watched and where they stopped) |
| Child facing | False (the child sees the Core picker; this feature feeds it) |
| Storage schema | 1: key-value records `catalog.*`, `controls`, `download.*`, `play.*` |

## Modules

| File | What it does |
|---|---|
| `lib/f7_content.dart` | Entry point: manifest, catalogue refresh and restore, the content source and `contentLibrary` capability, `pick` ranking, parental controls, downloads, history, settings status |
| `lib/src/catalog.dart` | Signed catalogue document, `CatalogVerifier` over pinned Ed25519 publisher keys, licence windows, the `CatalogTransport` interface |
| `lib/src/controls.dart` | `ParentalControls`: age band, hidden items, "their shows", offline only |
| `lib/src/downloads.dart` | `DownloadManager` over a platform `Downloader`: states, byte budget, least-recently-played eviction |
| `lib/src/history.dart` | `PlayHistory`: plays, last position, finished flag |

## Rules it keeps

- **Nothing unverified reaches a child.** The catalogue is refused whole unless its Ed25519 signature verifies against a pinned publisher key, its schema version is known and it is newer than the one held. A refusal keeps the last good catalogue; a cached document that stops verifying is dropped.
- **Licence windows are honoured.** An item outside its window is not listed, not picked and not downloadable.
- **The parent decides.** Age band (default from the child's age), hidden items, "their shows" first, offline only; set behind the Core's parent gate.
- **Fits the block.** The picker can ask for items no longer than the planned block (A3).
- **Offline is honest.** `isAvailableOffline` is true only for a completed download; a downloaded item is handed to the player as a local file with its DRM scheme intact.
- **Playback is not its job.** Every locator goes to the native engine's player (AVPlayer, ExoPlayer), which handles FairPlay and Widevine.

Exit gate: the generic feature gate in the design document, section 11.5.
