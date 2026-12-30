import 'package:material_ui/material_ui.dart';

import '../models/project_models.dart';
import '../state/studio_controller.dart';
import '../theme/studio_theme.dart';
import '../widgets/waveform_widgets.dart';

class ExportScreen extends StatefulWidget {
  const ExportScreen({super.key, required this.controller});

  final StudioController controller;

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  late final TextEditingController _nameCtrl;
  late ExportSettings _settings;

  @override
  void initState() {
    super.initState();
    final projName = widget.controller.activeProject?.name ?? 'soundslice_mix';
    final clean = projName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    _nameCtrl = TextEditingController(text: clean);
    _settings = ExportSettings(fileName: clean);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final proj = ctrl.activeProject;
        final durMs = proj?.totalDurationMs ?? 0;
        final estBytes = _settings.estimateBytes(durMs);
        final locked = _settings.format.requiresPro && !ctrl.entitlements.isPro;

        return Scaffold(
          appBar: AppBar(title: const Text('Export song')),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _nameCtrl,
                          decoration: InputDecoration(
                            labelText: 'File name',
                            suffixText: '.${_settings.format.extension}',
                            border: const OutlineInputBorder(),
                          ),
                          onChanged: (v) => setState(() => _settings.fileName = v),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Format',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        RadioGroup<ExportFormat>(
                          groupValue: _settings.format,
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() => _settings.format = v);
                          },
                          child: Column(
                            children: ExportFormat.values
                                .map(
                                  (fmt) => RadioListTile<ExportFormat>(
                                    contentPadding: EdgeInsets.zero,
                                    value: fmt,
                                    title: Row(
                                      children: [
                                        Text(fmt.label),
                                        if (fmt.requiresPro) ...[
                                          const SizedBox(width: 8),
                                          ProBadge(
                                            label: fmt == ExportFormat.flac
                                                ? 'PRO • 1.1'
                                                : 'PRO',
                                          ),
                                        ],
                                      ],
                                    ),
                                    subtitle: Text(
                                      fmt.subtitle,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: StudioColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Quality',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 10),
                        if (_settings.format == ExportFormat.mp3 ||
                            _settings.format == ExportFormat.m4a)
                          SegmentedButton<int>(
                            segments: const [
                              ButtonSegment(value: 128, label: Text('128 kbps')),
                              ButtonSegment(value: 192, label: Text('192 kbps')),
                              ButtonSegment(value: 256, label: Text('256 kbps')),
                              ButtonSegment(value: 320, label: Text('320 kbps')),
                            ],
                            selected: {_settings.bitrateKbps},
                            onSelectionChanged: (s) =>
                                setState(() => _settings.bitrateKbps = s.first),
                          )
                        else
                          SegmentedButton<int>(
                            segments: const [
                              ButtonSegment(value: 16, label: Text('16-bit')),
                              ButtonSegment(value: 24, label: Text('24-bit')),
                              ButtonSegment(value: 32, label: Text('32-bit f')),
                            ],
                            selected: {_settings.bitDepth},
                            onSelectionChanged: (s) =>
                                setState(() => _settings.bitDepth = s.first),
                          ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Estimated file size',
                              style: TextStyle(color: StudioColors.textSecondary),
                            ),
                            Text(
                              '${formatBytes(estBytes)} • ${formatTimeMs(durMs, showHundredths: false)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),
                if (ctrl.isExporting) ...[
                  LinearProgressIndicator(value: ctrl.exportProgress),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Exporting ${(ctrl.exportProgress * 100).round()}%...'),
                      TextButton(
                        onPressed: ctrl.cancelExport,
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                ] else if (locked) ...[
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: StudioColors.proGold,
                      foregroundColor: Colors.black,
                    ),
                    onPressed: ctrl.unlockProOneTime,
                    icon: const Icon(Icons.lock_open),
                    label: Text('Unlock Pro (one-time) for ${_settings.format.label}'),
                  ),
                ] else ...[
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: StudioColors.accent,
                      foregroundColor: const Color(0xFF06131E),
                    ),
                    onPressed: () => ctrl.runExport(_settings),
                    icon: const Icon(Icons.file_download_outlined),
                    label: Text('Export ${_settings.format.label}'),
                  ),
                ],

                if (ctrl.lastExportPath != null) ...[
                  const SizedBox(height: 14),
                  Card(
                    color: StudioColors.success.withValues(alpha: 0.12),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.check_circle, color: StudioColors.success),
                              SizedBox(width: 8),
                              Text(
                                'Export complete',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            ctrl.lastExportPath!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: StudioColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => ctrl.setNotice(
                                  'Saved copy to device Music/SoundSlice folder.',
                                ),
                                icon: const Icon(Icons.save_alt),
                                label: const Text('Save'),
                              ),
                              const SizedBox(width: 10),
                              OutlinedButton.icon(
                                onPressed: () => ctrl.setNotice(
                                  'System share sheet hook ready (share_plus on mobile).',
                                ),
                                icon: const Icon(Icons.share_outlined),
                                label: const Text('Share'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
