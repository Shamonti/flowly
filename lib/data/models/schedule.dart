import 'package:hive/hive.dart';

class Schedule {
  const Schedule({
    required this.id,
    required this.routineId,
    required this.timeOfDay,
    required this.repeatPattern,
    required this.active,
    this.alarm = false,
  });

  final String id;
  final String routineId;
  final String timeOfDay;
  final String repeatPattern;
  final bool active;

  /// Ring as an exact, full-screen alarm instead of a quiet notification.
  final bool alarm;

  Map<String, Object?> toJson() => {
    'id': id,
    'routineId': routineId,
    'timeOfDay': timeOfDay,
    'repeatPattern': repeatPattern,
    'active': active,
    'alarm': alarm,
  };

  factory Schedule.fromJson(Map<String, Object?> json) => Schedule(
    id: json['id']! as String,
    routineId: json['routineId']! as String,
    timeOfDay: json['timeOfDay']! as String,
    repeatPattern: json['repeatPattern']! as String,
    active: json['active']! as bool,
    alarm: json['alarm'] as bool? ?? false,
  );
}

class ScheduleAdapter extends TypeAdapter<Schedule> {
  @override
  final int typeId = 3;

  @override
  Schedule read(BinaryReader reader) {
    final fields = <int, dynamic>{
      for (var i = 0, count = reader.readByte(); i < count; i++)
        reader.readByte(): reader.read(),
    };
    return Schedule(
      id: fields[0] as String,
      routineId: fields[1] as String,
      timeOfDay: fields[2] as String,
      repeatPattern: fields[3] as String,
      active: fields[4] as bool,
      alarm: fields[5] as bool? ?? false,
    );
  }

  @override
  void write(BinaryWriter writer, Schedule obj) {
    writer
      ..writeByte(6)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.routineId)
      ..writeByte(2)
      ..write(obj.timeOfDay)
      ..writeByte(3)
      ..write(obj.repeatPattern)
      ..writeByte(4)
      ..write(obj.active)
      ..writeByte(5)
      ..write(obj.alarm);
  }
}
