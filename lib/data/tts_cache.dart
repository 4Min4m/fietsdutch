import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Dutch TTS audio for drills, rendered once to files on the device so it
/// plays like the book audio (screen off, known duration).
class TtsCache {
  TtsCache(this.root);

  final Directory root;

  static Future<TtsCache> open() async {
    final dir = await getApplicationSupportDirectory();
    return TtsCache(Directory(p.join(dir.path, 'tts')));
  }

  File file(String text) => File(p.join(root.path, '${_hash(text)}.wav'));

  bool has(String text) {
    final f = file(text);
    return f.existsSync() && f.lengthSync() > 44; // more than a WAV header
  }

  bool hasAll(Iterable<String> texts) => texts.every(has);

  /// Renders the missing [texts]. Returns false when no Dutch voice is
  /// installed (Android settings → Text-to-speech).
  Future<bool> prepare(Iterable<String> texts) async {
    final missing = texts.where((t) => !has(t)).toSet();
    if (missing.isEmpty) return true;
    final tts = FlutterTts();
    try {
      if (await tts.isLanguageAvailable('nl-NL') != true) return false;
      await tts.setLanguage('nl-NL');
      await tts.setSpeechRate(0.45);
      await tts.awaitSynthCompletion(true);
      await root.create(recursive: true);
      for (final t in missing) {
        await tts.synthesizeToFile(t, file(t).path, true);
      }
      return true;
    } catch (e) {
      debugPrint('TtsCache.prepare: $e');
      return false;
    }
  }

  /// FNV-1a: a short, stable file name for a text.
  static String _hash(String text) {
    var h = 0xcbf29ce484222325;
    for (final b in utf8.encode(text)) {
      h = (h ^ b) * 0x100000001b3;
    }
    return (h & 0x7fffffffffffffff).toRadixString(16);
  }
}
