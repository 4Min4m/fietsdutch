# FietsDutch

Audio-first Dutch trainer (Flutter, Android first) built on the 50languages phrasebook.
Full spec: `docs/SPEC.md` — read it before any work. Content: `assets/data/lessons.json`.

## Owner
- Native language Persian; learning Dutch for the Dutch job market (target: ~6 months).
- Uses the app mainly on a 2-hour bike commute: screen off, headset buttons only.
- Talk to the owner in Persian; code, comments and commit messages in English.

## Rules
- Ride mode must keep working with the screen locked. Test every change to the audio
  handler against: single/double/triple headset press, pause/resume, screen off for long sessions.
- Do not bundle, cut or modify the 50languages mp3 files; download them at runtime from
  book2.nl and cache them on the device (CC BY-NC-ND, personal use).
- Keep it simple: smallest change that solves the task; no new dependency without a reason.
- Work phase by phase (SPEC §6). Finish Phase 1 acceptance criteria before starting Phase 2.
- After each change, make sure `flutter analyze` and `flutter test` pass; the APK is built by
  GitHub Actions (`.github/workflows/build-apk.yml`).
