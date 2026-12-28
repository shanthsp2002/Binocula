/// Display modes: registration rules, encoder parsing and the Kernel
/// dropping a disabled feature's mode.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_kit/binocula_kit.dart';
import 'package:test/test.dart';

const String fp =
    '3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855e';

final class FixedEncoder implements DisplayModeEncoder {
  FixedEncoder(this.mode, this.json, {this.throws = false});
  @override
  final String mode;
  final Map<String, Object?> json;
  final bool throws;
  @override
  Map<String, Object?> encoderParams(EncoderRequest request) =>
      throws ? throw StateError('screen too small') : json;
}

final class ModeFeature implements Feature {
  ModeFeature(this.id, this.encoder, {this.declare = true});
  final String id;
  final DisplayModeEncoder encoder;
  final bool declare;
  @override
  FeatureManifest get manifest => FeatureManifest(
        id: id,
        version: '0.1.0',
        kitRange: '^1.0.0',
        displayName: id,
        description: id,
        extensionPoints:
            declare ? {ExtensionPoint.displayMode} : const <ExtensionPoint>{},
        publishes: const {},
        subscribes: const {},
        stages: const {},
        capabilitiesProvided: const {},
        capabilitiesRequired: const {},
        declaresNetwork: false,
        declaresCamera: false,
        storesPersonalData: false,
        childFacing: false,
        schemaVersion: 1,
      );
  @override
  Future<void> migrate(int? from, FeatureStore store) async {}
  @override
  void register(FeatureRegistry registry, FeatureContext context) =>
      registry.addDisplayMode(encoder);
  @override
  Future<void> dispose() async {}
}

const request = EncoderRequest(
    viewportWidthPx: 2532,
    viewportHeightPx: 1170,
    pxPerCm: 181.1,
    amblyopicEye: 'left');

void main() {
  group('EncoderParams.fromJson', () {
    test('parses both encoders and refuses the unknown', () {
      final a = EncoderParams.fromJson({
        'type': 'anaglyph',
        'amblyopicChannel': 'cyan',
      }) as AnaglyphParams;
      expect(a.amblyopicChannel, 'cyan');
      expect(a.calibrationMatrix, AnaglyphParams.identityMatrix);
      final s = EncoderParams.fromJson({
        'type': 'splitStereo',
        'ipdPx': 1100,
        'lensDistortion': [0.34, 0.55]
      }) as SplitStereoParams;
      expect(s.ipdPx, 1100);
      expect(s.lensDistortion, [0.34, 0.55]);
      expect(() => EncoderParams.fromJson({'type': 'hologram'}),
          throwsFormatException);
      expect(() => EncoderParams.fromJson({'type': 'splitStereo', 'ipdPx': 1}),
          throwsFormatException);
    });
  });

  group('DisplayModeRegistry', () {
    test('serves a registered mode, refuses others, drops by owner', () {
      final r = DisplayModeRegistry();
      expect(r.modes, ['anaglyph']);
      expect(r.encoderFor('splitStereo', request), isNull);
      r.add(
          'f8',
          FixedEncoder('splitStereo', {
            'type': 'splitStereo',
            'ipdPx': 1100,
            'lensDistortion': [0, 0]
          }));
      expect(r.modes, ['anaglyph', 'splitStereo']);
      expect(r.ownerOf('splitStereo'), 'f8');
      expect(r.encoderFor('splitStereo', request), isA<SplitStereoParams>());
      expect(
          () => r.add('f9', FixedEncoder('splitStereo', {})), throwsStateError);
      expect(
          () => r.add('f9', FixedEncoder('anaglyph', {})), throwsArgumentError);
      expect(
          () => r.add('f9', FixedEncoder('hologram', {})), throwsArgumentError);
      // An encoder that refuses the screen, or lies about its type, yields
      // null so the shell falls back to anaglyph.
      r.add('f8', FixedEncoder('splitStereo', {}, throws: true));
      expect(r.encoderFor('splitStereo', request), isNull);
      r.add(
          'f8',
          FixedEncoder('splitStereo', {
            'type': 'anaglyph',
            'amblyopicChannel': 'red',
          }));
      expect(r.encoderFor('splitStereo', request), isNull);
      r.removeOwner('f8');
      expect(r.modes, ['anaglyph']);
    });
  });

  group('Kernel', () {
    late CoreDatabase db;
    late Ledger ledger;
    late FakeClock clock;

    setUp(() async {
      db = CoreDatabase.open(':memory:', migrations: coreMigrations);
      clock = FakeClock(wall: DateTime.utc(2027, 1, 12, 15), mono: 100000);
      ledger = Ledger(db, InMemoryKeyStore(), clock, installKeyFingerprint: fp);
      await ledger.open();
    });

    tearDown(() => db.close());

    Kernel kernel() => Kernel(
        database: db,
        ledger: ledger,
        clock: clock,
        validator: const PermissiveValidator());

    final good = {
      'type': 'splitStereo',
      'ipdPx': 1100,
      'lensDistortion': [0, 0]
    };

    test('a feature mode is served until the feature is disabled', () async {
      final k = kernel();
      await k
          .loadFeatures([ModeFeature('f8', FixedEncoder('splitStereo', good))]);
      expect(k.displayModes.modes, ['anaglyph', 'splitStereo']);
      expect(k.displayModes.encoderFor('splitStereo', request), isNotNull);
      k.setKillSwitch('f8', enabled: false);
      expect(k.displayModes.modes, ['anaglyph']);
      await k.shutdown();
    });

    test('undeclared, duplicate or unknown modes disable the feature',
        () async {
      final k = kernel();
      await k.loadFeatures([
        ModeFeature('f8', FixedEncoder('splitStereo', good)),
        ModeFeature('f9', FixedEncoder('splitStereo', good)),
        ModeFeature('f10', FixedEncoder('hologram', good)),
        ModeFeature('f11', FixedEncoder('splitStereo', good), declare: false),
      ]);
      expect(k.featureById('f8')!.status, FeatureStatus.enabled);
      expect(k.featureById('f9')!.disableReason, DisableReason.registerFailed);
      expect(k.featureById('f10')!.disableReason, DisableReason.registerFailed);
      expect(k.featureById('f11')!.disableReason,
          DisableReason.undeclaredExtension);
      expect(k.displayModes.ownerOf('splitStereo'), 'f8');
      await k.shutdown();
    });
  });
}
