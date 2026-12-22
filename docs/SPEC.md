# FietsDutch — product & technical spec

A personal, audio-first Dutch trainer built on the 50languages (book2) phrasebook
(100 lessons, ~1,800 sentences, Persian ⇄ Dutch). Main use case: **2 hours a day on a
bicycle, eyes-free and hands-free**, controlled only with headset buttons. Secondary
use: short screen sessions at home.

Goal of the owner: become genuinely usable in Dutch within ~6 months to enter the
Dutch job market. The 50languages course covers A1–A2; later phases add B1-level,
work-related material.

---

## 1. Principles

1. **Audio-first.** Everything in Ride mode must work with the screen off.
2. **Active, not passive.** Every item is a prompt → the learner speaks → the app reveals / checks.
3. **No action = the common case.** On a bike, pressing buttons is costly. Silence means
   "I got it"; a button press means "I didn't" or "skip".
4. **Spaced repetition decides what comes back.** Errors return soon, known items fade out.
5. **Novelty every session.** Mix new lesson material, reviews and drills that recombine
   known words into new sentences, so the session never becomes a fixed loop.
6. **Offline once downloaded.** Audio is cached on the phone; no network needed on the road.
7. **Personal use.** The 50languages audio is CC BY-NC-ND. The app streams/caches the
   original files from book2.nl at runtime for personal use and does not cut, modify or
   bundle them. Show attribution ("Audio: 50LANGUAGES / book2, CC BY-NC-ND") in About.

---

## 2. Content

### 2.1 `assets/data/lessons.json`

```json
[
  {
    "lesson": 1,
    "title_fa": "اشخاص/مردم",
    "title_nl": "Mensen",
    "rows": [ { "id": "0003", "fa": "من", "nl": "ik" }, ... ]
  },
  ...
]
```

- `id` is the book2 sentence id, shared across languages.
- Dutch audio:   `https://www.book2.nl/book2/NL/SOUND/{id}.mp3`
- Persian audio: `https://www.book2.nl/book2/FA/SOUND/{id}.mp3`
- 100 lessons × 18 rows. Rows go from single words to full sentences, grouped in
  triplets on the website (rows 1–3, 4–6 …); keep `row index` for that grouping.

### 2.2 `assets/data/drills.json` (Phase 3, generated offline by Claude)

Generated from the vocabulary of lessons 1..N so drills only use known words.

```json
{
  "id": "d-012-04",
  "unlockAfterLesson": 12,
  "type": "substitution",          // substitution | transform | qa | translate
  "base_nl": "Ik woon in Amsterdam.",
  "cue_nl": "wij",                 // spoken by NL TTS
  "answer_nl": "Wij wonen in Amsterdam.",
  "fa": "ما در آمستردام زندگی می‌کنیم.",
  "accept": ["Wij wonen in Amsterdam.", "We wonen in Amsterdam."]
}
```

Drill types:
- **substitution** – change subject/object/time: `Ik woon in Amsterdam … wij` → `Wij wonen in Amsterdam.`
- **transform** – statement → question, positive → negative, present → past (later lessons).
- **qa** – app asks a Dutch question, learner answers about themselves (graded loosely / self-graded).
- **translate** – new Persian sentence (not in the book) built from known words.

Drill audio: Dutch via on-device TTS (`flutter_tts`, `nl-NL`). Persian prompt text for
`translate` drills: Persian TTS if the device has a voice, otherwise pre-rendered audio
files in a later phase.

---

## 3. Modes

### 3.1 Ride mode (screen off, headset only)

Start: one big button "Start ride" (+ optional duration: 30/60/120 min). After that,
everything is audio.

#### Headset controls (via `audio_service`, which detects multi-clicks)

| Press | Media action | Meaning in Ride mode |
|---|---|---|
| single | play/pause | Pause / resume the session |
| double | skipToNext | "Easy / skip" → grade Easy, go on |
| triple | skipToPrevious | "I got it wrong" → grade Again, replay the item now |
| none | — | Default grade = Good |

Earcons (short sounds) confirm every press so the learner knows it registered.

#### Step types (each step = sequence of audio clips + silences)

Silence length is computed from the Dutch clip duration: `pause = clamp(1.4 × nlDuration + 1.0 s, 2 s, 8 s)`; user-adjustable multiplier in settings.

1. **Learn (new item)**: FA → short gap → NL → pause (shadow) → NL → pause (shadow).
2. **Recall FA→NL**: FA → pause (learner says the Dutch) → NL (answer) → pause (repeat) → grading window.
3. **Listen NL→FA**: NL → pause (learner thinks of the meaning) → FA.
4. **Drill** (Phase 3): NL base → NL cue (TTS) → pause → NL answer (TTS) → pause.
5. **Lesson intro / section announcements**: short TTS or earcon ("Les twaalf", "Herhaling").

Grading window = the repeat pause after the answer. Press within it to override the
default grade.

#### Session composer

A ride session is built from blocks and re-planned on the fly:

1. Warm-up: due reviews (max ~10 min).
2. New material in chunks of 6 rows: Learn steps in triplets, each triplet followed by Recall steps of that triplet.
3. Review: only cards that are due (one card per sentence per block). A new sentence's production card comes back once after ~10 min (FSRS learning step); its recognition card (Listen) waits until the next day.
4. Drills (Phase 3) for unlocked lessons.
5. Repeat 2–4 until time runs out. Up to `newPerDay` new rows (default 18 = 1 lesson); past that, more new rows only when nothing is due (not when `newPerDay` is 0). Extra practice of known rows (10-min cooldown) only when no new rows are left.

Grades feed the scheduler (section 5). An item graded Again by the speech check is re-inserted 3–6 steps later in the same session; a triple press replays it at once instead.

#### Speech check (Phase 2)

During the Recall pause, listen with on-device Dutch speech recognition, compare to
`nl` (normalize case/punctuation, word-level edit distance):
- ≥ 90% → "correct" earcon, grade Good (no need to press anything),
- 60–90% → "almost" earcon + play the answer,
- < 60% / nothing heard → play the answer; grade Again.
Manual buttons still override. Must be toggleable (wind noise!).

### 3.2 Screen mode (home)

- Lesson list with progress per lesson; sentence list with tap-to-play (NL / FA).
- Exercises: type the Dutch (with diff highlighting), multiple choice, dictation
  (hear NL → type), word-order (tap words to build sentence).
- End-of-lesson quiz (10 items, mixed) and weekly test over everything learned.
- Stats: streak, minutes, items learned/mature, weak items list.

---

## 4. Tech stack

- **Flutter** (Android first, iOS later from the same code).
- `just_audio` + `audio_service` – playback in background, media session, headset buttons, lock-screen controls.
- `flutter_tts` – Dutch TTS for cues/drills.
- `speech_to_text` (Android `SpeechRecognizer`, offline `nl-NL` pack) – Phase 2. **Spike first**: confirm it works with screen off / app in background. Fallback: `vosk_flutter` with the small Dutch model.
- `fsrs` (pub.dev) – scheduling.
- `sqflite` – progress (card states, review log, settings).
- `path_provider` + `http` – download & cache mp3 files to app storage (per lesson, Wi-Fi only by default, "Download all" button ≈ 3,600 small files).
- State: `riverpod` (or plain `ChangeNotifier` if simpler).

### Project layout

```
lib/
  main.dart
  data/        lessons_repository.dart, audio_cache.dart, db.dart
  srs/         scheduler.dart (FSRS wrapper)
  ride/        audio_handler.dart (audio_service), session_composer.dart, steps.dart, earcons.dart
  speech/      (Phase 2)
  ui/          home, lessons, lesson_detail, exercises/, stats, settings
assets/
  data/lessons.json
  sounds/      earcons (own, generated)
```

### Build & delivery

- GitHub Actions workflow `build-apk.yml`: on push to `main` → `flutter build apk --release`
  → upload APK as artifact and attach to a GitHub Release (`latest`), so the phone can
  download it directly. Signing key from repository secrets (keystore base64).
- iOS (later): needs macOS runner + Apple Developer account for TestFlight.

---

## 5. Scheduling

Two cards per sentence: `fa→nl` (production, main) and `nl→fa` (recognition).
Production card is introduced with the lesson; recognition card is only reviewed in
Listen steps. FSRS with desired retention 0.9. Daily new limit default 18 rows.

---

## 6. Phases & acceptance criteria

**Phase 1 — Ride MVP (use it on the bike ASAP)**
- lessons.json loaded; audio for a lesson downloaded and cached.
- Ride mode with Learn / Recall / Listen steps, computed pauses, headset single/double/triple press, earcons.
- Simple scheduler (FSRS) + persistence; session composer as in 3.1.
- Works with screen locked for 2 hours without being killed (foreground service, battery-optimization prompt).
- APK built by GitHub Actions.

**Phase 2 — Correction**
- Speech check in Recall steps (after background-mic spike), toggle in settings.
- Per-item mistake history; "weak items" block in sessions.

**Phase 3 — Variety & tests**
- drills.json (generated by Claude per batch of 10 lessons) + Drill steps.
- Screen mode exercises, end-of-lesson quiz, weekly test, stats.

**Phase 4 — Beyond A2 (months 3–6)**
- B1 content focused on work: job interview, workplace small talk, emails, phone calls, KNM/inburgering topics. Generated dialogues with TTS audio, same step engine.
- Optional online mode: free conversation with an LLM API (user's own key).

**Phase 5 — iOS & sharing**
- iOS build, own TTS-based content pack for sharing with family.
