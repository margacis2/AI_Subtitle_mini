import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

class UnigramTokenizer {
  final Map<String, int> vocab = {};
  final Map<int, String> idToVocab = {};
  int padTokenId = 60715;
  int eosTokenId = 0;
  int unkTokenId = 1;
  int maxTokenLength = 1;
  String? loadError;

  static const Map<String, String> _diacriticFold = {
    'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a',
    'Á': 'A', 'À': 'A', 'Â': 'A', 'Ä': 'A', 'Ã': 'A', 'Å': 'A',
    'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
    'É': 'E', 'È': 'E', 'Ê': 'E', 'Ë': 'E',
    'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
    'Í': 'I', 'Ì': 'I', 'Î': 'I', 'Ï': 'I',
    'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
    'Ó': 'O', 'Ò': 'O', 'Ô': 'O', 'Ö': 'O', 'Õ': 'O',
    'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
    'Ú': 'U', 'Ù': 'U', 'Û': 'U', 'Ü': 'U',
    'ñ': 'n', 'Ñ': 'N', 'ç': 'c', 'Ç': 'C',
  };

  UnigramTokenizer._();

  static Future<UnigramTokenizer> fromFile(String tokenizerJsonPath) async {
    final tokenizer = UnigramTokenizer._();
    final file = File(tokenizerJsonPath);
    if (!await file.exists()) {
      tokenizer.loadError = 'Tokenizer file not found at $tokenizerJsonPath';
      return tokenizer;
    }

    try {
      final raw = await file.readAsString(encoding: utf8);
      if (raw.trim().isEmpty) {
        tokenizer.loadError = 'Tokenizer file is empty: $tokenizerJsonPath';
        return tokenizer;
      }
      if (raw.startsWith('version https://git-lfs.github.com/spec/v1')) {
        tokenizer.loadError =
            'Tokenizer file is a Git LFS pointer instead of JSON. Re-download the language pack.';
        return tokenizer;
      }

      final jsonMap = await Isolate.run(() => jsonDecode(raw) as Map<String, dynamic>);

      // 1. Parse Vocab from Model (Unigram List or BPE Map)
      final model = jsonMap['model'] as Map<String, dynamic>?;
      if (model != null) {
        if (model['vocab'] is List) {
          final list = model['vocab'] as List;
          for (int i = 0; i < list.length; i++) {
            final item = list[i];
            if (item is List && item.isNotEmpty) {
              String token = item[0].toString();
              if (token.startsWith(' ') && !token.startsWith('\u2581')) {
                token = '\u2581${token.substring(1)}';
              } else if (token.startsWith('Ġ')) {
                token = '\u2581${token.substring(1)}';
              }
              tokenizer.vocab[token] = i;
              tokenizer.idToVocab[i] = token;
              if (token.length > tokenizer.maxTokenLength) {
                tokenizer.maxTokenLength = token.length;
              }
            }
          }
        } else if (model['vocab'] is Map) {
          final map = model['vocab'] as Map<String, dynamic>;
          for (final entry in map.entries) {
            final id = (entry.value as num).toInt();
            String token = entry.key;
            if (token.startsWith(' ') && !token.startsWith('\u2581')) {
              token = '\u2581${token.substring(1)}';
            } else if (token.startsWith('Ġ')) {
              token = '\u2581${token.substring(1)}';
            }
            tokenizer.vocab[token] = id;
            tokenizer.idToVocab[id] = token;
            if (token.length > tokenizer.maxTokenLength) {
              tokenizer.maxTokenLength = token.length;
            }
          }
        }
      }

      // 2. Parse Added / Special Tokens
      if (jsonMap['added_tokens'] is List) {
        for (final item in jsonMap['added_tokens'] as List) {
          if (item is Map) {
            final content = item['content']?.toString();
            final id = (item['id'] as num?)?.toInt();
            if (content != null && id != null) {
              tokenizer.vocab[content] = id;
              tokenizer.idToVocab[id] = content;
              if (content == '</s>' || content == '<eos>') tokenizer.eosTokenId = id;
              if (content == '<pad>') tokenizer.padTokenId = id;
              if (content == '<unk>') tokenizer.unkTokenId = id;
            }
          }
        }
      }

      if (tokenizer.vocab.containsKey('<pad>')) {
        tokenizer.padTokenId = tokenizer.vocab['<pad>']!;
      }
      if (tokenizer.vocab.containsKey('</s>')) {
        tokenizer.eosTokenId = tokenizer.vocab['</s>']!;
      }
      if (tokenizer.vocab.containsKey('<unk>')) {
        tokenizer.unkTokenId = tokenizer.vocab['<unk>']!;
      }

      if (tokenizer.vocab.isEmpty) {
        tokenizer.loadError = 'Tokenizer vocab is empty in $tokenizerJsonPath';
      }
    } catch (e) {
      tokenizer.loadError = 'Failed to parse tokenizer JSON: $e';
    }

    return tokenizer;
  }

  static String normalizeInput(String text) {
    return text
        .replaceAll('\u00A0', ' ')
        .replaceAll('\u200B', '')
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Encodes text into subword token IDs using greedy longest-match SentencePiece/BPE tokenization
  /// with diacritic/byte fallback for accented characters (e.g. "Tomá?").
  List<int> encode(String text, {int maxTokens = 256}) {
    final clean = normalizeInput(text);
    if (clean.isEmpty || vocab.isEmpty) return [];

    String prepared = clean.replaceAll(' ', '\u2581');
    if (!prepared.startsWith('\u2581')) {
      prepared = '\u2581$prepared';
    }

    final tokens = <int>[];
    int i = 0;
    final length = prepared.length;

    while (i < length && tokens.length < maxTokens - 1) {
      bool matched = false;
      final limit = min(maxTokenLength, length - i);

      for (int len = limit; len > 0; len--) {
        final sub = prepared.substring(i, i + len);
        final id = vocab[sub];
        if (id != null) {
          tokens.add(id);
          i += len;
          matched = true;
          break;
        }
      }

      if (!matched) {
        final ch = prepared[i];
        // Try diacritic-folded character if exact accented char isn't in vocab
        final folded = _diacriticFold[ch];
        if (folded != null && vocab.containsKey(folded)) {
          tokens.add(vocab[folded]!);
        } else {
          // Try SentencePiece byte-fallback token e.g. <0xC3>
          final bytes = utf8.encode(ch);
          bool byteMatched = false;
          for (final b in bytes) {
            final hexTok = '<0x${b.toRadixString(16).toUpperCase().padLeft(2, '0')}>';
            final bid = vocab[hexTok];
            if (bid != null) {
              tokens.add(bid);
              byteMatched = true;
            }
          }
          if (!byteMatched) {
            tokens.add(unkTokenId);
          }
        }
        i += 1;
      }
    }

    tokens.add(eosTokenId);
    return tokens;
  }

  /// Decodes a sequence of subword token IDs into readable target text.
  String decode(List<int> ids) {
    final buffer = StringBuffer();
    for (final id in ids) {
      if (id == padTokenId || id == eosTokenId) continue;
      final token = idToVocab[id];
      if (token == null) continue;

      if ((token.startsWith('<') && token.endsWith('>')) ||
          token == '<s>' ||
          token == '</s>') {
        continue;
      }

      if (token.startsWith('\u2581') || token.startsWith('Ġ')) {
        buffer.write(' ');
        buffer.write(token.substring(1));
      } else if (token.startsWith(' ')) {
        buffer.write(' ');
        buffer.write(token.substring(1));
      } else if (token.startsWith('##')) {
        buffer.write(token.substring(2));
      } else {
        buffer.write(token);
      }
    }
    return buffer.toString().trim();
  }
}
