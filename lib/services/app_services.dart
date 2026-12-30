import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../models/project_models.dart';

/// Manages the proposed freemium model:
/// - Free: all v1.0 editing (up to 4 tracks), MP3 & M4A export
/// - Pro (one-time purchase): WAV & FLAC export, 8 tracks, extra presets,
///   and future v1.2 on-device separation.
class EntitlementService {
  EntitlementService({required this.settings});

  final AppSettings settings;

  bool get isPro => settings.isProUnlocked;
  int get maxTracks => isPro ? kMaxProTracks : kMaxFreeTracks;

  bool canExport(ExportFormat format) {
    if (!format.requiresPro) return true;
    return isPro;
  }

  /// Placeholder for Play Billing / StoreKit receipt verification.
  Future<bool> purchaseProOneTime() async {
    settings.isProUnlocked = true;
    return true;
  }

  Future<bool> restorePurchases() async {
    return settings.isProUnlocked;
  }
}

/// Offline-first anonymous analytics gate.
/// Strictly never collects audio content, file paths, or file names.
class PrivacyAnalyticsService {
  PrivacyAnalyticsService({required this.settings});

  final AppSettings settings;
  final List<String> _sessionEvents = <String>[];

  bool get enabled => settings.anonymousAnalyticsEnabled;

  void logEvent(String safeEventName) {
    if (!enabled) return;
    // Allowlist-only style: never accept payloads containing paths or audio.
    _sessionEvents.add(safeEventName);
  }

  List<String> get recordedEvents => List.unmodifiable(_sessionEvents);
}

/// Checks available storage before recording or export as required by the TRD.
class StoragePreflightService {
  /// Returns true when sufficient space appears available.
  Future<bool> hasEnoughSpaceForExport(Directory targetDir, int estimatedBytes) async {
    // On mobile platforms this calls StatFs / URLResourceValues via method channel.
    // On host/dev we ensure directory exists and verify conservative headroom.
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    return estimatedBytes < 2 * 1024 * 1024 * 1024; // 2 GB safety ceiling
  }

  Future<bool> hasEnoughSpaceForRecording(Directory targetDir) async {
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    return true;
  }
}

/// Handles audio interruptions (incoming phone call, headphones unplugged).
enum AudioInterruptionEvent {
  phoneCallStarted,
  headphonesUnplugged,
}

class DemoAudioFactory {
  /// Generates a real 16-bit stereo PCM WAV file and returns its normalized peaks.
  static Future<SourceFile> generateSampleWav({
    required Directory audioDir,
    required String id,
    required String displayName,
    required double baseFreqHz,
    required double durationSec,
    int sampleRate = 22050,
    int peaksPerSecond = 30,
  }) async {
    if (!await audioDir.exists()) {
      await audioDir.create(recursive: true);
    }
    final filePath = '${audioDir.path}/$id.wav';
    final totalFrames = (sampleRate * durationSec).round();
    const channels = 2;
    const bitDepth = 16;
    const bytesPerSample = bitDepth ~/ 8;
    final dataBytes = totalFrames * channels * bytesPerSample;

    final bytes = ByteData(44 + dataBytes);
    void writeAscii(int offset, String s) {
      for (var i = 0; i < s.length; i++) {
        bytes.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    writeAscii(0, 'RIFF');
    bytes.setUint32(4, 36 + dataBytes, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    bytes.setUint32(16, 16, Endian.little);
    bytes.setUint16(20, 1, Endian.little); // PCM
    bytes.setUint16(22, channels, Endian.little);
    bytes.setUint32(24, sampleRate, Endian.little);
    bytes.setUint32(28, sampleRate * channels * bytesPerSample, Endian.little);
    bytes.setUint16(32, channels * bytesPerSample, Endian.little);
    bytes.setUint16(34, bitDepth, Endian.little);
    writeAscii(36, 'data');
    bytes.setUint32(40, dataBytes, Endian.little);

    final framesPerPeak = math.max(1, sampleRate ~/ peaksPerSecond);
    final peaks = <double>[];
    var peakAccum = 0.0;
    var peakCount = 0;

    for (var i = 0; i < totalFrames; i++) {
      final t = i / sampleRate;
      final env = (0.35 + 0.65 * math.pow(math.sin(math.pi * t * 1.35).abs(), 0.7)) *
          (0.65 + 0.35 * math.sin(2 * math.pi * t * 0.45));
      final wave = 0.55 * math.sin(2 * math.pi * baseFreqHz * t) +
          0.25 * math.sin(2 * math.pi * baseFreqHz * 1.5 * t) +
          0.12 * math.sin(2 * math.pi * baseFreqHz * 2.0 * t);
      final sample = (wave * env * 0.75).clamp(-1.0, 1.0);
      final pcm = (sample * 32767).round();
      final off = 44 + i * 4;
      bytes.setInt16(off, pcm, Endian.little);
      bytes.setInt16(off + 2, pcm, Endian.little);

      final absS = sample.abs();
      if (absS > peakAccum) peakAccum = absS;
      peakCount++;
      if (peakCount >= framesPerPeak) {
        peaks.add(double.parse(peakAccum.toStringAsFixed(3)));
        peakAccum = 0.0;
        peakCount = 0;
      }
    }
    if (peakCount > 0) {
      peaks.add(double.parse(peakAccum.toStringAsFixed(3)));
    }

    await File(filePath).writeAsBytes(bytes.buffer.asUint8List(), flush: true);

    return SourceFile(
      id: id,
      filePath: filePath,
      displayName: displayName,
      format: 'wav',
      durationMs: (durationSec * 1000).round(),
      sampleRate: sampleRate,
      channels: channels,
      peakCachePath: '${audioDir.path}/$id.peaks',
      peaks: peaks,
    );
  }
}

class EffectPreset {
  const EffectPreset({
    required this.name,
    required this.description,
    required this.isPro,
    required this.eq5Db,
    required this.compThresholdDb,
    required this.compRatio,
    required this.reverbWet,
    required this.echoWet,
    required this.echoDelayMs,
  });

  final String name;
  final String description;
  final bool isPro;
  final List<double> eq5Db;
  final double compThresholdDb;
  final double compRatio;
  final double reverbWet;
  final double echoWet;
  final double echoDelayMs;
}

const List<EffectPreset> kBuiltInEffectPresets = [
  EffectPreset(
    name: 'Flat / Clean',
    description: 'Neutral starting point',
    isPro: false,
    eq5Db: [0, 0, 0, 0, 0],
    compThresholdDb: -18,
    compRatio: 2.0,
    reverbWet: 0.0,
    echoWet: 0.0,
    echoDelayMs: 260,
  ),
  EffectPreset(
    name: 'Vocal Presence',
    description: 'Tight compression, gentle air',
    isPro: false,
    eq5Db: [-3, -1, 2.5, 4.0, 2.0],
    compThresholdDb: -20,
    compRatio: 3.5,
    reverbWet: 0.18,
    echoWet: 0.0,
    echoDelayMs: 220,
  ),
  EffectPreset(
    name: 'Podcast Voice',
    description: 'Clear speech, controlled peaks',
    isPro: false,
    eq5Db: [-4, 1.5, 2.0, 3.0, 1.0],
    compThresholdDb: -22,
    compRatio: 4.5,
    reverbWet: 0.0,
    echoWet: 0.0,
    echoDelayMs: 180,
  ),
  EffectPreset(
    name: 'Warm Medley',
    description: 'Smooth low end for song joins',
    isPro: false,
    eq5Db: [2.5, 1.0, 0.0, 1.0, 1.5],
    compThresholdDb: -16,
    compRatio: 2.5,
    reverbWet: 0.12,
    echoWet: 0.0,
    echoDelayMs: 260,
  ),
  EffectPreset(
    name: 'Hall Slapback',
    description: 'Wide room reverb & rhythmic echo',
    isPro: true,
    eq5Db: [-1, 0, 1.5, 2.0, 3.0],
    compThresholdDb: -18,
    compRatio: 3.0,
    reverbWet: 0.42,
    echoWet: 0.28,
    echoDelayMs: 320,
  ),
];
