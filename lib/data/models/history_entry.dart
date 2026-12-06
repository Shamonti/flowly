import 'package:hive/hive.dart';

class HistoryEntry {
  const HistoryEntry({
    required this.id,
    required this.routineId,
    required this.startedAt,
    required this.endedAt,
    required this.stepsCompleted,
    required this.totalTimeSecs,
    this.detailJson,
  });

  final String id;
  final String routineId;
  final DateTime startedAt;
  final DateTime endedAt;
  final int stepsCompleted;
  final int totalTimeSecs;
  final String? detailJson;

  HistoryEntry copyWith({String? detailJson}) => HistoryEntry(
    id: id,
    routineId: routineId,
    startedAt: startedAt,
    endedAt: endedAt,
    stepsCompleted: stepsCompleted,
    totalTimeSecs: totalTimeSecs,
    detailJson: detailJson ?? this.detailJson,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'routineId': routineId,
    'startedAt': startedAt.toIso8601String(),
    'endedAt': endedAt.toIso8601String(),
    'stepsCompleted': stepsCompleted,
    'totalTimeSecs': totalTimeSecs,
    'detailJson': detailJson,
  };

  factory HistoryEntry.fromJson(Map<String, Object?> json) => HistoryEntry(
    id: json['id']! as String,
    routineId: json['routineId']! as String,
    startedAt: DateTime.parse(json['startedAt']! as String),
    endedAt: DateTime.parse(json['endedAt']! as String),
    stepsCompleted: json['stepsCompleted']! as int,
    totalTimeSecs: json['totalTimeSecs']! as int,
    detailJson: json['detailJson'] as String?,
  );
}

class HistoryEntryAdapter extends TypeAdapter<HistoryEntry> {
  @override
  final int typeId = 4;

  @override
  HistoryEntry read(BinaryReader reader) {
    final fields = <int, dynamic>{
      for (var i = 0, count = reader.readByte(); i < count; i++)
        reader.readByte(): reader.read(),
    };
    return HistoryEntry(
      id: fields[0] as String,
      routineId: fields[1] as String,
      startedAt: fields[2] as DateTime,
      endedAt: fields[3] as DateTime,
      stepsCompleted: fields[4] as int,
      totalTimeSecs: fields[5] as int,
      detailJson: fields[6] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, HistoryEntry obj) {
    writer
      ..writeByte(7)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.routineId)
      ..writeByte(2)
      ..write(obj.startedAt)
      ..writeByte(3)
      ..write(obj.endedAt)
      ..writeByte(4)
      ..write(obj.stepsCompleted)
      ..writeByte(5)
      ..write(obj.totalTimeSecs)
      ..writeByte(6)
      ..write(obj.detailJson);
  }
}
