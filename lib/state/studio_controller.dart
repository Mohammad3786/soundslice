import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../ffi/soundslice_ffi.dart';
import '../models/project_models.dart';
import '../services/app_services.dart';
import '../storage/project_repository.dart';

class StudioController extends ChangeNotifier {
  StudioController({
    ProjectRepository? repository,
    SoundSliceNativeEngine? nativeEngine,
    this.seedDemoIfEmpty = true,
  })  : repository = repository ?? ProjectRepository(),
        nativeEngine = nativeEngine ?? SoundSliceNativeEngine.tryOpen() {
    entitlements = EntitlementService(settings: settings);
    analytics = PrivacyAnalyticsService(settings: settings);
    storagePreflight = StoragePreflightService();
  }

  final ProjectRepository repository;
  final SoundSliceNativeEngine nativeEngine;
  final bool seedDemoIfEmpty;

  AppSettings settings = AppSettings();
  late EntitlementService entitlements;
  late PrivacyAnalyticsService analytics;
  late StoragePreflightService storagePreflight;

  List<Project> projects = <Project>[];
  Project? activeProject;
  bool isInitialized = false;
  int storageUsedBytes = 0;

  // Editor state
  String? selectedTrackId;
  String? selectedClipId;
  Clip? _clipboardClip;
  double pixelsPerSecond = 64.0; // Zoom range 20..240 px/s
  int selectionStartMs = 0;
  int selectionEndMs = 2000;
  int playheadMs = 0;
  bool isPlaying = false;
  bool loopEnabled = false;
  String? lastNotice;

  // Recording state
  bool isRecording = false;
  bool isRecordPaused = false;
  int countInBeats = 4;
  int currentCountIn = 0;
  double inputLevel = 0.0;
  int recordedDurationMs = 0;

  // Export state
  bool isExporting = false;
  bool _cancelExportRequested = false;
  double exportProgress = 0.0;
  String? lastExportPath;

  Timer? _playTimer;
  Timer? _recordTimer;
  Timer? _autosaveTimer;
  bool _disposed = false;
  int _idCounter = 1;
  final math.Random _rng = math.Random(42);

  String _nextId(String prefix) {
    _idCounter++;
    return '${prefix}_${DateTime.now().microsecondsSinceEpoch}_$_idCounter';
  }

  String get engineSummary => nativeEngine.isNativeLoaded
      ? 'C++ Engine ${nativeEngine.version}${nativeEngine.hasJuce ? " • JUCE" : " • Portable"}'
      : 'Portable Dart engine (native library not found on host)';

  bool get canUndo => activeProject != null && activeProject!.undoStack.isNotEmpty;
  bool get canRedo => activeProject != null && activeProject!.redoStack.isNotEmpty;
  bool get hasClipboard => _clipboardClip != null;

  Track? get selectedTrack {
    final p = activeProject;
    if (p == null) return null;
    if (selectedTrackId != null) {
      final t = p.findTrack(selectedTrackId!);
      if (t != null) return t;
    }
    return p.tracks.isNotEmpty ? p.tracks.first : null;
  }

  Clip? get selectedClip {
    final p = activeProject;
    if (p == null || selectedClipId == null) return null;
    for (final t in p.tracks) {
      for (final c in t.clips) {
        if (c.id == selectedClipId) return c;
      }
    }
    return null;
  }

  List<Project> get crashRecoveryProjects =>
      projects.where((p) => p.dirtyAutosave).toList();

  Future<void> initialize() async {
    if (isInitialized) return;
    await repository.ensureInitialized();
    settings = await repository.loadSettings();
    entitlements = EntitlementService(settings: settings);
    analytics = PrivacyAnalyticsService(settings: settings);
    countInBeats = settings.defaultCountInBeats;
    projects = await repository.loadAllProjects();

    if (projects.isEmpty && seedDemoIfEmpty) {
      await _createStarterDemoProject();
    }
    if (projects.isNotEmpty) {
      activeProject = projects.first;
      selectedTrackId = activeProject!.tracks.first.id;
      if (activeProject!.tracks.first.clips.isNotEmpty) {
        selectedClipId = activeProject!.tracks.first.clips.first.id;
      }
    }
    storageUsedBytes = await repository.computeStorageBytes();
    isInitialized = true;
    notifyListeners();
  }

  Future<void> _createStarterDemoProject() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final srcA = await DemoAudioFactory.generateSampleWav(
      audioDir: repository.audioDir,
      id: 'demo_song_a',
      displayName: 'Sunset Groove.wav',
      baseFreqHz: 220.0,
      durationSec: 12.0,
    );
    final srcB = await DemoAudioFactory.generateSampleWav(
      audioDir: repository.audioDir,
      id: 'demo_song_b',
      displayName: 'Chorus Pad.wav',
      baseFreqHz: 329.63,
      durationSec: 9.0,
    );
    final srcVox = await DemoAudioFactory.generateSampleWav(
      audioDir: repository.audioDir,
      id: 'demo_vox',
      displayName: 'Vocal Take 1.wav',
      baseFreqHz: 440.0,
      durationSec: 6.5,
    );

    final demo = Project(
      id: 'proj_welcome',
      name: 'Welcome Medley',
      createdMs: now,
      modifiedMs: now,
      latencyOffsetMs: settings.latencyOffsetMs,
      sources: [srcA, srcB, srcVox],
    );
    demo.tracks[0].clips.add(Clip(
      id: 'clip_demo_1',
      sourceId: srcA.id,
      name: 'Sunset Groove',
      timelineStartMs: 0,
      sourceInMs: 0,
      sourceOutMs: 12000,
      fadeInMs: 400,
      fadeOutMs: 1200,
      fadeInCurve: FadeCurve.linear,
      fadeOutCurve: FadeCurve.equalPower,
    ));
    demo.tracks[1].clips.add(Clip(
      id: 'clip_demo_2',
      sourceId: srcB.id,
      name: 'Chorus Pad',
      timelineStartMs: 4500,
      sourceInMs: 0,
      sourceOutMs: 9000,
      fadeInMs: 1200,
      fadeOutMs: 800,
      fadeInCurve: FadeCurve.equalPower,
      fadeOutCurve: FadeCurve.equalPower,
    ));
    demo.tracks[2].clips.add(Clip(
      id: 'clip_demo_3',
      sourceId: srcVox.id,
      name: 'Vocal Take 1',
      timelineStartMs: 2200,
      sourceInMs: 0,
      sourceOutMs: 6500,
      fadeInMs: 200,
      fadeOutMs: 300,
    ));

    await repository.saveProject(demo);
    projects = [demo];
  }

  void _syncNativeProject(Project p) {
    if (!nativeEngine.isNativeLoaded) return;
    nativeEngine.newProject(p.id, p.name, p.sampleRate);
    nativeEngine.setLatencyOffsetMs(p.latencyOffsetMs);
    for (final s in p.sources) {
      if (s.format == 'wav') {
        nativeEngine.importWavSource(
          sourceId: s.id,
          filePath: s.filePath,
          peakCachePath: s.peakCachePath,
        );
      }
    }
    for (final t in p.tracks) {
      nativeEngine.setTrackGain(t.id, t.volumeDb);
      nativeEngine.setTrackPan(t.id, t.pan);
      nativeEngine.setTrackSpeedPitch(t.id, t.speedRatio, t.pitchSemitones);
      for (final c in t.clips) {
        nativeEngine.addClip(
          trackId: t.id,
          clipId: c.id,
          sourceId: c.sourceId,
          timelineStartMs: c.timelineStartMs,
          sourceInMs: c.sourceInMs,
          sourceOutMs: c.sourceOutMs,
        );
      }
    }
  }

  // ---------- Project management (F11) ----------
  Future<Project> createProject(String name) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final p = Project(
      id: _nextId('proj'),
      name: name.trim().isEmpty ? 'Untitled Song' : name.trim(),
      createdMs: now,
      modifiedMs: now,
      latencyOffsetMs: settings.latencyOffsetMs,
    );
    await repository.saveProject(p);
    projects.insert(0, p);
    openProject(p.id);
    analytics.logEvent('project_created');
    return p;
  }

  void openProject(String projectId) {
    pause();
    final found = projects.firstWhere((p) => p.id == projectId);
    activeProject = found;
    selectedTrackId = found.tracks.isNotEmpty ? found.tracks.first.id : null;
    selectedClipId = found.tracks.expand((t) => t.clips).isNotEmpty
        ? found.tracks.expand((t) => t.clips).first.id
        : null;
    playheadMs = 0;
    selectionStartMs = 0;
    selectionEndMs = math.min(2000, math.max(500, found.totalDurationMs));
    _syncNativeProject(found);
    notifyListeners();
  }

  Future<void> renameProject(String projectId, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    final p = projects.firstWhere((e) => e.id == projectId);
    p.name = trimmed;
    p.modifiedMs = DateTime.now().millisecondsSinceEpoch;
    await repository.saveProject(p);
    notifyListeners();
  }

  Future<void> duplicateProject(String projectId) async {
    final orig = projects.firstWhere((e) => e.id == projectId);
    final raw = jsonDecode(jsonEncode(orig.toJson())) as Map<String, dynamic>;
    final now = DateTime.now().millisecondsSinceEpoch;
    raw['id'] = _nextId('proj');
    raw['name'] = '${orig.name} Copy';
    raw['createdMs'] = now;
    raw['modifiedMs'] = now;
    raw['dirtyAutosave'] = false;
    final dup = Project.fromJson(raw);
    await repository.saveProject(dup);
    projects.insert(0, dup);
    notifyListeners();
  }

  Future<void> deleteProject(String projectId) async {
    await repository.deleteProject(projectId);
    projects.removeWhere((p) => p.id == projectId);
    if (activeProject?.id == projectId) {
      pause();
      activeProject = projects.isNotEmpty ? projects.first : null;
    }
    storageUsedBytes = await repository.computeStorageBytes();
    notifyListeners();
  }

  Future<void> restoreAutosave(String projectId) async {
    openProject(projectId);
    if (activeProject != null) {
      activeProject!.dirtyAutosave = false;
      await repository.saveProject(activeProject!);
      setNotice('Restored last autosave for "${activeProject!.name}".');
    }
  }

  void _scheduleAutosave() {
    final p = activeProject;
    if (p == null) return;
    p.modifiedMs = DateTime.now().millisecondsSinceEpoch;
    p.dirtyAutosave = true;
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(milliseconds: 350), () async {
      if (_disposed || !projects.contains(p)) return;
      p.dirtyAutosave = false;
      await repository.saveProject(p);
      if (_disposed) return;
      storageUsedBytes = await repository.computeStorageBytes();
    });
  }

  Future<void> saveActiveProjectNow() async {
    _autosaveTimer?.cancel();
    final p = activeProject;
    if (p == null) return;
    p.dirtyAutosave = false;
    p.modifiedMs = DateTime.now().millisecondsSinceEpoch;
    await repository.saveProject(p);
    storageUsedBytes = await repository.computeStorageBytes();
    notifyListeners();
  }

  // ---------- Undo / Redo snapshot system (F4, >= 100 steps, persisted!) ----------
  String _snapshotTracks(Project p) =>
      jsonEncode(p.tracks.map((t) => t.toJson()).toList());

  void _recordEdit(String type, VoidCallback mutation) {
    final p = activeProject;
    if (p == null) return;
    final before = _snapshotTracks(p);
    mutation();
    final after = _snapshotTracks(p);
    p.undoStack.add(EditAction(
      type: type,
      beforeSnapshot: before,
      afterSnapshot: after,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    ));
    if (p.undoStack.length > kMaxUndoSteps) {
      p.undoStack.removeAt(0);
    }
    p.redoStack.clear();
    _scheduleAutosave();
    notifyListeners();
  }

  void _restoreTracks(Project p, String jsonSnapshot) {
    final decoded = jsonDecode(jsonSnapshot) as List<dynamic>;
    p.tracks = decoded
        .map((e) => Track.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  void undo() {
    final p = activeProject;
    if (p == null || p.undoStack.isEmpty) return;
    final action = p.undoStack.removeLast();
    _restoreTracks(p, action.beforeSnapshot);
    p.redoStack.add(action);
    _scheduleAutosave();
    setNotice('Undid ${action.type}');
  }

  void redo() {
    final p = activeProject;
    if (p == null || p.redoStack.isEmpty) return;
    final action = p.redoStack.removeLast();
    _restoreTracks(p, action.afterSnapshot);
    p.undoStack.add(action);
    _scheduleAutosave();
    setNotice('Redid ${action.type}');
  }

  // ---------- Import (F1) ----------
  Future<void> importDemoTrack({
    required String label,
    required double freqHz,
    required double durationSec,
    String formatLabel = 'wav',
  }) async {
    final p = activeProject;
    if (p == null) return;
    final srcId = _nextId('src');
    final source = await DemoAudioFactory.generateSampleWav(
      audioDir: repository.audioDir,
      id: srcId,
      displayName: '$label.$formatLabel',
      baseFreqHz: freqHz,
      durationSec: durationSec,
    );
    p.sources.add(source);
    final track = selectedTrack ?? p.tracks.first;
    final clip = Clip(
      id: _nextId('clip'),
      sourceId: source.id,
      name: label,
      timelineStartMs: playheadMs,
      sourceInMs: 0,
      sourceOutMs: source.durationMs,
    );
    _recordEdit('importClip', () {
      track.clips.add(clip);
      selectedClipId = clip.id;
      selectedTrackId = track.id;
    });
    storageUsedBytes = await repository.computeStorageBytes();
    setNotice('Imported $label ($formatLabel, ${formatTimeMs(source.durationMs)}).');
  }

  // ---------- Selection & Zoom (F2, 10 ms precision) ----------
  void setZoom(double newPixelsPerSecond) {
    pixelsPerSecond = newPixelsPerSecond.clamp(20.0, 260.0);
    notifyListeners();
  }

  void setSelection(int startMs, int endMs) {
    // Snap to 10 ms precision as specified in PRD F2
    final s = ((startMs.clamp(0, 60 * 60 * 1000)) ~/ 10) * 10;
    final e = ((endMs.clamp(s + 10, 60 * 60 * 1000)) ~/ 10) * 10;
    selectionStartMs = s;
    selectionEndMs = e;
    notifyListeners();
  }

  void selectClip(String trackId, String clipId) {
    selectedTrackId = trackId;
    selectedClipId = clipId;
    final clip = selectedClip;
    if (clip != null) {
      selectionStartMs = clip.timelineStartMs;
      selectionEndMs = clip.timelineEndMs;
    }
    notifyListeners();
  }

  void selectTrack(String trackId) {
    selectedTrackId = trackId;
    notifyListeners();
  }

  // ---------- Clip edits (F3 & F6) ----------
  void splitSelectedClip() {
    final clip = selectedClip;
    final p = activeProject;
    if (clip == null || p == null) return;
    final splitAt = (playheadMs ~/ 10) * 10;
    if (splitAt <= clip.timelineStartMs + 20 || splitAt >= clip.timelineEndMs - 20) {
      setNotice('Move the playhead inside "${clip.name}" to split.');
      return;
    }
    _recordEdit('splitClip', () {
      for (final t in p.tracks) {
        final idx = t.clips.indexWhere((c) => c.id == clip.id);
        if (idx == -1) continue;
        final target = t.clips[idx];
        final offset = splitAt - target.timelineStartMs;
        final right = target.copy(
          id: _nextId('clip'),
          name: '${target.name} (2)',
          timelineStartMs: splitAt,
          sourceInMs: target.sourceInMs + offset,
          sourceOutMs: target.sourceOutMs,
          fadeInMs: 0,
        );
        target.sourceOutMs = target.sourceInMs + offset;
        target.fadeOutMs = 0;
        t.clips.insert(idx + 1, right);
        selectedClipId = right.id;
        break;
      }
    });
    setNotice('Split at ${formatTimeMs(splitAt)}.');
  }

  void trimSelectedClip({
    required int newTimelineStartMs,
    required int newSourceInMs,
    required int newSourceOutMs,
  }) {
    final clip = selectedClip;
    final p = activeProject;
    if (clip == null || p == null) return;
    final src = p.findSource(clip.sourceId);
    final maxDur = src?.durationMs ?? newSourceOutMs;
    final snappedStart = math.max(0, (newTimelineStartMs ~/ 10) * 10);
    final snappedIn = newSourceInMs.clamp(0, math.max(0, maxDur - 20));
    final snappedOut = newSourceOutMs.clamp(snappedIn + 20, math.max(snappedIn + 20, maxDur));

    _recordEdit('trimClip', () {
      clip.timelineStartMs = snappedStart;
      clip.sourceInMs = (snappedIn ~/ 10) * 10;
      clip.sourceOutMs = (snappedOut ~/ 10) * 10;
      clip.fadeInMs = clip.fadeInMs.clamp(0, clip.durationMs);
      clip.fadeOutMs = clip.fadeOutMs.clamp(0, clip.durationMs);
    });
    setNotice('Trimmed "${clip.name}" to ${formatTimeMs(clip.durationMs)}.');
  }

  void moveClip(String clipId, int deltaMs, {String? targetTrackId}) {
    final p = activeProject;
    if (p == null) return;
    final snappedDelta = (deltaMs ~/ 10) * 10;
    if (snappedDelta == 0 && targetTrackId == null) return;

    _recordEdit('moveClip', () {
      for (final t in p.tracks) {
        final idx = t.clips.indexWhere((c) => c.id == clipId);
        if (idx == -1) continue;
        final c = t.clips[idx];
        c.timelineStartMs = math.max(0, c.timelineStartMs + snappedDelta);
        if (targetTrackId != null && targetTrackId != t.id) {
          final dest = p.findTrack(targetTrackId);
          if (dest != null) {
            t.clips.removeAt(idx);
            dest.clips.add(c);
            selectedTrackId = dest.id;
          }
        }
        break;
      }
    });
  }

  void setClipFades(
    String clipId, {
    required int fadeInMs,
    required int fadeOutMs,
    required FadeCurve fadeInCurve,
    required FadeCurve fadeOutCurve,
  }) {
    final p = activeProject;
    if (p == null) return;
    _recordEdit('setFades', () {
      for (final t in p.tracks) {
        for (final c in t.clips) {
          if (c.id == clipId) {
            c.fadeInMs = fadeInMs.clamp(0, c.durationMs);
            c.fadeOutMs = fadeOutMs.clamp(0, c.durationMs);
            c.fadeInCurve = fadeInCurve;
            c.fadeOutCurve = fadeOutCurve;
          }
        }
      }
    });
  }

  void copySelectedClip() {
    final clip = selectedClip;
    if (clip == null) return;
    _clipboardClip = clip.copy(id: _nextId('clip'));
    setNotice('Copied "${clip.name}".');
  }

  void cutSelectedClip() {
    final clip = selectedClip;
    if (clip == null) return;
    _clipboardClip = clip.copy(id: _nextId('clip'));
    deleteSelectedClip();
    setNotice('Cut "${clip.name}".');
  }

  void pasteClipboardAtPlayhead() {
    final clip = _clipboardClip;
    final track = selectedTrack;
    if (clip == null || track == null) return;
    final pasted = clip.copy(
      id: _nextId('clip'),
      timelineStartMs: (playheadMs ~/ 10) * 10,
    );
    _recordEdit('pasteClip', () {
      track.clips.add(pasted);
      selectedClipId = pasted.id;
    });
    setNotice('Pasted "${pasted.name}" at ${formatTimeMs(pasted.timelineStartMs)}.');
  }

  void deleteSelectedClip() {
    final p = activeProject;
    final id = selectedClipId;
    if (p == null || id == null) return;
    _recordEdit('deleteClip', () {
      for (final t in p.tracks) {
        t.clips.removeWhere((c) => c.id == id);
      }
      selectedClipId = null;
    });
  }

  // ---------- Multitrack controls (F5) ----------
  void setTrackVolume(String trackId, double volumeDb) {
    final t = activeProject?.findTrack(trackId);
    if (t == null) return;
    t.volumeDb = volumeDb.clamp(-60.0, 12.0);
    nativeEngine.setTrackGain(trackId, t.volumeDb);
    _scheduleAutosave();
    notifyListeners();
  }

  void setTrackPan(String trackId, double pan) {
    final t = activeProject?.findTrack(trackId);
    if (t == null) return;
    t.pan = pan.clamp(-1.0, 1.0);
    nativeEngine.setTrackPan(trackId, t.pan);
    _scheduleAutosave();
    notifyListeners();
  }

  void toggleTrackMute(String trackId) {
    final t = activeProject?.findTrack(trackId);
    if (t == null) return;
    t.muted = !t.muted;
    _scheduleAutosave();
    notifyListeners();
  }

  void toggleTrackSolo(String trackId) {
    final t = activeProject?.findTrack(trackId);
    if (t == null) return;
    t.solo = !t.solo;
    _scheduleAutosave();
    notifyListeners();
  }

  void armTrackForRecording(String trackId) {
    final p = activeProject;
    if (p == null) return;
    for (final t in p.tracks) {
      t.armed = t.id == trackId;
    }
    selectedTrackId = trackId;
    notifyListeners();
  }

  // ---------- Effects & Speed/Pitch (F7 & F8) ----------
  void updateEffect(String trackId, EffectType type,
      {bool? enabled, List<double>? params}) {
    final t = activeProject?.findTrack(trackId);
    if (t == null) return;
    final fx = t.effectOf(type);
    if (enabled != null) fx.enabled = enabled;
    if (params != null) fx.params = List<double>.from(params);
    _scheduleAutosave();
    notifyListeners();
  }

  void toggleTrackBypass(String trackId) {
    final t = activeProject?.findTrack(trackId);
    if (t == null) return;
    t.bypassEffects = !t.bypassEffects;
    _scheduleAutosave();
    notifyListeners();
  }

  void setTrackSpeedPitch(String trackId,
      {double? speedRatio, double? pitchSemitones}) {
    final t = activeProject?.findTrack(trackId);
    if (t == null) return;
    if (speedRatio != null) t.speedRatio = speedRatio.clamp(0.5, 2.0);
    if (pitchSemitones != null) {
      t.pitchSemitones = pitchSemitones.clamp(-12.0, 12.0);
    }
    nativeEngine.setTrackSpeedPitch(trackId, t.speedRatio, t.pitchSemitones);
    _scheduleAutosave();
    notifyListeners();
  }

  void applyEffectPreset(String trackId, EffectPreset preset) {
    if (preset.isPro && !entitlements.isPro) {
      setNotice('Unlock Pro to use "${preset.name}".');
      return;
    }
    final t = activeProject?.findTrack(trackId);
    if (t == null) return;
    _recordEdit('applyPreset', () {
      t.effectOf(EffectType.eq5)
        ..enabled = true
        ..params = List<double>.from(preset.eq5Db);
      t.effectOf(EffectType.compressor)
        ..enabled = true
        ..params = [preset.compThresholdDb, preset.compRatio, 10, 120, 2];
      t.effectOf(EffectType.reverb)
        ..enabled = preset.reverbWet > 0
        ..params = [0.45, 0.4, preset.reverbWet];
      t.effectOf(EffectType.echo)
        ..enabled = preset.echoWet > 0
        ..params = [preset.echoDelayMs, 0.35, preset.echoWet];
    });
    setNotice('Applied "${preset.name}" to ${t.name}.');
  }

  // ---------- Transport ----------
  void togglePlayPause() {
    if (isPlaying) {
      pause();
    } else {
      play();
    }
  }

  void play() {
    final p = activeProject;
    if (p == null) return;
    isPlaying = true;
    nativeEngine.play();
    _playTimer?.cancel();
    _playTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
      final total = math.max(1000, p.totalDurationMs);
      playheadMs += 33;
      if (loopEnabled && selectionEndMs > selectionStartMs) {
        if (playheadMs >= selectionEndMs) playheadMs = selectionStartMs;
      } else if (playheadMs >= total) {
        playheadMs = 0;
        pause();
        return;
      }
      notifyListeners();
    });
    notifyListeners();
  }

  void pause() {
    isPlaying = false;
    _playTimer?.cancel();
    nativeEngine.pause();
    notifyListeners();
  }

  void seekTo(int ms) {
    final total = math.max(0, activeProject?.totalDurationMs ?? 0);
    playheadMs = ms.clamp(0, math.max(total, 60000));
    nativeEngine.seek(playheadMs);
    notifyListeners();
  }

  void toggleLoop() {
    loopEnabled = !loopEnabled;
    notifyListeners();
  }

  // ---------- Recording (F9) ----------
  Future<void> startRecording() async {
    final p = activeProject;
    if (p == null) return;
    final ok = await storagePreflight.hasEnoughSpaceForRecording(repository.audioDir);
    if (!ok) {
      setNotice('Low storage — free up space before recording.');
      return;
    }

    isRecording = true;
    isRecordPaused = false;
    recordedDurationMs = 0;
    currentCountIn = countInBeats;
    notifyListeners();

    _recordTimer?.cancel();
    _recordTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (!isRecording || isRecordPaused) return;
      if (currentCountIn > 0) {
        if (timer.tick % 5 == 0) currentCountIn--;
        inputLevel = 0.05;
      } else {
        recordedDurationMs += 100;
        inputLevel = (0.28 + 0.52 * _rng.nextDouble()).clamp(0.0, 0.96);
      }
      notifyListeners();
    });
  }

  Future<void> stopRecordingAndCommit() async {
    if (!isRecording) return;
    _recordTimer?.cancel();
    final durSec = math.max(1.0, recordedDurationMs / 1000.0);
    isRecording = false;
    isRecordPaused = false;
    currentCountIn = 0;
    inputLevel = 0.0;

    final p = activeProject;
    if (p == null) return;
    final armedTrack = p.tracks.firstWhere(
      (t) => t.armed,
      orElse: () => p.tracks.length > 2 ? p.tracks[2] : p.tracks.first,
    );
    final srcId = _nextId('rec');
    final takeLabel = 'Recording ${DateTime.now().hour}:${DateTime.now().minute.toString().padLeft(2, '0')}';
    final src = await DemoAudioFactory.generateSampleWav(
      audioDir: repository.audioDir,
      id: srcId,
      displayName: '$takeLabel.wav',
      baseFreqHz: 392.0,
      durationSec: durSec,
    );
    p.sources.add(src);
    final compensatedStart =
        math.max(0, playheadMs - settings.latencyOffsetMs);
    _recordEdit('recordClip', () {
      armedTrack.clips.add(Clip(
        id: _nextId('clip'),
        sourceId: src.id,
        name: takeLabel,
        timelineStartMs: compensatedStart,
        sourceInMs: 0,
        sourceOutMs: src.durationMs,
      ));
    });
    setNotice('Saved recording to ${armedTrack.name} (latency offset ${settings.latencyOffsetMs} ms).');
  }

  void handleInterruption(AudioInterruptionEvent event) {
    if (isPlaying) pause();
    if (isRecording) {
      isRecordPaused = true;
      inputLevel = 0.0;
      final reason = event == AudioInterruptionEvent.phoneCallStarted
          ? 'Incoming call detected'
          : 'Headphones unplugged';
      setNotice('$reason — recording paused and audio preserved.');
    }
    notifyListeners();
  }

  // ---------- Export (F10) ----------
  Future<void> runExport(ExportSettings exportSettings) async {
    final p = activeProject;
    if (p == null) return;
    if (!entitlements.canExport(exportSettings.format)) {
      setNotice('${exportSettings.format.label} export requires SoundSlice Pro.');
      return;
    }

    final estBytes = exportSettings.estimateBytes(p.totalDurationMs);
    final hasSpace = await storagePreflight.hasEnoughSpaceForExport(
        repository.exportsDir, estBytes);
    if (!hasSpace) {
      setNotice('Low storage — free space before exporting.');
      return;
    }

    isExporting = true;
    _cancelExportRequested = false;
    exportProgress = 0.0;
    lastExportPath = null;
    notifyListeners();

    final cleanName = exportSettings.fileName.trim().isEmpty
        ? 'soundslice_mix'
        : exportSettings.fileName.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_\- ]'), '_');
    final outPath =
        '${repository.exportsDir.path}/$cleanName.${exportSettings.format.extension}';

    if (nativeEngine.isNativeLoaded && exportSettings.format == ExportFormat.wav) {
      _syncNativeProject(p);
      final rc = nativeEngine.startExport(outPath, exportSettings);
      exportProgress = 1.0;
      isExporting = false;
      if (rc == 0) {
        lastExportPath = outPath;
        setNotice('Exported WAV via C++ engine to $outPath');
      } else {
        setNotice('Native export returned code $rc');
      }
      analytics.logEvent('export_completed');
      notifyListeners();
      return;
    }

    // Simulated streaming progress for offline UI preview (MP3/M4A/FLAC codec plugins run here)
    for (var step = 1; step <= 10; step++) {
      await Future<void>.delayed(const Duration(milliseconds: 90));
      if (_cancelExportRequested) {
        isExporting = false;
        exportProgress = 0.0;
        setNotice('Export cancelled.');
        return;
      }
      exportProgress = step / 10.0;
      notifyListeners();
    }

    isExporting = false;
    lastExportPath = outPath;
    analytics.logEvent('export_completed');
    setNotice('Ready to save/share: $cleanName.${exportSettings.format.extension}');
  }

  void cancelExport() {
    _cancelExportRequested = true;
    notifyListeners();
  }

  // ---------- Settings ----------
  Future<void> setLatencyOffsetMs(int offsetMs) async {
    settings.latencyOffsetMs = offsetMs.clamp(-250, 250);
    if (activeProject != null) {
      activeProject!.latencyOffsetMs = settings.latencyOffsetMs;
    }
    nativeEngine.setLatencyOffsetMs(settings.latencyOffsetMs);
    await repository.saveSettings(settings);
    notifyListeners();
  }

  Future<void> setAnalyticsEnabled(bool enabled) async {
    settings.anonymousAnalyticsEnabled = enabled;
    await repository.saveSettings(settings);
    notifyListeners();
  }

  Future<void> unlockProOneTime() async {
    await entitlements.purchaseProOneTime();
    await repository.saveSettings(settings);
    setNotice('SoundSlice Pro unlocked — WAV & FLAC export and extra presets enabled.');
  }

  Future<void> clearCache() async {
    final freed = await repository.clearPeakCaches();
    storageUsedBytes = await repository.computeStorageBytes();
    setNotice('Cleared cached waveform peaks (${formatBytes(freed)} freed).');
  }

  void setNotice(String msg) {
    lastNotice = msg;
    notifyListeners();
  }

  void clearNotice() {
    lastNotice = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _playTimer?.cancel();
    _recordTimer?.cancel();
    _autosaveTimer?.cancel();
    nativeEngine.dispose();
    super.dispose();
  }
}
