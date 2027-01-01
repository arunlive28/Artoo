import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/artoo_backend.dart';
import '../../core/native_file_dialog.dart';
import '../../src/rust/api.dart';
import '../../themes/app_themes.dart';

class AppSettingsDialog extends StatefulWidget {
  final ArtooBackend backend;
  final double chatFontSize;
  final ValueChanged<double> onFontSizeChanged;
  final bool autoPreview;
  final ValueChanged<bool> onAutoPreviewChanged;
  final VoidCallback onOpenPermissionRules;
  final VoidCallback onOpenTts;
  final int initialTab;

  const AppSettingsDialog({
    super.key,
    required this.backend,
    required this.chatFontSize,
    required this.onFontSizeChanged,
    required this.autoPreview,
    required this.onAutoPreviewChanged,
    required this.onOpenPermissionRules,
    required this.onOpenTts,
    this.initialTab = 0,
  });

  @override
  State<AppSettingsDialog> createState() => _AppSettingsDialogState();
}

class _AppSettingsDialogState extends State<AppSettingsDialog>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late double _fontSize;
  late bool _autoPreview;

  bool _loading = true;
  bool _nativeToolCalling = true;
  bool _jsonFallback = false;
  bool _autoApproveReads = true;
  bool _autoApproveSafeShell = false;
  List<String> _accessiblePaths = const [];
  ApiArtooPathsInfo? _pathsInfo;
  final _newPathCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabs = TabController(
      length: 4,
      initialIndex: widget.initialTab.clamp(0, 3),
      vsync: this,
    );
    _fontSize = widget.chatFontSize;
    _autoPreview = widget.autoPreview;
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _newPathCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final toolCfg = await widget.backend.getToolSettings();
    final jsonFallback = await widget.backend.getJsonToolFallback();
    final paths = await widget.backend.getArtooPathsInfo();
    if (!mounted) return;
    setState(() {
      _nativeToolCalling = toolCfg.nativeToolCalling;
      _jsonFallback = jsonFallback;
      _autoApproveReads = toolCfg.autoApproveReads;
      _autoApproveSafeShell = toolCfg.autoApproveSafeShell;
      _accessiblePaths = List.of(toolCfg.accessiblePaths);
      _pathsInfo = paths;
      _loading = false;
    });
  }

  Future<void> _saveToolSettings() async {
    await widget.backend.saveToolSettings(
      ApiToolSettings(
        nativeToolCalling: _nativeToolCalling,
        autoApproveReads: _autoApproveReads,
        autoApproveSafeShell: _autoApproveSafeShell,
        accessiblePaths: _accessiblePaths,
      ),
    );
    await widget.backend.setJsonToolFallback(_jsonFallback);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Saved tool & safety settings.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _addPath(String raw) {
    final path = raw.trim();
    if (path.isEmpty || _accessiblePaths.contains(path)) return;
    setState(() {
      _accessiblePaths = [..._accessiblePaths, path];
      _newPathCtrl.clear();
    });
  }

  Future<void> _pickFolder() async {
    final picked = await NativeFileDialog.pickDirectory(
      dialogTitle: 'Add Accessible Folder',
    );
    if (picked != null && picked.isNotEmpty) {
      _addPath(picked);
    }
  }

  Future<void> _openFolder(String dir) async {
    if (Platform.isLinux) {
      await Process.start('xdg-open', [dir], mode: ProcessStartMode.detached);
    }
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied: $text'),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Dialog(
      backgroundColor: Colors.transparent,
      child: StyledSurface(
        width: 680,
        padding: const EdgeInsets.all(20),
        child: SizedBox(
          height: 520,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.settings_outlined, color: p.accentB, size: 21),
                  const SizedBox(width: 8),
                  Text(
                    'Artoo Settings',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: p.onSurface,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              TabBar(
                controller: _tabs,
                labelColor: p.accentB,
                unselectedLabelColor: p.onSurface.withValues(alpha: 0.65),
                indicatorColor: p.accentB,
                tabs: const [
                  Tab(icon: Icon(Icons.tune, size: 16), text: 'Appearance'),
                  Tab(icon: Icon(Icons.build_circle_outlined, size: 16), text: 'Tools & Safety'),
                  Tab(icon: Icon(Icons.folder_special_outlined, size: 16), text: 'Folders & Skills'),
                  Tab(icon: Icon(Icons.info_outline, size: 16), text: 'About'),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : TabBarView(
                        controller: _tabs,
                        children: [
                          _buildAppearanceTab(p),
                          _buildToolsTab(p),
                          _buildFoldersTab(p),
                          _buildAboutTab(p),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAppearanceTab(AppPalette p) {
    return ListView(
      children: [
        Text(
          'Chat Font Size: ${_fontSize.round()} px',
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.onSurface),
        ),
        Slider(
          value: _fontSize,
          min: 11.0,
          max: 24.0,
          divisions: 13,
          label: '${_fontSize.round()} px',
          onChanged: (v) {
            setState(() => _fontSize = v);
            widget.onFontSizeChanged(v);
          },
        ),
        Container(
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(
            color: p.onSurface.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: p.onSurface.withValues(alpha: 0.12)),
          ),
          child: Text(
            'Preview: The quick brown fox jumps over the lazy dog — clear and readable at ${_fontSize.round()} px.',
            style: TextStyle(fontSize: _fontSize, height: 1.5, color: p.onSurface),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Auto-open Preview for HTML / Markdown docs'),
          subtitle: Text(
            'Preview stays strictly for docs, files & images (never chat or tool approvals).',
            style: TextStyle(fontSize: 11.5, color: p.onSurface.withValues(alpha: 0.65)),
          ),
          value: _autoPreview,
          onChanged: (v) {
            setState(() => _autoPreview = v);
            widget.onAutoPreviewChanged(v);
          },
        ),
        const Divider(height: 22),
        Row(
          children: [
            Text('Theme:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.onSurface)),
            const SizedBox(width: 8),
            const ThemeCycleButton(),
            const ThemeMenuButton(),
            const Spacer(),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                widget.onOpenTts();
              },
              icon: const Icon(Icons.volume_up_outlined, size: 16),
              label: const Text('Voice / Local TTS'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildToolsTab(AppPalette p) {
    return ListView(
      children: [
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Native tool / function calling'),
          subtitle: Text(
            'Send OpenAI tool schemas natively. Turn off for small local models that only emit fenced JSON blocks.',
            style: TextStyle(fontSize: 11, color: p.onSurface.withValues(alpha: 0.62)),
          ),
          value: _nativeToolCalling,
          onChanged: (v) => setState(() => _nativeToolCalling = v),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('JSON-block fallback parser'),
          subtitle: Text(
            'Parse ```tool_call``` / ```json``` blocks when native tool_calls is empty.',
            style: TextStyle(fontSize: 11, color: p.onSurface.withValues(alpha: 0.62)),
          ),
          value: _jsonFallback,
          onChanged: (v) => setState(() => _jsonFallback = v),
        ),
        const Divider(height: 16),
        Text(
          'Auto-Reviewer',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.onSurface),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Auto-approve read-only file inspection'),
          subtitle: Text(
            'Allows list_files, read_file & grep_search inside workspace, skills & accessible folders without prompting.',
            style: TextStyle(fontSize: 11, color: p.onSurface.withValues(alpha: 0.62)),
          ),
          value: _autoApproveReads,
          onChanged: (v) => setState(() => _autoApproveReads = v),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Auto-approve non-destructive shell commands'),
          subtitle: Text(
            'Destructive commands (rm -rf, mkfs, etc.) always stay hard-blocked.',
            style: TextStyle(fontSize: 11, color: p.onSurface.withValues(alpha: 0.62)),
          ),
          value: _autoApproveSafeShell,
          onChanged: (v) => setState(() => _autoApproveSafeShell = v),
        ),
        const Divider(height: 16),
        Row(
          children: [
            Text(
              'Extra Accessible Folders (read/inspect)',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.onSurface),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                widget.onOpenPermissionRules();
              },
              icon: const Icon(Icons.shield_outlined, size: 15),
              label: const Text('Granular Rules'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _newPathCtrl,
                decoration: const InputDecoration(
                  hintText: '/home/user/docs or /path/to/your/project',
                ),
                onSubmitted: _addPath,
              ),
            ),
            const SizedBox(width: 6),
            IconButton.outlined(
              tooltip: 'Browse folder',
              onPressed: _pickFolder,
              icon: const Icon(Icons.folder_open, size: 18),
            ),
            const SizedBox(width: 4),
            IconButton.outlined(
              tooltip: 'Add path',
              onPressed: () => _addPath(_newPathCtrl.text),
              icon: const Icon(Icons.add, size: 18),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_accessiblePaths.isEmpty)
          Text(
            'No extra folders added (Data & Skills folders are always readable by default).',
            style: TextStyle(fontSize: 11, color: p.onSurface.withValues(alpha: 0.58)),
          )
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _accessiblePaths
                .map(
                  (path) => Chip(
                    label: Text(path, style: const TextStyle(fontSize: 11)),
                    onDeleted: () => setState(() {
                      _accessiblePaths = _accessiblePaths.where((x) => x != path).toList();
                    }),
                  ),
                )
                .toList(),
          ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerRight,
          child: StyledButton(
            label: 'Save Tool Settings',
            icon: Icons.save_outlined,
            compact: true,
            onPressed: _saveToolSettings,
          ),
        ),
      ],
    );
  }

  Widget _buildFoldersTab(AppPalette p) {
    final info = _pathsInfo;
    if (info == null) return const SizedBox.shrink();

    Widget pathRow(String label, String path) => Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: p.onSurface.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: p.onSurface.withValues(alpha: 0.1)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.accentB)),
                    const SizedBox(height: 2),
                    SelectableText(
                      path,
                      style: TextStyle(fontSize: 11.5, fontFamily: 'monospace', color: p.onSurface),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Copy path',
                onPressed: () => _copy(path),
                icon: const Icon(Icons.copy_rounded, size: 16),
              ),
              if (Directory(path).existsSync())
                IconButton(
                  tooltip: 'Open folder',
                  onPressed: () => _openFolder(path),
                  icon: const Icon(Icons.folder_open, size: 17),
                ),
            ],
          ),
        );

    return ListView(
      children: [
        Text(
          'These paths are automatically shared with the agent inside <artoo_environment> so it always knows where your skills and config live.',
          style: TextStyle(fontSize: 11.5, color: p.onSurface.withValues(alpha: 0.7)),
        ),
        const SizedBox(height: 12),
        pathRow('Data & Config Folder', info.dataDir),
        pathRow('Skills Folder (place .md guides here)', info.skillsDir),
        pathRow('Transcript Database', info.dbPath),
        const SizedBox(height: 8),
        Row(
          children: [
            Text(
              'Detected Skill Files (${info.skillFiles.length})',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.onSurface),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh, size: 15),
              label: const Text('Reload'),
            ),
          ],
        ),
        if (info.skillFiles.isEmpty)
          Text(
            'No .md files in skills folder yet.',
            style: TextStyle(fontSize: 11.5, color: p.onSurface.withValues(alpha: 0.55)),
          )
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: info.skillFiles
                .map((f) => Chip(label: Text(f, style: const TextStyle(fontSize: 11))))
                .toList(),
          ),
      ],
    );
  }

  Future<void> _openUrl(String url) async {
    if (Platform.isLinux) {
      await Process.start('xdg-open', [url], mode: ProcessStartMode.detached);
    }
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Opened (and copied): $url'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget _buildAboutTab(AppPalette p) {
    Widget linkCard({
      required IconData icon,
      required String title,
      required String subtitle,
      required String url,
    }) {
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: p.onSurface.withValues(alpha: 0.045),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.onSurface.withValues(alpha: 0.12)),
        ),
        child: ListTile(
          dense: true,
          leading: Icon(icon, color: p.accentB, size: 20),
          title: Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: p.onSurface,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: TextStyle(
              fontSize: 11.5,
              color: p.onSurface.withValues(alpha: 0.65),
            ),
          ),
          trailing: Icon(
            Icons.open_in_new_rounded,
            size: 16,
            color: p.onSurface.withValues(alpha: 0.6),
          ),
          onTap: () => _openUrl(url),
        ),
      );
    }

    return ListView(
      children: [
        Row(
          children: [
            const GradientTitle('Artoo', size: 28),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: p.accentB.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: p.accentB.withValues(alpha: 0.4)),
              ),
              child: Text(
                'v0.1.0',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: p.accentB,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Local-first Flutter + Rust AI chat and coding-agent desktop workbench with SQLite FTS5 memory, context budgeting, MCP tools, and expressive animated robot avatar.',
          style: TextStyle(
            fontSize: 12.5,
            height: 1.45,
            color: p.onSurface.withValues(alpha: 0.78),
          ),
        ),
        const SizedBox(height: 16),
        linkCard(
          icon: Icons.language_rounded,
          title: 'hanudash.in',
          subtitle: 'Explore more free apps & projects at https://hanudash.in',
          url: 'https://hanudash.in',
        ),
        linkCard(
          icon: Icons.code_rounded,
          title: 'GitHub Repository',
          subtitle: 'https://github.com/arunlive28/Artoo',
          url: 'https://github.com/arunlive28/Artoo',
        ),
        linkCard(
          icon: Icons.key_outlined,
          title: 'Get a Free OpenRouter API Key',
          subtitle: 'https://openrouter.ai/keys (works with openrouter/free)',
          url: 'https://openrouter.ai/keys',
        ),
        const SizedBox(height: 6),
        Text(
          'License & Credits',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: p.onSurface,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'MIT License — Copyright (c) 2027 Hanudash.in.\n'
          'Includes MIT-licensed robot-head animation code adapted from fayazara/robot-heads (Copyright (c) 2026 Fayaz Ahmed).',
          style: TextStyle(
            fontSize: 11.2,
            height: 1.45,
            color: p.onSurface.withValues(alpha: 0.65),
          ),
        ),
      ],
    );
  }
}
