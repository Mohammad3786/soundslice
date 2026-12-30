import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:soundslice/ffi/soundslice_ffi.dart';
import 'package:soundslice/models/project_models.dart';
import 'package:soundslice/state/studio_controller.dart';
import 'package:soundslice/storage/project_repository.dart';

void main() {
  late Directory tempDir;
  late ProjectRepository repo;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('soundslice_test_');
    repo = ProjectRepository(rootDir: tempDir);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('110+ edits undo/redo survives restart via JSON persistence', () async {
    final ctrl = StudioController(
      repository: repo,
      seedDemoIfEmpty: false,
    );
    await ctrl.initialize();
    await ctrl.createProject('Undo Stress');

    final src = SourceFile(
      id: 'src_1',
      filePath: '${tempDir.path}/dummy.wav',
      displayName: 'dummy.wav',
      format: 'wav',
      durationMs: 10000,
    );
    ctrl.activeProject!.sources.add(src);
    final track = ctrl.activeProject!.tracks.first;
    track.clips.add(Clip(
      id: 'c_base',
      sourceId: src.id,
      name: 'Base',
      timelineStartMs: 0,
      sourceInMs: 0,
      sourceOutMs: 10000,
    ));
    ctrl.selectClip(track.id, 'c_base');

    for (var i = 0; i < 110; i++) {
      ctrl.moveClip('c_base', 10);
    }
    expect(ctrl.activeProject!.undoStack.length, 110);
    expect(ctrl.selectedClip!.timelineStartMs, 1100);

    await ctrl.saveActiveProjectNow();
    ctrl.dispose();

    // Simulate full app restart
    final restarted = StudioController(
      repository: repo,
      seedDemoIfEmpty: false,
    );
    await restarted.initialize();
    expect(restarted.activeProject!.name, 'Undo Stress');
    expect(restarted.activeProject!.undoStack.length, 110);

    for (var i = 0; i < 10; i++) {
      restarted.undo();
    }
    expect(restarted.activeProject!.undoStack.length, 100);
    expect(restarted.activeProject!.redoStack.length, 10);
    expect(restarted.selectedClip!.timelineStartMs, 1000);

    restarted.redo();
    expect(restarted.selectedClip!.timelineStartMs, 1010);
    restarted.dispose();
  });

  test('Split, trim, copy/paste, delete and fade curves work with 10ms snap', () async {
    final ctrl = StudioController(repository: repo, seedDemoIfEmpty: false);
    await ctrl.initialize();
    await ctrl.createProject('Edit Flow');

    await ctrl.importDemoTrack(
      label: 'Test Stem',
      freqHz: 220,
      durationSec: 4.0,
    );
    expect(ctrl.activeProject!.tracks.first.clips.length, 1);

    // Split inside clip at 1500 ms
    ctrl.seekTo(1503); // snaps to 1500
    ctrl.splitSelectedClip();
    expect(ctrl.activeProject!.tracks.first.clips.length, 2);

    // Apply fades
    final rightClip = ctrl.selectedClip!;
    ctrl.setClipFades(
      rightClip.id,
      fadeInMs: 250,
      fadeOutMs: 500,
      fadeInCurve: FadeCurve.linear,
      fadeOutCurve: FadeCurve.equalPower,
    );
    expect(ctrl.selectedClip!.fadeInMs, 250);
    expect(ctrl.selectedClip!.fadeOutCurve, FadeCurve.equalPower);

    // Copy & paste
    ctrl.copySelectedClip();
    ctrl.seekTo(5000);
    ctrl.pasteClipboardAtPlayhead();
    expect(ctrl.activeProject!.tracks.first.clips.length, 3);

    // Delete
    ctrl.deleteSelectedClip();
    expect(ctrl.activeProject!.tracks.first.clips.length, 2);

    // Undo restores deleted clip
    ctrl.undo();
    expect(ctrl.activeProject!.tracks.first.clips.length, 3);
    ctrl.dispose();
  });

  test('Entitlements gate WAV/FLAC export until Pro one-time unlock', () async {
    final ctrl = StudioController(repository: repo, seedDemoIfEmpty: false);
    await ctrl.initialize();
    expect(ctrl.entitlements.canExport(ExportFormat.mp3), isTrue);
    expect(ctrl.entitlements.canExport(ExportFormat.m4a), isTrue);
    expect(ctrl.entitlements.canExport(ExportFormat.wav), isFalse);
    expect(ctrl.entitlements.canExport(ExportFormat.flac), isFalse);

    await ctrl.unlockProOneTime();
    expect(ctrl.entitlements.canExport(ExportFormat.wav), isTrue);
    expect(ctrl.entitlements.canExport(ExportFormat.flac), isTrue);
    ctrl.dispose();
  });

  test('Privacy analytics defaults off and ignores events when disabled', () async {
    final ctrl = StudioController(repository: repo, seedDemoIfEmpty: false);
    await ctrl.initialize();
    expect(ctrl.analytics.enabled, isFalse);
    ctrl.analytics.logEvent('export_completed');
    expect(ctrl.analytics.recordedEvents, isEmpty);

    await ctrl.setAnalyticsEnabled(true);
    ctrl.analytics.logEvent('export_completed');
    expect(ctrl.analytics.recordedEvents, ['export_completed']);
    ctrl.dispose();
  });

  test('Native C++ FFI library loads and reports version on Linux host', () {
    final engine = SoundSliceNativeEngine.tryOpen();
    expect(engine.isNativeLoaded, isTrue);
    expect(engine.version, contains('0.1.0'));
    expect(engine.newProject('ffi_proj', 'FFI Smoke', 44100), 0);
    expect(engine.setLatencyOffsetMs(-12), 0);
    engine.dispose();
  });
}
