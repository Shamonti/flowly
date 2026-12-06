part of 'routine_list_screen.dart';

class RoutineEditorScreen extends ConsumerStatefulWidget {
  const RoutineEditorScreen({super.key, this.routine});

  final Routine? routine;

  @override
  ConsumerState<RoutineEditorScreen> createState() =>
      _RoutineEditorScreenState();
}

class _RoutineEditorScreenState extends ConsumerState<RoutineEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  String _color = _colors.first.value;
  String _icon = _icons.first.value;
  final _steps = <_StepDraft>[];
  final _deletedStepIds = <String>{};
  final _schedules = <_ScheduleDraft>[];
  final _deletedScheduleIds = <String>{};
  // shortcut: images picked then abandoned by leaving without Save stay on
  // disk until delete-all; sweep media/ for unreferenced files if it matters.
  final _orphanImages = <String>{};
  var _loading = true;

  @override
  void initState() {
    super.initState();
    final routine = widget.routine;
    _nameController = TextEditingController(text: routine?.name ?? '');
    _color = routine?.color ?? _colors.first.value;
    _icon = routine?.icon ?? _icons.first.value;
    _loadSteps();
  }

  Future<void> _loadSteps() async {
    final routine = widget.routine;
    if (routine != null) {
      final steps = await ref
          .read(stepRepositoryProvider)
          .listByRoutine(routine.id);
      final schedules = await ref
          .read(scheduleRepositoryProvider)
          .listByRoutine(routine.id);
      _steps.addAll(steps.map(_StepDraft.fromStep));
      _schedules.addAll(schedules.map(_ScheduleDraft.fromSchedule));
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.routine == null ? 'Create routine' : 'Edit routine'),
        actions: [TextButton(onPressed: _save, child: const Text('Save'))],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Form(
                key: _formKey,
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    TextFormField(
                      controller: _nameController,
                      decoration: const InputDecoration(labelText: 'Name'),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? 'Name required'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: _color,
                      decoration: const InputDecoration(labelText: 'Color'),
                      items: _colors
                          .map(
                            (color) => DropdownMenuItem(
                              value: color.value,
                              child: Text(color.label),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setState(() => _color = value ?? _color),
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: _icon,
                      decoration: const InputDecoration(labelText: 'Icon'),
                      items: _icons
                          .map(
                            (icon) => DropdownMenuItem(
                              value: icon.value,
                              child: Text(icon.label),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setState(() => _icon = value ?? _icon),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Text(
                          'Steps',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () => _editStep(),
                          icon: const Icon(Icons.add),
                          label: const Text('Add step'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_steps.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Text('No steps yet. Add one when ready.'),
                      )
                    else
                      ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemBuilder: (context, index) => _StepTile(
                          key: ValueKey(_steps[index].id),
                          step: _steps[index],
                          onEdit: () => _editStep(index),
                          onDelete: () => _deleteStep(index),
                        ),
                        itemCount: _steps.length,
                        onReorderItem: _reorderStep,
                      ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Reminders',
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => _editSchedule(),
                          icon: const Icon(Icons.add),
                          label: const Text('Add reminder'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_schedules.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Text('No reminders.'),
                      )
                    else
                      ..._schedules.indexed.map(
                        (item) => _ScheduleTile(
                          schedule: item.$2,
                          onEdit: () => _editSchedule(item.$1),
                          onDelete: () => _deleteSchedule(item.$1),
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }

  Future<void> _editStep([int? index]) async {
    final existing = index == null ? null : _steps[index];
    MediaStore? store;
    try {
      store = await ref.read(mediaStoreProvider.future);
    } catch (_) {
      // No documents dir (tests, unsupported platform): images unavailable.
    }
    if (!mounted) return;
    final result = await showDialog<_StepDraft>(
      context: context,
      builder: (context) => _StepDialog(step: existing, store: store),
    );
    if (result == null) return;
    final oldImage = existing?.imagePath;
    if (oldImage != null && oldImage != result.imagePath) {
      _orphanImages.add(oldImage);
    }
    setState(() {
      if (index == null) {
        _steps.add(result);
      } else {
        _steps[index] = result;
      }
    });
  }

  void _deleteStep(int index) {
    final removed = _steps.removeAt(index);
    if (!removed.isNew) _deletedStepIds.add(removed.id);
    if (removed.imagePath != null) _orphanImages.add(removed.imagePath!);
    setState(() {});
  }

  void _reorderStep(int oldIndex, int newIndex) {
    setState(() {
      final step = _steps.removeAt(oldIndex);
      _steps.insert(newIndex, step);
    });
  }

  Future<void> _editSchedule([int? index]) async {
    final existing = index == null ? null : _schedules[index];
    final result = await showDialog<_ScheduleDraft>(
      context: context,
      builder: (context) => _ScheduleDialog(schedule: existing),
    );
    if (result == null) return;
    setState(() {
      if (index == null) {
        _schedules.add(result);
      } else {
        _schedules[index] = result;
      }
    });
  }

  void _deleteSchedule(int index) {
    final removed = _schedules.removeAt(index);
    if (!removed.isNew) _deletedScheduleIds.add(removed.id);
    setState(() {});
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final now = DateTime.now().toUtc();
    final existing = widget.routine;
    final routineId = existing?.id ?? _newId('routine');
    final routine = Routine(
      id: routineId,
      name: _nameController.text.trim(),
      color: _color,
      icon: _icon,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
      isTemplate: existing?.isTemplate ?? false,
    );
    final routineRepository = ref.read(routineRepositoryProvider);
    final stepRepository = ref.read(stepRepositoryProvider);
    final scheduleRepository = ref.read(scheduleRepositoryProvider);
    await routineRepository.save(routine);
    for (final id in _deletedStepIds) {
      await stepRepository.delete(id);
    }
    for (var index = 0; index < _steps.length; index++) {
      final step = _steps[index];
      await stepRepository.save(
        RoutineStep(
          id: step.id,
          routineId: routineId,
          order: index,
          title: step.title,
          durationSecs: step.durationSecs,
          notes: step.notes,
          audioPath: step.audioPath,
          imagePath: step.imagePath,
          isBreak: step.isBreak,
          skipInShort: step.skipInShort,
          autoNext: step.autoNext,
        ),
      );
    }
    if (_orphanImages.isNotEmpty) {
      try {
        final store = await ref.read(mediaStoreProvider.future);
        for (final path in _orphanImages) {
          await store.delete(path);
        }
      } catch (_) {
        // Best effort: an orphaned image is harmless, losing the save isn't.
      }
    }
    for (final id in _deletedScheduleIds) {
      await scheduleRepository.delete(id);
      await ReminderScheduler.cancel(id);
    }
    for (final schedule in _schedules) {
      await scheduleRepository.save(
        Schedule(
          id: schedule.id,
          routineId: routineId,
          timeOfDay: schedule.timeOfDay,
          repeatPattern: schedule.repeatPattern,
          active: schedule.active,
        ),
      );
    }
    await ReminderScheduler.rescheduleRoutine(scheduleRepository, routineId);
    ref
      ..invalidate(routinesProvider)
      ..invalidate(routineStepsProvider(routineId));
    if (mounted) Navigator.of(context).pop();
  }
}

class _StepTile extends StatelessWidget {
  const _StepTile({
    required super.key,
    required this.step,
    required this.onEdit,
    required this.onDelete,
  });

  final _StepDraft step;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tags = [
      formatDurationInput(step.durationSecs),
      if (step.isBreak) 'Break',
      if (step.skipInShort) 'Short: skipped',
      if (step.autoNext) 'Auto-next',
    ].join(' • ');
    final hasNotes = step.notes.isNotEmpty;
    // The theme's cards have no margin; space them here so rows don't touch.
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: ListTile(
          contentPadding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          leading: const Icon(Icons.drag_handle),
          title: Text(step.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            hasNotes ? '$tags\n${step.notes}' : tags,
            maxLines: hasNotes ? 3 : 2,
            overflow: TextOverflow.ellipsis,
          ),
          isThreeLine: hasNotes,
          onTap: onEdit,
          trailing: PopupMenuButton<String>(
            tooltip: 'More for ${step.title}',
            onSelected: (value) => value == 'edit' ? onEdit() : onDelete(),
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepDialog extends StatefulWidget {
  const _StepDialog({this.step, this.store});

  final _StepDraft? step;

  /// Null when images can't be stored here; the image picker is hidden.
  final MediaStore? store;

  @override
  State<_StepDialog> createState() => _StepDialogState();
}

class _StepDialogState extends State<_StepDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _durationController;
  late final TextEditingController _notesController;
  late bool _isBreak;
  late bool _skipInShort;
  late bool _autoNext;
  String? _imagePath;

  @override
  void initState() {
    super.initState();
    final step = widget.step;
    _titleController = TextEditingController(text: step?.title ?? '');
    _durationController = TextEditingController(
      text: formatDurationInput(step?.durationSecs ?? 60),
    );
    _isBreak = step?.isBreak ?? false;
    _skipInShort = step?.skipInShort ?? false;
    _autoNext = step?.autoNext ?? false;
    _imagePath = step?.imagePath;
    _notesController = TextEditingController(text: step?.notes ?? '');
  }

  @override
  void dispose() {
    _titleController.dispose();
    _durationController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Widget _imageRow(MediaStore store) {
    final file = _imagePath == null ? null : store.resolve(_imagePath!);
    if (file == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => _pickImage(store),
          icon: const Icon(Icons.image_outlined),
          label: const Text('Add image'),
        ),
      );
    }
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.file(
            file,
            width: 64,
            height: 64,
            fit: BoxFit.cover,
            semanticLabel: 'Step image',
          ),
        ),
        const Spacer(),
        TextButton(
          onPressed: () => setState(() => _imagePath = null),
          child: const Text('Remove image'),
        ),
      ],
    );
  }

  Future<void> _pickImage(MediaStore store) async {
    final picked = await FilePicker.pickFile(type: FileType.image);
    final path = picked?.path;
    if (path == null) return;
    try {
      final stored = await store.importImage(File(path));
      if (mounted) setState(() => _imagePath = stored);
    } on MediaRejected catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.reason)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      // Two switches plus the image row overflow small screens otherwise.
      scrollable: true,
      title: Text(widget.step == null ? 'Add step' : 'Edit step'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _titleController,
              decoration: const InputDecoration(labelText: 'Title'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Title required'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _durationController,
              decoration: const InputDecoration(labelText: 'Duration (m:ss)'),
              keyboardType: TextInputType.datetime,
              validator: (value) => parseDurationInput(value ?? '') == null
                  ? 'Enter a time like 5:00'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notesController,
              decoration: const InputDecoration(labelText: 'Notes'),
              maxLines: 2,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Break'),
              subtitle: const Text('A rest between steps'),
              value: _isBreak,
              onChanged: (value) => setState(() => _isBreak = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Skip on busy days'),
              subtitle: const Text('Left out of the short version'),
              value: _skipInShort,
              onChanged: (value) => setState(() => _skipInShort = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Auto-next'),
              subtitle: const Text(
                'Start the next step when time runs out. Off: the timer '
                'counts up until you tap Done.',
              ),
              value: _autoNext,
              onChanged: (value) => setState(() => _autoNext = value),
            ),
            if (widget.store != null) _imageRow(widget.store!),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.of(context).pop(
              _StepDraft(
                id: widget.step?.id ?? _newId('step'),
                title: _titleController.text.trim(),
                durationSecs: parseDurationInput(_durationController.text)!,
                notes: _notesController.text.trim(),
                isNew: widget.step?.isNew ?? true,
                isBreak: _isBreak,
                skipInShort: _skipInShort,
                autoNext: _autoNext,
                imagePath: _imagePath,
                audioPath: widget.step?.audioPath,
              ),
            );
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _ScheduleTile extends StatelessWidget {
  const _ScheduleTile({
    required this.schedule,
    required this.onEdit,
    required this.onDelete,
  });

  final _ScheduleDraft schedule;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: ListTile(
          leading: Icon(
            schedule.active
                ? Icons.notifications_active
                : Icons.notifications_off,
          ),
          title: Text(schedule.timeOfDay),
          subtitle: Text(
            '${_patternLabel(schedule.repeatPattern)}${schedule.active ? '' : ' • off'}',
          ),
          trailing: Wrap(
            children: [
              IconButton(
                tooltip: 'Edit reminder',
                icon: const Icon(Icons.edit_outlined),
                onPressed: onEdit,
              ),
              IconButton(
                tooltip: 'Delete reminder',
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScheduleDialog extends StatefulWidget {
  const _ScheduleDialog({this.schedule});

  final _ScheduleDraft? schedule;

  @override
  State<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<_ScheduleDialog> {
  late TimeOfDay _time;
  late String _repeatPattern;
  late bool _active;

  @override
  void initState() {
    super.initState();
    final schedule = widget.schedule;
    _time = _parseTimeOfDay(schedule?.timeOfDay ?? '09:00');
    _repeatPattern = schedule?.repeatPattern ?? 'daily';
    _active = schedule?.active ?? true;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.schedule == null ? 'Add reminder' : 'Edit reminder'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Time'),
            subtitle: Text(_formatTimeOfDay(_time)),
            trailing: const Icon(Icons.schedule),
            onTap: _pickTime,
          ),
          DropdownButtonFormField<String>(
            initialValue: _repeatPattern,
            decoration: const InputDecoration(labelText: 'Repeat'),
            items: const [
              DropdownMenuItem(value: 'daily', child: Text('Daily')),
              DropdownMenuItem(value: 'weekdays', child: Text('Weekdays')),
              DropdownMenuItem(value: 'weekends', child: Text('Weekends')),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _repeatPattern = value);
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Active'),
            value: _active,
            onChanged: (value) => setState(() => _active = value),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop(
              _ScheduleDraft(
                id: widget.schedule?.id ?? _newId('schedule'),
                timeOfDay: _formatTimeOfDay(_time),
                repeatPattern: _repeatPattern,
                active: _active,
                isNew: widget.schedule?.isNew ?? true,
              ),
            );
          },
          child: const Text('Save'),
        ),
      ],
    );
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) setState(() => _time = picked);
  }
}

class _StepDraft {
  const _StepDraft({
    required this.id,
    required this.title,
    required this.durationSecs,
    required this.notes,
    required this.isNew,
    this.isBreak = false,
    this.skipInShort = false,
    this.autoNext = false,
    this.imagePath,
    this.audioPath,
  });

  factory _StepDraft.fromStep(RoutineStep step) => _StepDraft(
    id: step.id,
    title: step.title,
    durationSecs: step.durationSecs,
    notes: step.notes,
    isNew: false,
    isBreak: step.isBreak,
    skipInShort: step.skipInShort,
    autoNext: step.autoNext,
    imagePath: step.imagePath,
    audioPath: step.audioPath,
  );

  final String id;
  final String title;
  final int durationSecs;
  final String notes;
  final bool isNew;
  final bool isBreak;
  final bool skipInShort;
  final bool autoNext;
  final String? imagePath;
  final String? audioPath;
}

class _ScheduleDraft {
  const _ScheduleDraft({
    required this.id,
    required this.timeOfDay,
    required this.repeatPattern,
    required this.active,
    required this.isNew,
  });

  factory _ScheduleDraft.fromSchedule(Schedule schedule) => _ScheduleDraft(
    id: schedule.id,
    timeOfDay: schedule.timeOfDay,
    repeatPattern: schedule.repeatPattern,
    active: schedule.active,
    isNew: false,
  );

  final String id;
  final String timeOfDay;
  final String repeatPattern;
  final bool active;
  final bool isNew;
}
