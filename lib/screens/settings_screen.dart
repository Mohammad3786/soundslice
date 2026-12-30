import 'package:material_ui/material_ui.dart';

import '../models/project_models.dart';
import '../state/studio_controller.dart';
import '../theme/studio_theme.dart';
import '../widgets/waveform_widgets.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});

  final StudioController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final s = controller.settings;
        return Scaffold(
          appBar: AppBar(title: const Text('Settings')),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Pro one-time purchase card
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.workspace_premium,
                        color: StudioColors.proGold),
                    title: Row(
                      children: [
                        Text(s.isProUnlocked
                            ? 'SoundSlice Pro active'
                            : 'SoundSlice Free'),
                        if (s.isProUnlocked) ...[
                          const SizedBox(width: 8),
                          const ProBadge(),
                        ],
                      ],
                    ),
                    subtitle: Text(
                      s.isProUnlocked
                          ? 'WAV/FLAC export, up to 8 tracks & extra presets unlocked.'
                          : 'One-time purchase unlocks WAV/FLAC export, more tracks, extra presets & future stem separation.',
                    ),
                    trailing: s.isProUnlocked
                        ? null
                        : ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: StudioColors.proGold,
                              foregroundColor: Colors.black,
                            ),
                            onPressed: controller.unlockProOneTime,
                            child: const Text('Upgrade'),
                          ),
                  ),
                ),

                const SizedBox(height: 12),
                // Latency calibration
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Recording latency calibration',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              '${s.latencyOffsetMs} ms',
                              style: const TextStyle(
                                color: StudioColors.accent,
                                fontWeight: FontWeight.w700,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Adjust until recorded vocals align tightly with backing tracks (target: under 10 ms error).',
                          style: TextStyle(
                            fontSize: 12,
                            color: StudioColors.textSecondary,
                          ),
                        ),
                        Slider(
                          value: s.latencyOffsetMs.toDouble(),
                          min: -200,
                          max: 200,
                          divisions: 80,
                          label: '${s.latencyOffsetMs} ms',
                          onChanged: (v) =>
                              controller.setLatencyOffsetMs(v.round()),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 12),
                // Storage
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.storage_outlined),
                    title: const Text('Local project storage'),
                    subtitle: Text(
                      '${formatBytes(controller.storageUsedBytes)} used on device (audio stays offline).',
                    ),
                    trailing: TextButton(
                      onPressed: controller.clearCache,
                      child: const Text('Clear peaks'),
                    ),
                  ),
                ),

                const SizedBox(height: 12),
                // Privacy
                Card(
                  child: SwitchListTile(
                    secondary: const Icon(Icons.privacy_tip_outlined),
                    title: const Text('Anonymous analytics'),
                    subtitle: const Text(
                      'Off by default. Never includes audio content or file names.',
                    ),
                    value: s.anonymousAnalyticsEnabled,
                    onChanged: controller.setAnalyticsEnabled,
                  ),
                ),

                const SizedBox(height: 12),
                // Engine & open-source licences
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.memory_outlined),
                        title: const Text('Audio engine'),
                        subtitle: Text(controller.engineSummary),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.description_outlined),
                        title: const Text('Open-source licences'),
                        subtitle: const Text(
                          'Flutter, JUCE 8 hook, Oboe (Android), Core Audio (iOS), LAME LGPL review note.',
                        ),
                        onTap: () => showLicensePage(
                          context: context,
                          applicationName: 'SoundSlice',
                          applicationVersion: '1.0.0',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
