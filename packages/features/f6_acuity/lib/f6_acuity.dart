/// Feature F6, Home Acuity Check: a parent-proctored symbol-matching test
/// of each eye between clinic visits, sized exactly for the screen and
/// distance, labelled monitoring only, with a two-line loss flagged to the
/// parent dashboard (F2) and the clinician (F5) (design section 6, F6;
/// requirements C9, S1).
///
/// What it does:
/// - Sizes optotypes from the device's pixel density and the test distance
///   with the Kit's optics formula, the same one the Core uses for therapy.
/// - Runs the protocol in `staircase.dart` for the fellow eye first (the
///   safety eye, S1) and then the amblyopic eye, with crowding bars.
/// - Keeps a baseline per eye (the clinic value the parent enters behind
///   the gate, else the first home check) and compares every check with it.
/// - On a loss of two or more lines in the fellow eye, publishes an
///   `AdverseEventReported` (severe) and a system `SafetyPauseRaised` with
///   reason `acuityDrop`, which the Core holds until a clinician clears it.
///   On a loss in the amblyopic eye, an `AdverseEventReported` (moderate)
///   only. F2 lists both; F5 syncs at once.
/// - Says when a check is due: never done, 28 days since the last, or a new
///   prescription.
///
/// What it does not do: diagnose, replace clinic testing, or change the
/// prescription. Every result carries `monitoringOnly: true`.
library;

import 'dart:async';
import 'dart:math';

import 'package:binocula_kit/binocula_kit.dart';

import 'src/optotypes.dart';
import 'src/results.dart';
import 'src/staircase.dart';

export 'src/optotypes.dart';
export 'src/results.dart';
export 'src/staircase.dart';

/// Storage schema version: 1 = key-value records `result.*`, `baseline.*`,
/// `lastDate`, `due`.
const int f6SchemaVersion = 1;

/// Source of ids for reports and pauses.
typedef IdSource = String Function();

/// How one check is run: the screen, the distance, the child.
final class AcuityCheckConfig {
  /// Creates a config.
  const AcuityCheckConfig({
    required this.pxPerCm,
    required this.testDistanceCm,
    required this.childAgeYears,
    this.set,
    this.crowded = true,
  });

  /// The screen's pixel density (from the Core's device geometry).
  final double pxPerCm;

  /// How far the child sits, measured by the parent with the in-app guide.
  final double testDistanceCm;

  /// For the default symbol set.
  final int childAgeYears;

  /// Override of the symbol set.
  final SymbolSet? set;

  /// Crowding bars (default on).
  final bool crowded;

  /// Pixels per degree at the test distance.
  double get pxPerDeg => testPxPerDeg(pxPerCm, testDistanceCm);

  /// The set in use.
  SymbolSet get symbolSet => set ?? SymbolSet.forAge(childAgeYears);
}

/// A check in progress: fellow eye, then amblyopic eye.
final class AcuityCheck {
  /// Creates a check; [first] is tested first.
  AcuityCheck(this.config,
      {required Eye first, required this.date, Random? random})
      : _order = [first, first.other],
        _random = random ?? Random() {
    _current = _testFor(_order[0]);
  }

  /// Configuration.
  final AcuityCheckConfig config;

  /// `YYYY-MM-DD`.
  final String date;

  final List<Eye> _order;
  final Random _random;
  final Map<Eye, EyeResult> _results = <Eye, EyeResult>{};
  late EyeTest _current;

  EyeTest _testFor(Eye eye) => EyeTest(eye,
      set: config.symbolSet,
      pxPerDeg: config.pxPerDeg,
      crowded: config.crowded,
      random: _random);

  /// The eye under test.
  EyeTest get eyeTest => _current;

  /// Which eye to cover now (the one not under test).
  Eye get eyeToCover => _current.eye.other;

  /// True when both eyes are done.
  bool get done => _results.length == 2;

  /// The next symbol, or null when the check is complete. Moves to the
  /// second eye by itself when the first finishes.
  Presentation? next() {
    if (done) return null;
    if (_current.done) {
      _results[_current.eye] = _current.result;
      if (_results.length == 2) return null;
      _current = _testFor(_order[1]);
    }
    return _current.next();
  }

  /// Records the match for the symbol [next] returned.
  Trial answer(String chosen) {
    final t = _current.answer(chosen);
    if (_current.done) {
      _results[_current.eye] = _current.result;
      if (_results.length < 2) _current = _testFor(_order[1]);
    }
    return t;
  }

  /// The result; only valid when [done].
  AcuityResult get result {
    if (!done) throw StateError('check not complete');
    return AcuityResult(
      date: date,
      left: _results[Eye.left]!,
      right: _results[Eye.right]!,
      testDistanceCm: config.testDistanceCm,
      pxPerDeg: config.pxPerDeg,
      set: config.symbolSet,
      crowded: config.crowded,
    );
  }
}

/// What came of a completed check.
final class AcuityOutcome {
  /// Creates an outcome.
  const AcuityOutcome({
    required this.result,
    required this.fellowDropLines,
    required this.amblyopicDropLines,
    required this.reportIds,
    required this.pauseId,
  });

  /// The result stored.
  final AcuityResult result;

  /// Lines lost in the fellow eye against its baseline, or null.
  final int? fellowDropLines;

  /// Lines lost in the amblyopic eye against its baseline, or null.
  final int? amblyopicDropLines;

  /// Adverse-event reports published (0 to 2).
  final List<String> reportIds;

  /// The safety pause raised for a fellow-eye drop, or null.
  final String? pauseId;

  /// A drop was flagged in either eye.
  bool get flagged => reportIds.isNotEmpty;
}

/// What Parent Settings shows.
final class AcuityStatus {
  /// Creates a status.
  const AcuityStatus({
    required this.due,
    required this.latest,
    required this.leftBaseline,
    required this.rightBaseline,
    required this.checks,
  });

  /// A check is wanted now.
  final bool due;

  /// The most recent result, or null.
  final AcuityResult? latest;

  /// Left baseline, or null.
  final Baseline? leftBaseline;

  /// Right baseline, or null.
  final Baseline? rightBaseline;

  /// Checks done so far.
  final int checks;
}

/// The feature.
final class F6AcuityFeature implements Feature, AcuityCheckProvider {
  /// Creates the feature for a child whose amblyopic eye is [amblyopicEye]
  /// (`left` or `right`, from the Core profile). [random] seeds the symbol
  /// order in tests.
  F6AcuityFeature(
      {required IdSource newId, required String amblyopicEye, Random? random})
      : _newId = newId,
        amblyopicEye = Eye.values.byName(amblyopicEye),
        _random = random;

  final IdSource _newId;
  final Random? _random;

  /// The amblyopic eye.
  final Eye amblyopicEye;

  /// The fellow eye (safety eye).
  Eye get fellowEye => amblyopicEye.other;

  FeatureContext? _context;
  AcuityBook? _book;
  AcuitySummary? _latest;
  final StreamController<AcuitySummary> _results =
      StreamController<AcuitySummary>.broadcast();

  @override
  FeatureManifest get manifest => FeatureManifest(
        id: 'f6_acuity',
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: 'Home Acuity Check',
        description:
            'A supervised at-home visual acuity screen for each eye between clinic visits, flagging drops for the clinician.',
        extensionPoints: {
          ExtensionPoint.uiFlow,
          ExtensionPoint.uiSlotParentSettings,
          ExtensionPoint.capabilityProvider,
          ExtensionPoint.eventSubscribe,
          ExtensionPoint.eventPublish,
        },
        publishes: {
          EventType.adverseEventReported,
          EventType.safetyPauseRaised
        },
        subscribes: {EventType.prescriptionUpdated},
        stages: const <StageId>{},
        capabilitiesProvided: {Capability.acuityCheck},
        capabilitiesRequired: const <Capability>{},
        declaresNetwork: false,
        declaresCamera: false,
        storesPersonalData: true,
        childFacing: true,
        schemaVersion: f6SchemaVersion,
      );

  /// Version 1 is key-value only; nothing to create.
  @override
  Future<void> migrate(int? from, FeatureStore store) async {}

  @override
  void register(FeatureRegistry registry, FeatureContext context) {
    _context = context;
    _book = AcuityBook(context.store);
    registry.provide(Capability.acuityCheck, this);
    registry.on(
        EventType.prescriptionUpdated, (_) => unawaited(_book!.markDue()));
  }

  /// Loads the latest result for [latest]. The app calls it once after the
  /// Kernel has loaded features.
  Future<void> restore() async {
    final r = await _book!.latest();
    if (r != null) _latest = await _summaryOf(r);
  }

  /// Starts a check: fellow eye first.
  AcuityCheck startCheck(AcuityCheckConfig config) =>
      AcuityCheck(config, first: fellowEye, date: _today(), random: _random);

  /// Stores a completed [check], sets first-time baselines, compares with
  /// the baselines and publishes the flags. Returns what happened.
  Future<AcuityOutcome> complete(AcuityCheck check) async {
    final r = check.result;
    final fellow = r.of(fellowEye);
    final ambly = r.of(amblyopicEye);
    final fellowBase = await _baselineOrSet(fellowEye, fellow, r.date);
    final amblyBase = await _baselineOrSet(amblyopicEye, ambly, r.date);
    final fellowDrop = dropLines(fellow, fellowBase);
    final amblyDrop = dropLines(ambly, amblyBase);
    await _book!.add(r);
    final reports = <String>[];
    String? pauseId;
    final ctx = _context!;
    if (fellowDrop != null && fellowDrop >= dropLinesThreshold) {
      final reportId = _newId();
      reports.add(reportId);
      ctx.publish(AdverseEventReportedEvent(
        reportId: reportId,
        kind: 'acuityChange',
        severity: 'severe',
        reportedBy: 'parent',
        duringSession: false,
        note:
            'Home check (monitoring only): fellow eye $fellowDrop lines below baseline.',
      ));
      pauseId = _newId();
      ctx.publish(SafetyPauseRaisedEvent(
        pauseId: pauseId,
        raisedBy: 'system',
        reason: 'acuityDrop',
        note:
            'Fellow-eye acuity down $fellowDrop lines on a home check; clinician review needed.',
      ));
      ctx.logger.warn('fellow-eye acuity drop',
          fields: <String, Object?>{'lines': fellowDrop});
    }
    if (amblyDrop != null && amblyDrop >= dropLinesThreshold) {
      final reportId = _newId();
      reports.add(reportId);
      ctx.publish(AdverseEventReportedEvent(
        reportId: reportId,
        kind: 'acuityChange',
        severity: 'moderate',
        reportedBy: 'parent',
        duringSession: false,
        note:
            'Home check (monitoring only): amblyopic eye $amblyDrop lines below baseline.',
      ));
      ctx.logger.warn('amblyopic-eye acuity drop',
          fields: <String, Object?>{'lines': amblyDrop});
    }
    _latest = await _summaryOf(r);
    _results.add(_latest!);
    ctx.logger.info('acuity check stored', fields: <String, Object?>{
      'left': r.left.logMar,
      'right': r.right.logMar,
      'flagged': reports.isNotEmpty,
    });
    return AcuityOutcome(
      result: r,
      fellowDropLines: fellowDrop,
      amblyopicDropLines: amblyDrop,
      reportIds: reports,
      pauseId: pauseId,
    );
  }

  /// Records the clinic acuity for [eye] from the last visit (parent, behind
  /// the gate). Replaces any home baseline.
  Future<void> setClinicBaseline(Eye eye, double logMar,
          {required String date}) =>
      _book!.setBaseline(eye,
          Baseline(logMar: logMar, source: BaselineSource.clinic, date: date));

  /// True when a check is wanted today.
  Future<bool> isDue() => _book!.isDue(_today());

  /// The settings view.
  Future<AcuityStatus> status() async => AcuityStatus(
        due: await isDue(),
        latest: await _book!.latest(),
        leftBaseline: await _book!.baseline(Eye.left),
        rightBaseline: await _book!.baseline(Eye.right),
        checks: (await _book!.all()).length,
      );

  /// All results, oldest first.
  Future<List<AcuityResult>> history() => _book!.all();

  @override
  AcuitySummary? get latest => _latest;

  @override
  Stream<AcuitySummary> get results => _results.stream;

  Future<Baseline?> _baselineOrSet(Eye eye, EyeResult r, String date) async {
    final existing = await _book!.baseline(eye);
    if (existing != null) return existing;
    if (r.logMar == null) return null;
    final b =
        Baseline(logMar: r.logMar!, source: BaselineSource.home, date: date);
    await _book!.setBaseline(eye, b);
    return b;
  }

  Future<AcuitySummary> _summaryOf(AcuityResult r) async => AcuitySummary(
        date: r.date,
        left: EyeAcuity(
            logMar: r.left.logMar,
            baselineLogMar: (await _book!.baseline(Eye.left))?.logMar),
        right: EyeAcuity(
            logMar: r.right.logMar,
            baselineLogMar: (await _book!.baseline(Eye.right))?.logMar),
        testDistanceCm: r.testDistanceCm,
      );

  String _today() {
    final u = _context!.clock.now().toUtc();
    return '${u.year.toString().padLeft(4, '0')}-${u.month.toString().padLeft(2, '0')}-${u.day.toString().padLeft(2, '0')}';
  }

  @override
  Future<void> dispose() => _results.close();
}
