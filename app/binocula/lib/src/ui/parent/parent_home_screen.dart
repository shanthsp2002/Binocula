/// The parent's home (plan, workstream D): today's minutes, why Play is
/// unavailable if it is, and the way to everything else. F2's dashboard
/// draws the week when the feature is on; the Core's summary stands in
/// otherwise.
library;

import 'package:binocula_shell/binocula_shell.dart';
import 'package:f2_parent_home/f2_parent_home.dart';
import 'package:material_ui/material_ui.dart';

import '../../services.dart';
import '../theme.dart';
import 'child_setup_screen.dart';
import 'features_screen.dart';
import 'library_screen.dart';
import 'prescription_screen.dart';

/// Summary and navigation for the parent.
class ParentHomeScreen extends StatefulWidget {
  /// Creates the screen.
  const ParentHomeScreen({required this.services, super.key});

  /// The services.
  final AppServices services;

  @override
  State<ParentHomeScreen> createState() => _ParentHomeScreenState();
}

class _ParentHomeScreenState extends State<ParentHomeScreen> {
  StartState? _state;
  DashboardSnapshot? _dashboard;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final state = await widget.services.startState();
    DashboardSnapshot? dash;
    final f2 = widget.services.features?.f2;
    if (f2 != null && widget.services.featureOn('f2_parent_home')) {
      dash = await f2.dashboard(widget.services.today());
    }
    if (!mounted) return;
    setState(() {
      _state = state;
      _dashboard = dash;
    });
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    await _load();
  }

  String _words(StartBlocker b) => switch (b) {
        StartBlocker.noPrescription =>
          'No prescription yet. Enter one below or pair with your clinic.',
        StartBlocker.prescriptionNotValidToday =>
          'The prescription does not cover today.',
        StartBlocker.followUpOverdue =>
          'A follow-up visit is overdue. Therapy pauses until it is recorded.',
        StartBlocker.safetyPauseOpen =>
          'Therapy is paused for safety. See Features for details.',
        StartBlocker.deviceNotAllowed =>
          'This device cannot run therapy (screen too small or no viewing distance).',
        StartBlocker.doneForToday => 'Today\'s dose is complete.',
      };

  @override
  Widget build(BuildContext context) {
    final s = widget.services;
    final state = _state;
    final text = Theme.of(context).textTheme;
    final child = s.child!;
    return Scaffold(
      appBar: AppBar(title: Text('${child.nickname}\'s therapy')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (state == null)
            const Center(child: CircularProgressIndicator())
          else ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    ProgressRing(
                      fraction: state.ringFraction,
                      size: 96,
                      strokeWidth: 8,
                      color: state.doneForToday ? kDone : kPrimary,
                      child: Text('${state.minutesDone}',
                          key: const Key('today-minutes'),
                          style: text.headlineSmall),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              state.minutesPrescribed == 0
                                  ? 'No prescription'
                                  : '${state.minutesDone} of ${state.minutesPrescribed} minutes today',
                              style: text.titleMedium),
                          if (_dashboard != null) ...[
                            const SizedBox(height: 4),
                            Text(
                                '${_dashboard!.weekMinutes} of ${_dashboard!.weeklyTargetMinutes} minutes this week, '
                                'streak ${_dashboard!.streakDays} days',
                                style: text.bodyMedium),
                          ],
                          for (final b in state.blockers)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(_words(b),
                                  key: Key('blocker-${b.name}'),
                                  style: text.bodyMedium?.copyWith(
                                      color: b == StartBlocker.doneForToday
                                          ? kDone
                                          : Colors.orange[900])),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_dashboard != null) _WeekBars(snapshot: _dashboard!),
          ],
          const SizedBox(height: 16),
          _Nav(
            key: const Key('nav-prescription'),
            icon: Icons.medical_information_outlined,
            label: 'Prescription',
            onTap: () => _open(PrescriptionScreen(services: s)),
          ),
          _Nav(
            key: const Key('nav-library'),
            icon: Icons.video_library_outlined,
            label: 'Shows',
            onTap: () => _open(LibraryScreen(services: s)),
          ),
          _Nav(
            key: const Key('nav-child'),
            icon: Icons.child_care,
            label: 'Child',
            onTap: () => _open(
                ChildSetupScreen(services: s, onSaved: () {}, firstRun: false)),
          ),
          _Nav(
            key: const Key('nav-features'),
            icon: Icons.extension_outlined,
            label: 'Features and status',
            onTap: () => _open(FeaturesScreen(services: s)),
          ),
        ],
      ),
    );
  }
}

class _Nav extends StatelessWidget {
  const _Nav(
      {required this.icon,
      required this.label,
      required this.onTap,
      super.key});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          minTileHeight: kTouchTarget,
          leading: Icon(icon, size: 32, color: kPrimary),
          title: Text(label),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
      );
}

/// Seven bars, one per day, against the daily target.
class _WeekBars extends StatelessWidget {
  const _WeekBars({required this.snapshot});

  final DashboardSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final target = snapshot.dailyTargetMinutes;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SizedBox(
          height: 96,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final d in snapshot.last7Days)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Semantics(
                      label: '${d.date}: ${d.attentiveMinutes} minutes',
                      child: FractionallySizedBox(
                        heightFactor: target == 0
                            ? 0
                            : (d.attentiveMinutes / target).clamp(0.05, 1.0),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color:
                                d.attentiveMinutes >= target ? kDone : kPrimary,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
