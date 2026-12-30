import 'dart:math' as math;

const int kSchemaVersion = 1;
const int kMaxFreeTracks = 4;
const int kMaxProTracks = 8;
const int kMinUndoSteps = 100;
const int kMaxUndoSteps = 200;

enum FadeCurve {
  linear(0, 'Linear'),
  equalPower(1, 'Equal power');

  const FadeCurve(this.nativeValue, this.label);
  final int nativeValue;
  final String label;

  static FadeCurve fromNative(int v) =>
      v == 1 ? FadeCurve.equalPower : FadeCurve.linear;
}

enum EffectType {
  gain(0, 'Gain', 'gain'),
  normalize(1, 'Normalize', 'normalize'),
  eq5(2, '5-Band EQ', 'eq5'),
  compressor(3, 'Compressor', 'compressor'),
  reverb(4, 'Reverb', 'reverb'),
  echo(5, 'Echo', 'echo');

  const EffectType(this.nativeValue, this.label, this.jsonKey);
  final int nativeValue;
  final String label;
  final String jsonKey;

  static EffectType fromJson(String key) {
    return EffectType.values.firstWhere(
      (e) => e.jsonKey == key,
      orElse: () => EffectType.gain,
    );
  }
}

enum ExportFormat {
  mp3(0, 'MP3', 'mp3', false, 'Free tier • Universal compatibility'),
  m4a(1, 'M4A / AAC', 'm4a', false, 'Free tier • Smaller files, great quality'),
  wav(2, 'WAV', 'wav', true, 'Pro • Uncompressed studio master'),
  flac(3, 'FLAC', 'flac', true, 'Pro / v1.1 • Lossless compressed');

  const ExportFormat(
    this.nativeValue,
    this.label,
    this.extension,
    this.requiresPro,
    this.subtitle,
  );

  final int nativeValue;
  final String label;
  final String extension;
  final bool requiresPro;
  final String subtitle;
}

class AudioEffect {
  AudioEffect({
    required this.type,
    this.enabled = false,
    required List<double> params,
  }) : params = List<double>.from(params);

  final EffectType type;
  bool enabled;
  List<double> params;

  factory AudioEffect.defaults(EffectType type) {
    switch (type) {
      case EffectType.gain:
        return AudioEffect(type: type, params: [0.0]);
      case EffectType.normalize:
        return AudioEffect(type: type, params: [-0.5]);
      case EffectType.eq5:
        return AudioEffect(type: type, params: [0.0, 0.0, 0.0, 0.0, 0.0]);
      case EffectType.compressor:
        return AudioEffect(type: type, params: [-18.0, 3.0, 10.0, 120.0, 2.0]);
      case EffectType.reverb:
        return AudioEffect(type: type, params: [0.45, 0.4, 0.2]);
      case EffectType.echo:
        return AudioEffect(type: type, params: [260.0, 0.35, 0.2]);
    }
  }

  AudioEffect copy() => AudioEffect(
        type: type,
        enabled: enabled,
        params: List<double>.from(params),
      );

  Map<String, dynamic> toJson() => {
        'type': type.jsonKey,
        'enabled': enabled,
        'params': params,
      };

  factory AudioEffect.fromJson(Map<String, dynamic> json) {
    final type = EffectType.fromJson(json['type'] as String? ?? 'gain');
    final def = AudioEffect.defaults(type);
    final rawParams = (json['params'] as List<dynamic>?)
            ?.map((e) => (e as num).toDouble())
            .toList() ??
        def.params;
    return AudioEffect(
      type: type,
      enabled: json['enabled'] as bool? ?? false,
      params: rawParams.isEmpty ? def.params : rawParams,
    );
  }
}

class SourceFile {
  SourceFile({
    required this.id,
    required this.filePath,
    required this.displayName,
    required this.format,
    required this.durationMs,
    this.sampleRate = 44100,
    this.channels = 2,
    this.peakCachePath = '',
    List<double>? peaks,
  }) : peaks = peaks ?? <double>[];

  final String id;
  final String filePath;
  final String displayName;
  final String format;
  final int durationMs;
  final int sampleRate;
  final int channels;
  final String peakCachePath;

  /// Normalized absolute amplitudes in [0, 1] for fast waveform rendering.
  final List<double> peaks;

  Map<String, dynamic> toJson() => {
        'id': id,
        'filePath': filePath,
        'displayName': displayName,
        'format': format,
        'durationMs': durationMs,
        'sampleRate': sampleRate,
        'channels': channels,
        'peakCachePath': peakCachePath,
        'peaks': peaks,
      };

  factory SourceFile.fromJson(Map<String, dynamic> json) => SourceFile(
        id: json['id'] as String? ?? '',
        filePath: json['filePath'] as String? ?? '',
        displayName: json['displayName'] as String? ?? 'Audio Clip',
        format: json['format'] as String? ?? 'wav',
        durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
        sampleRate: (json['sampleRate'] as num?)?.toInt() ?? 44100,
        channels: (json['channels'] as num?)?.toInt() ?? 2,
        peakCachePath: json['peakCachePath'] as String? ?? '',
        peaks: (json['peaks'] as List<dynamic>?)
                ?.map((e) => (e as num).toDouble())
                .toList() ??
            const [],
      );
}

class Clip {
  Clip({
    required this.id,
    required this.sourceId,
    required this.name,
    required this.timelineStartMs,
    required this.sourceInMs,
    required this.sourceOutMs,
    this.fadeInMs = 0,
    this.fadeOutMs = 0,
    this.fadeInCurve = FadeCurve.linear,
    this.fadeOutCurve = FadeCurve.equalPower,
  });

  final String id;
  final String sourceId;
  String name;
  int timelineStartMs;
  int sourceInMs;
  int sourceOutMs;
  int fadeInMs;
  int fadeOutMs;
  FadeCurve fadeInCurve;
  FadeCurve fadeOutCurve;

  int get durationMs => math.max(0, sourceOutMs - sourceInMs);
  int get timelineEndMs => timelineStartMs + durationMs;

  Clip copy({
    String? id,
    String? name,
    int? timelineStartMs,
    int? sourceInMs,
    int? sourceOutMs,
    int? fadeInMs,
    int? fadeOutMs,
    FadeCurve? fadeInCurve,
    FadeCurve? fadeOutCurve,
  }) =>
      Clip(
        id: id ?? this.id,
        sourceId: sourceId,
        name: name ?? this.name,
        timelineStartMs: timelineStartMs ?? this.timelineStartMs,
        sourceInMs: sourceInMs ?? this.sourceInMs,
        sourceOutMs: sourceOutMs ?? this.sourceOutMs,
        fadeInMs: fadeInMs ?? this.fadeInMs,
        fadeOutMs: fadeOutMs ?? this.fadeOutMs,
        fadeInCurve: fadeInCurve ?? this.fadeInCurve,
        fadeOutCurve: fadeOutCurve ?? this.fadeOutCurve,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'sourceId': sourceId,
        'name': name,
        'timelineStartMs': timelineStartMs,
        'sourceInMs': sourceInMs,
        'sourceOutMs': sourceOutMs,
        'fadeInMs': fadeInMs,
        'fadeOutMs': fadeOutMs,
        'fadeInCurve': fadeInCurve.nativeValue,
        'fadeOutCurve': fadeOutCurve.nativeValue,
      };

  factory Clip.fromJson(Map<String, dynamic> json) => Clip(
        id: json['id'] as String? ?? '',
        sourceId: json['sourceId'] as String? ?? '',
        name: json['name'] as String? ?? 'Clip',
        timelineStartMs: (json['timelineStartMs'] as num?)?.toInt() ?? 0,
        sourceInMs: (json['sourceInMs'] as num?)?.toInt() ?? 0,
        sourceOutMs: (json['sourceOutMs'] as num?)?.toInt() ?? 0,
        fadeInMs: (json['fadeInMs'] as num?)?.toInt() ?? 0,
        fadeOutMs: (json['fadeOutMs'] as num?)?.toInt() ?? 0,
        fadeInCurve:
            FadeCurve.fromNative((json['fadeInCurve'] as num?)?.toInt() ?? 0),
        fadeOutCurve:
            FadeCurve.fromNative((json['fadeOutCurve'] as num?)?.toInt() ?? 1),
      );
}

class Track {
  Track({
    required this.id,
    required this.name,
    required this.order,
    required this.colorHex,
    this.volumeDb = 0.0,
    this.pan = 0.0,
    this.muted = false,
    this.solo = false,
    this.armed = false,
    this.bypassEffects = false,
    this.speedRatio = 1.0,
    this.pitchSemitones = 0.0,
    List<AudioEffect>? effectChain,
    List<Clip>? clips,
  })  : effectChain = effectChain ??
            EffectType.values.map(AudioEffect.defaults).toList(),
        clips = clips ?? <Clip>[];

  final String id;
  String name;
  int order;
  int colorHex;
  double volumeDb;
  double pan;
  bool muted;
  bool solo;
  bool armed;
  bool bypassEffects;
  double speedRatio;
  double pitchSemitones;
  List<AudioEffect> effectChain;
  List<Clip> clips;

  AudioEffect effectOf(EffectType type) {
    return effectChain.firstWhere(
      (fx) => fx.type == type,
      orElse: () {
        final fx = AudioEffect.defaults(type);
        effectChain.add(fx);
        return fx;
      },
    );
  }

  Track copy() => Track(
        id: id,
        name: name,
        order: order,
        colorHex: colorHex,
        volumeDb: volumeDb,
        pan: pan,
        muted: muted,
        solo: solo,
        armed: armed,
        bypassEffects: bypassEffects,
        speedRatio: speedRatio,
        pitchSemitones: pitchSemitones,
        effectChain: effectChain.map((e) => e.copy()).toList(),
        clips: clips.map((c) => c.copy()).toList(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'order': order,
        'colorHex': colorHex,
        'volumeDb': volumeDb,
        'pan': pan,
        'muted': muted,
        'solo': solo,
        'armed': armed,
        'bypassEffects': bypassEffects,
        'speedRatio': speedRatio,
        'pitchSemitones': pitchSemitones,
        'effectChain': effectChain.map((e) => e.toJson()).toList(),
        'clips': clips.map((c) => c.toJson()).toList(),
      };

  factory Track.fromJson(Map<String, dynamic> json) => Track(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? 'Track',
        order: (json['order'] as num?)?.toInt() ?? 0,
        colorHex: (json['colorHex'] as num?)?.toInt() ?? 0xFF38BDF8,
        volumeDb: (json['volumeDb'] as num?)?.toDouble() ?? 0.0,
        pan: (json['pan'] as num?)?.toDouble() ?? 0.0,
        muted: json['muted'] as bool? ?? false,
        solo: json['solo'] as bool? ?? false,
        armed: json['armed'] as bool? ?? false,
        bypassEffects: json['bypassEffects'] as bool? ?? false,
        speedRatio: (json['speedRatio'] as num?)?.toDouble() ?? 1.0,
        pitchSemitones: (json['pitchSemitones'] as num?)?.toDouble() ?? 0.0,
        effectChain: (json['effectChain'] as List<dynamic>?)
            ?.map((e) => AudioEffect.fromJson(e as Map<String, dynamic>))
            .toList(),
        clips: (json['clips'] as List<dynamic>?)
                ?.map((e) => Clip.fromJson(e as Map<String, dynamic>))
                .toList() ??
            <Clip>[],
      );
}

class EditAction {
  EditAction({
    required this.type,
    required this.beforeSnapshot,
    required this.afterSnapshot,
    required this.timestampMs,
  });

  final String type;
  final String beforeSnapshot;
  final String afterSnapshot;
  final int timestampMs;

  Map<String, dynamic> toJson() => {
        'type': type,
        'before': beforeSnapshot,
        'after': afterSnapshot,
        'timestampMs': timestampMs,
      };

  factory EditAction.fromJson(Map<String, dynamic> json) => EditAction(
        type: json['type'] as String? ?? 'edit',
        beforeSnapshot: json['before'] as String? ?? '[]',
        afterSnapshot: json['after'] as String? ?? '[]',
        timestampMs: (json['timestampMs'] as num?)?.toInt() ?? 0,
      );
}

class Project {
  Project({
    required this.id,
    required this.name,
    this.sampleRate = 44100,
    required this.createdMs,
    required this.modifiedMs,
    this.schemaVersion = kSchemaVersion,
    this.latencyOffsetMs = 0,
    this.dirtyAutosave = false,
    List<SourceFile>? sources,
    List<Track>? tracks,
    List<EditAction>? undoStack,
    List<EditAction>? redoStack,
  })  : sources = sources ?? <SourceFile>[],
        tracks = tracks ?? defaultTracks(),
        undoStack = undoStack ?? <EditAction>[],
        redoStack = redoStack ?? <EditAction>[];

  final String id;
  String name;
  int sampleRate;
  int createdMs;
  int modifiedMs;
  int schemaVersion;
  int latencyOffsetMs;
  bool dirtyAutosave;
  List<SourceFile> sources;
  List<Track> tracks;
  List<EditAction> undoStack;
  List<EditAction> redoStack;

  static List<Track> defaultTracks() => [
        Track(id: 'track_1', name: 'Lead / Song A', order: 0, colorHex: 0xFF38BDF8),
        Track(id: 'track_2', name: 'Backing / Song B', order: 1, colorHex: 0xFFA78BFA),
        Track(id: 'track_3', name: 'Vocals', order: 2, colorHex: 0xFF34D399),
        Track(id: 'track_4', name: 'FX / Ambience', order: 3, colorHex: 0xFFFBBF24),
      ];

  int get totalDurationMs {
    var maxEnd = 0;
    for (final t in tracks) {
      for (final c in t.clips) {
        if (c.timelineEndMs > maxEnd) maxEnd = c.timelineEndMs;
      }
    }
    return maxEnd;
  }

  SourceFile? findSource(String sourceId) {
    for (final s in sources) {
      if (s.id == sourceId) return s;
    }
    return null;
  }

  Track? findTrack(String trackId) {
    for (final t in tracks) {
      if (t.id == trackId) return t;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'sampleRate': sampleRate,
        'createdMs': createdMs,
        'modifiedMs': modifiedMs,
        'schemaVersion': schemaVersion,
        'latencyOffsetMs': latencyOffsetMs,
        'dirtyAutosave': dirtyAutosave,
        'sources': sources.map((s) => s.toJson()).toList(),
        'tracks': tracks.map((t) => t.toJson()).toList(),
        'undoStack': undoStack.map((a) => a.toJson()).toList(),
        'redoStack': redoStack.map((a) => a.toJson()).toList(),
      };

  factory Project.fromJson(Map<String, dynamic> json) => Project(
        id: json['id'] as String? ?? 'proj_${DateTime.now().millisecondsSinceEpoch}',
        name: json['name'] as String? ?? 'Untitled Project',
        sampleRate: (json['sampleRate'] as num?)?.toInt() ?? 44100,
        createdMs: (json['createdMs'] as num?)?.toInt() ?? 0,
        modifiedMs: (json['modifiedMs'] as num?)?.toInt() ?? 0,
        schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? kSchemaVersion,
        latencyOffsetMs: (json['latencyOffsetMs'] as num?)?.toInt() ?? 0,
        dirtyAutosave: json['dirtyAutosave'] as bool? ?? false,
        sources: (json['sources'] as List<dynamic>?)
                ?.map((e) => SourceFile.fromJson(e as Map<String, dynamic>))
                .toList() ??
            <SourceFile>[],
        tracks: (json['tracks'] as List<dynamic>?)
                ?.map((e) => Track.fromJson(e as Map<String, dynamic>))
                .toList() ??
            defaultTracks(),
        undoStack: (json['undoStack'] as List<dynamic>?)
                ?.map((e) => EditAction.fromJson(e as Map<String, dynamic>))
                .toList() ??
            <EditAction>[],
        redoStack: (json['redoStack'] as List<dynamic>?)
                ?.map((e) => EditAction.fromJson(e as Map<String, dynamic>))
                .toList() ??
            <EditAction>[],
      );
}

class ExportSettings {
  ExportSettings({
    this.format = ExportFormat.mp3,
    this.sampleRate = 44100,
    this.bitrateKbps = 192,
    this.bitDepth = 16,
    this.channels = 2,
    this.fileName = 'soundslice_mix',
  });

  ExportFormat format;
  int sampleRate;
  int bitrateKbps;
  int bitDepth;
  int channels;
  String fileName;

  int estimateBytes(int durationMs) {
    final seconds = durationMs / 1000.0;
    if (seconds <= 0) return 0;
    switch (format) {
      case ExportFormat.wav:
        return (44 + seconds * sampleRate * channels * (bitDepth / 8)).round();
      case ExportFormat.flac:
        return (seconds * sampleRate * channels * (bitDepth / 8) * 0.58).round();
      case ExportFormat.mp3:
      case ExportFormat.m4a:
        return (seconds * (bitrateKbps * 1000 / 8)).round();
    }
  }
}

class AppSettings {
  AppSettings({
    this.latencyOffsetMs = 0,
    this.anonymousAnalyticsEnabled = false,
    this.isProUnlocked = false,
    this.defaultCountInBeats = 4,
    this.headphoneWarningShown = false,
  });

  int latencyOffsetMs;
  bool anonymousAnalyticsEnabled;
  bool isProUnlocked;
  int defaultCountInBeats;
  bool headphoneWarningShown;

  Map<String, dynamic> toJson() => {
        'latencyOffsetMs': latencyOffsetMs,
        'anonymousAnalyticsEnabled': anonymousAnalyticsEnabled,
        'isProUnlocked': isProUnlocked,
        'defaultCountInBeats': defaultCountInBeats,
        'headphoneWarningShown': headphoneWarningShown,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
        latencyOffsetMs: (json['latencyOffsetMs'] as num?)?.toInt() ?? 0,
        anonymousAnalyticsEnabled:
            json['anonymousAnalyticsEnabled'] as bool? ?? false,
        isProUnlocked: json['isProUnlocked'] as bool? ?? false,
        defaultCountInBeats:
            (json['defaultCountInBeats'] as num?)?.toInt() ?? 4,
        headphoneWarningShown:
            json['headphoneWarningShown'] as bool? ?? false,
      );
}

String formatTimeMs(int ms, {bool showHundredths = true}) {
  final clamped = math.max(0, ms);
  final totalSeconds = clamped ~/ 1000;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  final millis = clamped % 1000;
  final mStr = minutes.toString().padLeft(2, '0');
  final sStr = seconds.toString().padLeft(2, '0');
  if (!showHundredths) return '$mStr:$sStr';
  final hStr = (millis ~/ 10).toString().padLeft(2, '0');
  return '$mStr:$sStr.$hStr';
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
}
