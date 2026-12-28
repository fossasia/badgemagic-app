import 'dart:convert';
import 'dart:io';

import 'package:badgemagic/storage/file_queue.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

class FileStorage {
  static const Uuid _uuid = Uuid();
  static const badgeTextFilename = 'badge_original_texts.json';
  static const badgeClipartPrefix = 'data_badge-';

  static final _unsafeCharacters = RegExp(r'[/\\\x00-\x1f]');

  static final _deviceName = RegExp(
      r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)',
      caseSensitive: false);

  static bool isValidBadgeName(String name, {bool existing = false}) {
    final trimmed = name.trim();
    return trimmed.isNotEmpty &&
        trimmed != '.' &&
        trimmed != '..' &&
        !name.contains(_unsafeCharacters) &&
        (existing ||
            (!name.contains(RegExp(r'[<>:"|?*]')) &&
                !_deviceName.hasMatch(trimmed))) &&
        '${trimmed.toLowerCase()}.json' != badgeTextFilename;
  }

  static Future<Set<String>> jsonNames() async {
    final directory = await getApplicationDocumentsDirectory();
    return directory
        .list(followLinks: false)
        .map((entry) => entry.uri.pathSegments.last)
        .where((filename) => filename.toLowerCase().endsWith('.json'))
        .map((filename) => filename.substring(0, filename.length - 5))
        .toSet();
  }

  /// Keep the spelling of an existing name when confirming an overwrite.
  static Future<String?> matchingBadgeName(String name,
      {String? excluding}) async {
    final names = await jsonNames();
    if (names.contains(name) && '$name.json' != excluding) return name;
    final key = name.trim().toLowerCase();
    return names
        .where((base) =>
            '$base.json' != excluding && base.trim().toLowerCase() == key)
        .firstOrNull;
  }

  static Future<String> filePath(String filename) async {
    if (filename.contains(_unsafeCharacters) ||
        filename == '.' ||
        filename == '..') {
      throw const FormatException('Invalid filename');
    }
    final directory = await getApplicationDocumentsDirectory();
    return '${directory.path}/$filename';
  }

  // All badges use the same text index. Hold one queue across name selection,
  // conversion, the disk commit and publication to the in-memory cache.
  static final _files = FileQueue();
  FileStorage._();

  static Future<T> transaction<T>(Future<T> Function(FileStorage) action) =>
      _files.run(() async {
        final storage = FileStorage._();
        await storage._recover();
        return action(storage);
      });

  static Future<File> write(String filename, String data,
          {bool overwrite = false}) =>
      transaction((storage) async {
        await storage
            .commit({filename: data}, create: {if (!overwrite) filename});
        return File(await filePath(filename));
      });

  // Staging and publication are in the same directory. There is no empty
  // destination file for a failed or interrupted create to leave behind.
  static Future<File> _stage(File target, String content) async {
    final temp = File('${target.parent.path}/.${_uuid.v4()}.tmp');
    try {
      return await temp.writeAsString(content, flush: true);
    } catch (_) {
      if (await temp.exists()) await temp.delete();
      rethrow;
    }
  }

  static const _journal = '.badge-undo';

  static Future<File> _jsonFile(String name) async {
    if (!name.endsWith('.json')) {
      throw const FormatException('Invalid JSON filename');
    }
    return File(await filePath(name));
  }

  /// A null value deletes the file. An interrupted group is undone before
  /// the next operation, including the first library load after a restart.
  Future<void> commit(Map<String, String?> changes,
      {Set<String> create = const {}}) async {
    if (changes.isEmpty) return;
    final staged = <File, File?>{};
    final undo = <String, List<String?>>{};
    final journal = File(await filePath(_journal));
    try {
      for (final entry in changes.entries) {
        final target = await _jsonFile(entry.key);
        final content = entry.value;
        final exists = await target.exists();
        if (exists && create.contains(entry.key)) {
          throw FileSystemException('File already exists', target.path);
        }
        if (changes.length > 1) {
          undo[entry.key] = [
            if (exists) await target.readAsString() else null,
            content
          ];
        }
        staged[target] = content == null ? null : await _stage(target, content);
      }
      if (undo.isNotEmpty) {
        final pending = await _stage(journal, jsonEncode(undo));
        try {
          pending.renameSync(journal.path);
        } finally {
          if (pending.existsSync()) pending.deleteSync();
        }
      }
      // No await between the final check and rename in this isolate.
      for (final entry in staged.entries) {
        final target = entry.key;
        final temp = entry.value;
        if (temp == null) {
          target.deleteSync();
        } else {
          if (create.contains(target.uri.pathSegments.last) &&
              FileSystemEntity.typeSync(target.path, followLinks: false) !=
                  FileSystemEntityType.notFound) {
            throw FileSystemException('File already exists', target.path);
          }
          temp.renameSync(target.path);
        }
      }
      if (undo.isNotEmpty) journal.deleteSync();
    } catch (_) {
      await _recover();
      rethrow;
    } finally {
      for (final file in staged.values.whereType<File>()) {
        if (file.existsSync()) file.deleteSync();
      }
    }
  }

  Future<void> _recover() async {
    final journal = File(await filePath(_journal));
    if (!await journal.exists()) return;
    final undo =
        jsonDecode(await journal.readAsString()) as Map<String, dynamic>;
    for (final entry in undo.entries) {
      final target = await _jsonFile(entry.key);
      final before = entry.value[0] as String?;
      final after = entry.value[1] as String?;
      final current =
          await target.exists() ? await target.readAsString() : null;
      // Do not undo a file that has since been replaced independently.
      if (current != after || before == after) continue;
      if (before == null) {
        await target.delete();
      } else {
        final temp = await _stage(target, before);
        await temp.rename(target.path);
      }
    }
    await journal.delete();
  }

  static String generateUniqueFilename({bool fromBadge = false}) {
    final String uniqueId = _uuid.v4();
    final String timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    final prefix = fromBadge ? badgeClipartPrefix : 'data_';
    return '$prefix${timestamp}_$uniqueId.json';
  }
}
