/// Features and their state, the column the plan calls Settings
/// (workstream D): each feature's status now, with its own slot to come.
library;

import 'package:material_ui/material_ui.dart';

import '../../services.dart';
import '../theme.dart';

/// Every loaded feature and its Kernel status.
class FeaturesScreen extends StatelessWidget {
  /// Creates the screen.
  const FeaturesScreen({required this.services, super.key});

  /// The services.
  final AppServices services;

  @override
  Widget build(BuildContext context) {
    final rt = services.runtime;
    return Scaffold(
      appBar: AppBar(title: const Text('Features and status')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              minTileHeight: kTouchTarget,
              leading: const Icon(Icons.phone_android, color: kPrimary),
              title: const Text('This device'),
              subtitle: Text(
                  '${rt.deviceGeometry.deviceId}, ${rt.deviceGeometry.source.name}, '
                  'therapy ${rt.deviceGeometry.therapyAllowed ? 'allowed' : 'not allowed'}'),
            ),
          ),
          for (final f in rt.kernel.features)
            Card(
              child: ListTile(
                key: Key('feature-${f.id}'),
                minTileHeight: kTouchTarget,
                leading: Icon(
                    f.status.name == 'enabled'
                        ? Icons.check_circle_outline
                        : Icons.pause_circle_outline,
                    color: f.status.name == 'enabled' ? kDone : Colors.grey),
                title: Text(f.manifest?.displayName ?? f.id),
                subtitle: Text(f.manifest?.description ?? f.status.name),
              ),
            ),
        ],
      ),
    );
  }
}
