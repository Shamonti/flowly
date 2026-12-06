import 'package:hive/hive.dart';

class Routine {
  const Routine({
    required this.id,
    required this.name,
    required this.color,
    required this.icon,
    required this.createdAt,
    required this.updatedAt,
    required this.isTemplate,
    this.autoNext = true,
  });

  final String id;
  final String name;
  final String color;
  final String icon;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isTemplate;

  /// False: each step waits for a manual "Done" after its timer ends.
  final bool autoNext;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    'icon': icon,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'isTemplate': isTemplate,
    'autoNext': autoNext,
  };

  factory Routine.fromJson(Map<String, Object?> json) => Routine(
    id: json['id']! as String,
    name: json['name']! as String,
    color: json['color']! as String,
    icon: json['icon']! as String,
    createdAt: DateTime.parse(json['createdAt']! as String),
    updatedAt: DateTime.parse(json['updatedAt']! as String),
    isTemplate: json['isTemplate']! as bool,
    autoNext: json['autoNext'] as bool? ?? true,
  );
}

class RoutineAdapter extends TypeAdapter<Routine> {
  @override
  final int typeId = 1;

  @override
  Routine read(BinaryReader reader) {
    final fields = <int, dynamic>{
      for (var i = 0, count = reader.readByte(); i < count; i++)
        reader.readByte(): reader.read(),
    };
    return Routine(
      id: fields[0] as String,
      name: fields[1] as String,
      color: fields[2] as String,
      icon: fields[3] as String,
      createdAt: fields[4] as DateTime,
      updatedAt: fields[5] as DateTime,
      isTemplate: fields[6] as bool,
      autoNext: fields[7] as bool? ?? true,
    );
  }

  @override
  void write(BinaryWriter writer, Routine obj) {
    writer
      ..writeByte(8)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(obj.color)
      ..writeByte(3)
      ..write(obj.icon)
      ..writeByte(4)
      ..write(obj.createdAt)
      ..writeByte(5)
      ..write(obj.updatedAt)
      ..writeByte(6)
      ..write(obj.isTemplate)
      ..writeByte(7)
      ..write(obj.autoNext);
  }
}
