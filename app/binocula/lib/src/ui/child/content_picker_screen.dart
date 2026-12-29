/// The picker right after Play (design 8 principle 6): big cards, the
/// ones that fit the block first. With F7 enabled its library is already
/// part of the Kernel's catalogue, so the list needs no feature code here.
library;

import 'package:binocula_kit/binocula_kit.dart';
import 'package:binocula_shell/binocula_shell.dart';
import 'package:material_ui/material_ui.dart';

import '../../services.dart';
import '../theme.dart';

/// Pops with the chosen [ContentChoice], or null.
class ContentPickerScreen extends StatefulWidget {
  /// Creates the picker for a block of [blockMinutes] (null: any length).
  const ContentPickerScreen(
      {required this.services, required this.blockMinutes, super.key});

  /// The services.
  final AppServices services;

  /// Planned block length.
  final int? blockMinutes;

  @override
  State<ContentPickerScreen> createState() => _ContentPickerScreenState();
}

class _ContentPickerScreenState extends State<ContentPickerScreen> {
  List<ContentChoice>? _choices;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await widget.services.allContent();
    if (!mounted) return;
    setState(() => _choices = choicesFor(items,
        blockMinutes: widget.blockMinutes,
        ageYears: widget.services.childAgeYears ?? 7));
  }

  @override
  Widget build(BuildContext context) {
    final choices = _choices;
    return Scaffold(
      appBar: AppBar(title: const Text('What shall we watch?')),
      body: choices == null
          ? const Center(child: CircularProgressIndicator())
          : choices.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.movie_outlined,
                          size: 96, color: kPrimary),
                      const SizedBox(height: 8),
                      Text('Ask a grown-up to add a show',
                          key: const Key('no-content'),
                          style: Theme.of(context).textTheme.titleLarge),
                    ],
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.all(16),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 260,
                      mainAxisExtent: 150,
                      crossAxisSpacing: 16,
                      mainAxisSpacing: 16),
                  itemCount: choices.length,
                  itemBuilder: (context, i) => _Card(
                      choice: choices[i],
                      onTap: () => Navigator.of(context).pop(choices[i])),
                ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.choice, required this.onTap});

  final ContentChoice choice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ContentItem item = choice.item;
    return Card(
      key: Key('content-${item.id}'),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.play_circle_fill,
                  size: 48, color: choice.fitsBlock ? kAccent : kPrimary),
              const Spacer(),
              Text(item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium),
              Text('${choice.minutes} min',
                  style: Theme.of(context).textTheme.bodyMedium),
            ],
          ),
        ),
      ),
    );
  }
}
