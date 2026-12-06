import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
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
import '../../services/schedule_calculator.dart';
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

final activeSchedulesProvider = FutureProvider<List<Schedule>>((ref) {
  return ref.watch(scheduleRepositoryProvider).listActive();
});

enum _RoutineFilter { all, todo, done }

class RoutineListScreen extends ConsumerStatefulWidget {
  const RoutineListScreen({super.key});

  @override
  ConsumerState<RoutineListScreen> createState() => _RoutineListScreenState();
}

class _RoutineListScreenState extends ConsumerState<RoutineListScreen> {
  var _filter = _RoutineFilter.all;

  @override
  Widget build(BuildContext context) {
    final routines = ref.watch(routinesProvider);
    final entries =
        ref.watch(historyEntriesProvider).asData?.value ??
        const <HistoryEntry>[];
    final doneIds = routineIdsDoneOn(entries, DateTime.now());
    return Scaffold(
      extendBody: true,
      body: SafeArea(
        bottom: false,
        child: routines.when(
          data: (items) {
            final done = items.where((r) => doneIds.contains(r.id)).length;
            final todo = items.where((r) => !doneIds.contains(r.id)).toList();
            final shown = items
                .where(
                  (r) => switch (_filter) {
                    _RoutineFilter.all => true,
                    _RoutineFilter.todo => !doneIds.contains(r.id),
                    _RoutineFilter.done => doneIds.contains(r.id),
                  },
                )
                .toList();
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 128),
              children: [
                const _HomeHeader(),
                const SizedBox(height: 20),
                if (items.isEmpty)
                  const _EmptyRoutinesView()
                else ...[
                  _DailyGoalCard(
                    total: items.length,
                    done: done,
                    next: todo.isEmpty ? null : todo.first,
                  ),
                  const SizedBox(height: 16),
                  _StatsRow(entries: entries),
                  const SizedBox(height: 28),
                  _SectionTitle('Your routines', trailing: '${items.length}'),
                  const SizedBox(height: 12),
                  NeuSegmented<_RoutineFilter>(
                    selected: _filter,
                    onChanged: (f) => setState(() => _filter = f),
                    segments: [
                      NeuSegment(
                        _RoutineFilter.all,
                        'All',
                        count: items.length,
                      ),
                      NeuSegment(
                        _RoutineFilter.todo,
                        'To do',
                        count: todo.length,
                      ),
                      NeuSegment(
                        _RoutineFilter.done,
                        'Done',
                        count: done,
                        countColor: _green,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        _filter == _RoutineFilter.done
                            ? 'Nothing finished yet today.'
                            : 'All done for today.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  for (final routine in shown) ...[
                    _RoutineCard(
                      routine,
                      doneToday: doneIds.contains(routine.id),
                    ),
                    const SizedBox(height: 14),
                  ],
                ],
              ],
            );
          },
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
        onHistory: () => _openHistory(context),
        onToday: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const TodayScreen())),
        onSettings: () => _openSettings(context),
      ),
    );
  }
}

const _green = Color(0xFF22B07D);

void _openHistory(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const HistoryScreen()));

void _openSettings(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));

class _HomeHeader extends StatelessWidget {
  const _HomeHeader();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 17
        ? 'Good afternoon'
        : 'Good evening';
    return Row(
      children: [
        // Raised avatar disc (no accounts: the app's own mark stands in).
        Container(
          width: 48,
          height: 48,
          decoration: ShapeDecoration(
            color: Color.alphaBlend(
              scheme.primary.withValues(alpha: 0.12),
              theme.scaffoldBackgroundColor,
            ),
            shape: NeuBorder.of(context, radius: 48, depth: 8),
          ),
          child: Icon(Icons.self_improvement_rounded, color: scheme.primary),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$greeting,',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              Text(
                'Ready to flow?',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        NeuIconButton(
          icon: Icons.settings_outlined,
          tooltip: 'Settings',
          onPressed: () => _openSettings(context),
        ),
      ],
    );
  }
}

class _DailyGoalCard extends StatelessWidget {
  const _DailyGoalCard({
    required this.done,
    required this.total,
    required this.next,
  });

  final int done;
  final int total;

  /// First routine not finished today; null when all are done.
  final Routine? next;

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
                    'DAILY GOAL',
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
                  if (next != null) ...[
                    const SizedBox(height: 14),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        textStyle: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: () => _startRunner(context, next!),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              'Start next',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          SizedBox(width: 6),
                          Icon(Icons.arrow_forward_rounded, size: 18),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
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

/// Floating pill nav: two items each side of a raised gradient create button.
class _HomeNavBar extends StatelessWidget {
  const _HomeNavBar({
    required this.onCreate,
    required this.onHistory,
    required this.onToday,
    required this.onSettings,
  });

  final VoidCallback onCreate;
  final VoidCallback onHistory;
  final VoidCallback onToday;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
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
                          icon: Icons.home_outlined,
                          label: 'Home',
                          selected: true,
                        ),
                      ),
                      Expanded(
                        child: _NavItem(
                          icon: Icons.calendar_today_outlined,
                          label: 'History',
                          onTap: onHistory,
                        ),
                      ),
                      const SizedBox(width: 84),
                      Expanded(
                        child: _NavItem(
                          icon: Icons.view_timeline_outlined,
                          label: 'Today',
                          onTap: onToday,
                        ),
                      ),
                      Expanded(
                        child: _NavItem(
                          icon: Icons.person_outline_rounded,
                          label: 'Profile & settings',
                          onTap: onSettings,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 0,
                child: GradientIconButton(
                  icon: Icons.add_rounded,
                  tooltip: 'Create routine',
                  onPressed: onCreate,
                  size: 66,
                  circle: true,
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

const _weekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String _shortDate(DateTime d) =>
    '${_weekdayShort[d.weekday - 1]}, ${d.day} ${_monthNames[d.month - 1].substring(0, 3)}';

String _hhmm(DateTime d) {
  final l = d.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Week view of finished runs (the design's "My Tasks" screen): day strip,
/// runs for the picked day, and a Progress tab with stats and a chart.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key, this.showProgress = false});

  final bool showProgress;

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  late var _day = _dateOnly(DateTime.now());
  late var _progress = widget.showProgress;
  var _chartRuns = false;

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(historyEntriesProvider);
    final theme = Theme.of(context);
    final today = _dateOnly(DateTime.now());
    final weekStart = _day.subtract(Duration(days: _day.weekday - 1));
    final week = [for (var i = 0; i < 7; i++) weekStart.add(Duration(days: i))];
    final canGoForward = week.last.isBefore(today);
    return Scaffold(
      body: SafeArea(
        child: history.when(
          data: (entries) {
            final weekRuns = entries
                .where((e) => week.any((d) => isSameLocalDay(e.endedAt, d)))
                .length;
            final dayEntries = entries
                .where((e) => isSameLocalDay(e.endedAt, _day))
                .toList();
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                Row(
                  children: [
                    NeuIconButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: 'Back',
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'History',
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '$weekRuns run${weekRuns == 1 ? '' : 's'} this week',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    NeuIconButton(
                      icon: Icons.calendar_today_outlined,
                      tooltip: 'Jump to today',
                      onPressed: () => setState(() => _day = today),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_monthNames[_day.month - 1]} ${_day.year}',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    NeuIconButton(
                      icon: Icons.chevron_left_rounded,
                      tooltip: 'Previous week',
                      size: 38,
                      onPressed: () => setState(
                        () => _day = _day.subtract(const Duration(days: 7)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    NeuIconButton(
                      icon: Icons.chevron_right_rounded,
                      tooltip: 'Next week',
                      size: 38,
                      onPressed: canGoForward
                          ? () => setState(() {
                              final next = _day.add(const Duration(days: 7));
                              _day = next.isAfter(today) ? today : next;
                            })
                          : null,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    for (final d in week)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: _DayTile(
                            day: d,
                            selected: d == _day,
                            hasRuns: entries.any(
                              (e) => isSameLocalDay(e.endedAt, d),
                            ),
                            onTap: d.isAfter(today)
                                ? null
                                : () => setState(() => _day = d),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                NeuSegmented<bool>(
                  selected: _progress,
                  onChanged: (v) => setState(() => _progress = v),
                  segments: [
                    NeuSegment(false, 'Runs', count: dayEntries.length),
                    const NeuSegment(true, 'Progress'),
                  ],
                ),
                const SizedBox(height: 22),
                if (_progress) ...[
                  _StatsRow(entries: entries),
                  const SizedBox(height: 16),
                  _ChartCard(
                    entries: entries,
                    week: week,
                    day: _day,
                    runs: _chartRuns,
                    onMetric: (v) => setState(() => _chartRuns = v),
                  ),
                ] else ...[
                  Row(
                    children: [
                      Text(
                        _day == today
                            ? 'Today'
                            : _weekdayShort[_day.weekday - 1],
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        _shortDate(_day),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (entries.isEmpty)
                    const _EmptyHistoryView()
                  else if (dayEntries.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Text(
                        'No runs on this day.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  for (final entry in dayEntries) ...[
                    _HistoryTile(entry: entry),
                    const SizedBox(height: 14),
                  ],
                ],
              ],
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

/// Today's plan: each routine scheduled today with its start → end window,
/// whether it is done, and routines with no reminder today as "Anytime".
class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final now = DateTime.now();
    final routines = ref.watch(routinesProvider);
    final schedules = ref.watch(activeSchedulesProvider);
    final entries =
        ref.watch(historyEntriesProvider).asData?.value ??
        const <HistoryEntry>[];
    final doneIds = routineIdsDoneOn(entries, now);
    return Scaffold(
      body: SafeArea(
        child: switch ((routines, schedules)) {
          (AsyncData(value: final items), AsyncData(value: final active)) =>
            Builder(
              builder: (context) {
                final byId = {for (final r in items) r.id: r};
                final planned =
                    active
                        .where(
                          (s) =>
                              byId.containsKey(s.routineId) &&
                              scheduleFiresOn(s.repeatPattern, now),
                        )
                        .toList()
                      ..sort((a, b) => a.timeOfDay.compareTo(b.timeOfDay));
                final plannedIds = {for (final s in planned) s.routineId};
                final anytime = items
                    .where((r) => !plannedIds.contains(r.id))
                    .toList();
                return ListView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  children: [
                    Row(
                      children: [
                        NeuIconButton(
                          icon: Icons.arrow_back_rounded,
                          tooltip: 'Back',
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Today',
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                _shortDate(now),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    if (planned.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          'No routines scheduled today.\n'
                          'Add a reminder in a routine to plan it here.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: muted,
                          ),
                        ),
                      ),
                    for (final s in planned) ...[
                      _TodayTile(
                        routine: byId[s.routineId]!,
                        start: _parseTimeOfDay(s.timeOfDay),
                        done: doneIds.contains(s.routineId),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (anytime.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      _SectionTitle('Anytime', trailing: '${anytime.length}'),
                      const SizedBox(height: 12),
                      for (final r in anytime) ...[
                        _TodayTile(routine: r, done: doneIds.contains(r.id)),
                        const SizedBox(height: 14),
                      ],
                    ],
                  ],
                );
              },
            ),
          (AsyncError(:final error), _) ||
          (_, AsyncError(:final error)) => _LoadErrorView(
            message: 'Could not load today.',
            detail: '$error',
            onRetry: () => ref
              ..invalidate(routinesProvider)
              ..invalidate(activeSchedulesProvider),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

class _TodayTile extends ConsumerWidget {
  const _TodayTile({required this.routine, required this.done, this.start});

  final Routine routine;
  final bool done;

  /// Scheduled start today; null for an unscheduled routine.
  final TimeOfDay? start;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final steps =
        ref.watch(routineStepsProvider(routine.id)).asData?.value ??
        const <RoutineStep>[];
    final secs = steps.fold<int>(0, (sum, s) => sum + s.durationSecs);
    final now = DateTime.now();
    String detail = _formatDuration(secs);
    String? status;
    final start = this.start;
    if (start != null) {
      final from = DateTime(
        now.year,
        now.month,
        now.day,
        start.hour,
        start.minute,
      );
      final to = from.add(Duration(seconds: secs));
      detail =
          '${start.format(context)} – ${TimeOfDay.fromDateTime(to).format(context)} · $detail';
      if (!done) {
        status = now.isBefore(from)
            ? 'Starts in ${_formatDuration(from.difference(now).inSeconds + 59)}'
            : now.isBefore(to)
            ? 'Now'
            : 'Missed';
      }
    }
    final color = _parseColor(routine.color);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: ShapeDecoration(
                color: theme.scaffoldBackgroundColor,
                shape: NeuBorder.of(context, radius: 14, depth: 6),
              ),
              child: Icon(_iconFor(routine.icon), color: color),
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
                      decoration: done ? TextDecoration.lineThrough : null,
                      color: done ? muted : null,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    detail,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  if (status != null) ...[
                    const SizedBox(height: 6),
                    TagPill(label: status, color: color),
                  ],
                ],
              ),
            ),
            if (done)
              const Icon(Icons.check_circle_rounded, color: _green, size: 32)
            else
              GradientIconButton(
                tooltip: 'Start ${routine.name}',
                icon: Icons.play_arrow_rounded,
                size: 44,
                circle: true,
                onPressed: steps.isEmpty
                    ? null
                    : () => _startRunner(context, routine),
              ),
          ],
        ),
      ),
    );
  }
}

/// Raised day tile; the picked day is a gradient tile, a dot marks run days.
class _DayTile extends StatelessWidget {
  const _DayTile({
    required this.day,
    required this.selected,
    required this.hasRuns,
    required this.onTap,
  });

  final DateTime day;
  final bool selected;
  final bool hasRuns;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = selected
        ? scheme.onPrimary
        : onTap == null
        ? scheme.onSurfaceVariant.withValues(alpha: 0.5)
        : scheme.onSurface;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: '${_weekdayShort[day.weekday - 1]} ${day.day}',
      child: Material(
        color: selected ? scheme.primary : theme.scaffoldBackgroundColor,
        shape: selected ? shape : NeuBorder.of(context, radius: 16, depth: 8),
        elevation: selected ? 8 : 0,
        shadowColor: scheme.primary.withValues(alpha: 0.5),
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Ink(
            decoration: selected
                ? ShapeDecoration(
                    shape: shape,
                    gradient: AppTheme.primaryGradient(scheme.primary),
                  )
                : null,
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  children: [
                    Text(
                      _weekdayShort[day.weekday - 1],
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: selected
                            ? scheme.onPrimary.withValues(alpha: 0.85)
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${day.day}',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: fg,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: !hasRuns
                            ? Colors.transparent
                            : selected
                            ? scheme.onPrimary
                            : _green,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Weekly line chart card: Time / Runs toggle and the week's date range.
class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.entries,
    required this.week,
    required this.day,
    required this.runs,
    required this.onMetric,
  });

  final List<HistoryEntry> entries;
  final List<DateTime> week;
  final DateTime day;
  final bool runs;
  final ValueChanged<bool> onMetric;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final values = [
      for (final d in week)
        entries
            .where((e) => isSameLocalDay(e.endedAt, d))
            .fold<double>(0, (sum, e) => sum + (runs ? 1 : e.totalTimeSecs)),
    ];
    final i = week.indexOf(day);
    final v = values[i];
    final bubble = runs ? '${v.round()}' : _formatDuration(v.round());
    String md(DateTime d) =>
        '${_monthNames[d.month - 1].substring(0, 3)} ${d.day}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: NeuSegmented<bool>(
                    selected: runs,
                    onChanged: onMetric,
                    segments: const [
                      NeuSegment(false, 'Time'),
                      NeuSegment(true, 'Runs'),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 13,
                  ),
                  decoration: ShapeDecoration(
                    color: theme.scaffoldBackgroundColor,
                    shape: NeuBorder.of(context, radius: 999, depth: 6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.calendar_today_outlined,
                        size: 15,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${md(week.first)} – ${md(week.last)}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            SoftLineChart(
              values: values,
              labels: [for (final d in week) _weekdayShort[d.weekday - 1]],
              highlight: i,
              bubble: bubble,
            ),
          ],
        ),
      ),
    );
  }
}

/// A finished run as a task card: checked inset box, tag, time range.
class _HistoryTile extends ConsumerWidget {
  const _HistoryTile({required this.entry});

  final HistoryEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final routine = ref
        .watch(routinesProvider)
        .asData
        ?.value
        .where((r) => r.id == entry.routineId)
        .firstOrNull;
    final color = routine == null
        ? theme.colorScheme.primary
        : _parseColor(routine.color);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: ShapeDecoration(
                color: theme.scaffoldBackgroundColor,
                shape: NeuBorder.of(context, radius: 10, depth: 5, inset: true),
              ),
              child: Icon(
                Icons.check_rounded,
                size: 20,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    routine == null
                        ? 'Completed routine'
                        : 'Completed ${routine.name}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      TagPill(
                        label:
                            '${entry.stepsCompleted} step${entry.stepsCompleted == 1 ? '' : 's'}',
                        color: color,
                      ),
                      const SizedBox(width: 10),
                      Icon(Icons.schedule_rounded, size: 15, color: muted),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          '${_hhmm(entry.startedAt)} – ${_hhmm(entry.endedAt)}',
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Text(
              _formatDuration(entry.totalTimeSecs),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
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
          ],
        ),
      ),
    );
  }
}

class _RoutineCard extends ConsumerWidget {
  const _RoutineCard(this.routine, {this.doneToday = false});

  final Routine routine;
  final bool doneToday;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final steps = ref.watch(routineStepsProvider(routine.id));
    final theme = Theme.of(context);
    final color = _parseColor(routine.color);
    final hasSteps = steps.maybeWhen(
      data: (items) => items.isNotEmpty,
      orElse: () => false,
    );
    // A short version only makes sense with something to leave out.
    final stepList = steps.asData?.value ?? const <RoutineStep>[];
    final hasShort = stepList.length >= 2;
    final muted = theme.colorScheme.onSurfaceVariant;
    final Widget summary = steps.maybeWhen(
      data: (items) {
        if (items.isEmpty) {
          return Text(
            'No steps yet · tap to add some',
            style: theme.textTheme.bodyMedium?.copyWith(color: muted),
          );
        }
        final totalSecs = items.fold<int>(
          0,
          (sum, step) => sum + step.durationSecs,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                TagPill(
                  label: '${items.length} step${items.length == 1 ? '' : 's'}',
                  color: color,
                ),
                const SizedBox(width: 10),
                Icon(Icons.schedule_rounded, size: 15, color: muted),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    _formatDuration(totalSecs),
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // shortcut: end time is fixed at build, so it can go stale while
            // home stays open; add a minute ticker if that matters.
            Text(
              'Ends ${TimeOfDay.fromDateTime(DateTime.now().add(Duration(seconds: totalSecs))).format(context)} if started now',
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
        );
      },
      orElse: () => Text(
        'Loading steps…',
        style: theme.textTheme.bodyMedium?.copyWith(color: muted),
      ),
    );
    return Card(
      child: InkWell(
        // The card can't clip (it would cut its shadows), so the ripple is
        // shaped to the card's rounded outline instead.
        customBorder: theme.cardTheme.shape,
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
                        // Finished today: struck through like a done task.
                        decoration: doneToday
                            ? TextDecoration.lineThrough
                            : null,
                        color: doneToday ? muted : null,
                      ),
                    ),
                    const SizedBox(height: 6),
                    summary,
                  ],
                ),
              ),
              GradientIconButton(
                tooltip: 'Start ${routine.name}',
                icon: Icons.play_arrow_rounded,
                size: 48,
                circle: true,
                onPressed: hasSteps
                    ? () => _startRunner(context, routine)
                    : null,
              ),
              PopupMenuButton<String>(
                tooltip: 'More for ${routine.name}',
                onSelected: (value) {
                  if (value == 'short') {
                    _pickShortVersion(context, routine, stepList);
                  }
                  if (value == 'edit') _openEditor(context, ref, routine);
                  if (value == 'delete') _confirmDelete(context, ref, routine);
                },
                itemBuilder: (context) => [
                  if (hasShort)
                    const PopupMenuItem(
                      value: 'short',
                      child: Text('Start short version…'),
                    ),
                  const PopupMenuItem(
                    value: 'edit',
                    child: Text('Edit routine'),
                  ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete routine'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lets the user pick this run's steps; saved `skipInShort` flags only set
/// the starting selection, nothing picked here is stored.
Future<void> _pickShortVersion(
  BuildContext context,
  Routine routine,
  List<RoutineStep> steps,
) async {
  final picked = await showModalBottomSheet<Set<String>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ShortVersionSheet(routine: routine, steps: steps),
  );
  if (picked == null || !context.mounted) return;
  await _startRunner(context, routine, onlyStepIds: picked);
}

class _ShortVersionSheet extends StatefulWidget {
  const _ShortVersionSheet({required this.routine, required this.steps});

  final Routine routine;
  final List<RoutineStep> steps;

  @override
  State<_ShortVersionSheet> createState() => _ShortVersionSheetState();
}

class _ShortVersionSheetState extends State<_ShortVersionSheet> {
  late final _picked = {
    for (final s in widget.steps)
      if (!s.skipInShort) s.id,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secs = widget.steps
        .where((s) => _picked.contains(s.id))
        .fold<int>(0, (sum, s) => sum + s.durationSecs);
    final ends = TimeOfDay.fromDateTime(
      DateTime.now().add(Duration(seconds: secs)),
    ).format(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(
              'Short ${widget.routine.name}',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              'Pick the steps for this run only.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final s in widget.steps)
                  CheckboxListTile(
                    value: _picked.contains(s.id),
                    title: Text(s.title),
                    secondary: Text(formatDurationInput(s.durationSecs)),
                    controlAffinity: ListTileControlAffinity.leading,
                    onChanged: (v) => setState(
                      () =>
                          v == true ? _picked.add(s.id) : _picked.remove(s.id),
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _picked.isEmpty
                          ? 'Pick at least one step'
                          : '${_formatDuration(secs)} · ends $ends',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: _picked.isEmpty
                        ? null
                        : () => Navigator.of(context).pop(_picked),
                    child: const Text('Start'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _startRunner(
  BuildContext context,
  Routine routine, {
  Set<String>? onlyStepIds,
}) async {
  // The card is unmounted while a session runs (startup screen swaps home
  // for the runner), so hold the container, not this widget's ref.
  final container = ProviderScope.containerOf(context, listen: false);
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => RunnerScreen(
        routineId: routine.id,
        routineName: routine.name,
        onlyStepIds: onlyStepIds,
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
  _Choice('Night', 'night'),
];

Future<void> _openEditor(
  BuildContext context,
  WidgetRef ref, [
  Routine? routine,
]) async {
  // Read before the await: saving the first routine replaces the empty
  // view that owns [ref], and a disposed ref throws.
  final container = ProviderScope.containerOf(context, listen: false);
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => RoutineEditorScreen(routine: routine),
    ),
  );
  container
    ..invalidate(routinesProvider)
    ..invalidate(activeSchedulesProvider);
  if (routine != null) container.invalidate(routineStepsProvider(routine.id));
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
    ..invalidate(activeSchedulesProvider)
    ..invalidate(routineStepsProvider(routine.id));
}

IconData _iconFor(String value) {
  return switch (value) {
    'home' => Icons.home_outlined,
    'night' => Icons.bedtime_outlined,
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
