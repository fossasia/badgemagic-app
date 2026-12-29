import 'dart:convert';
import 'dart:io';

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
    final cached = await _cacheFile(_indexFile);
    try {
      final bytes = await _download(_indexFile);
      final badges = parseIndex(utf8.decode(bytes));
      await cached.writeAsBytes(bytes);
      return badges;
    } catch (e) {
      logger.i('Community index is not available online: $e');
    }
    try {
      if (await cached.exists()) {
        return parseIndex(await cached.readAsString());
      }
    } catch (e) {
      logger.w('Ignoring the cached community index: $e');
    }
    return parseIndex(await _assets.loadString(_bundledIndex));
  }

  Future<BadgeFrames> loadFrames(CommunityBadge badge) async {
    final cached = await _cacheFile('${badge.id}.png');
    if (await cached.exists()) {
      try {
        return CommunityBadgeConverter.decode(await cached.readAsBytes());
      } catch (e) {
        logger.w('Ignoring the cached design ${badge.id}: $e');
      }
    }
    final bytes = await _download(badge.file);
    final frames = CommunityBadgeConverter.decode(bytes);
    await cached.writeAsBytes(bytes);
    return frames;
  }

  void dispose() => _client.close();

  /// Skips invalid entries, so one bad design does not hide the others.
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
    return badges.values.toList();
  }

  Future<Uint8List> _download(String path) async {
    final response =
        await _client.get(_libraryUrl.resolve(path)).timeout(_timeout);
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode} for $path');
    }
    if (response.bodyBytes.length > _maxDownloadBytes) {
      throw HttpException('$path is too large');
    }
    return response.bodyBytes;
  }

  Future<File> _cacheFile(String name) async {
    final cache = await getApplicationCacheDirectory();
    final folder = Directory('${cache.path}/community_badges');
    await folder.create(recursive: true);
    return File('${folder.path}/$name');
  }
}
