import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// One phrasebook row: a sentence in Persian and Dutch sharing a book2 id.
class LessonRow {
  const LessonRow({
    required this.id,
    required this.fa,
    required this.nl,
    required this.lesson,
    required this.index,
  });

  /// book2 sentence id, e.g. "0003".
  final String id;
  final String fa;
  final String nl;

  /// Lesson number (1-based).
  final int lesson;

  /// LessonRow index inside the lesson (0-based); rows are grouped in triplets.
  final int index;

  int get triplet => index ~/ 3;
}

class Lesson {
  const Lesson({
    required this.number,
    required this.titleFa,
    required this.titleNl,
    required this.rows,
  });

  final int number;
  final String titleFa;
  final String titleNl;
  final List<LessonRow> rows;
}

class LessonsRepository {
  LessonsRepository(this.lessons)
      : _rowsById = {
          for (final l in lessons)
            for (final r in l.rows) r.id: r,
        };

  final List<Lesson> lessons;
  final Map<String, LessonRow> _rowsById;

  static Future<LessonsRepository> load() async =>
      LessonsRepository(parse(await rootBundle.loadString('assets/data/lessons.json')));

  static List<Lesson> parse(String json) {
    final data = jsonDecode(json) as List<dynamic>;
    return [
      for (final l in data.cast<Map<String, dynamic>>())
        Lesson(
          number: l['lesson'] as int,
          titleFa: l['title_fa'] as String,
          titleNl: l['title_nl'] as String,
          rows: [
            for (final (i, r) in (l['rows'] as List<dynamic>).cast<Map<String, dynamic>>().indexed)
              LessonRow(
                id: r['id'] as String,
                fa: r['fa'] as String,
                nl: r['nl'] as String,
                lesson: l['lesson'] as int,
                index: i,
              ),
          ],
        ),
    ];
  }

  LessonRow? row(String id) => _rowsById[id];
}
