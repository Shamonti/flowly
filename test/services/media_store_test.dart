import 'dart:io';

import 'package:flowly/services/media_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory docs;
  late MediaStore store;

  setUp(() {
    docs = Directory.systemTemp.createTempSync('flowly_media_');
    store = MediaStore(docs.path);
  });
  tearDown(() => docs.deleteSync(recursive: true));

  test(
    'importImage copies into media/{uuid}.ext and delete removes it',
    () async {
      final src = File('${docs.path}/pic.PNG')..writeAsBytesSync([1, 2, 3]);

      final path = await store.importImage(src);
      expect(path, matches(RegExp(r'^media/[0-9a-f-]{36}\.png$')));
      final stored = store.resolve(path)!;
      expect(stored.readAsBytesSync(), [1, 2, 3]);

      await store.delete(path);
      expect(stored.existsSync(), isFalse);
    },
  );

  test('importImage rejects non-image extensions', () async {
    final src = File('${docs.path}/notes.txt')..writeAsStringSync('x');
    expect(store.importImage(src), throwsA(isA<MediaRejected>()));
  });

  test('resolve refuses paths outside media/', () {
    expect(store.resolve('../secret.png'), isNull);
    expect(store.resolve('/etc/passwd'), isNull);
    expect(store.resolve('other/a.png'), isNull);
    expect(store.resolve(''), isNull);
  });
}
