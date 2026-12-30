/// F1's wizard: the parent, wearing the glasses, taps the faintest visible
/// patches, checks the correction, sets brightness, matches the outline to
/// a bank card and sees the viewing distance. Every word and rule comes
/// from the shell's [CalibrationWizard] and [CardOutline]; this file only
/// draws them and forwards taps to F1's [CalibrationFlow].
library;

import 'package:binocula_kit/binocula_kit.dart' show FilterColor;
import 'package:binocula_shell/binocula_shell.dart';
import 'package:f1_calibration/f1_calibration.dart';
import 'package:material_ui/material_ui.dart';

import '../../services.dart';
import '../theme.dart';

/// The calibration wizard. Pops `true` when a calibration was saved.
class CalibrationScreen extends StatefulWidget {
  /// Creates the screen.
  const CalibrationScreen({required this.services, super.key});

  /// The services.
  final AppServices services;

  @override
  State<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState extends State<CalibrationScreen> {
  late final CalibrationFlow _flow = widget.services.startCalibration();
  late final CalibrationWizard _wizard = CalibrationWizard(_flow);
  late final CardOutline _outline =
      CardOutline(platformPxPerCm: _flow.inputs.platformPxPerCm);
  late double _brightness = _flow.inputs.defaultBrightnessFraction;
  String? _cardError;
  bool _saving = false;

  /// Runs [change] on the flow and redraws.
  void _apply(void Function() change) => setState(change);

  Future<void> _finish() async {
    setState(() => _saving = true);
    await widget.services.completeCalibration(_flow);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_wizard.title)),
      body: Column(
        children: [
          LinearProgressIndicator(
              key: const Key('calibration-progress'),
              value: _wizard.progress,
              color: kPrimary),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(_wizard.instruction,
                    key: const Key('calibration-instruction'),
                    style: Theme.of(context).textTheme.bodyLarge),
                if (_wizard.warning case final w?)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(w,
                        key: const Key('calibration-warning'),
                        style: const TextStyle(color: Colors.deepOrange)),
                  ),
                const SizedBox(height: 16),
                if (_saving)
                  const Center(child: CircularProgressIndicator())
                else
                  _stepBody(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepBody(BuildContext context) => switch (_flow.step) {
        CalibrationStep.chooseGlasses => _glasses(),
        CalibrationStep.brightness => _brightnessStep(),
        CalibrationStep.screenSize => _screenSize(context),
        CalibrationStep.distance => _distance(),
        CalibrationStep.done => const SizedBox.shrink(),
        _ => _patches(),
      };

  Widget _glasses() => Column(
        children: [
          for (final g in glassesCatalogue)
            Card(
              child: ListTile(
                key: Key('glasses-${g.id}'),
                minTileHeight: kTouchTarget,
                leading: _GlassesIcon(g),
                title: Text(g.displayName),
                onTap: () => _apply(() => _flow.chooseGlasses(g.id)),
              ),
            ),
        ],
      );

  Widget _patches() {
    final colors = _flow.patchColors();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: Colors.black,
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < colors.length; i++)
                GestureDetector(
                  key: Key('patch-$i'),
                  onTap: () => _apply(() => _flow.submitPatch(i)),
                  child: Container(
                    width: kTouchTarget,
                    height: kTouchTarget,
                    color: Color.fromRGBO(
                        (colors[i][0] * 255).round(),
                        (colors[i][1] * 255).round(),
                        (colors[i][2] * 255).round(),
                        1),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.tonal(
          key: const Key('patch-none'),
          onPressed: () => _apply(() => _flow.submitPatch(null)),
          child: const Text('None'),
        ),
        if (_wizard.canSkipVerification)
          TextButton(
            key: const Key('skip-verify'),
            onPressed: () => _apply(_flow.skipVerification),
            child: const Text('Skip the check'),
          ),
      ],
    );
  }

  Widget _brightnessStep() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${(_brightness * 100).round()}%',
              key: const Key('brightness-value'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 32)),
          Slider(
            key: const Key('brightness-slider'),
            value: _brightness,
            min: minBrightnessFraction,
            max: 1,
            onChanged: (v) => setState(() => _brightness = v),
          ),
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('brightness-keep'),
            onPressed: () => _apply(() => _flow.submitBrightness(null)),
            child: const Text('Use the suggested brightness'),
          ),
          TextButton(
            key: const Key('brightness-next'),
            onPressed: () => _apply(() => _flow.submitBrightness(_brightness)),
            child: const Text('Use this brightness'),
          ),
        ],
      );

  Widget _screenSize(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final step = _outline.widthPx * 0.01;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: GestureDetector(
            key: const Key('card-outline'),
            onHorizontalDragUpdate: (d) =>
                _apply(() => _outline.resize(d.delta.dx * dpr)),
            child: Container(
              width: _outline.widthPx / dpr,
              height: _outline.heightPx / dpr,
              decoration: BoxDecoration(
                border: Border.all(color: kPrimary, width: 3),
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: const Text('bank card', style: TextStyle(color: kInk)),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton.filledTonal(
              key: const Key('card-narrower'),
              iconSize: 32,
              onPressed: () => _apply(() => _outline.resize(-step)),
              icon: const Icon(Icons.remove),
            ),
            const SizedBox(width: 24),
            IconButton.filledTonal(
              key: const Key('card-wider'),
              iconSize: 32,
              onPressed: () => _apply(() => _outline.resize(step)),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          _outline.confirmsPlatform
              ? 'Matches what the device reports'
              : '${(_outline.deviation * 100).round()}% off what the device reports',
          key: const Key('card-deviation'),
          textAlign: TextAlign.center,
        ),
        if (_cardError case final e?)
          Text(e,
              key: const Key('card-error'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.deepOrange)),
        const SizedBox(height: 8),
        FilledButton(
          key: const Key('card-done'),
          onPressed: () => _apply(() {
            try {
              _flow.submitScreenOutline(_outline.widthPx);
              _cardError = null;
            } on ArgumentError {
              _cardError = 'That does not look like a card. Try again.';
            }
          }),
          child: const Text('It matches'),
        ),
      ],
    );
  }

  Widget _distance() => Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.face, size: 72, color: kAccent),
              Container(
                width: 120,
                height: 3,
                margin: const EdgeInsets.symmetric(horizontal: 8),
                color: kInk,
              ),
              const Icon(Icons.smartphone, size: 72, color: kPrimary),
            ],
          ),
          Text('${_flow.inputs.targetDistanceCm.round()} cm',
              key: const Key('distance-value'),
              style: const TextStyle(fontSize: 32)),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('distance-ok'),
            onPressed: () {
              _flow.acknowledgeDistance();
              _finish();
            },
            child: const Text('Got it'),
          ),
        ],
      );
}

/// Two coloured lenses for a catalogue entry.
class _GlassesIcon extends StatelessWidget {
  const _GlassesIcon(this.model);

  final GlassesModel model;

  static Color _of(FilterColor f) => switch (f) {
        FilterColor.red => const Color(0xFFE53935),
        FilterColor.cyan => const Color(0xFF26C6DA),
        FilterColor.blue => const Color(0xFF1E88E5),
      };

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(radius: 12, backgroundColor: _of(model.leftFilter)),
          const SizedBox(width: 4),
          CircleAvatar(radius: 12, backgroundColor: _of(model.rightFilter)),
        ],
      );
}
