/// Replays every vector of `Specs/contrast/vectors.json` and the 30-day
/// scenario through the Dart ramp, and checks the stored form against the
/// contrast_state schema.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:test/test.dart';

import '../helpers/repo.dart';

void main() {
  final vectors = readJson('Specs/contrast/vectors.json');

  ContrastState run(Map<String, Object?> input, ContrastState? state) {
    final prev = input['previousDay'] as Map<String, Object?>?;
    return nextContrast(
      policy: ContrastPolicy.fromJson(input['policy']! as Map<String, Object?>),
      today: input['today']! as String,
      state: state,
      previousDayAttentiveSeconds: prev?['attentiveSeconds'] as int?,
      difficultyReported: input['difficultyReported']! as bool,
      clinicianOverridePercent:
          (input['clinicianOverridePercent'] as num?)?.toDouble(),
      policyChanged: input['policyChanged']! as bool,
    );
  }

  /// Compares numerically: vectors carry ints where Dart holds doubles.
  Map<String, Object?> norm(Map<String, Object?> m) =>
      m.map((k, v) => MapEntry(k, v is num ? v.toDouble() : v));

  for (final c
      in (vectors['cases']! as List<Object?>).cast<Map<String, Object?>>()) {
    test('vector ${c['name']} (rule ${c['rule']})', () {
      final input = c['input']! as Map<String, Object?>;
      final stateJson = input['state'] as Map<String, Object?>?;
      final state =
          stateJson == null ? null : ContrastState.fromJson(stateJson);
      final out = run(input, state);
      expect(norm(out.toJson()), norm(c['expected']! as Map<String, Object?>));
    });
  }

  test('30-day scenario replays with the output fed back as state', () {
    final scenario =
        (vectors['scenarios']! as List<Object?>).first! as Map<String, Object?>;
    final policy = scenario['policy']! as Map<String, Object?>;
    ContrastState? state;
    for (final step
        in (scenario['steps']! as List<Object?>).cast<Map<String, Object?>>()) {
      state = run({
        'policy': policy,
        'today': step['today'],
        'previousDay': step['previousDay'],
        'difficultyReported': step['difficultyReported'],
        'clinicianOverridePercent': step['clinicianOverridePercent'],
        'policyChanged': false,
      }, state);
      expect(
          norm(state.toJson()), norm(step['expected']! as Map<String, Object?>),
          reason: step['today'] as String);
    }
  });

  test('stored form validates against contrast_state.schema.json', () {
    final s = nextContrast(
      policy: const RampPolicy(
          startPercent: 20,
          stepUpPercent: 5,
          stepDownPercent: 5,
          qualifyingMinutes: 15,
          minPercent: 10,
          maxPercent: 100),
      today: '2027-01-12',
      state: null,
      previousDayAttentiveSeconds: null,
      difficultyReported: false,
      clinicianOverridePercent: null,
      policyChanged: false,
    );
    final stored = s.toStoredJson(
        childId: 'c0ffee00-0000-4000-8000-000000000001',
        evaluatedAt: '2027-01-12T16:00:00.000Z');
    expect(SpecSchemas.instance.validate('contrast_state.schema.json', stored),
        isEmpty);
  });

  test('policy fingerprint changes with any parameter', () {
    const a = RampPolicy(
        startPercent: 20,
        stepUpPercent: 5,
        stepDownPercent: 5,
        qualifyingMinutes: 15,
        minPercent: 10,
        maxPercent: 100);
    const b = RampPolicy(
        startPercent: 20,
        stepUpPercent: 5,
        stepDownPercent: 5,
        qualifyingMinutes: 20,
        minPercent: 10,
        maxPercent: 100);
    expect(a.fingerprint, isNot(b.fingerprint));
    expect(
        a.fingerprint,
        const RampPolicy(
                startPercent: 20,
                stepUpPercent: 5,
                stepDownPercent: 5,
                qualifyingMinutes: 15,
                minPercent: 10,
                maxPercent: 100)
            .fingerprint);
  });
}
