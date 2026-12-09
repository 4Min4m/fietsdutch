import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'lessons_repository.dart';

enum AudioLang { nl, fa }

/// Downloads the original 50languages / book2 mp3 files on demand and keeps
/// them unmodified on the device (CC BY-NC-ND, personal use; never bundled).
class AudioCache {
  AudioCache(this.root, {http.Client? client}) : _client = client ?? http.Client();

  final Directory root;
  final http.Client _client;

  static Future<AudioCache> open() async {
    final dir = await getApplicationSupportDirectory();
    return AudioCache(Directory(p.join(dir.path, 'audio')));
  }

  static Uri url(AudioLang lang, String id) =>
      Uri.parse('https://www.book2.nl/book2/${lang.name.toUpperCase()}/SOUND/$id.mp3');

  File file(AudioLang lang, String id) =>
      File(p.join(root.path, lang.name, '$id.mp3'));

  bool hasRow(LessonRow r) =>
      file(AudioLang.nl, r.id).existsSync() && file(AudioLang.fa, r.id).existsSync();

  bool hasLesson(Lesson l) => l.rows.every(hasRow);

  /// Downloads all NL + FA files of [lesson] that are missing.
  /// Calls [onProgress] with (done, total). Throws on network errors.
  Future<void> downloadLesson(
    Lesson lesson, {
    void Function(int done, int total)? onProgress,
  }) async {
    final jobs = [
      for (final r in lesson.rows)
        for (final lang in AudioLang.values) (lang, r.id),
    ];
    var done = 0;
    // A few parallel requests; the files are small.
    const parallel = 4;
    for (var i = 0; i < jobs.length; i += parallel) {
      await Future.wait(jobs.skip(i).take(parallel).map((j) async {
        await _download(j.$1, j.$2);
        onProgress?.call(++done, jobs.length);
      }));
    }
  }

  Future<void> _download(AudioLang lang, String id) async {
    final f = file(lang, id);
    if (f.existsSync()) return;
    final res = await _client.get(url(lang, id));
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
      throw HttpException('HTTP ${res.statusCode} for ${url(lang, id)}');
    }
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.part');
    await tmp.writeAsBytes(res.bodyBytes, flush: true);
    await tmp.rename(f.path);
  }
}
