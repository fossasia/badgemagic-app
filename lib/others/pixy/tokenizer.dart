import 'dart:convert';
import 'dart:typed_data';

/// Byte-level CLIP BPE from Pixy's ordered tokens and merge pairs.
class PixyTokenizer {
  PixyTokenizer(Map<String, dynamic> config)
      : _vocab = _ranks(config['tokens']),
        _merges = _ranks(config['merges']),
        _bos = config['bos'] as int,
        _eos = config['eos'] as int,
        _pad = config['pad'] as int,
        length = config['max_len'] as int;

  final Map<String, int> _vocab, _merges;
  final int _bos, _eos, _pad, length;

  static Map<String, int> _ranks(List<dynamic> items) => {
        for (var i = 0; i < items.length; i++) items[i] as String: i,
      };

  static final _words = RegExp(
      r"'s|'t|'re|'ve|'m|'ll|'d|\p{L}+|\p{N}|[^\s\p{L}\p{N}]+",
      unicode: true);

  // CLIP maps whitespace and control bytes above the Latin-1 range.
  static final _bytes = () {
    var next = 256;
    return List.generate(256, (b) {
      final printable =
          (b >= 33 && b <= 126) || (b >= 161 && b <= 172) || b >= 174;
      return String.fromCharCode(printable ? b : next++);
    });
  }();

  Iterable<int> _encode(String word) sync* {
    final parts = [for (final b in utf8.encode(word)) _bytes[b]];
    parts.last += '</w>';
    while (parts.length > 1) {
      var best = _merges.length;
      var index = -1;
      for (var i = 1; i < parts.length; i++) {
        final rank = _merges['${parts[i - 1]} ${parts[i]}'];
        if (rank != null && rank < best) {
          index = i;
          best = rank;
        }
      }
      if (index < 0) break;
      final left = parts[index - 1], right = parts[index];
      for (var i = 1; i < parts.length; i++) {
        if (parts[i - 1] == left && parts[i] == right) {
          parts[i - 1] = left + right;
          parts.removeAt(i);
        }
      }
    }
    for (final part in parts) {
      yield _vocab[part]!;
    }
  }

  ({Int64List ids, Int64List mask}) encode(String subject) {
    final tokens = _words
        .allMatches(subject.toLowerCase())
        .expand((word) => _encode(word[0]!))
        .take(length - 2);
    final ids = Int64List.fromList([_bos, ...tokens, _eos]);
    final padded = Int64List(length)
      ..setAll(0, ids)
      ..fillRange(ids.length, length, _pad);
    return (ids: padded, mask: Int64List(length)..fillRange(0, ids.length, 1));
  }
}
