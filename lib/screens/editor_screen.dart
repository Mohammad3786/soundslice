import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/project_models.dart';
import '../state/studio_controller.dart';
import '../theme/studio_theme.dart';
import '../widgets/waveform_widgets.dart';
import 'effects_sheet.dart';
import 'export_screen.dart';
import 'record_screen.dart';
import 'settings_screen.dart';

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key, required this.controller});

  final StudioController controller;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final ScrollController _timelineScroll = ScrollController();
  double _baseZoom = 64.0;

  @override
  void dispose() {
    _timelineScroll.dispose();
    super.dispose();
  }

  Future<void> _showImportMenu(BuildContext context) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: StudioColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                'Import audio',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                'Supports MP3, WAV, M4A/AAC, FLAC and audio from video via system picker.',
              ),
            ),
            ListTile(
              leading: const Icon(Icons.music_note, color: StudioColors.accent),
              title: const Text('Sample song stem (WAV)'),
              subtitle: const Text('Generates a local 8-second stereo WAV + peaks'),
              onTap: () => Navigator.pop(ctx, 'wav'),
            ),
            ListTile(
              leading: const Icon(Icons.audio_file, color: StudioColors.success),
              title: const Text('Sample chorus loop (MP3 preview)'),
              subtitle: const Text('Adds a 6-second backing loop to selected track'),
              onTap: () => Navigator.pop(ctx, 'mp3'),
            ),
            ListTile(
              leading: const Icon(Icons.video_library_outlined,
                  color: StudioColors.warning),
              title: const Text('Extract audio from video (M4A hook)'),
              subtitle: const Text('System file picker integration on Android/iOS'),
              onTap: () => Navigator.pop(ctx, 'm4a'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null) return;
    switch (choice) {
      case 'wav':
        await widget.controller.importDemoTrack(
          label: 'Imported Stem',
          freqHz: 261.63,
          durationSec: 8.0,
          formatLabel: 'wav',
        );
        break;
      case 'mp3':
        await widget.controller.importDemoTrack(
          label: 'Chorus Loop',
          freqHz: 392.0,
          durationSec: 6.0,
          formatLabel: 'mp3',
        );
        break;
      case 'm4a':
        await widget.controller.importDemoTrack(
          label: 'Video Audio',
          freqHz: 293.66,
          durationSec: 5.5,
          formatLabel: 'm4a',
        );
        break;
    }
  }

  Future<void> _openNumericEditor(BuildContext context) async {
    final clip = widget.controller.selectedClip;
    if (clip == null) {
      widget.controller.setNotice('Select a clip first to edit exact timing.');
      return;
    }
    final res = await showNumericTimeEntryDialog(context, clip: clip);
    if (res == null) return;
    widget.controller.trimSelectedClip(
      newTimelineStartMs: res.timelineStartMs,
      newSourceInMs: res.sourceInMs,
      newSourceOutMs: res.sourceOutMs,
    );
    widget.controller.setClipFades(
      clip.id,
      fadeInMs: res.fadeInMs,
      fadeOutMs: res.fadeOutMs,
      fadeInCurve: res.fadeInCurve,
      fadeOutCurve: res.fadeOutCurve,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        final project = ctrl.activeProject;
        if (project == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Editor')),
            body: const Center(child: Text('No active project.')),
          );
        }

        final selectedClip = ctrl.selectedClip;
        final totalMs = math.max(15000, project.totalDurationMs + 3000);
        final timelineWidth =
            math.max(420.0, (totalMs / 1000.0) * ctrl.pixelsPerSecond + 160);

        return Scaffold(
          appBar: AppBar(
            title: Text(
              project.name,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              Semantics(
                label: 'Undo last edit',
                child: IconButton(
                  tooltip: 'Undo (${project.undoStack.length})',
                  icon: const Icon(Icons.undo),
                  onPressed: ctrl.canUndo ? ctrl.undo : null,
                ),
              ),
              Semantics(
                label: 'Redo edit',
                child: IconButton(
                  tooltip: 'Redo (${project.redoStack.length})',
                  icon: const Icon(Icons.redo),
                  onPressed: ctrl.canRedo ? ctrl.redo : null,
                ),
              ),
              Semantics(
                label: 'Export song',
                child: IconButton(
                  tooltip: 'Export',
                  icon: const Icon(Icons.file_upload_outlined,
                      color: StudioColors.accent),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ExportScreen(controller: ctrl),
                      ),
                    );
                  },
                ),
              ),
              Semantics(
                label: 'Open settings',
                child: IconButton(
                  tooltip: 'Settings',
                  icon: const Icon(Icons.settings_outlined),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SettingsScreen(controller: ctrl),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (ctrl.lastNotice != null)
                  Material(
                    color: StudioColors.surfaceElevated,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 6),
                      child: Row(
                        children: [
                          const Icon(Icons.info_outline,
                              size: 16, color: StudioColors.accent),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              ctrl.lastNotice!,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close, size: 16),
                            onPressed: ctrl.clearNotice,
                          ),
                        ],
                      ),
                    ),
                  ),

                // Transport bar
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: const BoxDecoration(
                    color: StudioColors.surface,
                    border: Border(
                      bottom: BorderSide(color: StudioColors.border),
                    ),
                  ),
                  child: Row(
                    children: [
                      Semantics(
                        label: 'Jump to start',
                        child: IconButton(
                          icon: const Icon(Icons.skip_previous),
                          onPressed: () => ctrl.seekTo(0),
                        ),
                      ),
                      Semantics(
                        label: ctrl.isPlaying ? 'Pause playback' : 'Play',
                        child: IconButton.filled(
                          style: IconButton.styleFrom(
                            backgroundColor: StudioColors.accent,
                            foregroundColor: const Color(0xFF06131E),
                          ),
                          icon: Icon(
                              ctrl.isPlaying ? Icons.pause : Icons.play_arrow),
                          onPressed: ctrl.togglePlayPause,
                        ),
                      ),
                      Semantics(
                        label: 'Toggle loop playback',
                        child: IconButton(
                          icon: Icon(
                            Icons.repeat,
                            color: ctrl.loopEnabled
                                ? StudioColors.accent
                                : StudioColors.textSecondary,
                          ),
                          onPressed: ctrl.toggleLoop,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${formatTimeMs(ctrl.playheadMs)} / ${formatTimeMs(project.totalDurationMs)}',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Zoom out',
                        icon: const Icon(Icons.zoom_out),
                        onPressed: () => ctrl.setZoom(ctrl.pixelsPerSecond - 18),
                      ),
                      IconButton(
                        tooltip: 'Zoom in',
                        icon: const Icon(Icons.zoom_in),
                        onPressed: () => ctrl.setZoom(ctrl.pixelsPerSecond + 18),
                      ),
                    ],
                  ),
                ),

                // Multitrack timeline (pinch to zoom!)
                Expanded(
                  child: GestureDetector(
                    onScaleStart: (_) => _baseZoom = ctrl.pixelsPerSecond,
                    onScaleUpdate: (details) {
                      if ((details.scale - 1.0).abs() > 0.04) {
                        ctrl.setZoom(_baseZoom * details.scale);
                      }
                    },
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Fixed track headers
                          SizedBox(
                            width: 146,
                            child: Column(
                              children: [
                                Container(
                                  height: 36,
                                  alignment: Alignment.centerLeft,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10),
                                  decoration: const BoxDecoration(
                                    color: StudioColors.surfaceElevated,
                                    border: Border(
                                      right: BorderSide(
                                          color: StudioColors.border),
                                      bottom: BorderSide(
                                          color: StudioColors.border),
                                    ),
                                  ),
                                  child: Text(
                                    '${project.tracks.length} tracks',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: StudioColors.textSecondary,
                                    ),
                                  ),
                                ),
                                ...project.tracks.map(
                                  (track) => _TrackHeader(
                                    track: track,
                                    isSelected:
                                        ctrl.selectedTrackId == track.id,
                                    onSelect: () => ctrl.selectTrack(track.id),
                                    onToggleMute: () =>
                                        ctrl.toggleTrackMute(track.id),
                                    onToggleSolo: () =>
                                        ctrl.toggleTrackSolo(track.id),
                                    onVolumeChanged: (v) =>
                                        ctrl.setTrackVolume(track.id, v),
                                    onPanChanged: (v) =>
                                        ctrl.setTrackPan(track.id, v),
                                    onOpenEffects: () => showEffectsSheet(
                                      context,
                                      controller: ctrl,
                                      trackId: track.id,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Scrollable timeline lanes
                          Expanded(
                            child: SingleChildScrollView(
                              controller: _timelineScroll,
                              scrollDirection: Axis.horizontal,
                              child: SizedBox(
                                width: timelineWidth,
                                child: Stack(
                                  children: [
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        TimelineRulerWidget(
                                          totalMs: totalMs,
                                          pixelsPerSecond:
                                              ctrl.pixelsPerSecond,
                                          playheadMs: ctrl.playheadMs,
                                          selectionStartMs:
                                              ctrl.selectionStartMs,
                                          selectionEndMs: ctrl.selectionEndMs,
                                          loopEnabled: ctrl.loopEnabled,
                                          onSeek: ctrl.seekTo,
                                        ),
                                        ...project.tracks.map(
                                          (track) => _TrackLane(
                                            track: track,
                                            project: project,
                                            controller: ctrl,
                                            width: timelineWidth,
                                          ),
                                        ),
                                      ],
                                    ),
                                    // Full-height playhead cursor
                                    Positioned(
                                      left: (ctrl.playheadMs / 1000.0) *
                                          ctrl.pixelsPerSecond,
                                      top: 0,
                                      bottom: 0,
                                      child: IgnorePointer(
                                        child: Container(
                                          width: 2,
                                          color: StudioColors.accent
                                              .withValues(alpha: 0.9),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Selection status strip
                if (selectedClip != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 6),
                    decoration: const BoxDecoration(
                      color: StudioColors.surface,
                      border: Border(top: BorderSide(color: StudioColors.border)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Selected: ${selectedClip.name} • '
                            '${formatTimeMs(selectedClip.timelineStartMs)} → '
                            '${formatTimeMs(selectedClip.timelineEndMs)} • '
                            'Fade ${selectedClip.fadeInMs}/${selectedClip.fadeOutMs} ms',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: StudioColors.textSecondary,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => _openNumericEditor(context),
                          icon: const Icon(Icons.dialpad, size: 16),
                          label: const Text('Exact'),
                        ),
                      ],
                    ),
                  ),

                // Editing toolbar (minimum 48 dp touch targets)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  decoration: const BoxDecoration(
                    color: StudioColors.surfaceElevated,
                    border: Border(top: BorderSide(color: StudioColors.border)),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _toolBtn(Icons.add_circle_outline, 'Import',
                            () => _showImportMenu(context)),
                        _toolBtn(Icons.mic_none, 'Record', () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => RecordScreen(controller: ctrl),
                            ),
                          );
                        }),
                        _toolBtn(Icons.content_cut, 'Split',
                            selectedClip != null ? ctrl.splitSelectedClip : null),
                        _toolBtn(Icons.cut_outlined, 'Cut',
                            selectedClip != null ? ctrl.cutSelectedClip : null),
                        _toolBtn(Icons.copy_outlined, 'Copy',
                            selectedClip != null ? ctrl.copySelectedClip : null),
                        _toolBtn(Icons.paste_outlined, 'Paste',
                            ctrl.hasClipboard ? ctrl.pasteClipboardAtPlayhead : null),
                        _toolBtn(Icons.delete_outline, 'Delete',
                            selectedClip != null ? ctrl.deleteSelectedClip : null),
                        _toolBtn(Icons.tune, 'Effects', () {
                          final t = ctrl.selectedTrack;
                          if (t == null) return;
                          showEffectsSheet(context,
                              controller: ctrl, trackId: t.id);
                        }),
                        _toolBtn(Icons.dialpad, 'Timing',
                            selectedClip != null ? () => _openNumericEditor(context) : null),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _toolBtn(IconData icon, String label, VoidCallback? onPressed) {
    return Semantics(
      label: label,
      button: true,
      enabled: onPressed != null,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onPressed,
        child: Container(
          constraints: const BoxConstraints(minWidth: 62, minHeight: 50),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 20,
                color: onPressed != null
                    ? StudioColors.textPrimary
                    : StudioColors.textSecondary.withValues(alpha: 0.4),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  color: onPressed != null
                      ? StudioColors.textPrimary
                      : StudioColors.textSecondary.withValues(alpha: 0.4),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrackHeader extends StatelessWidget {
  const _TrackHeader({
    required this.track,
    required this.isSelected,
    required this.onSelect,
    required this.onToggleMute,
    required this.onToggleSolo,
    required this.onVolumeChanged,
    required this.onPanChanged,
    required this.onOpenEffects,
  });

  final Track track;
  final bool isSelected;
  final VoidCallback onSelect;
  final VoidCallback onToggleMute;
  final VoidCallback onToggleSolo;
  final ValueChanged<double> onVolumeChanged;
  final ValueChanged<double> onPanChanged;
  final VoidCallback onOpenEffects;

  @override
  Widget build(BuildContext context) {
    final color = Color(track.colorHex);
    return GestureDetector(
      onTap: onSelect,
      child: Container(
        height: 92,
        padding: const EdgeInsets.fromLTRB(8, 6, 6, 4),
        decoration: BoxDecoration(
          color: isSelected
              ? StudioColors.surfaceElevated
              : StudioColors.surface,
          border: Border(
            left: BorderSide(color: color, width: 3),
            right: const BorderSide(color: StudioColors.border),
            bottom: const BorderSide(color: StudioColors.border),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    track.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: onOpenEffects,
                  child: const Padding(
                    padding: EdgeInsets.all(2),
                    child: Icon(Icons.auto_fix_high,
                        size: 14, color: StudioColors.accent),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                _miniToggle('M', track.muted, StudioColors.danger, onToggleMute),
                const SizedBox(width: 4),
                _miniToggle('S', track.solo, StudioColors.warning, onToggleSolo),
                const Spacer(),
                Text(
                  '${track.volumeDb.round()} dB',
                  style: const TextStyle(
                    fontSize: 10,
                    color: StudioColors.textSecondary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.5,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 6),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 10),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      height: 18,
                      child: Slider(
                        value: track.volumeDb.clamp(-36.0, 6.0),
                        min: -36.0,
                        max: 6.0,
                        onChanged: onVolumeChanged,
                      ),
                    ),
                    SizedBox(
                      height: 16,
                      child: Slider(
                        value: track.pan.clamp(-1.0, 1.0),
                        min: -1.0,
                        max: 1.0,
                        activeColor: color,
                        onChanged: onPanChanged,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniToggle(
      String label, bool active, Color color, VoidCallback onTap) {
    return Semantics(
      label: label == 'M' ? 'Mute track' : 'Solo track',
      toggled: active,
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 24,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? color : StudioColors.bg,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: active ? color : StudioColors.border),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: active ? Colors.black : StudioColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _TrackLane extends StatelessWidget {
  const _TrackLane({
    required this.track,
    required this.project,
    required this.controller,
    required this.width,
  });

  final Track track;
  final Project project;
  final StudioController controller;
  final double width;

  @override
  Widget build(BuildContext context) {
    final trackColor = Color(track.colorHex);
    return Container(
      width: width,
      height: 92,
      decoration: const BoxDecoration(
        color: StudioColors.bg,
        border: Border(bottom: BorderSide(color: StudioColors.border)),
      ),
      child: Stack(
        children: track.clips.map((clip) {
          final left =
              (clip.timelineStartMs / 1000.0) * controller.pixelsPerSecond;
          final src = project.findSource(clip.sourceId);
          return Positioned(
            left: left,
            top: 15,
            child: WaveformClipWidget(
              clip: clip,
              source: src,
              trackColor: trackColor,
              pixelsPerSecond: controller.pixelsPerSecond,
              isSelected: controller.selectedClipId == clip.id,
              onTap: () => controller.selectClip(track.id, clip.id),
              onMoveDeltaMs: (deltaMs) => controller.moveClip(clip.id, deltaMs),
              onFadeInChanged: (fadeInMs) => controller.setClipFades(
                clip.id,
                fadeInMs: fadeInMs,
                fadeOutMs: clip.fadeOutMs,
                fadeInCurve: clip.fadeInCurve,
                fadeOutCurve: clip.fadeOutCurve,
              ),
              onFadeOutChanged: (fadeOutMs) => controller.setClipFades(
                clip.id,
                fadeInMs: clip.fadeInMs,
                fadeOutMs: fadeOutMs,
                fadeInCurve: clip.fadeInCurve,
                fadeOutCurve: clip.fadeOutCurve,
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
