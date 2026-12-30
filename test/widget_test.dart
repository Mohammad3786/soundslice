import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:soundslice/main.dart';
import 'package:soundslice/models/project_models.dart';
import 'package:soundslice/state/studio_controller.dart';
import 'package:soundslice/storage/project_repository.dart';

void main() {
  testWidgets('Home screen renders starter project and opens Editor',
      (WidgetTester tester) async {
    late Directory tempDir;
    late StudioController ctrl;

    await tester.runAsync(() async {
      tempDir = await Directory.systemTemp.createTemp('soundslice_ui_');
      ctrl = StudioController(
        repository: ProjectRepository(rootDir: tempDir),
        seedDemoIfEmpty: false,
      );
      await ctrl.initialize();
      final p = await ctrl.createProject('Welcome Medley');
      final now = DateTime.now().millisecondsSinceEpoch;
      final src = SourceFile(
        id: 'src_ui',
        filePath: '${tempDir.path}/sample.wav',
        displayName: 'sample.wav',
        format: 'wav',
        durationMs: 8000,
        peaks: List<double>.generate(80, (i) => 0.2 + (i % 5) * 0.14),
      );
      p.sources.add(src);
      p.tracks.first.clips.add(Clip(
        id: 'clip_ui_1',
        sourceId: src.id,
        name: 'Sunset Groove',
        timelineStartMs: 0,
        sourceInMs: 0,
        sourceOutMs: 8000,
        fadeInMs: 250,
        fadeOutMs: 400,
      ));
      p.modifiedMs = now;
      await ctrl.saveActiveProjectNow();
    });

    addTearDown(() async {
      ctrl.dispose();
      await tester.runAsync(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
    });

    await tester.pumpWidget(SoundSliceApp(controller: ctrl));
    await tester.pumpAndSettle();

    expect(find.text('SoundSlice'), findsOneWidget);
    expect(find.text('New project'), findsOneWidget);
    expect(find.text('Welcome Medley'), findsOneWidget);

    // Open starter project editor
    await tester.tap(find.text('Welcome Medley'));
    await tester.pumpAndSettle();

    expect(find.text('4 tracks'), findsOneWidget);
    expect(find.text('Import'), findsOneWidget);
    expect(find.text('Effects'), findsOneWidget);
    expect(find.text('Split'), findsOneWidget);
  });
}
