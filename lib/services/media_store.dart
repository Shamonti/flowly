import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'import_validator.dart' show kImageExtensions, kMaxMediaBytes;

/// Thrown when a picked file can't become step media; [reason] is user copy.
class MediaRejected implements Exception {
  const MediaRejected(this.reason);

  final String reason;

  @override
  String toString() => 'MediaRejected: $reason';
}

final mediaStoreProvider = FutureProvider<MediaStore>((ref) async {
  return MediaStore((await getApplicationDocumentsDirectory()).path);
});

/// Owns files under app documents `media/`. Every stored path is
/// `media/{uuid}.{ext}`, and every read goes through [resolve], which
/// refuses anything that would land outside that directory.
class MediaStore {
  MediaStore(this.appDocsPath);

  final String appDocsPath;
  static const _uuid = Uuid();

  /// Copies [source] in as a step image; returns its relative path.
  Future<String> importImage(File source) async {
    final dot = source.path.lastIndexOf('.');
    final ext = dot < 0 ? '' : source.path.substring(dot + 1).toLowerCase();
    if (!kImageExtensions.contains(ext)) {
      throw const MediaRejected('Use a JPG, PNG or WebP image.');
    }
    if (await source.length() > kMaxMediaBytes) {
      throw const MediaRejected('Image is larger than 5 MB.');
    }
    final dir = Directory('$appDocsPath/media');
    if (!await dir.exists()) await dir.create(recursive: true);
    final name = '${_uuid.v4()}.$ext';
    await source.copy('${dir.path}/$name');
    return 'media/$name';
  }

  /// Deletes a stored media file; unknown or unsafe paths are ignored.
  Future<void> delete(String? relativePath) async {
    if (relativePath == null) return;
    final file = resolve(relativePath);
    if (file != null && await file.exists()) await file.delete();
  }

  File? resolve(String relativePath) =>
      resolveMediaFile(relativePath, appDocsPath);
}

/// Resolves [relativePath] against the app's `media/` directory, or
/// returns null if it's absolute, contains `..`, or canonicalizes to
/// somewhere outside that directory. Stored paths are always generated
/// by the app, but this guards against a tampered/corrupt record
/// turning export or display into an arbitrary file read.
File? resolveMediaFile(String relativePath, String appDocsPath) {
  if (relativePath.isEmpty ||
      relativePath.startsWith('/') ||
      relativePath.startsWith(r'\') ||
      relativePath.contains('..') ||
      RegExp(r'^[a-zA-Z]:').hasMatch(relativePath)) {
    return null;
  }
  final mediaDirPath = _canonicalize('$appDocsPath/media');
  final filePath = _canonicalize('$appDocsPath/$relativePath');
  if (filePath != mediaDirPath &&
      !filePath.startsWith('$mediaDirPath${Platform.pathSeparator}')) {
    return null;
  }
  return File(filePath);
}

String _canonicalize(String rawPath) =>
    Uri.file(rawPath).normalizePath().toFilePath();
