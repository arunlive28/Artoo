import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/native_file_dialog.dart';
import '../../core/portable_paths.dart';
import '../../themes/app_themes.dart';

/// Groups multiple chats under a named Project with a dedicated folder path.
class ArtooProject {
  final String id;
  final String name;
  final String folderPath;
  final List<String> sessionIds;
  final bool collapsed;
  final int createdAt;

  const ArtooProject({
    required this.id,
    required this.name,
    required this.folderPath,
    this.sessionIds = const [],
    this.collapsed = false,
    required this.createdAt,
  });

  ArtooProject copyWith({
    String? name,
    String? folderPath,
    List<String>? sessionIds,
    bool? collapsed,
  }) {
    return ArtooProject(
      id: id,
      name: name ?? this.name,
      folderPath: folderPath ?? this.folderPath,
      sessionIds: sessionIds ?? this.sessionIds,
      collapsed: collapsed ?? this.collapsed,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'folderPath': folderPath,
        'sessionIds': sessionIds,
        'collapsed': collapsed,
        'createdAt': createdAt,
      };

  static ArtooProject fromJson(Map<String, dynamic> map) {
    final rawIds = map['sessionIds'];
    final ids = rawIds is List
        ? rawIds.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : <String>[];
    return ArtooProject(
      id: (map['id'] as String?) ?? 'proj_${DateTime.now().microsecondsSinceEpoch}',
      name: (map['name'] as String?) ?? 'Project',
      folderPath: (map['folderPath'] as String?) ?? '',
      sessionIds: ids,
      collapsed: (map['collapsed'] as bool?) ?? false,
      createdAt: (map['createdAt'] as int?) ?? 0,
    );
  }
}

/// Persists Projects locally via SharedPreferences + portable settings.json.
class ProjectStore extends ChangeNotifier {
  static const _kProjectsKey = 'artoo.projects_v1';

  List<ArtooProject> _projects = const [];
  List<ArtooProject> get projects => List.unmodifiable(_projects);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final portable = await PortablePaths.loadPortableSettings();
    final raw = (portable[_kProjectsKey] as String?) ??
        prefs.getString(_kProjectsKey);
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _projects = decoded
              .whereType<Map>()
              .map((m) => ArtooProject.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
      } catch (_) {
        _projects = const [];
      }
    }
    notifyListeners();
  }

  Future<void> _persist() async {
    final encoded = jsonEncode(_projects.map((p) => p.toJson()).toList());
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kProjectsKey, encoded);
    await PortablePaths.savePortableSetting(_kProjectsKey, encoded);
    notifyListeners();
  }

  ArtooProject? projectForSession(String? sessionId) {
    if (sessionId == null) return null;
    for (final p in _projects) {
      if (p.sessionIds.contains(sessionId)) return p;
    }
    return null;
  }

  Future<ArtooProject> createProject({
    required String name,
    required String folderPath,
  }) async {
    final proj = ArtooProject(
      id: 'proj_${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
      folderPath: folderPath.trim(),
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    _projects = [..._projects, proj];
    await _persist();
    return proj;
  }

  Future<void> updateProject({
    required String id,
    String? name,
    String? folderPath,
    bool? collapsed,
  }) async {
    _projects = _projects
        .map(
          (p) => p.id == id
              ? p.copyWith(
                  name: name?.trim(),
                  folderPath: folderPath?.trim(),
                  collapsed: collapsed,
                )
              : p,
        )
        .toList();
    await _persist();
  }

  Future<void> deleteProject(String id) async {
    _projects = _projects.where((p) => p.id != id).toList();
    await _persist();
  }

  Future<void> assignSessionToProject(
    String sessionId,
    String? projectId,
  ) async {
    _projects = _projects.map((p) {
      final cleaned = p.sessionIds.where((id) => id != sessionId).toList();
      if (projectId != null && p.id == projectId) {
        return p.copyWith(sessionIds: [sessionId, ...cleaned]);
      }
      return p.copyWith(sessionIds: cleaned);
    }).toList();
    await _persist();
  }

  Future<void> removeSession(String sessionId) async {
    var changed = false;
    final next = _projects.map((p) {
      if (!p.sessionIds.contains(sessionId)) return p;
      changed = true;
      return p.copyWith(
        sessionIds: p.sessionIds.where((id) => id != sessionId).toList(),
      );
    }).toList();
    if (changed) {
      _projects = next;
      await _persist();
    }
  }
}

/// Converts a chat/project title into a clean filename slug for exports.
String slugifyExportName(String raw, {String fallback = 'artoo-chat'}) {
  final cleaned = raw
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  if (cleaned.isEmpty) return fallback;
  return cleaned.length > 48 ? cleaned.substring(0, 48) : cleaned;
}

class ProjectEditDialog extends StatefulWidget {
  final ArtooProject? existing;

  const ProjectEditDialog({super.key, this.existing});

  @override
  State<ProjectEditDialog> createState() => _ProjectEditDialogState();
}

class _ProjectEditDialogState extends State<ProjectEditDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _folderCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _folderCtrl = TextEditingController(text: widget.existing?.folderPath ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _folderCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFolder() async {
    final picked = await NativeFileDialog.pickDirectory(
      dialogTitle: 'Select Project Folder',
    );
    if (picked != null && picked.isNotEmpty && mounted) {
      setState(() {
        _folderCtrl.text = picked;
        if (_nameCtrl.text.trim().isEmpty) {
          final segs = picked.split('/').where((s) => s.isNotEmpty).toList();
          if (segs.isNotEmpty) _nameCtrl.text = segs.last;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isEdit = widget.existing != null;
    return Dialog(
      backgroundColor: Colors.transparent,
      child: StyledSurface(
        width: 460,
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.folder_special_outlined, color: p.accentB, size: 20),
                const SizedBox(width: 8),
                Text(
                  isEdit ? 'Edit Project' : 'New Project',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: p.onSurface,
                  ),
                ),
                const Spacer(),
                Tooltip(
                  message: 'Close',
                  child: IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Project Name',
                hintText: 'e.g. hanuVerse VR',
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _folderCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Project Folder (Workspace)',
                      hintText: '/path/to/your/project',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: 'Browse folder',
                  child: OutlinedButton.icon(
                    onPressed: _pickFolder,
                    icon: const Icon(Icons.folder_open_outlined, size: 16),
                    label: const Text('Browse'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Every chat created inside this project automatically uses this folder as its workspace.',
              style: TextStyle(
                fontSize: 11,
                color: p.onSurface.withValues(alpha: 0.6),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                StyledButton(
                  label: isEdit ? 'Save' : 'Create',
                  icon: Icons.check,
                  compact: true,
                  onPressed: () {
                    final name = _nameCtrl.text.trim();
                    if (name.isEmpty) return;
                    Navigator.of(context).pop((
                      name: name,
                      folderPath: _folderCtrl.text.trim(),
                    ));
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
