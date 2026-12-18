import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'stroke_repository.g.dart';

typedef StrokeOrder = ({
  List<String> outlines,
  bool hongKong,
  String? radical,
  int? strokeCount,
  String? mandarin,
  String? cantonese,
  List<String> relatedWords,
});

abstract interface class StrokeRepository {
  Future<StrokeOrder?> read(String character);
  Future<List<CharacterMatch>> find(String query, String language);
}

typedef CharacterMatch = ({String character, String reading, String? example});

@Riverpod(keepAlive: true)
StrokeRepository strokeRepository(Ref ref) => AssetStrokeRepository(rootBundle);

@riverpod
Future<StrokeOrder?> characterStrokes(Ref ref, String character) =>
    ref.watch(strokeRepositoryProvider).read(character);

@Riverpod(keepAlive: true)
Future<Archive> pronunciationClips(Ref ref, String language) async {
  final data = await rootBundle.load('assets/strokes/$language.zip');
  return ZipDecoder().decodeBytes(Uint8List.sublistView(data));
}

class AssetStrokeRepository implements StrokeRepository {
  AssetStrokeRepository(this._bundle);

  final AssetBundle _bundle;
  late final _characters = _bundle.load('assets/strokes/characters.bin');
  late final _readings = _bundle
      .load('assets/strokes/readings.json.gz')
      .then((data) => compute(_decode, Uint8List.sublistView(data)));

  @override
  Future<List<CharacterMatch>> find(String query, String language) async {
    final entries = await _readings;
    final column = language == 'yue' ? 1 : 0;
    final direct = query.runes
        .map(String.fromCharCode)
        .where(entries.containsKey)
        .toSet();
    final exact = <String>{};
    final similar = <String>{};
    final target = direct.isEmpty
        ? query.trim().toLowerCase()
        : entries[direct.first][column] as String?;
    if (target != null && target.isNotEmpty) {
      final sound = _syllable(target);
      for (final entry in entries.entries) {
        final reading = entry.value[column] as String?;
        if (reading == target) {
          exact.add(entry.key);
        } else if (reading != null && _syllable(reading) == sound) {
          similar.add(entry.key);
        }
        if (similar.length >= 12 && (sound == target || exact.length >= 8)) {
          break;
        }
      }
    }
    final matches = {...direct, ...exact.take(8), ...similar.take(12)};
    return [
      for (final char in matches.take(16))
        (
          character: char,
          reading: entries[char][column] as String? ?? '',
          example: entries[char][2] as String?,
        ),
    ];
  }

  int? _blockNumber;
  Future<Map<String, dynamic>>? _lastBlock;

  @override
  Future<StrokeOrder?> read(String character) async {
    final code = character.runes.single;
    final number = code >> 9;
    if (_blockNumber != number) {
      _blockNumber = number;
      _lastBlock = _load(number);
    }
    final block = await _lastBlock!;
    final entry = block[character] as List<dynamic>?;
    if (entry == null) return null;
    final words = (block['_words'] as Map<String, dynamic>?)?[character];
    return (
      outlines: List<String>.unmodifiable(entry.skip(5).cast<String>()),
      hongKong: entry[4] as bool,
      radical: entry[0] as String?,
      strokeCount: entry[1] as int?,
      mandarin: entry[2] as String?,
      cantonese: entry[3] as String?,
      relatedWords: List<String>.unmodifiable(
        (words as List<dynamic>?)?.cast<String>() ?? const [],
      ),
    );
  }

  Future<Map<String, dynamic>> _load(int number) async {
    final data = await _characters;
    final count = data.getUint32(0);
    for (var i = 0; i < count; i++) {
      final row = 4 + 12 * i;
      if (data.getUint32(row) != number) continue;
      final start = data.getUint32(row + 4);
      final length = data.getUint32(row + 8);
      return compute(
        _decode,
        data.buffer.asUint8List(data.offsetInBytes + start, length),
      );
    }
    return const {};
  }
}

String _syllable(String reading) {
  const accents = 'āáǎàēéěèīíǐìōóǒòūúǔùǖǘǚǜ';
  return String.fromCharCodes([
    for (final rune in reading.runes)
      if (rune < 48 || rune > 57)
        if (accents.indexOf(String.fromCharCode(rune)) case final index
            when index >= 0)
          'aeiouü'.codeUnitAt(index ~/ 4)
        else
          rune,
  ]);
}

Map<String, dynamic> _decode(Uint8List bytes) => jsonDecode(
  utf8.decode(
    const GZipDecoder().decodeBytes(
      bytes,
      verify: true,
      maxOutputSize: 2 << 20,
    ),
  ),
) as Map<String, dynamic>;
