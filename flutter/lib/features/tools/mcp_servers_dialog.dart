import 'package:flutter/material.dart';

import '../../core/artoo_backend.dart';
import '../../src/rust/api.dart';
import '../../themes/app_themes.dart';

class McpServersDialog extends StatefulWidget {
  final ArtooBackend backend;

  const McpServersDialog({super.key, required this.backend});

  @override
  State<McpServersDialog> createState() => _McpServersDialogState();
}

class _McpServersDialogState extends State<McpServersDialog> {
  List<ApiMcpServerConfig> _servers = const [];
  Map<String, ApiMcpServerStatus> _statuses = {};
  List<ApiMcpToolInfo> _tools = const [];
  bool _loading = true;
  String? _busyServerId;

  final _nameCtrl = TextEditingController();
  final _commandCtrl = TextEditingController();
  final _argsCtrl = TextEditingController();
  final _urlCtrl = TextEditingController();
  String _transport = 'stdio';
  String? _editingServerId;
  bool _editingEnabled = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _commandCtrl.dispose();
    _argsCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final servers = await widget.backend.listMcpServers();
    final statuses = await widget.backend.getMcpStatuses();
    final tools = await widget.backend.listMcpTools();
    if (!mounted) return;
    setState(() {
      _servers = servers;
      _statuses = {for (final s in statuses) s.serverId: s};
      _tools = tools;
      _loading = false;
    });
  }

  void _startEditServer(ApiMcpServerConfig cfg) {
    setState(() {
      _editingServerId = cfg.id;
      _editingEnabled = cfg.enabled;
      _nameCtrl.text = cfg.name;
      _transport = cfg.transport;
      _commandCtrl.text = cfg.command;
      _argsCtrl.text = cfg.args.join(' ');
      _urlCtrl.text = cfg.url;
    });
  }

  void _cancelEdit() {
    setState(() {
      _editingServerId = null;
      _editingEnabled = true;
      _transport = 'stdio';
      _nameCtrl.clear();
      _commandCtrl.clear();
      _argsCtrl.clear();
      _urlCtrl.clear();
    });
  }

  Future<void> _saveServer({bool refreshAfter = false}) async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final id = _editingServerId ?? 'mcp_${DateTime.now().millisecondsSinceEpoch}';
    final enabled = _editingServerId != null ? _editingEnabled : true;
    final args = _argsCtrl.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();
    final cfg = ApiMcpServerConfig(
      id: id,
      name: name,
      transport: _transport,
      command: _commandCtrl.text.trim(),
      args: args,
      url: _urlCtrl.text.trim(),
      enabled: enabled,
    );
    await widget.backend.saveMcpServer(cfg);
    _cancelEdit();
    if (refreshAfter && enabled) {
      await _refreshServer(id);
    } else {
      await _load();
    }
  }

  Future<void> _toggleServer(ApiMcpServerConfig cfg, bool enabled) async {
    await widget.backend.saveMcpServer(
      ApiMcpServerConfig(
        id: cfg.id,
        name: cfg.name,
        transport: cfg.transport,
        command: cfg.command,
        args: cfg.args,
        url: cfg.url,
        enabled: enabled,
      ),
    );
    await _refreshServer(cfg.id);
  }

  Future<void> _refreshServer(String serverId) async {
    setState(() => _busyServerId = serverId);
    try {
      await widget.backend.refreshMcpServer(serverId);
    } finally {
      if (mounted) {
        setState(() => _busyServerId = null);
        await _load();
      }
    }
  }

  Future<void> _deleteServer(String serverId) async {
    await widget.backend.deleteMcpServer(serverId);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final sem = context.semanticColors;

    return Dialog(
      backgroundColor: Colors.transparent,
      child: StyledSurface(
        width: 580,
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'MCP Tool Servers',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: p.onSurface,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => Navigator.of(context).pop(_tools.length),
                  ),
                ],
              ),
              Text(
                'Connect external stdio or HTTP/SSE Model Context Protocol servers. Discovered tools are available in Plan & Build modes under your permission rules.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: p.onSurface.withValues(alpha: 0.65),
                ),
              ),
              const SizedBox(height: 12),
              if (_loading)
                const Center(child: CircularProgressIndicator())
              else if (_servers.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'No MCP servers configured yet.',
                    style: TextStyle(
                      fontSize: 12,
                      color: p.onSurface.withValues(alpha: 0.55),
                    ),
                  ),
                )
              else
                ..._servers.map((srv) {
                  final st = _statuses[srv.id];
                  final connected = st?.connected ?? false;
                  final busy = _busyServerId == srv.id;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.onSurface.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: connected
                            ? sem.success.withValues(alpha: 0.45)
                            : p.onSurface.withValues(alpha: 0.1),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.circle,
                              size: 9,
                              color: connected
                                  ? sem.success
                                  : st?.lastError != null
                                      ? sem.danger
                                      : p.onSurface.withValues(alpha: 0.3),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              srv.name,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                color: p.onSurface,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              srv.transport.toUpperCase(),
                              style: TextStyle(
                                fontSize: 10,
                                color: p.accentB,
                              ),
                            ),
                            if (srv.id.startsWith('builtin_')) ...[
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
                                  'BUNDLED',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w600,
                                    color: p.onSurface.withValues(alpha: 0.72),
                                  ),
                                ),
                              ),
                            ],
                            if (connected) ...[
                              const SizedBox(width: 6),
                              Text(
                                '${st?.toolCount ?? 0} tool(s)',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: sem.success,
                                ),
                              ),
                            ],
                            const Spacer(),
                            Switch(
                              value: srv.enabled,
                              onChanged: (v) => _toggleServer(srv, v),
                            ),
                            IconButton(
                              tooltip: 'Review & edit server settings',
                              onPressed: () => _startEditServer(srv),
                              icon: Icon(
                                Icons.edit_outlined,
                                size: 17,
                                color: _editingServerId == srv.id
                                    ? p.accentB
                                    : null,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Connect & refresh tools',
                              onPressed: busy
                                  ? null
                                  : () => _refreshServer(srv.id),
                              icon: busy
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.refresh, size: 17),
                            ),
                            IconButton(
                              tooltip: 'Delete server',
                              onPressed: () => _deleteServer(srv.id),
                              icon: Icon(
                                Icons.delete_outline,
                                size: 17,
                                color: sem.danger,
                              ),
                            ),
                          ],
                        ),
                        SelectableText(
                          srv.transport == 'http'
                              ? srv.url
                              : '${srv.command}${srv.args.isEmpty ? '' : ' ${srv.args.join(' ')}'}',
                          style: TextStyle(
                            fontSize: 11,
                            fontFamily: 'monospace',
                            color: p.onSurface.withValues(alpha: 0.72),
                          ),
                        ),
                        if (st?.lastError != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            st!.lastError!,
                            style: TextStyle(fontSize: 10.5, color: sem.danger),
                          ),
                        ],
                      ],
                    ),
                  );
                }),
              const Divider(height: 22),
              Row(
                children: [
                  Text(
                    _editingServerId != null
                        ? 'Edit MCP Server'
                        : 'Add MCP Server',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.onSurface,
                    ),
                  ),
                  if (_editingServerId != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      '($_editingServerId)',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                        color: p.onSurface.withValues(alpha: 0.55),
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: _cancelEdit,
                      child: const Text('Cancel Edit'),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Name',
                        hintText: 'filesystem / github / docs',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'stdio', label: Text('stdio')),
                      ButtonSegment(value: 'http', label: Text('HTTP')),
                    ],
                    selected: {_transport},
                    onSelectionChanged: (s) =>
                        setState(() => _transport = s.first),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_transport == 'stdio') ...[
                TextField(
                  controller: _commandCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Command',
                    hintText: 'npx',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _argsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Arguments (space-separated)',
                    hintText: '-y @modelcontextprotocol/server-filesystem /path',
                  ),
                ),
              ] else
                TextField(
                  controller: _urlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Endpoint URL',
                    hintText: 'http://127.0.0.1:8080/mcp',
                  ),
                ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (_editingServerId != null && _editingEnabled) ...[
                    OutlinedButton.icon(
                      onPressed: () => _saveServer(refreshAfter: true),
                      icon: const Icon(Icons.refresh, size: 15),
                      label: const Text('Save & Refresh'),
                    ),
                    const SizedBox(width: 8),
                  ],
                  StyledButton(
                    label: _editingServerId != null
                        ? 'Save Changes'
                        : 'Add Server',
                    icon: _editingServerId != null ? Icons.save_outlined : Icons.add,
                    compact: true,
                    onPressed: _saveServer,
                  ),
                ],
              ),
              if (_tools.isNotEmpty) ...[
                const Divider(height: 22),
                Text(
                  'Discovered Tools (${_tools.length})',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _tools
                      .map(
                        (t) => Tooltip(
                          message: t.description,
                          child: Chip(
                            label: Text(
                              t.namespacedName,
                              style: const TextStyle(fontSize: 10.5),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
