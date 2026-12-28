/// Results, baselines and the drop rule (requirements C9, S1): a home
/// check is compared with a reference per eye, the clinic value the parent
/// entered or, failing that, the first home check, and a loss of two or
/// more lines is a flag. Everything here is monitoring only and says so.
library;

import 'dart:convert';

import 'package:binocula_kit/binocula_kit.dart';

import 'optotypes.dart';
import 'staircase.dart';

/// Lines lost that count as a drop.
const int dropLinesThreshold = 2;

/// Days between routine checks.
const int checkIntervalDays = 28;

/// Where a baseline came from.
enum BaselineSource {
  /// Entered by the parent from the last clinic visit.
  clinic,

  /// The first home check.
  home,
}

/// A reference value for one eye.
final class Baseline {
  /// Creates a baseline.
  const Baseline(
      {required this.logMar, required this.source, required this.date});

  /// Parses [toJson].
  factory Baseline.fromJson(Map<String, Object?> j) => Baseline(
        logMar: (j['logMar']! as num).toDouble(),
        source: BaselineSource.values.byName(j['source']! as String),
        date: j['date']! as String,
      );

  /// The value.
  final double logMar;

  /// Clinic or home.
  final BaselineSource source;

  /// `YYYY-MM-DD` it applies from.
  final String date;

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'logMar': logMar,
        'source': source.name,
        'date': date,
      };
}

/// A completed check of both eyes.
final class AcuityResult {
  /// Creates a result.
  const AcuityResult({
    required this.date,
    required this.left,
    required this.right,
    required this.testDistanceCm,
    required this.pxPerDeg,
    required this.set,
    required this.crowded,
  });

  /// Parses [toJson].
  factory AcuityResult.fromJson(Map<String, Object?> j) => AcuityResult(
        date: j['date']! as String,
        left: EyeResult.fromJson((j['left']! as Map).cast<String, Object?>()),
        right: EyeResult.fromJson((j['right']! as Map).cast<String, Object?>()),
        testDistanceCm: (j['testDistanceCm']! as num).toDouble(),
        pxPerDeg: (j['pxPerDeg']! as num).toDouble(),
        set: SymbolSet.values.byName(j['set']! as String),
        crowded: j['crowded']! as bool,
      );

  /// `YYYY-MM-DD`.
  final String date;

  /// Left eye.
  final EyeResult left;

  /// Right eye.
  final EyeResult right;

  /// Distance used.
  final double testDistanceCm;

  /// Pixels per degree used for sizing.
  final double pxPerDeg;

  /// Symbol set.
  final SymbolSet set;

  /// Crowding bars.
  final bool crowded;

  /// The result for [eye].
  EyeResult of(Eye eye) => eye == Eye.left ? left : right;

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'date': date,
        'left': left.toJson(),
        'right': right.toJson(),
        'testDistanceCm': testDistanceCm,
        'pxPerDeg': pxPerDeg,
        'set': set.name,
        'crowded': crowded,
        'monitoringOnly': true,
      };
}

/// Lines lost by [eye] in [result] against [baseline]: positive is worse,
/// rounded to whole lines; null when either side is missing.
int? dropLines(EyeResult result, Baseline? baseline) {
  if (result.logMar == null || baseline == null) return null;
  return ((result.logMar! - baseline.logMar) / lineStep).round();
}

/// History and baselines over the feature store (`result.count`,
/// `result.<n>`, `baseline.<eye>`, `lastDate`, `due`).
final class AcuityBook {
  /// Creates a book.
  const AcuityBook(this.store);

  /// Storage.
  final FeatureStore store;

  /// Appends [r] and returns its index.
  Future<int> add(AcuityResult r) async {
    final n = int.tryParse(await store.get('result.count') ?? '') ?? 0;
    await store.set('result.$n', jsonEncode(r.toJson()));
    await store.set('result.count', (n + 1).toString());
    await store.set('lastDate', r.date);
    await store.remove('due');
    return n;
  }

  /// All results, oldest first.
  Future<List<AcuityResult>> all() async {
    final n = int.tryParse(await store.get('result.count') ?? '') ?? 0;
    final out = <AcuityResult>[];
    for (var i = 0; i < n; i++) {
      final t = await store.get('result.$i');
      if (t != null) {
        out.add(AcuityResult.fromJson(
            (jsonDecode(t) as Map).cast<String, Object?>()));
      }
    }
    return out;
  }

  /// The most recent result, or null.
  Future<AcuityResult?> latest() async {
    final n = int.tryParse(await store.get('result.count') ?? '') ?? 0;
    if (n == 0) return null;
    final t = await store.get('result.${n - 1}');
    return t == null
        ? null
        : AcuityResult.fromJson((jsonDecode(t) as Map).cast<String, Object?>());
  }

  /// The baseline for [eye], or null.
  Future<Baseline?> baseline(Eye eye) async {
    final t = await store.get('baseline.${eye.name}');
    return t == null
        ? null
        : Baseline.fromJson((jsonDecode(t) as Map).cast<String, Object?>());
  }

  /// Sets the baseline for [eye].
  Future<void> setBaseline(Eye eye, Baseline b) =>
      store.set('baseline.${eye.name}', jsonEncode(b.toJson()));

  /// Marks a check as wanted before the routine interval (a new
  /// prescription, a clinician's request).
  Future<void> markDue() => store.set('due', 'true');

  /// True when a check is wanted on [today]: never checked, marked due, or
  /// [checkIntervalDays] since the last one.
  Future<bool> isDue(String today) async {
    if (await store.get('due') == 'true') return true;
    final last = await store.get('lastDate');
    if (last == null) return true;
    return DateTime.parse(today).difference(DateTime.parse(last)).inDays >=
        checkIntervalDays;
  }
}
