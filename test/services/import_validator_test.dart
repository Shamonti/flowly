import 'dart:convert';
import 'dart:typed_data';

import 'package:flowly/services/import_validator.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _bytes(Map<String, Object?> json) =>
    Uint8List.fromList(utf8.encode(jsonEncode(json)));

Map<String, Object?> _goldenRoutine({Map<String, Object?>? audio}) {
  final step = <String, Object?>{
    'order': 0,
    'title': 'Stretch',
    'durationSecs': 120,
    'notes': 'Easy pace',
    'isBreak': false,
  };
  if (audio != null) step['audio'] = audio;

  return {
    'name': 'Morning',
    'color': '#0EA5A4',
    'icon': 'sunny',
    'isTemplate': false,
    'steps': [step],
    'schedules': [
      {'timeOfDay': '07:30', 'repeatPattern': 'daily', 'active': true},
    ],
  };
}

Map<String, Object?> _golden({Map<String, Object?>? audio, Object? media}) {
  final json = <String, Object?>{
    'schemaVersion': 1,
    'routines': [_goldenRoutine(audio: audio)],
  };
  if (media != null) json['media'] = media;
  return json;
}

void main() {
  test('accepts a golden fixture and builds the correct preview', () {
    final result = validateImport(_bytes(_golden()));

    expect(result.ok, isTrue);
    expect(result.errors, isEmpty);
    expect(result.preview, hasLength(1));
    expect(result.preview.single.name, 'Morning');
    expect(result.preview.single.stepCount, 1);
    expect(result.bundle!.routines.single.steps.single.title, 'Stretch');
    // Older backups have no skipInShort key.
    expect(result.bundle!.routines.single.steps.single.skipInShort, isFalse);
  });

  test('reads skipInShort and rejects a non-bool value', () {
    Map<String, Object?> withFlag(Object? value) {
      final json = _golden();
      final steps = ((json['routines'] as List)[0] as Map)['steps'] as List;
      (steps[0] as Map<String, Object?>)['skipInShort'] = value;
      return json;
    }

    final ok = validateImport(_bytes(withFlag(true)));
    expect(ok.bundle!.routines.single.steps.single.skipInShort, isTrue);

    final bad = validateImport(_bytes(withFlag('yes')));
    expect(bad.ok, isFalse);
    expect(bad.errors.join(), contains('skipInShort invalid'));
  });

  test('step autoNext is optional, bool-only; old routine key is ignored', () {
    Map<String, Object?> withFlag(Object? value) {
      final json = _golden();
      final routine = (json['routines'] as List)[0] as Map<String, Object?>;
      routine['autoNext'] = true; // Pre per-step backups had this.
      ((routine['steps'] as List)[0] as Map<String, Object?>)['autoNext'] =
          value;
      return json;
    }

    final missing = validateImport(_bytes(_golden()));
    expect(missing.bundle!.routines.single.steps.single.autoNext, isFalse);

    final ok = validateImport(_bytes(withFlag(true)));
    expect(ok.ok, isTrue);
    expect(ok.bundle!.routines.single.steps.single.autoNext, isTrue);

    final bad = validateImport(_bytes(withFlag('yes')));
    expect(bad.ok, isFalse);
    expect(bad.errors.join(), contains('autoNext invalid'));
  });

  test('accepts a golden fixture with embedded media', () {
    final bytes = utf8.encode('fake-audio-bytes');
    final json = _golden(
      audio: {'path': 'media/original.mp3', 'mediaKey': 'm0'},
      media: {'m0': base64Encode(bytes)},
    );

    final result = validateImport(_bytes(json));

    expect(result.ok, isTrue);
    final audio = result.bundle!.routines.single.steps.single.audio;
    expect(audio, isNotNull);
    expect(audio!.extension, 'mp3');
    expect(audio.bytes, bytes);
  });

  test('rejects files larger than the 2MB cap', () {
    final raw = Uint8List(kMaxImportJsonBytes + 1);
    final result = validateImport(raw);

    expect(result.ok, isFalse);
    expect(result.errors, isNotEmpty);
  });

  test('rejects malformed JSON', () {
    final result = validateImport(Uint8List.fromList(utf8.encode('{not json')));

    expect(result.ok, isFalse);
  });

  test('rejects an unsupported schema version', () {
    final json = _golden()..['schemaVersion'] = 999;

    final result = validateImport(_bytes(json));

    expect(result.ok, isFalse);
  });

  test('rejects bad field types', () {
    final json = _golden();
    (json['routines'] as List).cast<Map<String, Object?>>()[0]['isTemplate'] =
        'not-a-bool';

    final result = validateImport(_bytes(json));

    expect(result.ok, isFalse);
  });

  test('rejects a step with a non-integer duration', () {
    final json = _golden();
    final step = ((json['routines'] as List)[0] as Map)['steps'] as List;
    (step[0] as Map<String, Object?>)['durationSecs'] = 'sixty';

    final result = validateImport(_bytes(json));

    expect(result.ok, isFalse);
  });

  test('rejects more than 500 total steps', () {
    final steps = List.generate(
      501,
      (i) => {
        'order': i,
        'title': 'Step $i',
        'durationSecs': 10,
        'notes': '',
        'isBreak': false,
      },
    );
    final json = {
      'schemaVersion': 1,
      'routines': [
        {
          'name': 'Huge',
          'color': '#0EA5A4',
          'icon': 'sunny',
          'isTemplate': false,
          'steps': steps,
          'schedules': [],
        },
      ],
    };

    final result = validateImport(_bytes(json));

    expect(result.ok, isFalse);
  });

  group('media path traversal', () {
    test('rejects a path containing ..', () {
      final json = _golden(
        audio: {'path': 'media/../../etc/passwd.mp3', 'mediaKey': 'm0'},
        media: {'m0': base64Encode(utf8.encode('x'))},
      );

      final result = validateImport(_bytes(json));

      expect(result.ok, isFalse);
    });

    test('rejects an absolute unix path', () {
      final json = _golden(
        audio: {'path': '/etc/passwd.mp3', 'mediaKey': 'm0'},
        media: {'m0': base64Encode(utf8.encode('x'))},
      );

      final result = validateImport(_bytes(json));

      expect(result.ok, isFalse);
    });

    test('rejects an absolute windows path', () {
      final json = _golden(
        audio: {'path': r'C:\secrets\audio.mp3', 'mediaKey': 'm0'},
        media: {'m0': base64Encode(utf8.encode('x'))},
      );

      final result = validateImport(_bytes(json));

      expect(result.ok, isFalse);
    });

    test('rejects an unsupported file extension', () {
      final json = _golden(
        audio: {'path': 'media/payload.exe', 'mediaKey': 'm0'},
        media: {'m0': base64Encode(utf8.encode('x'))},
      );

      final result = validateImport(_bytes(json));

      expect(result.ok, isFalse);
    });

    test('rejects media bytes larger than the per-file cap', () {
      final big = base64Encode(Uint8List(kMaxMediaBytes + 1));
      final json = _golden(
        audio: {'path': 'media/original.mp3', 'mediaKey': 'm0'},
        media: {'m0': big},
      );

      final result = validateImport(_bytes(json));

      expect(result.ok, isFalse);
    });

    test('rejects a mediaKey that is missing from the media map', () {
      final json = _golden(
        audio: {'path': 'media/original.mp3', 'mediaKey': 'missing'},
        media: {'m0': base64Encode(utf8.encode('x'))},
      );

      final result = validateImport(_bytes(json));

      expect(result.ok, isFalse);
    });
  });
}
