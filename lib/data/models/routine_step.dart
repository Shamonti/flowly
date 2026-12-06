import 'package:hive/hive.dart';

class RoutineStep {
  const RoutineStep({
    required this.id,
    required this.routineId,
    required this.order,
    required this.title,
    required this.durationSecs,
    required this.notes,
    this.audioPath,
    this.imagePath,
    this.isBreak = false,
    this.skipInShort = false,
    this.autoNext = false,
  });

  final String id;
  final String routineId;
  final int order;
  final String title;
  final int durationSecs;
  final String notes;
  final String? audioPath;
  final String? imagePath;
  final bool isBreak;

  /// Left out when the routine runs as its short (busy-day) version.
  final bool skipInShort;

  /// True: the next step starts when time runs out. False (default): the
  /// timer counts up in overtime until the user taps Done.
  final bool autoNext;

  Map<String, Object?> toJson() => {
    'id': id,
    'routineId': routineId,
    'order': order,
    'title': title,
    'durationSecs': durationSecs,
    'notes': notes,
    'audioPath': audioPath,
    'imagePath': imagePath,
    'isBreak': isBreak,
    'skipInShort': skipInShort,
    'autoNext': autoNext,
  };

  factory RoutineStep.fromJson(Map<String, Object?> json) => RoutineStep(
    id: json['id']! as String,
    routineId: json['routineId']! as String,
    order: json['order']! as int,
    title: json['title']! as String,
    durationSecs: json['durationSecs']! as int,
    notes: json['notes']! as String,
    audioPath: json['audioPath'] as String?,
    imagePath: json['imagePath'] as String?,
    isBreak: json['isBreak'] as bool? ?? false,
    skipInShort: json['skipInShort'] as bool? ?? false,
    autoNext: json['autoNext'] as bool? ?? false,
  );
}

typedef Step = RoutineStep;

class RoutineStepAdapter extends TypeAdapter<RoutineStep> {
  @override
  final int typeId = 2;

  @override
  RoutineStep read(BinaryReader reader) {
    final fields = <int, dynamic>{
      for (var i = 0, count = reader.readByte(); i < count; i++)
        reader.readByte(): reader.read(),
    };
    return RoutineStep(
      id: fields[0] as String,
      routineId: fields[1] as String,
      order: fields[2] as int,
      title: fields[3] as String,
      durationSecs: fields[4] as int,
      notes: fields[5] as String,
      audioPath: fields[6] as String?,
      imagePath: fields[7] as String?,
      isBreak: fields[8] as bool? ?? false,
      skipInShort: fields[9] as bool? ?? false,
      autoNext: fields[10] as bool? ?? false,
    );
  }

  @override
  void write(BinaryWriter writer, RoutineStep obj) {
    writer
      ..writeByte(11)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.routineId)
      ..writeByte(2)
      ..write(obj.order)
      ..writeByte(3)
      ..write(obj.title)
      ..writeByte(4)
      ..write(obj.durationSecs)
      ..writeByte(5)
      ..write(obj.notes)
      ..writeByte(6)
      ..write(obj.audioPath)
      ..writeByte(7)
      ..write(obj.imagePath)
      ..writeByte(8)
      ..write(obj.isBreak)
      ..writeByte(9)
      ..write(obj.skipInShort)
      ..writeByte(10)
      ..write(obj.autoNext);
  }
}
