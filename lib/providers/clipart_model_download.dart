import 'dart:async';
import 'dart:io';

import 'package:badgemagic/others/clipart_log.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ModelStatus {
  idle,
  checking,
  downloading,
  cancelling,
  verifying,
  ready,
  failed,
  removalFailed
}

Future<String> _fileDigest(String path) async {
  final digest = await sha256.bind(File(path).openRead()).single;
  return digest.toString();
}

class ClipartModelFile {
  const ClipartModelFile(this.name, this.source, this.size, this.checksum);
  final String name, source, checksum;
  final int size;
  Uri get url => Uri.parse('$source/$name');
}

/// Shared by Draw Clipart screens so navigation doesn't restart a large transfer.
class ClipartModelDownload extends ChangeNotifier {
  static const _enabledKey = 'clipartModelEnabled';
  static const _verifiedKey = 'clipartModelVerified';
  static const _pixy = 'https://huggingface.co/harryfrz/pixy/resolve/'
      '9985693068447ff30d2e0931617e08e75eef72ac';
  static const models = [
    ClipartModelFile(
        'LFM3-1.7B-Q4_K_M.gguf',
        'https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF/resolve/'
            'cd0c74c575b5c416f3011b5b4c298077f26ca8c2',
        1099627808,
        '3793e1e6e2266919d6e015287221b41100175a98eddaba92e111aed3b05c93c4'),
    ClipartModelFile('text_fp16.onnx', _pixy, 126646247,
        'fc90146acb512381f60b36f90fb7b46775e0a9c18fa45c11e501f515fff69742'),
    ClipartModelFile('sprite_fp16.onnx', _pixy, 80626598,
        '8fe1940d927ff6ffa3547f08ed83193e6facadacc79284e49394869a0e4345ff'),
    ClipartModelFile('tokenizer.json', _pixy, 1199510,
        'b59c416f1d51fe85b6624c2ca470c5ee3248be96bd541e0e37213cb482187296'),
  ];
  static const _timeout = Duration(seconds: 60);

  ClipartModelDownload({
    http.Client Function()? createClient,
    List<ClipartModelFile> files = models,
  })  : _files = List.unmodifiable(files),
        _createClient = createClient ?? http.Client.new;

  final List<ClipartModelFile> _files;
  late final int size = _files.fold(0, (total, file) => total + file.size);
  final http.Client Function() _createClient;
  http.Client? _client;
  StreamIterator<List<int>>? _chunks;
  Future<void>? _activation;
  bool _disposed = false;
  ModelStatus _status = ModelStatus.idle;
  int _received = 0;
  int _completed = 0;
  Directory? _directory;

  ModelStatus get status => _status;
  double get progress => (_completed + _received) / size;
  String? get modelPath =>
      _status == ModelStatus.ready ? _file(_files.first).path : null;
  bool get canRemoveIncomplete =>
      _directory != null &&
      (_status == ModelStatus.failed ||
          (_status == ModelStatus.idle && _completed > 0));
  File _file(ClipartModelFile spec) => File('${_directory!.path}/${spec.name}');
  // Keep the previous GGUF verification stamp when upgrading an installation.
  String _key(ClipartModelFile spec) =>
      spec == _files.first ? _verifiedKey : '$_verifiedKey.${spec.name}';
  bool get _stopping => _disposed || _status == ModelStatus.cancelling;

  void _setStatus(ModelStatus status) {
    if (_disposed) return;
    _status = status;
    ClipartLog.trace('model=${status.name}');
    notifyListeners();
  }

  /// Startup may check a local installation but must never start a download.
  Future<void> restore() => _enable(localOnly: true);

  Future<void> setEnabled(bool enabled) async {
    if (enabled) {
      await _enable(localOnly: false);
      return;
    }
    if (_stopping || _directory == null || _status == ModelStatus.checking) {
      return;
    }

    // Hide the prompt and release any inference session before unlinking.
    _setStatus(ModelStatus.cancelling);
    try {
      _client?.close();
      await _chunks?.cancel();
      // Wait for the file writer or verification to finish before deletion.
      await _activation;
      final prefs = await SharedPreferences.getInstance();
      for (final spec in _files) {
        final installed = _file(spec);
        for (final file in [installed, File('${installed.path}.part')]) {
          if (await file.exists()) await file.delete();
        }
        await prefs.remove(_key(spec));
      }
      await prefs.remove(_enabledKey);
      _directory = null;
      _completed = 0;
      _received = 0;
      _setStatus(ModelStatus.idle);
    } catch (error, stack) {
      ClipartLog.error('remove model', error, stack);
      _setStatus(ModelStatus.removalFailed);
    }
  }

  Future<void> _enable({required bool localOnly}) {
    if (_disposed ||
        (_status != ModelStatus.idle && _status != ModelStatus.failed)) {
      return Future.value();
    }
    return _activation = _install(localOnly: localOnly);
  }

  Future<void> _install({required bool localOnly}) async {
    _received = _completed = 0;
    _setStatus(ModelStatus.checking);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (localOnly && prefs.getBool(_enabledKey) != true) {
        _setStatus(ModelStatus.idle);
        return;
      }

      final root = await getApplicationSupportDirectory();
      _directory = Directory('${root.path}/models');
      for (final spec in _files) {
        if (_stopping) return;
        final file = _file(spec);
        final size = spec.size, checksum = spec.checksum;
        final partial = File('${file.path}.part');
        final installed = await file.exists();
        if (!installed) {
          if (localOnly || _disposed) {
            _setStatus(ModelStatus.idle);
            return;
          }
          await file.parent.create(recursive: true);
          await _download(partial, spec);
        }
        if (_stopping) return;

        final candidate = installed ? file : partial;
        final stat = await candidate.stat();
        if (_stopping) return;
        // Avoid rehashing a gigabyte on every launch. Always hash new downloads
        // and recheck the private file if its size, timestamp or model pin changes.
        final stamp = '$checksum:${stat.modified.microsecondsSinceEpoch}';
        if (!installed ||
            stat.size != size ||
            prefs.getString(_key(spec)) != stamp) {
          _setStatus(ModelStatus.verifying);
          final valid = stat.size == size &&
              await compute(_fileDigest, candidate.path) == checksum;
          if (_stopping) return;
          if (!valid) {
            ClipartLog.error(
                'verify model',
                StateError(stat.size != size
                    ? 'Expected $size bytes, got ${stat.size}'
                    : 'Checksum mismatch'));
            await candidate.delete();
            if (!_stopping) _setStatus(ModelStatus.failed);
            return;
          }
          if (!installed) await partial.rename(file.path);
          await prefs.setString(_key(spec), stamp);
        }
        _completed += size;
        _received = 0;
      }
      if (_stopping) return;
      if (!localOnly) await prefs.setBool(_enabledKey, true);
      if (!_stopping) _setStatus(ModelStatus.ready);
    } catch (error, stack) {
      if (!_stopping) {
        ClipartLog.error('install model phase=${_status.name}', error, stack);
        _setStatus(ModelStatus.failed);
      }
    } finally {
      _client?.close();
      _client = null;
    }
  }

  Future<void> _download(File partial, ClipartModelFile spec) async {
    final size = spec.size;
    _received = await partial.exists() ? await partial.length() : 0;
    if (_received == size || _stopping) return;
    if (_received > size) _received = 0;
    final request = http.Request('GET', spec.url);
    // Ranges and pinned byte counts refer to the uncompressed model file.
    request.headers['Accept-Encoding'] = 'identity';
    if (_received > 0) request.headers['Range'] = 'bytes=$_received-';
    final client = _client ??= _createClient();
    _setStatus(ModelStatus.downloading);
    final response = await client.send(request).timeout(_timeout);
    if (_stopping) return;

    if (response.statusCode == HttpStatus.ok) {
      // The server ignored Range. Replace the partial file instead of appending.
      _received = 0;
    } else if (response.statusCode != HttpStatus.partialContent ||
        response.headers['content-range'] !=
            'bytes $_received-${size - 1}/$size') {
      throw HttpException(
          'Unexpected model response (HTTP ${response.statusCode})');
    }
    if (response.contentLength != null &&
        response.contentLength != size - _received) {
      throw const HttpException('Unexpected model length');
    }

    final output = await partial.open(
        mode: _received == 0 ? FileMode.write : FileMode.append);
    final chunks = _chunks = StreamIterator(response.stream.timeout(_timeout));
    try {
      // Wait for each write and allow cancellation even on a stalled stream.
      while (!_stopping && await chunks.moveNext()) {
        final chunk = chunks.current;
        if (_received + chunk.length > size) {
          throw const HttpException('Model too large');
        }
        await output.writeFrom(chunk);
        if (_stopping) return;
        final previous = _received * 100 ~/ size;
        _received += chunk.length;
        if (_received * 100 ~/ size != previous) notifyListeners();
      }
    } finally {
      _chunks = null;
      await output.close();
      await chunks.cancel();
    }
    if (!_stopping && _received != size) {
      throw const HttpException('Incomplete model');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _client?.close();
    super.dispose();
  }
}
