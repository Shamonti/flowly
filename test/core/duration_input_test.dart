import 'package:flowly/core/duration_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parseDurationInput accepts seconds and m:ss', () {
    expect(parseDurationInput('90'), 90);
    expect(parseDurationInput('1:30'), 90);
    expect(parseDurationInput('1:5'), 65);
    expect(parseDurationInput(' 2:00 '), 120);
  });

  test('parseDurationInput rejects zero, junk and bad seconds', () {
    expect(parseDurationInput('0:00'), isNull);
    expect(parseDurationInput('0'), isNull);
    expect(parseDurationInput('abc'), isNull);
    expect(parseDurationInput('1:75'), isNull);
    expect(parseDurationInput('-5'), isNull);
    expect(parseDurationInput(''), isNull);
  });

  test('formatDurationInput pads seconds', () {
    expect(formatDurationInput(65), '1:05');
    expect(formatDurationInput(600), '10:00');
  });
}
