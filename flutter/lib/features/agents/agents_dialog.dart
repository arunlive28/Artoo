import 'package:flutter/material.dart';

import '../../core/artoo_backend.dart';
import '../../src/rust/api.dart';
import '../../themes/app_themes.dart';

class AgentsDialog extends StatefulWidget {
  final ArtooBackend backend;
  final String? sessionId;
  final String? activeAgentId;
  final VoidCallback? onTriggerLearn;

  const AgentsDialog({
    super.key,
    required this.backend,
    required this.sessionId,
    required this.activeAgentId,
    this.onTriggerLearn,
  });

  @override
  State<AgentsDialog> createState() => _AgentsDialogState();
}

class _AgentsDialogState extends State<AgentsDialog> {
  List<ApiAgentProfile> _agents = const [];
  List<ApiMcpServerConfig> _mcpServers = const [];
  String? _activeAgentId;
  String? _editingAgentId;
  bool _loading = true;

  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _promptCtrl = TextEditingController();
  final _memoryCtrl = TextEditingController();
  final _pinnedMemoryCtrl = TextEditingController();
  String _defaultMode = 'build';
  String _faceShape = 'rectangle';
  Set<String> _allowedMcpIds = {};

  @override
  void initState() {
    super.initState();
    _activeAgentId = widget.activeAgentId;
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _promptCtrl.dispose();
    _memoryCtrl.dispose();
    _pinnedMemoryCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final agents = await widget.backend.listAgents();
    final mcps = await widget.backend.listMcpServers();
    final pinnedMem = await widget.backend.getPinnedMemory();
    String? active = _activeAgentId;
    if (widget.sessionId != null) {
      active = await widget.backend.getSessionAgentId(widget.sessionId!);
    }
    if (!mounted) return;
    setState(() {
      _agents = agents;
      _mcpServers = mcps;
      _pinnedMemoryCtrl.text = pinnedMem;
      _activeAgentId = active;
      _loading = false;
    });
  }

  void _startNew() {
    setState(() {
      _editingAgentId = null;
      _nameCtrl.clear();
      _descCtrl.clear();
      _promptCtrl.clear();
      _memoryCtrl.clear();
      _defaultMode = 'build';
      _faceShape = 'rectangle';
      _allowedMcpIds = {};
    });
  }

  void _startEdit(ApiAgentProfile agent) {
    setState(() {
      _editingAgentId = agent.id;
      _nameCtrl.text = agent.name;
      _descCtrl.text = agent.description;
      _promptCtrl.text = agent.systemPrompt;
      _memoryCtrl.text = agent.skillMemory;
      _defaultMode = agent.defaultMode.isEmpty ? 'build' : agent.defaultMode;
      _faceShape = agent.faceShape.isEmpty ? 'rectangle' : agent.faceShape;
      _allowedMcpIds = agent.allowedMcpIds.toSet();
    });
  }

  Future<void> _save({bool assignToSession = false}) async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final saved = await widget.backend.saveAgent(
      ApiAgentProfile(
        id: _editingAgentId ?? '',
        name: name,
        description: _descCtrl.text.trim(),
        systemPrompt: _promptCtrl.text.trim(),
        skillMemory: _memoryCtrl.text.trim(),
        tokenCount: 0,
        defaultMode: _defaultMode,
        allowedMcpIds: _allowedMcpIds.toList(),
        faceShape: _faceShape,
        updatedAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      ),
    );
    if (assignToSession && widget.sessionId != null) {
      await widget.backend.setSessionAgent(widget.sessionId!, saved.id);
      _activeAgentId = saved.id;
    }
    _editingAgentId = saved.id;
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saved agent "${saved.name}"')),
    );
  }

  Future<void> _delete(ApiAgentProfile agent) async {
    await widget.backend.deleteAgent(agent.id);
    if (_editingAgentId == agent.id) {
      _startNew();
    }
    if (_activeAgentId == agent.id) {
      _activeAgentId = null;
    }
    await _load();
  }

  Future<void> _toggleAssign(ApiAgentProfile agent) async {
    final sid = widget.sessionId;
    if (sid == null) return;
    final nextId = _activeAgentId == agent.id ? null : agent.id;
    await widget.backend.setSessionAgent(sid, nextId);
    setState(() => _activeAgentId = nextId);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final sem = context.semanticColors;

    return Dialog(
      backgroundColor: Colors.transparent,
      child: StyledSurface(
        width: 720,
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.smart_toy_outlined, color: p.accentB, size: 22),
                  const SizedBox(width: 8),
                  Text(
                    'Dedicated Agents & Skill Memory',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: p.onSurface,
                    ),
                  ),
                  const Spacer(),
                  if (widget.onTriggerLearn != null && widget.sessionId != null)
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop(_activeAgentId);
                        widget.onTriggerLearn!();
                      },
                      icon: const Icon(Icons.auto_stories_outlined, size: 15),
                      label: const Text('/learn from chat'),
                    ),
                  const SizedBox(width: 6),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => Navigator.of(context).pop(_activeAgentId),
                  ),
                ],
              ),
              Text(
                'Each agent keeps its own system prompt, default mode, allowed MCP tools, and private persistent skill memory updated with `/learn`.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: p.onSurface.withValues(alpha: 0.68),
                ),
              ),
              const SizedBox(height: 12),
              if (_loading)
                const Center(child: CircularProgressIndicator())
              else ...[
                if (_agents.isEmpty)
                  Text(
                    'No agents created yet.',
                    style: TextStyle(
                      fontSize: 12,
                      color: p.onSurface.withValues(alpha: 0.55),
                    ),
                  )
                else
                  ..._agents.map((agent) {
                    final isActive = _activeAgentId == agent.id;
                    final isEditing = _editingAgentId == agent.id;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isActive
                            ? p.accentB.withValues(alpha: 0.12)
                            : p.onSurface.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isActive
                              ? p.accentB.withValues(alpha: 0.65)
                              : isEditing
                                  ? p.accentA.withValues(alpha: 0.55)
                                  : p.onSurface.withValues(alpha: 0.1),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      agent.name,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.onSurface,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: p.onSurface.withValues(alpha: 0.08),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        agent.defaultMode.toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          color: p.accentB,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '~${agent.tokenCount} tok',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: p.onSurface.withValues(alpha: 0.55),
                                      ),
                                    ),
                                    if (agent.allowedMcpIds.isNotEmpty) ...[
                                      const SizedBox(width: 6),
                                      Text(
                                        '• ${agent.allowedMcpIds.length} MCP',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          color: p.onSurface.withValues(alpha: 0.55),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                if (agent.description.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    agent.description,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: p.onSurface.withValues(alpha: 0.68),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (widget.sessionId != null)
                            isActive
                                ? OutlinedButton(
                                    onPressed: () => _toggleAssign(agent),
                                    child: const Text('Active', style: TextStyle(fontSize: 11.5)),
                                  )
                                : FilledButton.tonal(
                                    onPressed: () => _toggleAssign(agent),
                                    child: const Text('Use', style: TextStyle(fontSize: 11.5)),
                                  ),
                          const SizedBox(width: 4),
                          IconButton(
                            tooltip: 'Edit agent & skill memory',
                            onPressed: () => _startEdit(agent),
                            icon: const Icon(Icons.edit_outlined, size: 17),
                          ),
                          IconButton(
                            tooltip: 'Delete agent',
                            onPressed: () => _delete(agent),
                            icon: Icon(Icons.delete_outline, size: 17, color: sem.danger),
                          ),
                        ],
                      ),
                    );
                  }),
                const Divider(height: 22),
                Row(
                  children: [
                    Text(
                      _editingAgentId != null ? 'Edit Agent' : 'Create Agent',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: p.onSurface,
                      ),
                    ),
                    const Spacer(),
                    if (_editingAgentId != null)
                      TextButton(
                        onPressed: _startNew,
                        child: const Text('+ New Agent'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Agent Name',
                          hintText: 'e.g. Blender Shader Coach',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    DropdownButton<String>(
                      value: _defaultMode,
                      items: const [
                        DropdownMenuItem(value: 'chat', child: Text('Chat')),
                        DropdownMenuItem(value: 'plan', child: Text('Plan')),
                        DropdownMenuItem(value: 'build', child: Text('Build')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _defaultMode = v);
                      },
                    ),
                    const SizedBox(width: 10),
                    DropdownButton<String>(
                      value: _faceShape,
                      items: const [
                        DropdownMenuItem(value: 'rectangle', child: Text('Rect')),
                        DropdownMenuItem(value: 'square', child: Text('Square')),
                        DropdownMenuItem(value: 'circle', child: Text('Circle')),
                        DropdownMenuItem(value: 'hexagon', child: Text('Hex')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _faceShape = v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _descCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Short Description',
                    hintText: 'What task is this agent specialized for?',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _promptCtrl,
                  minLines: 2,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'System Prompt',
                    hintText: 'Role, goals, style, and constraints…',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      'Learned Skill Memory (persistent across chats)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: p.onSurface,
                      ),
                    ),
                    const Spacer(),
                    if (_memoryCtrl.text.isNotEmpty)
                      TextButton(
                        onPressed: () => setState(() => _memoryCtrl.clear()),
                        child: const Text('Clear Memory', style: TextStyle(fontSize: 11)),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: _memoryCtrl,
                  minLines: 3,
                  maxLines: 8,
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    color: p.onSurface,
                  ),
                  decoration: const InputDecoration(
                    hintText:
                        'Run `/learn` during or after a chat to automatically extract reusable skills here — or edit bullets manually.',
                  ),
                ),
                if (_mcpServers.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Allowed MCP Servers (none selected = allow all enabled)',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: p.onSurface.withValues(alpha: 0.72),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _mcpServers
                        .map(
                          (srv) => FilterChip(
                            label: Text(srv.name, style: const TextStyle(fontSize: 11)),
                            selected: _allowedMcpIds.contains(srv.id),
                            onSelected: (sel) => setState(() {
                              if (sel) {
                                _allowedMcpIds.add(srv.id);
                              } else {
                                _allowedMcpIds.remove(srv.id);
                              }
                            }),
                          ),
                        )
                        .toList(),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (widget.sessionId != null) ...[
                      OutlinedButton.icon(
                        onPressed: () => _save(assignToSession: true),
                        icon: const Icon(Icons.check_circle_outline, size: 16),
                        label: const Text('Save & Use'),
                      ),
                      const SizedBox(width: 8),
                    ],
                    StyledButton(
                      label: _editingAgentId != null ? 'Save Changes' : 'Create Agent',
                      icon: Icons.save_outlined,
                      compact: true,
                      onPressed: _save,
                    ),
                  ],
                ),
                const Divider(height: 24),
                Row(
                  children: [
                    Icon(Icons.push_pin_outlined, size: 16, color: p.accentB),
                    const SizedBox(width: 6),
                    Text(
                      'Global Pinned Memory (shared across all agents & chats)',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: p.onSurface,
                      ),
                    ),
                    const Spacer(),
                    if (_pinnedMemoryCtrl.text.isNotEmpty)
                      TextButton(
                        onPressed: () => setState(() => _pinnedMemoryCtrl.clear()),
                        child: const Text('Clear', style: TextStyle(fontSize: 11)),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: _pinnedMemoryCtrl,
                  minLines: 2,
                  maxLines: 6,
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    color: p.onSurface,
                  ),
                  decoration: const InputDecoration(
                    hintText: 'Persistent facts, preferences, paths shared across every chat & agent…',
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await widget.backend.savePinnedMemory(_pinnedMemoryCtrl.text.trim());
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Saved global Pinned Memory.'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
                    icon: const Icon(Icons.save_outlined, size: 15),
                    label: const Text('Save Pinned Memory'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
