import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/app_info.dart';
import '../../data/repositories/providers.dart';
import '../../services/backup_service.dart';
import '../../services/delete_all_service.dart';
import '../../services/import_validator.dart';
import '../../services/runner_foreground_service.dart';
import '../routines/routine_list_screen.dart'
    show activeSchedulesProvider, historyEntriesProvider, routinesProvider;
import '../runner/session_controller.dart';
import 'settings_controller.dart';

bool get _isAndroid => !kIsWeb && Platform.isAndroid;

const _deleteConfirmPhrase = 'DELETE';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          children: [
            const _SectionHeader('Appearance'),
            RadioGroup<ThemeMode>(
              groupValue: themeMode,
              onChanged: (mode) {
                if (mode != null) {
                  ref.read(themeModeProvider.notifier).setThemeMode(mode);
                }
              },
              child: const Column(
                children: [
                  RadioListTile<ThemeMode>(
                    title: Text('System default'),
                    value: ThemeMode.system,
                  ),
                  RadioListTile<ThemeMode>(
                    title: Text('Light'),
                    value: ThemeMode.light,
                  ),
                  RadioListTile<ThemeMode>(
                    title: Text('Dark'),
                    value: ThemeMode.dark,
                  ),
                ],
              ),
            ),
            const Divider(),
            const _SectionHeader('Runner'),
            SwitchListTile(
              secondary: const Icon(Icons.record_voice_over_outlined),
              title: const Text('Voice guidance'),
              subtitle: const Text('Read each step aloud as it starts.'),
              value: !ref.watch(ttsMutedProvider),
              onChanged: (on) =>
                  ref.read(ttsMutedProvider.notifier).setMuted(!on),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.water_drop_outlined),
              title: const Text('Rain sounds'),
              subtitle: const Text('Gentle rain while a routine runs.'),
              value: ref.watch(backgroundNoiseProvider),
              onChanged: ref.read(backgroundNoiseProvider.notifier).set,
            ),
            SwitchListTile(
              secondary: const Icon(Icons.air_rounded),
              title: const Text('Breathing warm-up'),
              subtitle: const Text('Three slow breaths before the first step.'),
              value: ref.watch(breathingIntroProvider),
              onChanged: ref.read(breathingIntroProvider.notifier).set,
            ),
            const Divider(),
            const _SectionHeader('Backup'),
            ListTile(
              leading: const Icon(Icons.upload_outlined),
              title: const Text('Export data'),
              subtitle: const Text('Save a JSON backup of your routines.'),
              onTap: () => _exportData(context, ref),
            ),
            ListTile(
              leading: const Icon(Icons.download_outlined),
              title: const Text('Import data'),
              subtitle: const Text('Restore routines from a JSON backup.'),
              onTap: () => _importData(context, ref),
            ),
            const Divider(),
            const _SectionHeader('Danger zone'),
            ListTile(
              leading: Icon(
                Icons.delete_forever_outlined,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                'Delete all data',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              subtitle: const Text(
                'Removes every routine, step, reminder, and history entry.',
              ),
              onTap: () => _deleteAll(context, ref),
            ),
            const Divider(),
            const _SectionHeader('About'),
            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('App version'),
              subtitle: Text(kAppVersion),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    );
  }
}

BackupService _backupService(WidgetRef ref) => BackupService(
  routineRepository: ref.read(routineRepositoryProvider),
  stepRepository: ref.read(stepRepositoryProvider),
  scheduleRepository: ref.read(scheduleRepositoryProvider),
  historyRepository: ref.read(historyRepositoryProvider),
);

Future<void> _exportData(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final service = _backupService(ref);
    final data = await service.buildExportMap();
    final file = await service.writeExportFile(data);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], text: 'Flowly backup'),
    );
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Export failed. Please try again.')),
    );
  }
}

Future<void> _importData(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    final path = picked?.path;
    if (path == null) return;

    final file = File(path);
    final length = await file.length();
    if (length > kMaxImportJsonBytes) {
      messenger.showSnackBar(
        const SnackBar(content: Text('That file is larger than 2MB.')),
      );
      return;
    }
    final bytes = await file.readAsBytes();
    final result = validateImport(bytes);

    if (!context.mounted) return;
    if (!result.ok) {
      await _showErrorsDialog(context, result.errors);
      return;
    }

    final confirmed = await _showPreviewDialog(context, result.preview);
    if (confirmed != true) return;

    final service = _backupService(ref);
    final count = await service.commitImport(result.bundle!);
    ref
      ..invalidate(routinesProvider)
      ..invalidate(activeSchedulesProvider)
      ..invalidate(historyEntriesProvider);
    messenger.showSnackBar(
      SnackBar(content: Text('Imported $count routine(s).')),
    );
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Import failed. Please try again.')),
    );
  }
}

Future<void> _showErrorsDialog(BuildContext context, List<String> errors) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Could not import file'),
      content: SingleChildScrollView(child: Text(errors.join('\n'))),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

Future<bool?> _showPreviewDialog(
  BuildContext context,
  List<ImportPreviewItem> preview,
) {
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Import preview'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'This adds ${preview.length} routine(s) without touching your existing data:',
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: preview.length,
                itemBuilder: (context, index) {
                  final item = preview[index];
                  return ListTile(
                    dense: true,
                    title: Text(item.name),
                    trailing: Text('${item.stepCount} steps'),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Import'),
        ),
      ],
    ),
  );
}

Future<void> _deleteAll(BuildContext context, WidgetRef ref) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => const _DeleteAllDialog(),
  );
  if (confirmed != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);

  try {
    if (_isAndroid) {
      await RunnerForegroundService.stop();
      await RunnerForegroundService.clearPendingAction();
    }
    await DeleteAllService(
      boxes: container.read(flowlyBoxesProvider),
      scheduleRepository: container.read(scheduleRepositoryProvider),
      sessionRepository: container.read(sessionRepositoryProvider),
    ).run();
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Delete failed. Please try again.')),
    );
    return;
  } finally {
    // The controller may still hold an in-memory session even though its
    // backing data was just wiped; invalidate so it rebuilds from the
    // now-empty store instead of a stale in-memory RunnerSession.
    container
      ..invalidate(sessionControllerProvider)
      ..invalidate(routinesProvider)
      ..invalidate(activeSchedulesProvider)
      ..invalidate(historyEntriesProvider);
  }
  messenger.showSnackBar(
    const SnackBar(content: Text('All local data deleted.')),
  );
}

class _DeleteAllDialog extends StatefulWidget {
  const _DeleteAllDialog();

  @override
  State<_DeleteAllDialog> createState() => _DeleteAllDialogState();
}

class _DeleteAllDialogState extends State<_DeleteAllDialog> {
  final _controller = TextEditingController();
  var _canConfirm = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Delete all data?'),
      // Scrolls so the autofocused field's keyboard can't overflow it.
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'This permanently deletes every routine, step, reminder, and '
              'history entry on this device. This cannot be undone.',
            ),
            const SizedBox(height: 12),
            Text('Type $_deleteConfirmPhrase to confirm:'),
            TextField(
              controller: _controller,
              autofocus: true,
              onChanged: (value) =>
                  setState(() => _canConfirm = value == _deleteConfirmPhrase),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: _canConfirm ? () => Navigator.of(context).pop(true) : null,
          child: const Text('Delete everything'),
        ),
      ],
    );
  }
}
