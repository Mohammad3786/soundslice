import 'package:material_ui/material_ui.dart';

import '../models/project_models.dart';
import '../state/studio_controller.dart';
import '../theme/studio_theme.dart';
import '../widgets/waveform_widgets.dart';
import 'editor_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller});

  final StudioController controller;

  Future<void> _showNewProjectDialog(BuildContext context) async {
    final textCtrl = TextEditingController(text: 'New Medley');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioColors.surface,
        title: const Text('New project'),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Project name',
            hintText: 'e.g. Ringtone Cut, Dance Medley',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, textCtrl.text),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (name == null) return;
    await controller.createProject(name);
    if (!context.mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EditorScreen(controller: controller),
      ),
    );
  }

  Future<void> _showRenameDialog(BuildContext context, Project project) async {
    final textCtrl = TextEditingController(text: project.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioColors.surface,
        title: const Text('Rename project'),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Project name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, textCtrl.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (newName != null && newName.trim().isNotEmpty) {
      await controller.renameProject(project.id, newName);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final recovery = controller.crashRecoveryProjects;
        return Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: StudioColors.accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.graphic_eq, color: StudioColors.accent, size: 20),
                ),
                const SizedBox(width: 10),
                const Text(
                  'SoundSlice',
                  style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -0.3),
                ),
                if (controller.entitlements.isPro) ...[
                  const SizedBox(width: 8),
                  const ProBadge(),
                ],
              ],
            ),
            actions: [
              Semantics(
                label: 'Open settings',
                child: IconButton(
                  tooltip: 'Settings',
                  icon: const Icon(Icons.settings_outlined),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SettingsScreen(controller: controller),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Offline-first positioning banner
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        StudioColors.accent.withValues(alpha: 0.16),
                        StudioColors.surface,
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: StudioColors.accent.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Offline 4-track audio editor',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'No account, no ads. Audio stays on your device.',
                              style: TextStyle(
                                fontSize: 13,
                                color: StudioColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: StudioColors.accent,
                          foregroundColor: const Color(0xFF06131E),
                        ),
                        onPressed: () => _showNewProjectDialog(context),
                        icon: const Icon(Icons.add),
                        label: const Text('New project'),
                      ),
                    ],
                  ),
                ),

                if (recovery.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Card(
                    color: StudioColors.warning.withValues(alpha: 0.12),
                    child: ListTile(
                      leading: const Icon(Icons.restore, color: StudioColors.warning),
                      title: Text('Restore autosave for "${recovery.first.name}"'),
                      subtitle: const Text('Recovered from last unsaved editing session.'),
                      trailing: TextButton(
                        onPressed: () async {
                          await controller.restoreAutosave(recovery.first.id);
                          if (!context.mounted) return;
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => EditorScreen(controller: controller),
                            ),
                          );
                        },
                        child: const Text('Restore'),
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Projects',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      controller.engineSummary,
                      style: const TextStyle(
                        fontSize: 11,
                        color: StudioColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                if (controller.projects.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.library_music_outlined,
                            size: 40,
                            color: StudioColors.textSecondary,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'No projects yet',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Tap "New project" to trim a song, join a medley, or record vocals.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: StudioColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  ...controller.projects.map(
                    (project) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _ProjectCard(
                        project: project,
                        onOpen: () {
                          controller.openProject(project.id);
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => EditorScreen(controller: controller),
                            ),
                          );
                        },
                        onRename: () => _showRenameDialog(context, project),
                        onDuplicate: () => controller.duplicateProject(project.id),
                        onDelete: () => controller.deleteProject(project.id),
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
}

class _ProjectCard extends StatelessWidget {
  const _ProjectCard({
    required this.project,
    required this.onOpen,
    required this.onRename,
    required this.onDuplicate,
    required this.onDelete,
  });

  final Project project;
  final VoidCallback onOpen;
  final VoidCallback onRename;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final clipCount = project.tracks.fold<int>(0, (sum, t) => sum + t.clips.length);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: StudioColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.multitrack_audio, color: StudioColors.accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      project.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${formatTimeMs(project.totalDurationMs, showHundredths: false)} • '
                      '${project.tracks.length} tracks • $clipCount clips • '
                      '${project.undoStack.length} undo steps',
                      style: const TextStyle(
                        fontSize: 12,
                        color: StudioColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Project actions',
                onSelected: (action) {
                  switch (action) {
                    case 'rename':
                      onRename();
                      break;
                    case 'duplicate':
                      onDuplicate();
                      break;
                    case 'delete':
                      onDelete();
                      break;
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('Rename')),
                  PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
