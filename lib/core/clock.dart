import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Wall-clock time source. Exists so tests can jump time without real delays.
abstract class Clock {
  DateTime now();
}

class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime now() => DateTime.now();
}

final clockProvider = Provider<Clock>((ref) => const SystemClock());
