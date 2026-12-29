/// The finish moment (design 5.10 "End": cheerful finish, back to the
/// parent; design 8 principle 5: celebrates finishing, never nags). F3's
/// stickers and F9's card slot in here later.
library;

import 'package:binocula_core/binocula_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../services.dart';
import '../theme.dart';

/// Cheerful end of a block.
class FinishScreen extends StatelessWidget {
  /// Creates the screen.
  const FinishScreen(
      {required this.services,
      required this.attentiveMinutes,
      required this.reason,
      super.key});

  /// The services.
  final AppServices services;

  /// Attentive minutes in the block just ended.
  final int attentiveMinutes;

  /// Why the block ended.
  final EndReason reason;

  bool get _happy => switch (reason) {
        EndReason.completed ||
        EndReason.childStopped ||
        EndReason.parentStopped =>
          true,
        _ => false,
      };

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_happy ? Icons.celebration : Icons.nightlight_round,
                  size: 120, color: _happy ? kAccent : kPrimary),
              const SizedBox(height: 16),
              Text(_happy ? 'Well done!' : 'See you soon',
                  key: const Key('finish-title'), style: text.displaySmall),
              const SizedBox(height: 8),
              Text('$attentiveMinutes minutes', style: text.titleLarge),
              const SizedBox(height: 32),
              BigRoundButton(
                key: const Key('finish-home'),
                icon: Icons.home_rounded,
                label: 'Home',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
