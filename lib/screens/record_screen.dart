import 'package:material_ui/material_ui.dart';

import '../models/project_models.dart';
import '../services/app_services.dart';
import '../state/studio_controller.dart';
import '../theme/studio_theme.dart';
import '../widgets/waveform_widgets.dart';

class RecordScreen extends StatelessWidget {
  const RecordScreen({super.key, required this.controller});

  final StudioController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final project = controller.activeProject;
        if (project == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Record')),
            body: const Center(child: Text('Open a project first.')),
          );
        }

        final armedTrack = project.tracks.firstWhere(
          (t) => t.armed,
          orElse: () => project.tracks.length > 2 ? project.tracks[2] : project.tracks.first,
        );

        return Scaffold(
          appBar: AppBar(
            title: const Text('Record track'),
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Headphone warning (PRD)
                Card(
                  color: StudioColors.warning.withValues(alpha: 0.12),
                  child: const ListTile(
                    leading: Icon(Icons.headphones, color: StudioColors.warning),
                    title: Text('Use wired headphones for clean overdubs'),
                    subtitle: Text(
                      'Prevents backing-track bleed into your mic and keeps latency under 10 ms after calibration.',
                    ),
                  ),
                ),

                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Armed track',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: project.tracks
                              .map(
                                (t) => ChoiceChip(
                                  label: Text(t.name),
                                  selected: t.id == armedTrack.id,
                                  onSelected: controller.isRecording
                                      ? null
                                      : (_) => controller.armTrackForRecording(t.id),
                                ),
                              )
                              .toList(),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Count-in',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        SegmentedButton<int>(
                          segments: const [
                            ButtonSegment(value: 0, label: Text('Off')),
                            ButtonSegment(value: 2, label: Text('2 beats')),
                            ButtonSegment(value: 4, label: Text('4 beats')),
                          ],
                          selected: {controller.countInBeats},
                          onSelectionChanged: controller.isRecording
                              ? null
                              : (s) {
                                  controller.countInBeats = s.first;
                                  controller.settings.defaultCountInBeats = s.first;
                                  controller.setNotice('Count-in set to ${s.first} beats.');
                                },
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Text(
                          controller.currentCountIn > 0
                              ? 'Count-in: ${controller.currentCountIn}'
                              : formatTimeMs(controller.recordedDurationMs),
                          style: const TextStyle(
                            fontSize: 40,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          controller.isRecording
                              ? (controller.isRecordPaused
                                  ? 'Paused (audio preserved)'
                                  : 'Recording over playback • ${controller.settings.latencyOffsetMs} ms offset')
                              : 'Latency compensation: ${controller.settings.latencyOffsetMs} ms',
                          style: const TextStyle(
                            fontSize: 12,
                            color: StudioColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 18),
                        LevelMeterWidget(level: controller.inputLevel, height: 22),
                        const SizedBox(height: 22),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Semantics(
                              label: controller.isRecording
                                  ? 'Stop recording and save clip'
                                  : 'Start recording',
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: controller.isRecording
                                      ? StudioColors.surfaceElevated
                                      : StudioColors.danger,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 28, vertical: 14),
                                ),
                                onPressed: () async {
                                  if (controller.isRecording) {
                                    await controller.stopRecordingAndCommit();
                                    if (context.mounted) Navigator.pop(context);
                                  } else {
                                    await controller.startRecording();
                                  }
                                },
                                icon: Icon(controller.isRecording
                                    ? Icons.stop
                                    : Icons.fiber_manual_record),
                                label: Text(controller.isRecording
                                    ? 'Stop & keep take'
                                    : 'Record'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                if (controller.lastNotice != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    controller.lastNotice!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: StudioColors.accent,
                    ),
                  ),
                ],

                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: controller.isRecording
                      ? () => controller.handleInterruption(
                            AudioInterruptionEvent.headphonesUnplugged,
                          )
                      : null,
                  icon: const Icon(Icons.headset_off_outlined),
                  label: const Text('Simulate headphone unplug safety pause'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
