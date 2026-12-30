/// Features and their state, the column the plan calls Settings
/// (workstream D): each feature's status now, with its own slot as its
/// view arrives. F1's slot is here: the calibration card and the wizard.
library;

import 'package:material_ui/material_ui.dart';

import '../../services.dart';
import '../theme.dart';
import 'calibration_screen.dart';

/// Every loaded feature and its Kernel status, with F1's calibration card.
class FeaturesScreen extends StatefulWidget {
  /// Creates the screen.
  const FeaturesScreen({required this.services, super.key});

  /// The services.
  final AppServices services;

  @override
  State<FeaturesScreen> createState() => _FeaturesScreenState();
}

class _FeaturesScreenState extends State<FeaturesScreen> {
  Future<void> _calibrate() async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => CalibrationScreen(services: widget.services)));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final rt = widget.services.runtime;
    final status = widget.services.calibrationStatus();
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
          if (status != null)
            Card(
              key: const Key('calibration-card'),
              child: ListTile(
                minTileHeight: kTouchTarget,
                leading: Icon(
                    status.calibrated && status.crosstalkAcceptable
                        ? Icons.visibility
                        : Icons.visibility_outlined,
                    color: !status.calibrated
                        ? Colors.grey
                        : status.crosstalkAcceptable
                            ? kDone
                            : Colors.deepOrange),
                title: const Text('Glasses and screen'),
                subtitle:
                    Text(status.summary, key: const Key('calibration-summary')),
                trailing: FilledButton(
                  key: const Key('calibrate'),
                  onPressed: _calibrate,
                  child: Text(status.calibrated ? 'Redo' : 'Calibrate'),
                ),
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
