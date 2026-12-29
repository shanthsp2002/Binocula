/// The local prescription form (plan, workstream D) over the shell's
/// [LocalPrescriptionDraft]. A clinician's prescription is shown read-only.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:binocula_shell/binocula_shell.dart';
import 'package:material_ui/material_ui.dart';

import '../../services.dart';
import '../theme.dart';

/// Dose, blocks and starting contrast.
class PrescriptionScreen extends StatefulWidget {
  /// Creates the screen.
  const PrescriptionScreen({required this.services, super.key});

  /// The services.
  final AppServices services;

  @override
  State<PrescriptionScreen> createState() => _PrescriptionScreenState();
}

class _PrescriptionScreenState extends State<PrescriptionScreen> {
  late LocalPrescriptionDraft _draft;
  Prescription? _current;

  @override
  void initState() {
    super.initState();
    _current = widget.services.currentPrescription();
    final rx = _current;
    _draft = rx == null
        ? LocalPrescriptionDraft.forAge(widget.services.childAgeYears ?? 7)
        : LocalPrescriptionDraft(
            dailyMinutes: rx.dailyMinutes,
            daysPerWeek: rx.daysPerWeek,
            courseWeeks: rx.courseWeeks,
            minBlockMinutes: rx.minBlockMinutes,
            maxBlockMinutes: rx.maxBlockMinutes,
            startPercent: switch (rx.contrastPolicy) {
              RampPolicy(:final startPercent) => startPercent,
              FixedPolicy(:final percent) => percent,
            },
            fixationBlur: rx.fixationBlur != null);
  }

  void _save() {
    final s = widget.services;
    final rx = _draft.toPrescription(
        id: s.newId(),
        childId: s.child!.id,
        validFrom: s.today(),
        geometry: s.runtime.therapyGeometry);
    s.savePrescription(rx);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final locked = _current?.clinicianLocked ?? false;
    final errors = _draft.validate();
    final text = Theme.of(context).textTheme;
    void set(LocalPrescriptionDraft d) => setState(() => _draft = d);
    return Scaffold(
      appBar: AppBar(title: const Text('Prescription')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (locked)
            Card(
              color: kPrimary.withValues(alpha: 0.08),
              child: const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                    'Set by your clinic. Changes come through the clinic.'),
              ),
            )
          else
            Text(
                'Follow your eye doctor\'s instructions. These are the usual '
                'values for home use.',
                style: text.bodyMedium),
          const SizedBox(height: 8),
          IgnorePointer(
            ignoring: locked,
            child: Column(
              children: [
                NumberStepper(
                    label: 'Minutes a day',
                    value: _draft.dailyMinutes,
                    min: minDailyMinutes,
                    max: maxDailyMinutes,
                    step: 5,
                    onChanged: (v) => set(_draft.copyWith(dailyMinutes: v))),
                NumberStepper(
                    label: 'Days a week',
                    value: _draft.daysPerWeek,
                    min: 1,
                    max: 7,
                    onChanged: (v) => set(_draft.copyWith(daysPerWeek: v))),
                NumberStepper(
                    label: 'Weeks',
                    value: _draft.courseWeeks,
                    min: 1,
                    max: 52,
                    onChanged: (v) => set(_draft.copyWith(courseWeeks: v))),
                NumberStepper(
                    label: 'Shortest block',
                    value: _draft.minBlockMinutes,
                    min: minBlockMinutesAllowed,
                    max: maxBlockMinutesAllowed,
                    step: 5,
                    unit: ' min',
                    onChanged: (v) => set(_draft.copyWith(minBlockMinutes: v))),
                NumberStepper(
                    label: 'Longest block',
                    value: _draft.maxBlockMinutes,
                    min: minBlockMinutesAllowed,
                    max: maxBlockMinutesAllowed,
                    step: 5,
                    unit: ' min',
                    onChanged: (v) => set(_draft.copyWith(maxBlockMinutes: v))),
                NumberStepper(
                    label: 'Starting contrast',
                    value: _draft.startPercent.round(),
                    min: minStartPercent.round(),
                    max: maxStartPercent.round(),
                    step: 5,
                    unit: '%',
                    onChanged: (v) =>
                        set(_draft.copyWith(startPercent: v.toDouble()))),
                SwitchListTile(
                  key: const Key('blur-switch'),
                  title: const Text('Gentle blur where the strong eye looks'),
                  subtitle:
                      const Text('Used only when the camera feature is on'),
                  value: _draft.fixationBlur,
                  onChanged: (v) => set(_draft.copyWith(fixationBlur: v)),
                ),
              ],
            ),
          ),
          for (final e in errors)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_words(e),
                  key: Key('rx-error-${e.name}'),
                  style: text.bodyMedium?.copyWith(color: Colors.red[700])),
            ),
          const SizedBox(height: 16),
          if (!locked)
            FilledButton.icon(
              key: const Key('save-prescription'),
              onPressed: errors.isEmpty ? _save : null,
              icon: const Icon(Icons.check),
              label: const Text('Save'),
            ),
        ],
      ),
    );
  }

  String _words(PrescriptionDraftError e) => switch (e) {
        PrescriptionDraftError.dailyMinutesOutOfRange =>
          'Minutes a day must be $minDailyMinutes to $maxDailyMinutes.',
        PrescriptionDraftError.daysPerWeekOutOfRange =>
          'Days a week must be 1 to 7.',
        PrescriptionDraftError.courseWeeksOutOfRange =>
          'Weeks must be 1 to 52.',
        PrescriptionDraftError.blockBoundsInvalid =>
          'Blocks must be $minBlockMinutesAllowed to $maxBlockMinutesAllowed minutes, shortest first.',
        PrescriptionDraftError.blocksExceedDay =>
          'The shortest block is longer than the whole day.',
        PrescriptionDraftError.startPercentOutOfRange =>
          'Starting contrast must be ${minStartPercent.round()} to ${maxStartPercent.round()} percent.',
      };
}
