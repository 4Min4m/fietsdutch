import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// A drill (SPEC §2.2): recombines words of lessons 1..[unlockAfterLesson]
/// into new sentences. Its audio is Dutch TTS (see TtsCache).
class Drill {
  const Drill({
    required this.id,
    required this.unlockAfterLesson,
    required this.type,
    required this.baseNl,
    required this.cueNl,
    required this.answerNl,
    required this.fa,
    required this.accept,
  });

  final String id;
  final int unlockAfterLesson;

  /// substitution | transform | qa | translate
  final String type;
  final String baseNl;
  final String cueNl;
  final String answerNl;
  final String fa;

  /// Accepted answers (for the speech check).
  final List<String> accept;

  /// Texts that need TTS audio.
  List<String> get texts => [baseNl, cueNl, answerNl];

  factory Drill.fromJson(Map<String, dynamic> j) => Drill(
        id: j['id'] as String,
        unlockAfterLesson: j['unlockAfterLesson'] as int,
        type: j['type'] as String,
        baseNl: j['base_nl'] as String,
        cueNl: j['cue_nl'] as String,
        answerNl: j['answer_nl'] as String,
        fa: j['fa'] as String,
        accept: [for (final a in j['accept'] as List<dynamic>) a as String],
      );

  static List<Drill> parse(String json) => [
        for (final j in (jsonDecode(json) as List<dynamic>).cast<Map<String, dynamic>>())
          Drill.fromJson(j),
      ];

  static Future<List<Drill>> load() async =>
      parse(await rootBundle.loadString('assets/data/drills.json'));
}
