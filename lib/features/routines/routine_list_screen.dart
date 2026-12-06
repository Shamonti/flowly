import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/duration_input.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/soft_widgets.dart';
import '../../data/models/history_entry.dart';
import '../../data/models/routine.dart';
import '../../data/models/routine_step.dart';
import '../../data/models/schedule.dart';
import '../../data/repositories/providers.dart';
import '../../services/history_stats.dart';
import '../../services/media_store.dart';
import '../../services/schedule_reminder_service.dart';
import '../runner/runner_screen.dart';
import '../settings/settings_screen.dart';

part 'routine_editor.dart';

final routinesProvider = FutureProvider<List<Routine>>((ref) {
  return ref.watch(routineRepositoryProvider).list();
});

final routineStepsProvider = FutureProvider.family<List<RoutineStep>, String>((
  ref,
  routineId,
) {
  return ref.watch(stepRepositoryProvider).listByRoutine(routineId);
});

final historyEntriesProvider = FutureProvider((ref) {
  return ref.watch(historyRepositoryProvider).list();
});

class RoutineListScreen extends ConsumerWidget {
  const RoutineListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final routines = ref.watch(routinesProvider);
    final entries =
        ref.watch(historyEntriesProvider).asData?.value ??
        const <HistoryEntry>[];
    return Scaffold(
      extendBody: true,
      body: SafeArea(
        bottom: false,
        child: routines.when(
          data: (items) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 128),
            children: [
              const _HomeHeader(),
              const SizedBox(height: 20),
              if (items.isEmpty)
                const _EmptyRoutinesView()
              else ...[
                _DailyGoalCard(
                  total: items.length,
                  done: routinesDoneToday(
                    entries,
                    DateTime.now(),
                  ).clamp(0, items.length),
                ),
                const SizedBox(height: 16),
                _StatsRow(entries: entries),
                const SizedBox(height: 28),
                _SectionTitle('Your routines', trailing: '${items.length}'),
                const SizedBox(height: 12),
                for (final routine in items) ...[
                  _RoutineCard(routine),
                  const SizedBox(height: 14),
                ],
              ],
            ],
          ),
          error: (error, _) => _LoadErrorView(
            message: 'Could not load routines.',
            detail: '$error',
            onRetry: () => ref.invalidate(routinesProvider),
          ),
          loading: () => const Center(child: CircularProgressIndicator()),
        ),
      ),
      bottomNavigationBar: _HomeNavBar(
        onCreate: () => _openEditor(context, ref),
        onHistory: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const HistoryScreen())),
      ),
    );
  }
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 17
        ? 'Good afternoon'
        : 'Good evening';
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$greeting,',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text('Ready to flow?', style: theme.textTheme.headlineSmall),
            ],
          ),
        ),
        Card(
          shape: NeuBorder.of(context, radius: 16, depth: 8),
          child: IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
        ),
      ],
    );
  }
}

class _DailyGoalCard extends StatelessWidget {
  const _DailyGoalCard({required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final progress = total == 0 ? 0.0 : done / total;
    final left = total - done;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'TODAY',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: muted,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '$done/$total',
                          style: theme.textTheme.headlineLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        TextSpan(
                          text: ' routines',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    left == 0
                        ? 'Every routine done today. Nice flow.'
                        : '$left more to finish today.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            ProgressRing(
              value: progress,
              size: 122,
              strokeWidth: 11,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${(progress * 100).round()}%',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'done',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.entries});

  final List<HistoryEntry> entries;

  @override
  Widget build(BuildContext context) {
    final streak = currentDailyStreak(entries, DateTime.now());
    return Row(
      children: [
        Expanded(
          child: StatTile(
            icon: Icons.timer_outlined,
            color: const Color(0xFF5B7CFA),
            value: _formatDuration(totalHistoryTimeSecs(entries)),
            label: 'Focus',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: StatTile(
            icon: Icons.local_fire_department_outlined,
            color: const Color(0xFFF2706B),
            value: '$streak day${streak == 1 ? '' : 's'}',
            label: 'Streak',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: StatTile(
            icon: Icons.check_circle_outline,
            color: const Color(0xFF22B07D),
            value: '${entries.length}',
            label: 'Runs done',
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {required this.trailing});

  final String title;
  final String trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Text(title, style: theme.textTheme.titleLarge),
        const Spacer(),
        Text(
          trailing,
          style: theme.textTheme.titleMedium?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// Floating pill nav with a raised create button in the middle.
class _HomeNavBar extends StatelessWidget {
  const _HomeNavBar({required this.onCreate, required this.onHistory});

  final VoidCallback onCreate;
  final VoidCallback onHistory;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: SizedBox(
          height: 92,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              Card(
                shape: NeuBorder.of(context, radius: 999),
                child: SizedBox(
                  height: 68,
                  child: Row(
                    children: [
                      const Expanded(
                        child: _NavItem(
                          icon: Icons.home_rounded,
                          label: 'Home',
                          selected: true,
                        ),
                      ),
                      const SizedBox(width: 88),
                      Expanded(
                        child: _NavItem(
                          icon: Icons.insights_rounded,
                          label: 'History',
                          onTap: onHistory,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 0,
                child: Tooltip(
                  message: 'Create routine',
                  child: Material(
                    color: scheme.primary,
                    shape: const CircleBorder(),
                    elevation: 10,
                    shadowColor: scheme.primary.withValues(alpha: 0.6),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: onCreate,
                      child: Ink(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: AppTheme.primaryGradient(scheme.primary),
                        ),
                        child: SizedBox.square(
                          dimension: 66,
                          child: Icon(
                            Icons.add_rounded,
                            size: 34,
                            color: scheme.onPrimary,
                          ),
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

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    this.selected = false,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: label,
          onPressed: onTap ?? () {},
          icon: Icon(
            icon,
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
          ),
        ),
        Container(
          width: 5,
          height: 5,
          decoration: BoxDecoration(
            color: selected ? scheme.primary : Colors.transparent,
            shape: BoxShape.circle,
          ),
        ),
      ],
    );
  }
}

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(historyEntriesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: SafeArea(
        child: history.when(
          data: (entries) {
            if (entries.isEmpty) {
              return const _EmptyHistoryView();
            }
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              itemBuilder: (context, index) {
                if (index == 0) return _StatsRow(entries: entries);
                return _HistoryTile(entry: entries[index - 1]);
              },
              separatorBuilder: (_, index) =>
                  SizedBox(height: index == 0 ? 20 : 12),
              itemCount: entries.length + 1,
            );
          },
          error: (error, _) => _LoadErrorView(
            message: 'Could not load history.',
            detail: '$error',
            onRetry: () => ref.invalidate(historyEntriesProvider),
          ),
          loading: () => const Center(child: CircularProgressIndicator()),
        ),
      ),
    );
  }
}

class _HistoryTile extends ConsumerWidget {
  const _HistoryTile({required this.entry});

  final HistoryEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ended = entry.endedAt.toLocal();
    final date =
        '${ended.year}-${ended.month.toString().padLeft(2, '0')}-${ended.day.toString().padLeft(2, '0')}';
    final routines = ref.watch(routinesProvider);
    final name = routines.maybeWhen(
      data: (items) {
        for (final routine in items) {
          if (routine.id == entry.routineId) return routine.name;
        }
        return null;
      },
      orElse: () => null,
    );
    const done = Color(0xFF22B07D);
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: done.withValues(alpha: 0.14),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.check_rounded, color: done),
        ),
        title: Text(
          name == null ? 'Completed routine' : 'Completed $name',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text('$date · ${entry.stepsCompleted} steps'),
        trailing: Text(
          _formatDuration(entry.totalTimeSecs),
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

class _EmptyHistoryView extends StatelessWidget {
  const _EmptyHistoryView();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.history, size: 64, color: scheme.primary),
            const SizedBox(height: 20),
            Text(
              'No completed sessions yet',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            Text(
              'Finish a routine run and it shows up here with your streak.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadErrorView extends StatelessWidget {
  const _LoadErrorView({
    required this.message,
    required this.detail,
    required this.onRetry,
  });

  final String message;
  final String detail;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 56, color: scheme.error),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            FilledButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}

String _formatDuration(int totalSecs) {
  final hours = totalSecs ~/ 3600;
  final minutes = (totalSecs % 3600) ~/ 60;
  if (hours == 0) return '${minutes}m';
  return '${hours}h ${minutes}m';
}

class _EmptyRoutinesView extends ConsumerWidget {
  const _EmptyRoutinesView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.self_improvement, size: 72, color: scheme.primary),
            const SizedBox(height: 20),
            Text(
              'Build your first routine',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            Text(
              'A routine is a short list of timed steps. Start one when you need a clear path, not a pile of choices.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => _openEditor(context, ref),
                child: const Text('Create routine'),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => _addMorningSample(ref),
                child: const Text('Use Morning sample'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoutineCard extends ConsumerWidget {
  const _RoutineCard(this.routine);

  final Routine routine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final steps = ref.watch(routineStepsProvider(routine.id));
    final theme = Theme.of(context);
    final color = _parseColor(routine.color);
    final hasSteps = steps.maybeWhen(
      data: (items) => items.isNotEmpty,
      orElse: () => false,
    );
    final summary = steps.maybeWhen(
      data: (items) {
        if (items.isEmpty) return 'No steps yet · tap to add some';
        final totalSecs = items.fold<int>(
          0,
          (sum, step) => sum + step.durationSecs,
        );
        return '${items.length} step${items.length == 1 ? '' : 's'} · ${_formatDuration(totalSecs)}';
      },
      orElse: () => 'Loading steps…',
    );
    return Card(
      child: InkWell(
        onTap: () => _openEditor(context, ref, routine),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 4, 16),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: ShapeDecoration(
                  color: theme.scaffoldBackgroundColor,
                  shape: NeuBorder.of(context, radius: 16, depth: 8),
                ),
                child: Icon(_iconFor(routine.icon), color: color, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      routine.name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      summary,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton.filled(
                tooltip: 'Start ${routine.name}',
                iconSize: 28,
                style:
                    IconButton.styleFrom(
                      elevation: 6,
                      shadowColor: theme.colorScheme.primary.withValues(
                        alpha: 0.55,
                      ),
                    ).copyWith(
                      backgroundBuilder: (context, states, child) =>
                          states.contains(WidgetState.disabled)
                          ? child!
                          : DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: AppTheme.primaryGradient(
                                  theme.colorScheme.primary,
                                ),
                              ),
                              child: child,
                            ),
                    ),
                onPressed: hasSteps
                    ? () => _startRunner(context, routine)
                    : null,
                icon: const Icon(Icons.play_arrow_rounded),
              ),
              PopupMenuButton<String>(
                tooltip: 'More for ${routine.name}',
                onSelected: (value) {
                  if (value == 'edit') _openEditor(context, ref, routine);
                  if (value == 'delete') _confirmDelete(context, ref, routine);
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit routine')),
                  PopupMenuItem(value: 'delete', child: Text('Delete routine')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _startRunner(BuildContext context, Routine routine) async {
  // The card is unmounted while a session runs (startup screen swaps home
  // for the runner), so hold the container, not this widget's ref.
  final container = ProviderScope.containerOf(context, listen: false);
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => RunnerScreen(
        routineId: routine.id,
        routineName: routine.name,
        autoNext: routine.autoNext,
      ),
    ),
  );
  // The run may have written history; home shows today's progress from it.
  container.invalidate(historyEntriesProvider);
}

class _Choice {
  const _Choice(this.label, this.value);

  final String label;
  final String value;
}

const _colors = [
  _Choice('Teal', '#0EA5A4'),
  _Choice('Blue', '#2563EB'),
  _Choice('Green', '#16A34A'),
  _Choice('Orange', '#F97316'),
];

const _icons = [
  _Choice('Sunny', 'sunny'),
  _Choice('Home', 'home'),
  _Choice('Walk', 'walk'),
  _Choice('Checklist', 'checklist'),
];

Future<void> _openEditor(
  BuildContext context,
  WidgetRef ref, [
  Routine? routine,
]) async {
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => RoutineEditorScreen(routine: routine),
    ),
  );
  ref.invalidate(routinesProvider);
  if (routine != null) ref.invalidate(routineStepsProvider(routine.id));
}

Future<void> _confirmDelete(
  BuildContext context,
  WidgetRef ref,
  Routine routine,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Delete routine?'),
      content: Text('Delete ${routine.name} and its steps?'),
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
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  final stepRepository = ref.read(stepRepositoryProvider);
  final routineRepository = ref.read(routineRepositoryProvider);
  final scheduleRepository = ref.read(scheduleRepositoryProvider);
  final steps = await stepRepository.listByRoutine(routine.id);
  MediaStore? store;
  try {
    store = await ref.read(mediaStoreProvider.future);
  } catch (_) {
    // No documents dir (tests): nothing stored there to clean up.
  }
  for (final step in steps) {
    await store?.delete(step.imagePath);
    await stepRepository.delete(step.id);
  }
  final schedules = await scheduleRepository.listByRoutine(routine.id);
  for (final schedule in schedules) {
    await ReminderScheduler.cancel(schedule.id);
    await scheduleRepository.delete(schedule.id);
  }
  await routineRepository.delete(routine.id);
  ref
    ..invalidate(routinesProvider)
    ..invalidate(routineStepsProvider(routine.id));
}

Future<void> _addMorningSample(WidgetRef ref) async {
  final now = DateTime.now().toUtc();
  final routineId = _newId('routine');
  await ref
      .read(routineRepositoryProvider)
      .save(
        Routine(
          id: routineId,
          name: 'Morning',
          color: '#0EA5A4',
          icon: 'sunny',
          createdAt: now,
          updatedAt: now,
          isTemplate: false,
        ),
      );
  final stepRepository = ref.read(stepRepositoryProvider);
  for (final step in [
    const ('Hydrate', 60, 'Drink water.'),
    const ('Stretch', 180, 'Wake up gently.'),
    const ('Plan day', 300, 'Pick the next clear action.'),
  ].indexed) {
    await stepRepository.save(
      RoutineStep(
        id: _newId('step'),
        routineId: routineId,
        order: step.$1,
        title: step.$2.$1,
        durationSecs: step.$2.$2,
        notes: step.$2.$3,
      ),
    );
  }
  ref
    ..invalidate(routinesProvider)
    ..invalidate(routineStepsProvider(routineId));
}

IconData _iconFor(String value) {
  return switch (value) {
    'home' => Icons.home_outlined,
    'walk' => Icons.directions_walk,
    'checklist' => Icons.checklist,
    _ => Icons.wb_sunny_outlined,
  };
}

Color _parseColor(String value) {
  final hex = value.replaceFirst('#', '');
  final parsed = int.tryParse(hex, radix: 16);
  if (parsed == null) return const Color(0xFF0EA5A4);
  return Color(0xFF000000 | parsed);
}

TimeOfDay _parseTimeOfDay(String value) {
  final parts = value.split(':');
  return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
}

String _formatTimeOfDay(TimeOfDay time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

String _patternLabel(String value) => switch (value) {
  'weekdays' => 'Weekdays',
  'weekends' => 'Weekends',
  _ => 'Daily',
};

String _newId(String prefix) =>
    '$prefix-${DateTime.now().microsecondsSinceEpoch}';
