import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../data/tts_cache.dart';
import '../ride/earcons.dart';

/// "How it works" in Persian: step types, sounds and headset presses, with
/// play buttons for every sound the ride uses.
class HelpPage extends StatefulWidget {
  const HelpPage({super.key, required this.tts});

  final TtsCache tts;

  @override
  State<HelpPage> createState() => _HelpPageState();
}

class _HelpPageState extends State<HelpPage> {
  final _player = AudioPlayer();

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  /// Same choice as the ride: the spoken cue when rendered, else the beep.
  Future<void> _play(Earcon e, {String? say}) async {
    final text = say ?? e.spoken;
    try {
      if (text != null && widget.tts.has(text)) {
        await _player.setFilePath(widget.tts.file(text).path);
      } else {
        await _player.setAsset(e.asset);
      }
      await _player.play();
    } catch (_) {}
  }

  Widget _sound(String title, String meaning, Earcon e, {String? say}) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: IconButton.filledTonal(
            icon: const Icon(Icons.volume_up), onPressed: () => _play(e, say: say)),
        title: Text(title, textDirection: TextDirection.ltr, textAlign: TextAlign.right),
        subtitle: Text(meaning),
      );

  Widget _h(String t) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 6),
        child: Text(t, style: Theme.of(context).textTheme.titleMedium),
      );

  Widget _p(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t, style: const TextStyle(height: 1.6)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('How it works')),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _h('قانون اصلی'),
            _p('هر وقت صدای «تیک» کوتاه را شنیدی، نوبت توست که بلند به هلندی بگویی. '
                'بقیه‌ی وقت فقط گوش بده.'),
            _sound('تیک = نوبت تو', 'حالا بلند به هلندی بگو / تکرار کن', Earcon.turn),
            _p('اگر هیچ دکمه‌ای نزنی، یعنی «بلد بودم» (خوب) و آیتم طبق برنامه بعداً برمی‌گردد.'),
            _h('چهار نوع آیتم'),
            _p('۱) جمله‌ی جدید: فارسی ← هلندی ← تیک: تکرار کن ← دوباره هلندی ← تیک: تکرار کن.'),
            _p('۲) یادآوری (Recall): فارسی ← تیک: به هلندی بگو ← جواب درست ← تیک: یک بار دیگر تکرار کن. '
                'بعد از هر سه جمله‌ی جدید، همان سه جمله به این شکل پرسیده می‌شوند. '
                'برای همین گاهی فارسیِ همان جمله را دوباره می‌شنوی: این بار باید خودت هلندی‌اش را بگویی.'),
            _p('هر جمله‌ی جدید در همان جلسه فقط یک بار دیگر (حدود ۱۰ دقیقه بعد) پرسیده می‌شود؛ '
                'سؤال شنیداری‌اش از روز بعد می‌آید.'),
            _p('۳) شنیداری (Listen): هلندی ← سکوت (بدون تیک): فقط در ذهنت معنی‌اش را پیدا کن ← فارسی.'),
            _p('۴) تمرین (Oefening): جمله‌ی پایه ← کلمه‌ی جدید ← تیک: جمله‌ی تغییرکرده را بگو ← جواب ← تیک: تکرار کن.'),
            _h('دکمه‌ی هدست'),
            _sound('۱ بار: مکث / ادامه', 'Pauze / Verder — بعد از ادامه، همان آیتم از اول پخش می‌شود',
                Earcon.pause),
            _sound('۲ بار: آسان', 'Makkelijk — «خیلی راحت بود»؛ آیتم رد می‌شود و خیلی دیرتر برمی‌گردد. '
                'روی جمله‌ی جدید فقط رد می‌شود.', Earcon.easy),
            _sound('۳ بار: دوباره', 'Nog een keer — «بلد نبودم»؛ همین الان دوباره پخش می‌شود و '
                'چند آیتم بعد هم دوباره می‌آید.', Earcon.again),
            _p('هر کاری که با دکمه انجام شود، روی صفحه هم نوشته می‌شود.'),
            _h('اعلام‌ها (شروع هر بخش)'),
            _sound('Les 1 / Nieuwe zinnen', 'جمله‌های جدید (۶تا۶تا)', Earcon.lesson, say: 'Les 1'),
            _sound('Herhaling', 'مرور جمله‌هایی که وقت مرورشان رسیده', Earcon.review),
            _sound('Moeilijke zinnen', 'جمله‌هایی که اخیراً چند بار اشتباه گفتی', Earcon.weak),
            _sound('Oefening', 'تمرین تغییر جمله (درس‌های کامل‌شده)', Earcon.drill),
            _sound('Einde', 'پایان جلسه', Earcon.end),
            _p('اگر صدای هلندی اندروید (Text-to-speech → Nederlands) نصب نباشد، '
                'به جای این کلمه‌ها بوق کوتاه پخش می‌شود.'),
            _h('بررسی گفتار (اختیاری)'),
            _p('فقط وقتی در تنظیمات «Speech check» روشن باشد، برنامه به صدایت گوش می‌دهد. '
                'اگر خاموش باشد هیچ‌کس گوش نمی‌دهد و نمره را خودت با دکمه‌ها می‌دهی '
                '(هیچ کار = خوب، ۲ بار = آسان، ۳ بار = دوباره).'),
            _sound('Goed', 'درست گفتی', Earcon.correct),
            _sound('Bijna', 'تقریباً درست؛ زودتر برمی‌گردد', Earcon.almost),
            _p('اگر اشتباه باشد چیزی گفته نمی‌شود؛ فقط جواب درست پخش می‌شود و آیتم زود برمی‌گردد.'),
            _p('اگر چیزی نشنود (مثلاً هنوز شروع به گفتن نکرده بودی) نمره‌ای نمی‌دهد و فقط بقیه‌ی مکث را صبر می‌کند. '
                'صدای دو بوق کوتاه مال خود میکروفن اندروید است: شروع و پایان گوش دادن.'),
            _p('«او» در فارسی هم مرد است هم زن: hij و zij (و zijn/haar، u/jullie) هر دو درست حساب می‌شوند. '
                'اگر بررسی گفتار خاموش است و فقط ضمیر را اشتباه گفتی، دکمه نزن.'),
            _h('ترتیب یک جلسه'),
            _p('۱) مرور آیتم‌هایی که وقتشان رسیده (حداکثر ۱۰ دقیقه) ← '
                '۲) جمله‌های سخت ← ۳) جمله‌های جدید، ۶تا۶تا ← ۴) مرورِ فقط آیتم‌هایی که وقتشان رسیده ← '
                '۵) تمرین‌ها ← و دوباره از ۳. '
                'اگر چیزی برای مرور نمانده باشد، جمله‌های جدید ادامه پیدا می‌کنند (حتی بیشتر از سهمیه‌ی روزانه).'),
          ],
        ),
      ),
    );
  }
}
