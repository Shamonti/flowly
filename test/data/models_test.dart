import 'package:flowly/data/models/history_entry.dart';
import 'package:flowly/data/models/routine.dart';
import 'package:flowly/data/models/routine_step.dart';
import 'package:flowly/data/models/schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('models round trip through JSON', () {
    final createdAt = DateTime.utc(2026, 1, 2, 3, 4, 5);
    final updatedAt = DateTime.utc(2026, 1, 3, 3, 4, 5);
    final startedAt = DateTime.utc(2026, 1, 4, 3, 4, 5);
    final endedAt = DateTime.utc(2026, 1, 4, 3, 14, 5);

    expect(
      Routine.fromJson(
        Routine(
          id: 'routine-1',
          name: 'Morning',
          color: '#0EA5A4',
          icon: 'sunny',
          createdAt: createdAt,
          updatedAt: updatedAt,
          isTemplate: true,
        ).toJson(),
      ),
      isA<Routine>()
          .having((routine) => routine.id, 'id', 'routine-1')
          .having((routine) => routine.isTemplate, 'isTemplate', true),
    );

    expect(
      RoutineStep.fromJson(
        const RoutineStep(
          id: 'step-1',
          routineId: 'routine-1',
          order: 1,
          title: 'Stretch',
          durationSecs: 300,
          notes: 'Easy',
          audioPath: 'media/audio.mp3',
          imagePath: 'media/image.jpg',
        ).toJson(),
      ),
      isA<RoutineStep>()
          .having((step) => step.order, 'order', 1)
          .having((step) => step.audioPath, 'audioPath', 'media/audio.mp3'),
    );

    const short = RoutineStep(
      id: 'step-2',
      routineId: 'routine-1',
      order: 2,
      title: 'Meditation',
      durationSecs: 360,
      notes: '',
      skipInShort: true,
    );
    expect(RoutineStep.fromJson(short.toJson()).skipInShort, isTrue);
    // Records saved before the short version read as "keep".
    expect(
      RoutineStep.fromJson(short.toJson()..remove('skipInShort')).skipInShort,
      isFalse,
    );

    // Auto-next defaults off (count up); records without the key read off.
    expect(short.autoNext, isFalse);
    const auto = RoutineStep(
      id: 'step-3',
      routineId: 'routine-1',
      order: 3,
      title: 'Brush teeth',
      durationSecs: 120,
      notes: '',
      autoNext: true,
    );
    expect(RoutineStep.fromJson(auto.toJson()).autoNext, isTrue);
    expect(
      RoutineStep.fromJson(auto.toJson()..remove('autoNext')).autoNext,
      isFalse,
    );

    expect(
      Schedule.fromJson(
        const Schedule(
          id: 'schedule-1',
          routineId: 'routine-1',
          timeOfDay: '07:30',
          repeatPattern: 'weekdays',
          active: true,
        ).toJson(),
      ),
      isA<Schedule>()
          .having((schedule) => schedule.timeOfDay, 'timeOfDay', '07:30')
          .having((schedule) => schedule.active, 'active', true),
    );

    expect(
      HistoryEntry.fromJson(
        HistoryEntry(
          id: 'history-1',
          routineId: 'routine-1',
          startedAt: startedAt,
          endedAt: endedAt,
          stepsCompleted: 3,
          totalTimeSecs: 600,
          detailJson: '{"done":true}',
        ).toJson(),
      ),
      isA<HistoryEntry>()
          .having((entry) => entry.stepsCompleted, 'stepsCompleted', 3)
          .having((entry) => entry.detailJson, 'detailJson', '{"done":true}'),
    );
  });
}
