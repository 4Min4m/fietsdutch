import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../srs/scheduler.dart';

class Settings {
  const Settings({
    this.pauseMultiplier = 1.0,
    this.newPerDay = 18,
    this.sessionMinutes = 60,
    this.batteryAsked = false,
  });

  final double pauseMultiplier;
  final int newPerDay;
  final int sessionMinutes;

  /// The battery-optimisation question was shown once; later changes go
  /// through Settings.
  final bool batteryAsked;

  Settings copyWith({
    double? pauseMultiplier,
    int? newPerDay,
    int? sessionMinutes,
    bool? batteryAsked,
  }) =>
      Settings(
        pauseMultiplier: pauseMultiplier ?? this.pauseMultiplier,
        newPerDay: newPerDay ?? this.newPerDay,
        sessionMinutes: sessionMinutes ?? this.sessionMinutes,
        batteryAsked: batteryAsked ?? this.batteryAsked,
      );
}

/// Progress storage: card states, review log and settings.
class AppDb {
  AppDb(this._db);

  final Database _db;

  static Future<AppDb> open() async {
    final db = await openDatabase(
      p.join(await getDatabasesPath(), 'fietsdutch.db'),
      version: 1,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE cards (
            key TEXT PRIMARY KEY,
            row_id TEXT NOT NULL,
            dir INTEGER NOT NULL,
            state INTEGER NOT NULL,
            step INTEGER,
            stability REAL,
            difficulty REAL,
            due INTEGER NOT NULL,
            last_review INTEGER,
            introduced_at INTEGER NOT NULL
          )''');
        await db.execute('''
          CREATE TABLE review_log (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            card_key TEXT NOT NULL,
            grade INTEGER NOT NULL,
            reviewed_at INTEGER NOT NULL
          )''');
        await db.execute('CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      },
    );
    return AppDb(db);
  }

  Future<Map<String, SrsCard>> loadCards() async {
    final rows = await _db.query('cards');
    return {for (final r in rows) r['key'] as String: SrsCard.fromDbRow(r)};
  }

  Future<void> saveCard(SrsCard c) =>
      _db.insert('cards', c.toDbRow(), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> logReview(String key, Grade grade, DateTime at) => _db.insert('review_log', {
        'card_key': key,
        'grade': grade.index,
        'reviewed_at': at.millisecondsSinceEpoch,
      });

  /// Rows (production cards) introduced since local midnight.
  Future<int> introducedToday(DateTime now) async {
    final midnight = DateTime(now.year, now.month, now.day);
    final r = await _db.rawQuery(
      'SELECT COUNT(*) AS n FROM cards WHERE dir = ? AND introduced_at >= ?',
      [CardDir.production.index, midnight.millisecondsSinceEpoch],
    );
    return r.first['n'] as int;
  }

  Future<Settings> loadSettings() async {
    final m = {
      for (final r in await _db.query('settings')) r['key'] as String: r['value'] as String,
    };
    const d = Settings();
    return Settings(
      pauseMultiplier: double.tryParse(m['pauseMultiplier'] ?? '') ?? d.pauseMultiplier,
      newPerDay: int.tryParse(m['newPerDay'] ?? '') ?? d.newPerDay,
      sessionMinutes: int.tryParse(m['sessionMinutes'] ?? '') ?? d.sessionMinutes,
      batteryAsked: m['batteryAsked'] == 'true',
    );
  }

  Future<void> saveSettings(Settings s) => _db.transaction((t) async {
        for (final e in {
          'pauseMultiplier': '${s.pauseMultiplier}',
          'newPerDay': '${s.newPerDay}',
          'sessionMinutes': '${s.sessionMinutes}',
          'batteryAsked': '${s.batteryAsked}',
        }.entries) {
          await t.insert('settings', {'key': e.key, 'value': e.value},
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      });
}
