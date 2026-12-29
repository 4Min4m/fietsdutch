import 'package:material_ui/material_ui.dart';

import '../data/db.dart';
import '../speech/speech_check.dart';
import 'battery.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.db, required this.initial});

  final AppDb db;
  final Settings initial;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> with WidgetsBindingObserver {
  late Settings _s = widget.initial;
  Future<bool> _battery = Battery.isIgnoringOptimizations();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Refresh the battery status after returning from Android's settings.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(() => _battery = Battery.isIgnoringOptimizations());
    }
  }

  String? _micTest;

  /// Listens once (like a Recall step) and shows what was heard or the
  /// recognizer's error code.
  Future<void> _testMic() async {
    final speech = SpeechCheck(bluetooth: _s.headsetMic);
    setState(() => _micTest = 'Starting…');
    if (!await speech.init()) {
      setState(() => _micTest = 'Speech recognition is not available.');
      return;
    }
    setState(() => _micTest = 'Listening… say something in Dutch');
    final heard = await speech.listen(const Duration(seconds: 6));
    if (!mounted) return;
    setState(() => _micTest = heard.isNotEmpty
        ? 'Heard: "${heard.first}"'
        : speech.lastError != null
            ? 'Error: ${speech.lastError}'
            : 'Nothing heard.');
  }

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
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Speech check (beta)'),
            subtitle: const Text(
                'In Recall steps the app listens to your Dutch answer and grades it '
                '(high tone = correct, double tone = almost). Turn off in strong wind. '
                'Buttons still override.'),
            value: _s.speechCheck,
            onChanged: (on) async {
              if (on && !await SpeechCheck(bluetooth: _s.headsetMic).init()) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Speech recognition is not available or the '
                          'microphone permission was refused.')));
                }
                return;
              }
              _set(_s.copyWith(speechCheck: on));
            },
          ),
          if (_s.speechCheck) ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Use the Bluetooth headset microphone'),
              subtitle: const Text('Off: the phone\'s own microphone. '
                  'A change takes effect after restarting the app.'),
              value: _s.headsetMic,
              onChanged: (on) => _set(_s.copyWith(headsetMic: on)),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.mic),
              title: const Text('Test the microphone'),
              subtitle: Text(_micTest ?? 'Tap, then say a Dutch sentence.'),
              onTap: _testMic,
            ),
          ],
          const Divider(height: 32),
          FutureBuilder<bool>(
            future: _battery,
            builder: (context, snap) {
              final free = snap.data;
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(free == true ? Icons.battery_full : Icons.battery_alert,
                    color: free == true ? Colors.green : Colors.orange),
                title: const Text('Battery optimisation'),
                subtitle: Text(free == null
                    ? '…'
                    : free
                        ? 'Off for FietsDutch: rides keep running with the screen locked.'
                        : 'On: Android may stop a long ride. Tap to turn it off.'),
                onTap: () =>
                    free == true ? Battery.openSettings() : Battery.requestIgnoreOptimizations(),
              );
            },
          ),
          const Divider(height: 32),
          const Text('Audio: 50LANGUAGES / book2, CC BY-NC-ND. '
              'Files are downloaded from book2.nl for personal use and not modified.',
              style: TextStyle(fontSize: 12)),
          const SizedBox(height: 8),
          const Text('Version $appVersion', style: TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}

/// Set by CI (`--dart-define=APP_VERSION=1.0.<run>`); "dev" for local builds.
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');
