import 'package:material_ui/material_ui.dart';

import '../models/project_models.dart';
import '../services/app_services.dart';
import '../state/studio_controller.dart';
import '../theme/studio_theme.dart';
import '../widgets/waveform_widgets.dart';

Future<void> showEffectsSheet(
  BuildContext context, {
  required StudioController controller,
  required String trackId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: StudioColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      builder: (_, scrollController) => _EffectsSheetBody(
        controller: controller,
        trackId: trackId,
        scrollController: scrollController,
      ),
    ),
  );
}

class _EffectsSheetBody extends StatelessWidget {
  const _EffectsSheetBody({
    required this.controller,
    required this.trackId,
    required this.scrollController,
  });

  final StudioController controller;
  final String trackId;
  final ScrollController scrollController;

  static const _eqLabels = ['60 Hz', '250 Hz', '1 kHz', '4 kHz', '12 kHz'];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final track = controller.activeProject?.findTrack(trackId);
        if (track == null) return const SizedBox.shrink();

        final gainFx = track.effectOf(EffectType.gain);
        final normFx = track.effectOf(EffectType.normalize);
        final eqFx = track.effectOf(EffectType.eq5);
        final compFx = track.effectOf(EffectType.compressor);
        final revFx = track.effectOf(EffectType.reverb);
        final echoFx = track.effectOf(EffectType.echo);

        return ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: StudioColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Effects — ${track.name}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Text(
                        'Preview live. Non-destructive processing.',
                        style: TextStyle(
                          fontSize: 12,
                          color: StudioColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Semantics(
                  label: track.bypassEffects
                      ? 'Effects bypassed, showing before audio. Tap to enable after.'
                      : 'Effects active, showing after audio. Tap to compare before.',
                  child: FilterChip(
                    selected: !track.bypassEffects,
                    label: Text(track.bypassEffects ? 'Before' : 'After'),
                    avatar: Icon(
                      track.bypassEffects
                          ? Icons.compare_arrows
                          : Icons.auto_fix_high,
                      size: 16,
                    ),
                    onSelected: (_) => controller.toggleTrackBypass(track.id),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 14),
            const Text(
              'Presets',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 48,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: kBuiltInEffectPresets.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, idx) {
                  final preset = kBuiltInEffectPresets[idx];
                  return ActionChip(
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(preset.name),
                        if (preset.isPro) ...[
                          const SizedBox(width: 6),
                          const ProBadge(),
                        ],
                      ],
                    ),
                    onPressed: () =>
                        controller.applyEffectPreset(track.id, preset),
                  );
                },
              ),
            ),

            const SizedBox(height: 16),
            // Independent Speed and Pitch (F8)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Speed & Pitch (independent)',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    _labeledSlider(
                      label: 'Speed',
                      valueLabel: '${track.speedRatio.toStringAsFixed(2)}x',
                      value: track.speedRatio,
                      min: 0.5,
                      max: 2.0,
                      onChanged: (v) =>
                          controller.setTrackSpeedPitch(track.id, speedRatio: v),
                    ),
                    _labeledSlider(
                      label: 'Pitch',
                      valueLabel:
                          '${track.pitchSemitones >= 0 ? "+" : ""}${track.pitchSemitones.toStringAsFixed(1)} st',
                      value: track.pitchSemitones,
                      min: -12.0,
                      max: 12.0,
                      onChanged: (v) => controller.setTrackSpeedPitch(
                        track.id,
                        pitchSemitones: v,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 10),
            // Gain & Normalize
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Gain & Normalize',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        Switch(
                          value: gainFx.enabled,
                          onChanged: (v) => controller.updateEffect(
                            track.id,
                            EffectType.gain,
                            enabled: v,
                          ),
                        ),
                      ],
                    ),
                    _labeledSlider(
                      label: 'Gain',
                      valueLabel: '${gainFx.params[0].toStringAsFixed(1)} dB',
                      value: gainFx.params[0].clamp(-24.0, 24.0),
                      min: -24.0,
                      max: 24.0,
                      onChanged: (v) => controller.updateEffect(
                        track.id,
                        EffectType.gain,
                        enabled: true,
                        params: [v],
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Normalize peaks'),
                      subtitle: Text(
                        'Target ${normFx.params[0].toStringAsFixed(1)} dBFS',
                        style: const TextStyle(fontSize: 12),
                      ),
                      value: normFx.enabled,
                      onChanged: (v) => controller.updateEffect(
                        track.id,
                        EffectType.normalize,
                        enabled: v,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 10),
            // 5-band EQ
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('5-Band EQ',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        Switch(
                          value: eqFx.enabled,
                          onChanged: (v) => controller.updateEffect(
                            track.id,
                            EffectType.eq5,
                            enabled: v,
                          ),
                        ),
                      ],
                    ),
                    for (var i = 0; i < 5; i++)
                      _labeledSlider(
                        label: _eqLabels[i],
                        valueLabel:
                            '${eqFx.params[i] >= 0 ? "+" : ""}${eqFx.params[i].toStringAsFixed(1)} dB',
                        value: eqFx.params[i].clamp(-12.0, 12.0),
                        min: -12.0,
                        max: 12.0,
                        onChanged: (v) {
                          final updated = List<double>.from(eqFx.params);
                          updated[i] = v;
                          controller.updateEffect(
                            track.id,
                            EffectType.eq5,
                            enabled: true,
                            params: updated,
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 10),
            // Compressor
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Compressor',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        Switch(
                          value: compFx.enabled,
                          onChanged: (v) => controller.updateEffect(
                            track.id,
                            EffectType.compressor,
                            enabled: v,
                          ),
                        ),
                      ],
                    ),
                    _labeledSlider(
                      label: 'Threshold',
                      valueLabel: '${compFx.params[0].toStringAsFixed(0)} dB',
                      value: compFx.params[0].clamp(-40.0, 0.0),
                      min: -40.0,
                      max: 0.0,
                      onChanged: (v) {
                        final p = List<double>.from(compFx.params);
                        p[0] = v;
                        controller.updateEffect(
                          track.id,
                          EffectType.compressor,
                          enabled: true,
                          params: p,
                        );
                      },
                    ),
                    _labeledSlider(
                      label: 'Ratio',
                      valueLabel: '${compFx.params[1].toStringAsFixed(1)}:1',
                      value: compFx.params[1].clamp(1.0, 12.0),
                      min: 1.0,
                      max: 12.0,
                      onChanged: (v) {
                        final p = List<double>.from(compFx.params);
                        p[1] = v;
                        controller.updateEffect(
                          track.id,
                          EffectType.compressor,
                          enabled: true,
                          params: p,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 10),
            // Reverb
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Reverb',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        Switch(
                          value: revFx.enabled,
                          onChanged: (v) => controller.updateEffect(
                            track.id,
                            EffectType.reverb,
                            enabled: v,
                          ),
                        ),
                      ],
                    ),
                    _labeledSlider(
                      label: 'Room size',
                      valueLabel: '${(revFx.params[0] * 100).round()}%',
                      value: revFx.params[0].clamp(0.0, 1.0),
                      min: 0.0,
                      max: 1.0,
                      onChanged: (v) {
                        final p = List<double>.from(revFx.params);
                        p[0] = v;
                        controller.updateEffect(track.id, EffectType.reverb,
                            enabled: true, params: p);
                      },
                    ),
                    _labeledSlider(
                      label: 'Mix',
                      valueLabel: '${(revFx.params[2] * 100).round()}%',
                      value: revFx.params[2].clamp(0.0, 1.0),
                      min: 0.0,
                      max: 1.0,
                      onChanged: (v) {
                        final p = List<double>.from(revFx.params);
                        p[2] = v;
                        controller.updateEffect(track.id, EffectType.reverb,
                            enabled: true, params: p);
                      },
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 10),
            // Echo
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Echo',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        Switch(
                          value: echoFx.enabled,
                          onChanged: (v) => controller.updateEffect(
                            track.id,
                            EffectType.echo,
                            enabled: v,
                          ),
                        ),
                      ],
                    ),
                    _labeledSlider(
                      label: 'Delay',
                      valueLabel: '${echoFx.params[0].round()} ms',
                      value: echoFx.params[0].clamp(40.0, 1000.0),
                      min: 40.0,
                      max: 1000.0,
                      onChanged: (v) {
                        final p = List<double>.from(echoFx.params);
                        p[0] = v;
                        controller.updateEffect(track.id, EffectType.echo,
                            enabled: true, params: p);
                      },
                    ),
                    _labeledSlider(
                      label: 'Mix',
                      valueLabel: '${(echoFx.params[2] * 100).round()}%',
                      value: echoFx.params[2].clamp(0.0, 1.0),
                      min: 0.0,
                      max: 1.0,
                      onChanged: (v) {
                        final p = List<double>.from(echoFx.params);
                        p[2] = v;
                        controller.updateEffect(track.id, EffectType.echo,
                            enabled: true, params: p);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _labeledSlider({
    required String label,
    required String valueLabel,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 82,
          child: Text(label, style: const TextStyle(fontSize: 12)),
        ),
        Expanded(
          child: Semantics(
            label: '$label $valueLabel',
            child: Slider(
              value: value,
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 66,
          child: Text(
            valueLabel,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 12,
              fontFeatures: [FontFeature.tabularFigures()],
              color: StudioColors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
