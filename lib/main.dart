import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';

import 'data/audio_cache.dart';
import 'data/db.dart';
import 'data/drills_repository.dart';
import 'data/lessons_repository.dart';
import 'data/tts_cache.dart';
import 'ride/audio_handler.dart';
import 'ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repo = await LessonsRepository.load();
  final audio = await AudioCache.open();
  final db = await AppDb.open();
  final tts = await TtsCache.open();
  final drills = await Drill.load();
  final handler = await AudioService.init(
    builder: () => RideHandler(repo: repo, audio: audio, db: db, tts: tts, drills: drills),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'nl.fietsdutch.app.ride',
      androidNotificationChannelName: 'Ride',
      // Stay a foreground service while paused, so Android does not kill a
      // long ride at a red light.
      androidStopForegroundOnPause: false,
    ),
  );
  runApp(MaterialApp(
    title: 'FietsDutch',
    theme: ThemeData(colorSchemeSeed: Colors.orange, useMaterial3: true),
    home: HomePage(repo: repo, audio: audio, db: db, ride: handler, tts: tts, drills: drills),
  ));
}
