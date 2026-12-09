import 'package:material_ui/material_ui.dart';

import '../data/db.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.db, required this.initial});

  final AppDb db;
  final Settings initial;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late Settings _s = widget.initial;

  void _set(Settings s) {
    setState(() => _s = s);
    widget.db.saveSettings(s);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Pause length × ${_s.pauseMultiplier.toStringAsFixed(1)}'),
          const Text('Longer pauses give more time to speak.',
              style: TextStyle(fontSize: 12)),
          Slider(
            value: _s.pauseMultiplier,
            min: 0.5,
            max: 2.0,
            divisions: 15,
            label: _s.pauseMultiplier.toStringAsFixed(1),
            onChanged: (v) => _set(_s.copyWith(pauseMultiplier: v)),
          ),
          const SizedBox(height: 16),
          Text('New rows per day: ${_s.newPerDay}'),
          const Text('18 rows = 1 lesson.', style: TextStyle(fontSize: 12)),
          Slider(
            value: _s.newPerDay.toDouble(),
            min: 0,
            max: 54,
            divisions: 18,
            label: '${_s.newPerDay}',
            onChanged: (v) => _set(_s.copyWith(newPerDay: v.round())),
          ),
          const Divider(height: 32),
          const Text('Audio: 50LANGUAGES / book2, CC BY-NC-ND. '
              'Files are downloaded from book2.nl for personal use and not modified.',
              style: TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}
