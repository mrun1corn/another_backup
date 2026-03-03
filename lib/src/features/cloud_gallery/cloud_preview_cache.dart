import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/models.dart';

class CloudPreviewCache {
  CloudPreviewCache({
    this.maxBytes = 200 * 1024 * 1024,
    this.ttl = const Duration(days: 7),
  });

  final int maxBytes;
  final Duration ttl;

  Future<Directory> _baseDir() async {
    final Directory temp = await getTemporaryDirectory();
    final Directory dir = Directory(p.join(temp.path, 'cloud_preview_cache'));
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  String _nameFor(TelegramSavedMessageDocument doc) {
    final String key = '${doc.remoteChatId}:${doc.remoteMessageId}:${doc.fileName}';
    return '${base64Url.encode(utf8.encode(key)).replaceAll('=', '')}.bin';
  }

  Future<File?> get(TelegramSavedMessageDocument doc) async {
    final Directory dir = await _baseDir();
    final File file = File(p.join(dir.path, _nameFor(doc)));
    if (!file.existsSync()) {
      return null;
    }
    final DateTime modified = file.lastModifiedSync();
    if (DateTime.now().difference(modified) > ttl) {
      await file.delete();
      return null;
    }
    return file;
  }

  Future<File> put(TelegramSavedMessageDocument doc, String sourcePath) async {
    final Directory dir = await _baseDir();
    final File target = File(p.join(dir.path, _nameFor(doc)));
    await File(sourcePath).copy(target.path);
    await _evictIfNeeded(dir);
    return target;
  }

  Future<void> _evictIfNeeded(Directory dir) async {
    final List<FileSystemEntity> entities = dir.listSync();
    final List<File> files = entities.whereType<File>().toList();
    int total = 0;
    for (final File f in files) {
      total += f.lengthSync();
    }
    if (total <= maxBytes) {
      return;
    }

    files.sort((File a, File b) =>
        a.lastModifiedSync().millisecondsSinceEpoch.compareTo(
          b.lastModifiedSync().millisecondsSinceEpoch,
        ));

    for (final File file in files) {
      if (total <= maxBytes) {
        break;
      }
      final int len = file.lengthSync();
      await file.delete();
      total -= len;
    }
  }
}
