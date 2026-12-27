/// The sticker catalogue and the rules that grant stickers (design section
/// 6, F3; section 8 principles 5 and 7; requirement A6).
///
/// Rules, in one place so they can be read and argued over:
/// - A `finished` sticker for every block the child completes.
/// - One `showedUp` sticker per day for a session the child did not finish
///   but stayed with for at least [showedUpSeconds]. Showing up counts.
/// - Nothing once the day's prescribed minutes were already met before the
///   session began: rewards are for the prescription, never for exceeding
///   it. The block that crosses the target still earns its sticker.
/// - No sticker is ever taken away and nothing on screen says "missed".
///
/// Stickers are chosen deterministically from the session id so the same
/// session always yields the same sticker, preferring ones the child has not
/// collected yet.
library;

/// A sticker in the bundled catalogue. Identifiers name illustrations in the
/// app's asset bundle; no network, no purchases.
final class Sticker {
  /// Creates a catalogue entry.
  const Sticker(this.id, this.theme, this.label);

  /// Asset identifier, `^[a-z0-9_]+$`.
  final String id;

  /// Theme group for the sticker book.
  final String theme;

  /// Spoken label (the child does not need to read it).
  final String label;
}

/// The bundled catalogue, 24 stickers in four themes.
const List<Sticker> stickerCatalogue = <Sticker>[
  Sticker('fox_wave', 'forest', 'a waving fox'),
  Sticker('owl_glasses', 'forest', 'an owl with glasses'),
  Sticker('hedgehog_leaf', 'forest', 'a hedgehog under a leaf'),
  Sticker('deer_star', 'forest', 'a deer with a star'),
  Sticker('bear_honey', 'forest', 'a bear with honey'),
  Sticker('rabbit_hop', 'forest', 'a hopping rabbit'),
  Sticker('rocket_blue', 'space', 'a blue rocket'),
  Sticker('planet_rings', 'space', 'a ringed planet'),
  Sticker('astro_cat', 'space', 'an astronaut cat'),
  Sticker('moon_smile', 'space', 'a smiling moon'),
  Sticker('comet_tail', 'space', 'a comet'),
  Sticker('alien_wave', 'space', 'a friendly alien'),
  Sticker('whale_spout', 'sea', 'a spouting whale'),
  Sticker('turtle_swim', 'sea', 'a swimming turtle'),
  Sticker('octo_hats', 'sea', 'an octopus in hats'),
  Sticker('crab_dance', 'sea', 'a dancing crab'),
  Sticker('seahorse_pink', 'sea', 'a pink seahorse'),
  Sticker('starfish_sun', 'sea', 'a sunny starfish'),
  Sticker('dino_green', 'dinos', 'a green dinosaur'),
  Sticker('trex_tiny_arms', 'dinos', 'a tiny-armed T. rex'),
  Sticker('stego_plates', 'dinos', 'a stegosaurus'),
  Sticker('ptero_glide', 'dinos', 'a gliding pterosaur'),
  Sticker('egg_crack', 'dinos', 'a cracking egg'),
  Sticker('bronto_long', 'dinos', 'a long-necked dinosaur'),
];

/// Looks up a sticker by id.
Sticker? stickerById(String id) {
  for (final s in stickerCatalogue) {
    if (s.id == id) return s;
  }
  return null;
}

/// Why a sticker was granted.
enum GrantReason {
  /// The block was completed.
  finished,

  /// The child showed up and stayed a while, once a day.
  showedUp,
}

/// Why no sticker was granted; the UI shows a plain "see you next time",
/// never these words.
enum NoGrantReason {
  /// Too short to count as showing up.
  tooShort,

  /// Already had today's showed-up sticker.
  showedUpToday,

  /// The day's prescription was met before this session began.
  prescriptionMet,

  /// Stickers are off (experiment arm).
  stickersOff,
}

/// Seconds of attention that count as showing up.
const int showedUpSeconds = 5 * 60;

/// A sticker the child earned.
final class StickerGrant {
  /// Creates a grant.
  const StickerGrant({
    required this.stickerId,
    required this.sessionId,
    required this.date,
    required this.reason,
    required this.grantedAt,
  });

  /// Parses the stored form.
  factory StickerGrant.fromJson(Map<String, Object?> j) => StickerGrant(
        stickerId: j['stickerId']! as String,
        sessionId: j['sessionId']! as String,
        date: j['date']! as String,
        reason: GrantReason.values.byName(j['reason']! as String),
        grantedAt: j['grantedAt']! as String,
      );

  /// Catalogue id.
  final String stickerId;

  /// The session that earned it.
  final String sessionId;

  /// Local date (`YYYY-MM-DD`).
  final String date;

  /// Why.
  final GrantReason reason;

  /// Timestamp.
  final String grantedAt;

  /// Stored form.
  Map<String, Object?> toJson() => <String, Object?>{
        'stickerId': stickerId,
        'sessionId': sessionId,
        'date': date,
        'reason': reason.name,
        'grantedAt': grantedAt,
      };
}

/// The outcome of applying the rules to an ended session.
final class GrantDecision {
  /// A grant.
  const GrantDecision.grant(GrantReason this.reason) : refusal = null;

  /// No grant.
  const GrantDecision.none(NoGrantReason this.refusal) : reason = null;

  /// Set when granted.
  final GrantReason? reason;

  /// Set when not granted.
  final NoGrantReason? refusal;

  /// True when a sticker is due.
  bool get granted => reason != null;
}

/// Applies the grant rules.
///
/// [completed] is whether the block ended by itself; [attentiveSeconds] is
/// the session's attentive time; [attentiveMinutesBeforeSession] is the
/// day's attentive total before this session started; [dailyTargetMinutes]
/// is the prescription (null without one: no cap); [hadShowedUpToday] says
/// whether today's showed-up sticker is gone already.
GrantDecision decideGrant({
  required bool stickersOn,
  required bool completed,
  required int attentiveSeconds,
  required int attentiveMinutesBeforeSession,
  required int? dailyTargetMinutes,
  required bool hadShowedUpToday,
}) {
  if (!stickersOn) return const GrantDecision.none(NoGrantReason.stickersOff);
  if (dailyTargetMinutes != null &&
      attentiveMinutesBeforeSession >= dailyTargetMinutes) {
    return const GrantDecision.none(NoGrantReason.prescriptionMet);
  }
  if (completed) return const GrantDecision.grant(GrantReason.finished);
  if (attentiveSeconds < showedUpSeconds) {
    return const GrantDecision.none(NoGrantReason.tooShort);
  }
  if (hadShowedUpToday) {
    return const GrantDecision.none(NoGrantReason.showedUpToday);
  }
  return const GrantDecision.grant(GrantReason.showedUp);
}

/// FNV-1a 32-bit hash of [s]; deterministic across platforms.
int fnv1a(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h;
}

/// Picks the sticker for [sessionId]: an uncollected one when any remain
/// (indexed by the hash among them), otherwise any from the catalogue.
Sticker pickSticker(String sessionId, Set<String> collected) {
  final pool =
      stickerCatalogue.where((s) => !collected.contains(s.id)).toList();
  final from = pool.isEmpty ? stickerCatalogue : pool;
  return from[fnv1a(sessionId) % from.length];
}
