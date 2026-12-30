# SoundSlice — Offline Multitrack Song Editor

Phase 0 & core v1.0 scaffold built from **Song editor app: PRD and TRD** (30 Dec 2026).

> **Note:** `SoundSlice` is a placeholder app name using the proposed **Free + one-time Pro** model.

## Architecture

- **Flutter UI (`lib/`)**: Single codebase for Android and iOS.
  - **6 PRD Screens**: `HomeScreen`, `EditorScreen`, `EffectsSheet`, `RecordScreen`, `ExportScreen`, `SettingsScreen`.
  - **Accessibility**: `Semantics` labels on controls, ≥ 48 dp touch targets, and a numeric millisecond time-entry dialog (`Exact` / `Timing`) as an alternative to drag gestures.
  - **State & Storage**: Atomic JSON project files (`ProjectRepository`), SQLite index DDL matching the TRD schema, autosave with crash recovery banner, and a 200-step persistent undo/redo stack (exceeds the ≥ 100-step PRD requirement).
  - **FFI Bridge (`lib/ffi/soundslice_ffi.dart`)**: Zero-dependency `dart:ffi` bindings to `libsoundslice_engine`, with a safe portable Dart fallback when running headless tests without the `.so`.
- **Shared C++ Audio Engine (`native/engine/`)**:
  - Clean C ABI (`include/soundslice/soundslice_engine.h`) covering Project, Editing, Playback, Mix, Record, Output, Source Peak Cache, and real-time `ss_audio_process_block`.
  - **Engine rules enforced**:
    - Non-destructive editing (source files are never modified).
    - Real-time callback is lock-free, allocation-free, and disk-free (uses `LockFreeSpscQueue` + pre-allocated buffers).
    - 32-bit float internal audio processing.
    - Streaming WAV disk reader/writer (`WavStreamReader` / `WavStreamWriter`) so long files are never loaded whole into RAM.
    - Binary waveform peak cache (`.peaks` `SSPK` format) computed once per file.
  - **32-bit Float DSP (`src/dsp/`)**:
    - Linear & equal-power fades, Gain, peak Normalize, 5-band biquad EQ (60 Hz / 250 Hz / 1 kHz / 4 kHz / 12 kHz), Dynamics Compressor, stereo Schroeder Reverb, stereo Delay Echo.
    - Independent Speed (0.5x–2.0x) and Pitch (−12 to +12 semitones) via WSOLA time-stretching + resampling (swappable for a licensed library after listening tests).
  - **Optional native backends**: CMake toggles `-DSOUNDSLICE_ENABLE_JUCE=ON` (Oboe on Android, Core Audio on iOS) and `-DSOUNDSLICE_ENABLE_LAME=ON` (MP3 encoding).

## Platform Targets & Requirements

- **Android (`android/`)**:
  - `compileSdk = 36`, `targetSdk = 36`, `minSdk = 27` (Android 8.1)
  - 16 KB page-size linker flag (`-Wl,-z,max-page-size=16384`) configured in both `build.gradle.kts` and `native/engine/CMakeLists.txt`
  - Minimal permissions: `RECORD_AUDIO` only (imports use the system file picker instead of broad storage access)
- **iOS (`ios/`)**:
  - `IPHONEOS_DEPLOYMENT_TARGET = 16.0`
  - `NSMicrophoneUsageDescription` configured in `Info.plist`
  - `ios/SoundSliceEngine.podspec` ready for CocoaPods linking with `AVFoundation`, `AudioToolbox`, and `CoreAudio`

## Running Tests Locally

### C++ audio engine unit & regression tests
```bash
cmake -S native/engine -B native/engine/build -DCMAKE_BUILD_TYPE=Release
cmake --build native/engine/build -j
ctest --test-dir native/engine/build --output-on-failure
```

### Flutter analyze & tests
```bash
flutter analyze
flutter test
```

## Licensing & Next Milestones

- **JUCE 8**: Confirm tier before shipping (Starter is free up to $20k revenue/funding; Indie is $40/user/month up to $300k).
- **LAME / LGPL**: Verify dynamic linking, source publication, and attribution requirements before enabling `-DSOUNDSLICE_ENABLE_LAME=ON` (especially on iOS).
- **Mobile plugins to wire in Phase 0–3 on target devices**: NDK install for Android `.so` cross-compile, `file_picker` / `share_plus` / `sqflite` / `in_app_purchase`, OS media decoders (MP3/M4A/FLAC/video audio extraction), Oboe/Core Audio live callback stream, and loopback latency calibration across 10 Android + 3 iPhone test devices.
- **v1.1 / v1.2 roadmap**: noise reduction, silence removal, ringtone presets, FLAC export (1.1); optional on-device HT-Demucs stem separation + beat/key detection (1.2).
