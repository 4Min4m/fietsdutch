# First prompt for Claude Code (Phase 1)

Paste this into Claude Code after the repo contains `CLAUDE.md`, `docs/SPEC.md`
and `assets/data/lessons.json`:

---

Read CLAUDE.md and docs/SPEC.md. We are starting Phase 1 (Ride MVP).

1. Scaffold the Flutter app in this repo (package name `nl.fietsdutch.app`, Android first,
   min SDK 24). Keep the existing files.
2. Add `.github/workflows/build-apk.yml`: on every push to `main`, build a release APK
   and publish it as the asset of a GitHub Release tagged `latest` (replace the previous one),
   so I can download it on my phone. Use a debug signing config for now; note in the
   README how to switch to a real keystore via repository secrets.
3. Implement Phase 1 exactly as in SPEC §3.1 and §6:
   lessons repository, per-lesson audio download/cache from book2.nl (NL + FA files),
   audio_service handler with headset single/double/triple press, earcons,
   Learn / Recall / Listen steps with computed pauses, FSRS scheduling + sqflite,
   session composer, a minimal home screen (Start ride, duration, lesson progress,
   download lessons, settings: pause multiplier, new rows per day).
4. Android: foreground service for media playback, ask to ignore battery optimisation,
   so a 2-hour session with the screen locked is not killed.
5. Write unit tests for the session composer, the pause calculation and the scheduler wrapper.

Before writing code, show me a short plan (in Persian) of the files you will create,
then build it in small commits. When done, tell me where to download the APK and give
me a short test checklist for my first ride.
