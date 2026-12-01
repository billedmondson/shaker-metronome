# Shaker Metronome

A Flutter metronome that keeps time with a synthesized shaker.

## How it works

- `lib/shaker_synth.dart` builds the shaker sound from filtered "bead" noise, with a short swell before each hit and a fast decay. Each stroke varies a little, and forward and back strokes sound slightly different.
- The whole bar is rendered into one audio buffer, with every shake placed at an exact sample position. That buffer plays as a seamless loop through SoLoud (`flutter_soloud`), so the tempo is sample-accurate and never drifts.
- `audio_session` sets iOS audio to the *playback* category, so the ring/silent switch doesn't mute it.
- The screen stays awake while it plays. Settings are saved on the device.

Features: 30–260 BPM with presets, ± and tap tempo; 1–12 beats per bar with an optional accent on beat one; quarters, eighths, triplets or sixteenths; swing; four shaker tones; volume and off-beat ("ghost") level.

## Build in the cloud (GitHub Actions)

Each push to `main` runs `.github/workflows/ios.yml` on a macOS runner. It analyzes the code, runs the unit tests, does an unsigned release build for iOS, and uploads `Runner-unsigned.zip`.

An unsigned build proves the app compiles, but it can't be installed on an iPhone. Installing it takes signing, through one of these:
- **TestFlight from CI:** add App Store Connect API key secrets to the repo, then extend the workflow to sign and upload.
- **Your own Mac:** clone the repo and follow the steps below.

## Build on a Mac

```bash
flutter create --platforms=ios,android --org com.helloband --project-name shaker_metronome .
flutter pub get
flutter test
open ios/Runner.xcworkspace   # Signing & Capabilities → choose your Team
flutter run --release         # with your iPhone plugged in
```
