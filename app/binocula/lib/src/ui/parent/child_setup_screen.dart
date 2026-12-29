/// The child profile form (plan, workstream D), over the shell's
/// [ChildDraft]. On first run it is the only screen; later it sits behind
/// the parent gate.
library;

import 'package:binocula_shell/binocula_shell.dart';
import 'package:material_ui/material_ui.dart';

import '../../services.dart';
import '../theme.dart';

/// Nickname, avatar, birth month and year, amblyopic eye.
class ChildSetupScreen extends StatefulWidget {
  /// Creates the screen; [onSaved] runs after the profile is stored.
  const ChildSetupScreen(
      {required this.services,
      required this.onSaved,
      this.firstRun = false,
      super.key});

  /// The services.
  final AppServices services;

  /// Called after saving.
  final VoidCallback onSaved;

  /// Whether this is the first run (no back button, welcome text).
  final bool firstRun;

  @override
  State<ChildSetupScreen> createState() => _ChildSetupScreenState();
}

class _ChildSetupScreenState extends State<ChildSetupScreen> {
  late ChildDraft _draft;
  late final TextEditingController _nickname;
  bool _saving = false;

  DateTime get _now => widget.services.runtime.config.clock.now();

  @override
  void initState() {
    super.initState();
    _draft = ChildDraft(birthMonth: 6, birthYear: _now.year - 6);
    _nickname = TextEditingController();
  }

  @override
  void dispose() {
    _nickname.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_draft.canSave(_now) || _saving) return;
    setState(() => _saving = true);
    final profile = _draft.toProfile(id: widget.services.newId(), now: _now);
    await widget.services.createChild(profile);
    if (!mounted) return;
    widget.onSaved();
    if (!widget.firstRun) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final errors = _draft.validate(_now);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.firstRun ? 'Welcome to Binocula' : 'Child'),
          automaticallyImplyLeading: !widget.firstRun),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (widget.firstRun)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                  'A few things about your child. Binocula keeps a nickname, '
                  'a picture and a birth month, nothing more.',
                  style: text.bodyLarge),
            ),
          TextField(
            key: const Key('nickname'),
            controller: _nickname,
            maxLength: maxNicknameLength,
            decoration: const InputDecoration(labelText: 'Nickname'),
            onChanged: (v) =>
                setState(() => _draft = _draft.copyWith(nickname: v)),
          ),
          const SizedBox(height: 16),
          Text('Pick a friend', style: text.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final id in avatarIds)
                Semantics(
                  selected: _draft.avatar == id,
                  child: InkWell(
                    key: Key('avatar-$id'),
                    customBorder: const CircleBorder(),
                    onTap: () =>
                        setState(() => _draft = _draft.copyWith(avatar: id)),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: _draft.avatar == id
                                ? kPrimary
                                : Colors.transparent,
                            width: 4),
                      ),
                      child: AvatarBadge(avatarId: id, size: kTouchTarget),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          NumberStepper(
              label: 'Birth month',
              value: _draft.birthMonth ?? 6,
              min: 1,
              max: 12,
              onChanged: (v) =>
                  setState(() => _draft = _draft.copyWith(birthMonth: v))),
          NumberStepper(
              label: 'Birth year',
              value: _draft.birthYear ?? _now.year - 6,
              min: _now.year - maxChildAgeYears,
              max: _now.year,
              onChanged: (v) =>
                  setState(() => _draft = _draft.copyWith(birthYear: v))),
          const SizedBox(height: 16),
          Text('Which eye is being treated?', style: text.titleMedium),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            key: const Key('eye'),
            segments: const [
              ButtonSegment(
                  value: 'left',
                  label: Text('Left eye'),
                  icon: Icon(Icons.arrow_back)),
              ButtonSegment(
                  value: 'right',
                  label: Text('Right eye'),
                  icon: Icon(Icons.arrow_forward)),
            ],
            selected: {if (_draft.amblyopicEye != null) _draft.amblyopicEye!},
            emptySelectionAllowed: true,
            onSelectionChanged: (s) => setState(() => _draft =
                _draft.copyWith(amblyopicEye: s.isEmpty ? null : s.first)),
          ),
          const SizedBox(height: 24),
          if (errors.contains(ChildDraftError.youngerThanDesignedFor))
            Text(
                'Binocula is designed for children aged 3 and up. '
                'Please follow your eye doctor\'s advice.',
                style: text.bodyMedium?.copyWith(color: Colors.orange[800])),
          const SizedBox(height: 8),
          FilledButton.icon(
            key: const Key('save-child'),
            onPressed: _draft.canSave(_now) && !_saving ? _save : null,
            icon: const Icon(Icons.check),
            label: Text(widget.firstRun ? 'Start' : 'Save'),
          ),
        ],
      ),
    );
  }
}
