/// Game definitions and the construction rule that makes them binocular
/// (requirement D6): every game splits the elements a player needs across
/// the two eyes, so no eye alone can win. The amblyopic eye sees its
/// elements at full contrast; the fellow eye sees its elements at the
/// Core's current fellow-eye contrast, exactly as video does.
library;

/// Which eye an element is drawn to.
enum ElementEye {
  /// Full contrast, the weak eye.
  amblyopic,

  /// At the Core's fellow-eye contrast.
  fellow,

  /// Both eyes; decoration only, never something the player needs.
  both,
}

/// One kind of thing on screen.
final class GameElement {
  /// Creates an element.
  const GameElement({
    required this.role,
    required this.eye,
    required this.essential,
    this.sizeDeg = 2.0,
  });

  /// What it is (`target`, `cursor`, `hazard`, `background`).
  final String role;

  /// Which eye draws it.
  final ElementEye eye;

  /// The player cannot succeed without seeing it.
  final bool essential;

  /// Nominal size in degrees of visual angle at difficulty 1; the Core's
  /// geometry converts it to pixels for the screen and distance.
  final double sizeDeg;

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'role': role,
        'eye': eye.name,
        'essential': essential,
        'sizeDeg': sizeDeg,
      };
}

/// Whether a game has been shown to work (D6: separate efficacy plan).
enum EfficacyStatus {
  /// Built to the construction rule, not yet studied.
  unvalidated,

  /// Studied with a result on file.
  validated,
}

/// One mini-game.
final class GameSpec {
  /// Creates a spec.
  const GameSpec({
    required this.id,
    required this.name,
    required this.minAgeYears,
    required this.roundSeconds,
    required this.elements,
    this.efficacy = EfficacyStatus.unvalidated,
  });

  /// Stable id.
  final String id;

  /// Shown to the child.
  final String name;

  /// Youngest age offered (D6: seven and up).
  final int minAgeYears;

  /// Length of one round.
  final int roundSeconds;

  /// Everything drawn.
  final List<GameElement> elements;

  /// Efficacy status.
  final EfficacyStatus efficacy;

  /// Elements drawn to [eye].
  List<GameElement> forEye(ElementEye eye) =>
      elements.where((e) => e.eye == eye).toList();

  /// JSON form.
  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'minAgeYears': minAgeYears,
        'roundSeconds': roundSeconds,
        'elements': elements.map((e) => e.toJson()).toList(),
        'efficacy': efficacy.name,
      };
}

/// Why a spec fails the construction rule.
enum ConstructionFault {
  /// Nothing essential is drawn to the amblyopic eye: the fellow eye alone
  /// could play.
  amblyopicEyeNotNeeded,

  /// Nothing essential is drawn to the fellow eye: the amblyopic eye alone
  /// could play (and the game would not train combination).
  fellowEyeNotNeeded,

  /// An essential element is shown to both eyes, which lets one eye play.
  essentialShownToBoth,

  /// Offered below seven years.
  belowMinimumAge,
}

/// Checks the binocular construction rule. Empty means the game cannot be
/// won with either eye alone.
List<ConstructionFault> checkConstruction(GameSpec spec) {
  final faults = <ConstructionFault>[];
  if (!spec.elements.any((e) => e.essential && e.eye == ElementEye.amblyopic)) {
    faults.add(ConstructionFault.amblyopicEyeNotNeeded);
  }
  if (!spec.elements.any((e) => e.essential && e.eye == ElementEye.fellow)) {
    faults.add(ConstructionFault.fellowEyeNotNeeded);
  }
  if (spec.elements.any((e) => e.essential && e.eye == ElementEye.both)) {
    faults.add(ConstructionFault.essentialShownToBoth);
  }
  if (spec.minAgeYears < gamesMinAgeYears) {
    faults.add(ConstructionFault.belowMinimumAge);
  }
  return faults;
}

/// Games are for seven and up (D6).
const int gamesMinAgeYears = 7;

/// The built-in games. Each passes [checkConstruction]; the test suite
/// holds them to it.
const List<GameSpec> builtInGames = [
  GameSpec(
    id: 'balloon_pop',
    name: 'Balloon Pop',
    minAgeYears: 7,
    roundSeconds: 45,
    elements: [
      GameElement(
          role: 'target',
          eye: ElementEye.amblyopic,
          essential: true,
          sizeDeg: 3.0),
      GameElement(
          role: 'cursor',
          eye: ElementEye.fellow,
          essential: true,
          sizeDeg: 1.5),
      GameElement(
          role: 'hazard',
          eye: ElementEye.fellow,
          essential: true,
          sizeDeg: 2.5),
      GameElement(
          role: 'background',
          eye: ElementEye.both,
          essential: false,
          sizeDeg: 0),
    ],
  ),
  GameSpec(
    id: 'star_path',
    name: 'Star Path',
    minAgeYears: 7,
    roundSeconds: 60,
    elements: [
      GameElement(
          role: 'target',
          eye: ElementEye.amblyopic,
          essential: true,
          sizeDeg: 2.0),
      GameElement(
          role: 'path', eye: ElementEye.fellow, essential: true, sizeDeg: 4.0),
      GameElement(
          role: 'cursor',
          eye: ElementEye.amblyopic,
          essential: true,
          sizeDeg: 1.5),
      GameElement(
          role: 'background',
          eye: ElementEye.both,
          essential: false,
          sizeDeg: 0),
    ],
  ),
  GameSpec(
    id: 'fish_feed',
    name: 'Fish Feed',
    minAgeYears: 7,
    roundSeconds: 45,
    elements: [
      GameElement(
          role: 'target',
          eye: ElementEye.amblyopic,
          essential: true,
          sizeDeg: 2.5),
      GameElement(
          role: 'cursor',
          eye: ElementEye.fellow,
          essential: true,
          sizeDeg: 1.5),
      GameElement(
          role: 'background',
          eye: ElementEye.both,
          essential: false,
          sizeDeg: 0),
    ],
  ),
];

/// The game with [id], or null.
GameSpec? gameById(String id) =>
    builtInGames.where((g) => g.id == id).firstOrNull;
