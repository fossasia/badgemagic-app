import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:badgemagic/models/community_badge.dart';
import 'package:badgemagic/others/byte_array_utils.dart';
import 'package:badgemagic/others/community_badge_converter.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Loads designs from https://github.com/fossasia/badgemagic-art.
class CommunityBadgeRepository {
  static const String _bundledIndex = 'assets/community/index.json';
  static const String _indexFile = 'index.json';
  static const Duration _timeout = Duration(seconds: 15);
  static const int _maxDownloadBytes = 512 * 1024;
  static final Uri _libraryUrl = Uri.parse(
      'https://raw.githubusercontent.com/fossasia/badgemagic-art/main/');

  final http.Client _client;
  final AssetBundle _assets;

  CommunityBadgeRepository({http.Client? client, AssetBundle? assets})
      : _client = client ?? http.Client(),
        _assets = assets ?? rootBundle;

  /// Returns the online index, else the last downloaded one, else the bundled
  /// one.
  Future<List<CommunityBadge>> loadIndex() async {
    try {
      final bytes = await _download(_indexFile);
      final badges = parseIndex(utf8.decode(bytes));
      await _writeCache(_indexFile, bytes);
      return badges;
    } catch (e) {
      logger.i('Community index is not available online: $e');
    }
    try {
      final cached = await _cacheFile(_indexFile);
      return parseIndex(await cached.readAsString());
    } catch (e) {
      logger.w('Ignoring the cached community index: $e');
    }
    return parseIndex(await _assets.loadString(_bundledIndex));
  }

  /// Returns the online design, as it can change, else the last downloaded one.
  Future<BadgeFrames> loadFrames(CommunityBadge badge) async {
    final cacheName = '${badge.id}.png';
    try {
      final bytes = await _download(badge.file);
      final frames = CommunityBadgeConverter.decode(bytes);
      await _writeCache(cacheName, bytes);
      return frames;
    } catch (e) {
      logger.i('Design ${badge.id} is not available online: $e');
    }
    final cached = await _cacheFile(cacheName);
    return CommunityBadgeConverter.decode(await cached.readAsBytes());
  }

  void dispose() => _client.close();

  /// Skips invalid entries, so one bad design does not hide the others. An
  /// index without any valid entry is rejected.
  static List<CommunityBadge> parseIndex(String source) {
    final index = jsonDecode(source);
    if (index is! Map<String, dynamic> ||
        index['version'] != 1 ||
        index['designs'] is! List) {
      throw const FormatException('Unsupported community index');
    }

    final badges = <String, CommunityBadge>{};
    for (final entry in index['designs'] as List) {
      try {
        final badge = CommunityBadge.fromJson(entry as Map<String, dynamic>);
        badges.putIfAbsent(badge.id, () => badge);
      } catch (e) {
        logger.w('Skipping a community badge: $e');
      }
    }
    if (badges.isEmpty) {
      throw const FormatException('The community index has no valid designs');
    }
    return badges.values.toList();
  }

  Future<Uint8List> _download(String path) async {
    final abort = Completer<void>();
    final timer = Timer(_timeout, abort.complete);
    try {
      final response = await _client.send(http.AbortableRequest(
          'GET', _libraryUrl.resolve(path),
          abortTrigger: abort.future));
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode} for $path');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        bytes.add(chunk);
        if (bytes.length > _maxDownloadBytes) {
          throw HttpException('$path is too large');
        }
      }
      return bytes.takeBytes();
    } finally {
      timer.cancel();
      if (!abort.isCompleted) abort.complete();
    }
  }

  /// A failed write only costs the offline copy. The rename keeps the previous
  /// copy intact if the write is interrupted.
  Future<void> _writeCache(String name, Uint8List bytes) async {
    try {
      final target = await _cacheFile(name);
      final temporary = File('${target.path}.tmp');
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(target.path);
    } catch (e) {
      logger.w('Could not cache $name: $e');
    }
  }

  Future<File> _cacheFile(String name) async {
    final cache = await getApplicationCacheDirectory();
    final folder = Directory('${cache.path}/community_badges');
    await folder.create(recursive: true);
    return File('${folder.path}/$name');
  }
}
