/// The binocular construction rule and the built-in games.
library;

import 'package:f9_games/f9_games.dart';
import 'package:test/test.dart';

GameSpec spec(List<GameElement> elements, {int minAge = 7}) => GameSpec(
    id: 't',
    name: 't',
    minAgeYears: minAge,
    roundSeconds: 30,
    elements: elements);

void main() {
  test('every built-in game needs both eyes and is for seven and up', () {
    expect(builtInGames, isNotEmpty);
    for (final g in builtInGames) {
      expect(checkConstruction(g), isEmpty, reason: g.id);
      expect(g.minAgeYears, greaterThanOrEqualTo(gamesMinAgeYears));
      expect(g.efficacy, EfficacyStatus.unvalidated,
          reason: 'no study has reported yet');
      expect(g.forEye(ElementEye.amblyopic), isNotEmpty);
      expect(g.forEye(ElementEye.fellow), isNotEmpty);
      expect(g.toJson()['id'], g.id);
    }
    expect(gameById('balloon_pop')!.name, 'Balloon Pop');
    expect(gameById('nope'), isNull);
  });

  test('a game one eye could win fails the rule', () {
    // Everything essential on the amblyopic eye: the fellow eye is idle.
    expect(
        checkConstruction(spec(const [
          GameElement(
              role: 'target', eye: ElementEye.amblyopic, essential: true),
          GameElement(
              role: 'cursor', eye: ElementEye.amblyopic, essential: true),
          GameElement(
              role: 'background', eye: ElementEye.both, essential: false),
        ])),
        [ConstructionFault.fellowEyeNotNeeded]);
    // Everything essential on the fellow eye: the weak eye is not trained.
    expect(
        checkConstruction(spec(const [
          GameElement(role: 'target', eye: ElementEye.fellow, essential: true),
          GameElement(
              role: 'decor', eye: ElementEye.amblyopic, essential: false),
        ])),
        [ConstructionFault.amblyopicEyeNotNeeded]);
    // An essential element shown to both eyes gives one eye a way in.
    expect(
        checkConstruction(spec(const [
          GameElement(
              role: 'target', eye: ElementEye.amblyopic, essential: true),
          GameElement(role: 'cursor', eye: ElementEye.fellow, essential: true),
          GameElement(role: 'exit', eye: ElementEye.both, essential: true),
        ])),
        [ConstructionFault.essentialShownToBoth]);
    expect(
        checkConstruction(spec(const [
          GameElement(
              role: 'target', eye: ElementEye.amblyopic, essential: true),
          GameElement(role: 'cursor', eye: ElementEye.fellow, essential: true),
        ], minAge: 5)),
        [ConstructionFault.belowMinimumAge]);
  });
}
