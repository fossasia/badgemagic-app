import 'package:badgemagic/models/speed.dart';

/// A badge design listed in the index of the community library.
class CommunityBadge {
  static final RegExp _idPattern = RegExp(r'^[a-z0-9-]+$');
  static final RegExp _filePattern =
      RegExp(r'^designs/[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+\.png$');
  static final RegExp _unsafeNamePattern = RegExp(r'[\\/:*?"<>|\x00-\x1F]');

  /// Windows doesn't allow these as file names, even with an extension.
  static final RegExp _reservedNamePattern =
      RegExp(r'^(con|prn|aux|nul|com\d|lpt\d)\s*(\.|$)', caseSensitive: false);

  final String id;
  final String name;

  /// Path of the PNG with the tiled frames, relative to the root of the library.
  final String file;
  final String author;
  final String license;
  final Speed speed;

  const CommunityBadge({
    required this.id,
    required this.name,
    required this.file,
    required this.author,
    required this.license,
    required this.speed,
  });

  /// The index is downloaded, and [id] and [name] become file names, so
  /// anything that could leave the target folder is rejected.
  factory CommunityBadge.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final file = json['file'];
    final author = json['author'];
    final license = json['license'];
    final speed = json['speed'] ?? Speed.values.length;

    if (id is! String ||
        !_idPattern.hasMatch(id) ||
        _reservedNamePattern.hasMatch(id)) {
      throw FormatException('Invalid community badge id: $id');
    }
    if (name is! String ||
        name.trim().isEmpty ||
        _unsafeNamePattern.hasMatch(name) ||
        _reservedNamePattern.hasMatch(name.trim())) {
      throw FormatException('Invalid name of community badge $id');
    }
    if (file is! String || !_filePattern.hasMatch(file)) {
      throw FormatException('Invalid file of community badge $id');
    }
    if (author is! String || license is! String) {
      throw FormatException('Missing author or license of badge $id');
    }
    if (speed is! int || speed < 1 || speed > Speed.values.length) {
      throw FormatException('Invalid speed of community badge $id');
    }

    return CommunityBadge(
      id: id,
      name: name.trim(),
      file: file,
      author: author,
      license: license,
      speed: Speed.values[speed - 1],
    );
  }
}
