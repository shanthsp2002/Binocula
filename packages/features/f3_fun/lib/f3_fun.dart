/// Fun (f3_fun): the in-session companion, end-of-block stickers and the
/// sticker book (design section 6, F3; section 8; requirement A6).
///
/// What it does:
/// - Follows each session on the bus (`SessionStarted`, `SessionTick`,
///   `SessionEnded`) and drives a [CompanionTracker] whose cues the
///   in-session overlay plays (`src/companion.dart`). Progress is attentive
///   seconds, so the companion cheers when therapy is done, not when the
///   clock says so; looking away changes nothing on screen.
/// - At the end of a block applies the sticker rules (`src/stickers.dart`):
///   finished blocks earn one, showing up earns one a day, and nothing is
///   granted once the day's prescription was already met. Grants go to the
///   sticker book (`src/sticker_book.dart`) that the Home card shows.
/// - Runs behind an experiment arm (`src/experiment.dart`) so the effect on
///   logged adherence can be measured before it is on by default.
///
/// The feature publishes nothing and reads only the prescription summary;
/// the Flutter overlay, end panel and Home card call the methods here.
library;

import 'dart:async';

import 'package:binocula_kit/binocula_kit.dart';

import 'src/companion.dart';
import 'src/experiment.dart';
import 'src/sticker_book.dart';
import 'src/stickers.dart';

export 'src/companion.dart';
export 'src/experiment.dart';
export 'src/sticker_book.dart';
export 'src/stickers.dart';

/// Storage schema version: 1 = `grants:<childId>`, `experiment`,
/// `day:<childId>:<date>` key-value records.
const int f3SchemaVersion = 1;

/// Entry point of the Fun feature.
final class F3FunFeature implements Feature {
  /// Creates the feature. [reducedMotion] reports the system setting when
  /// a session starts; the app passes the platform's value. Does no work.
  F3FunFeature({bool Function()? reducedMotion})
      : _reducedMotion = reducedMotion ?? (() => false);

  final bool Function() _reducedMotion;
  FeatureContext? _context;
  StickerBook? _book;
  Experiment? _experiment;
  PrescriptionProvider? _prescriptions;
  final StreamController<CompanionCue> _cues =
      StreamController<CompanionCue>.broadcast();
  final StreamController<StickerGrant> _grants =
      StreamController<StickerGrant>.broadcast();
  _LiveSession? _live;
  Future<void> _pending = Future<void>.value();

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'f3_fun',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Fun',
        description:
            'Stickers, streak-free rewards and end-of-block celebrations that keep sessions pleasant without pressure or loss-aversion mechanics.',
        extensionPoints: {
          ExtensionPoint.uiSlotSessionEnd,
          ExtensionPoint.uiSlotInSession,
          ExtensionPoint.uiSlotHome,
          ExtensionPoint.eventSubscribe
        },
        publishes: const <EventType>{},
        subscribes: {
          EventType.sessionStarted,
          EventType.sessionTick,
          EventType.sessionEnded
        },
        stages: const <StageId>{},
        capabilitiesProvided: const <Capability>{},
        capabilitiesRequired: {Capability.prescription},
        declaresNetwork: false,
        declaresCamera: false,
        storesPersonalData: false,
        childFacing: true,
        schemaVersion: f3SchemaVersion,
      );

  /// Version 1 is key-value only; nothing to create.
  @override
  Future<void> migrate(int? from, FeatureStore store) async {}

  @override
  void register(FeatureRegistry registry, FeatureContext context) {
    _context = context;
    _book = StickerBook(context.store);
    _experiment = Experiment(context.store);
    _prescriptions =
        context.capability<PrescriptionProvider>(Capability.prescription);
    registry.on(EventType.sessionStarted, _onStarted);
    registry.on(EventType.sessionTick, _onTick);
    registry.on(EventType.sessionEnded, _onEnded);
  }

  /// Cues for the in-session overlay.
  Stream<CompanionCue> get cues => _cues.stream;

  /// Stickers as they are granted, for the end-of-block panel.
  Stream<StickerGrant> get grants => _grants.stream;

  /// The sticker book.
  StickerBook get book => _book!;

  /// The experiment arm.
  Experiment get experiment => _experiment!;

  /// Completes when every event delivered so far has been processed.
  Future<void> settle() => _pending;

  /// The sticker granted for [sessionId], once the session has ended.
  Future<StickerGrant?> grantFor(String childId, String sessionId) async {
    for (final g in await _book!.grants(childId)) {
      if (g.sessionId == sessionId) return g;
    }
    return null;
  }

  /// Why the last ended session earned nothing, for tests and the panel's
  /// plain goodbye. Null after a grant or before any session.
  NoGrantReason? lastRefusal;

  void _queue(Future<void> Function() work) {
    _pending = _pending.then((_) => work());
  }

  void _onStarted(KitEvent e) {
    final env = e as EventEnvelope;
    _queue(() async {
      final settings = await _experiment!.load(env.tsWall);
      final p = env.payload;
      final childId = p['childId']! as String;
      final date = env.tsWall.substring(0, 10);
      _live = _LiveSession(
        sessionId: env.sessionId ?? '',
        childId: childId,
        date: date,
        settings: settings,
        attentiveMinutesBefore: await _dayMinutes(childId, date),
        tracker: CompanionTracker(
            plannedMinutes: p['plannedMinutes']! as int,
            reducedMotion: _reducedMotion()),
      );
      if (settings.companionOn) _cues.add(_live!.tracker.start());
    });
  }

  void _onTick(KitEvent e) {
    final env = e as EventEnvelope;
    _queue(() async {
      final live = _live;
      if (live == null || live.sessionId != (env.sessionId ?? '')) return;
      final cue = live.tracker.tick(
          attentive: env.payload['attentive'] as bool?,
          wall: DateTime.parse(env.tsWall));
      if (cue != null && live.settings.companionOn) _cues.add(cue);
    });
  }

  void _onEnded(KitEvent e) {
    final env = e as EventEnvelope;
    _queue(() async {
      final live = _live;
      if (live == null || live.sessionId != (env.sessionId ?? '')) return;
      _live = null;
      final p = env.payload;
      final completed = p['endReason'] == 'completed';
      final attentive = p['attentiveSeconds']! as int;
      if (live.settings.companionOn) {
        _cues.add(live.tracker.end(completed: completed));
      }
      await _addDayMinutes(live.childId, live.date, attentive);
      final decision = decideGrant(
        stickersOn: live.settings.stickersOn,
        completed: completed,
        attentiveSeconds: attentive,
        attentiveMinutesBeforeSession: live.attentiveMinutesBefore,
        dailyTargetMinutes: _prescriptions?.current?.dailyMinutes,
        hadShowedUpToday: await _book!.hadShowedUp(live.childId, live.date),
      );
      if (!decision.granted) {
        lastRefusal = decision.refusal;
        return;
      }
      lastRefusal = null;
      final sticker =
          pickSticker(live.sessionId, await _book!.collected(live.childId));
      final grant = StickerGrant(
          stickerId: sticker.id,
          sessionId: live.sessionId,
          date: live.date,
          reason: decision.reason!,
          grantedAt: env.tsWall);
      await _book!.add(live.childId, grant);
      _grants.add(grant);
      _context!.logger.info('sticker granted',
          fields: <String, Object?>{'reason': grant.reason.name});
    });
  }

  // Attentive seconds per child and day, for the prescription cap. Kept
  // here rather than asked of F2 because features may not depend on each
  // other.
  Future<int> _dayMinutes(String childId, String date) async =>
      (int.tryParse(await _context!.store.get('day:$childId:$date') ?? '') ??
          0) ~/
      60;

  Future<void> _addDayMinutes(String childId, String date, int seconds) async {
    final key = 'day:$childId:$date';
    final before = int.tryParse(await _context!.store.get(key) ?? '') ?? 0;
    await _context!.store.set(key, (before + seconds).toString());
  }

  @override
  Future<void> dispose() async {
    await _pending;
    await _cues.close();
    await _grants.close();
    _context = null;
  }
}

final class _LiveSession {
  _LiveSession(
      {required this.sessionId,
      required this.childId,
      required this.date,
      required this.settings,
      required this.attentiveMinutesBefore,
      required this.tracker});
  final String sessionId;
  final String childId;
  final String date;
  final FunSettings settings;
  final int attentiveMinutesBefore;
  final CompanionTracker tracker;
}
