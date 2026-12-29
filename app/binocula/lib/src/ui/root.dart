/// The first screen: child setup on first run, else the child's start
/// screen. Everything for parents sits behind the PIN from there.
library;

import 'package:material_ui/material_ui.dart';

import '../services.dart';
import 'child/start_screen.dart';
import 'parent/child_setup_screen.dart';
import 'theme.dart';

/// The app widget.
class BinoculaApp extends StatelessWidget {
  /// Creates the app over [services].
  const BinoculaApp({required this.services, super.key});

  /// The services.
  final AppServices services;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Binocula',
        theme: binoculaTheme(),
        home: RootScreen(services: services),
      );
}

/// Chooses between first-run setup and the start screen.
class RootScreen extends StatefulWidget {
  /// Creates the root.
  const RootScreen({required this.services, super.key});

  /// The services.
  final AppServices services;

  @override
  State<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> {
  @override
  Widget build(BuildContext context) => widget.services.child == null
      ? ChildSetupScreen(
          services: widget.services,
          firstRun: true,
          onSaved: () => setState(() {}),
        )
      : StartScreen(services: widget.services);
}
