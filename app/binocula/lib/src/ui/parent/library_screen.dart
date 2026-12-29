/// The parent's shows (plan, workstream D: content import through the
/// system file picker into the local library). F7's catalogue, when on,
/// appears in the same list because both feed the Kernel's catalogue.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../../services.dart';
import '../theme.dart';

/// List and import.
class LibraryScreen extends StatefulWidget {
  /// Creates the screen.
  const LibraryScreen({required this.services, super.key});

  /// The services.
  final AppServices services;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  List<ContentItem>? _items;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await widget.services.allContent();
    if (mounted) setState(() => _items = items);
  }

  Future<void> _import() async {
    try {
      final item = await widget.services.importVideo();
      if (!mounted) return;
      setState(() => _notice = item == null ? null : 'Added ${item.title}');
      await _load();
    } on UnimplementedError {
      if (mounted) {
        setState(
            () => _notice = 'Importing is not available on this build yet.');
      }
    }
  }

  Future<void> _remove(ContentItem item) async {
    await widget.services.runtime.localContent.remove(item.id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      appBar: AppBar(title: const Text('Shows')),
      body: items == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_notice != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(_notice!, key: const Key('library-notice')),
                  ),
                FilledButton.icon(
                  key: const Key('import-video'),
                  onPressed: _import,
                  icon: const Icon(Icons.add),
                  label: const Text('Add a show from this device'),
                ),
                const SizedBox(height: 16),
                if (items.isEmpty)
                  const Text('No shows yet. Add one your child loves.')
                else
                  for (final item in items)
                    Card(
                      child: ListTile(
                        key: Key('library-${item.id}'),
                        minTileHeight: kTouchTarget,
                        leading:
                            const Icon(Icons.movie_outlined, color: kPrimary),
                        title: Text(item.title),
                        subtitle: Text(
                            '${(item.durationMs + 59999) ~/ 60000} min, ages ${item.ageBand.fromYears} to ${item.ageBand.toYears}'),
                        trailing:
                            item.locator.kind == ContentLocatorKind.localFile
                                ? IconButton(
                                    tooltip: 'Remove',
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: () => _remove(item))
                                : null,
                      ),
                    ),
              ],
            ),
    );
  }
}
