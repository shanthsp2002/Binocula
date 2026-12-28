/// One row per child and day; latest-before lookup for the next evaluation.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:test/test.dart';

void main() {
  late CoreDatabase db;
  setUp(() {
    db = CoreDatabase.open(':memory:', migrations: coreMigrations);
    ChildProfileStore(db).save(const ChildProfile(
        id: 'c1',
        nickname: 'Al',
        avatar: 'fox',
        birthMonth: 3,
        birthYear: 2020,
        amblyopicEye: 'left',
        createdAt: '2027-01-01T00:00:00.000Z'));
  });
  tearDown(() => db.close());

  StoredContrastState rec(String date, double pct, {String fp = 'ramp;a=1'}) =>
      StoredContrastState(
          state: ContrastState(
              date: date,
              fellowContrastPercent: pct,
              previousPercent: null,
              policyType: 'ramp',
              reason: ContrastReason.initial,
              qualifyingMinutesObserved: null),
          evaluatedAt: '${date}T08:00:00.000Z',
          policyFingerprint: fp);

  test('saves, reads by date, finds the latest earlier day, replaces', () {
    final store = ContrastStateStore(db);
    expect(store.forDate('c1', '2027-01-12'), isNull);
    store.save('c1', rec('2027-01-10', 30));
    store.save('c1', rec('2027-01-12', 25));
    expect(store.forDate('c1', '2027-01-12')!.state.fellowContrastPercent, 25);
    expect(store.forDate('c1', '2027-01-11'), isNull);
    final before = store.latestBefore('c1', '2027-01-12')!;
    expect(before.state.date, '2027-01-10');
    expect(before.policyFingerprint, 'ramp;a=1');
    expect(before.evaluatedAt, '2027-01-10T08:00:00.000Z');
    expect(store.latestBefore('c1', '2027-01-10'), isNull);
    store.save('c1', rec('2027-01-12', 20, fp: 'ramp;a=2'));
    final again = store.forDate('c1', '2027-01-12')!;
    expect(again.state.fellowContrastPercent, 20);
    expect(again.policyFingerprint, 'ramp;a=2');
  });
}
