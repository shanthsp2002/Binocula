/// Parental controls.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:f7_content/f7_content.dart';
import 'package:test/test.dart';

ContentItem item(String id, AgeBand band) => ContentItem(
    id: id,
    title: id,
    durationMs: 1,
    ageBand: band,
    locator: const ContentLocator(kind: ContentLocatorKind.hls, uri: 'u'),
    sourceId: 'f7_content');

void main() {
  test('age bands default from age and filter upward', () {
    expect(AgeBand.defaultMaxFor(3), AgeBand.years3to5);
    expect(AgeBand.defaultMaxFor(4), AgeBand.years3to5);
    expect(AgeBand.defaultMaxFor(5), AgeBand.years5to7);
    expect(AgeBand.defaultMaxFor(7), AgeBand.years7to12);
    expect(AgeBand.defaultMaxFor(12), AgeBand.years7to12);
    const c = ParentalControls(maxAgeBand: AgeBand.years5to7, blocked: {'b'});
    expect(c.allows(item('a', AgeBand.years3to5)), isTrue);
    expect(c.allows(item('a', AgeBand.years5to7)), isTrue);
    expect(c.allows(item('a', AgeBand.years7to12)), isFalse);
    expect(c.allows(item('b', AgeBand.years3to5)), isFalse);
  });

  test('round-trips and tolerates missing fields', () {
    const c = ParentalControls(
        maxAgeBand: AgeBand.years7to12,
        blocked: {'z', 'a'},
        favourites: {'f'},
        offlineOnly: true);
    final back =
        ParentalControls.fromJson(c.toJson(), fallback: AgeBand.years3to5);
    expect(back.toJson(), c.toJson());
    expect(c.toJson()['blocked'], ['a', 'z']);
    final sparse =
        ParentalControls.fromJson(const {}, fallback: AgeBand.years5to7);
    expect(sparse.maxAgeBand, AgeBand.years5to7);
    expect(sparse.offlineOnly, isFalse);
    expect(c.copyWith(offlineOnly: false).favourites, {'f'});
  });
}
