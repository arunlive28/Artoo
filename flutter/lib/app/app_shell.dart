import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/artoo_backend.dart';
import '../core/native_file_dialog.dart';
import '../core/portable_paths.dart';
import '../features/agents/agents_dialog.dart';
import '../features/chat/compaction_divider.dart';
import '../features/chat/message_bubble.dart';
import '../features/context/context_panel.dart';
import '../features/face/robot_head_types.dart';
import '../features/face/robot_head_widget.dart';
import '../features/face/robot_trick_stage.dart';
import '../features/preview/preview_pane.dart';
import '../features/projects/project_store.dart';
import '../features/settings/app_settings_dialog.dart';
import '../features/settings/provider_settings_dialog.dart';
import '../features/tools/mcp_servers_dialog.dart';
import '../features/tools/permission_rules_dialog.dart';
import '../features/tools/tool_call_card.dart';
import '../features/voice/local_stt_service.dart';
import '../features/voice/local_tts_service.dart';
import '../src/rust/api.dart';
import '../themes/app_themes.dart';

class _ActiveToolState {
  final String callId;
  final String toolName;
  final String argsJson;
  final String? output;
  final String? diffPreview;
  final bool isRunning;
  final bool ok;

  const _ActiveToolState({
    required this.callId,
    required this.toolName,
    required this.argsJson,
    this.output,
    this.diffPreview,
    this.isRunning = true,
    this.ok = true,
  });
}

class _PendingApproval {
  final String callId;
  final String toolName;
  final String summary;
  final String argsJson;
  final String? diffPreview;

  const _PendingApproval({
    required this.callId,
    required this.toolName,
    required this.summary,
    required this.argsJson,
    this.diffPreview,
  });
}

class AppShell extends StatefulWidget {
  final ArtooBackend backend;

  const AppShell({
    super.key,
    this.backend = const RustArtooBackend(),
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  ApiAgentMode _mode = ApiAgentMode.chat;
  bool _showLeftSidebar = true;
  bool _showRightInspector = true;

  final _composerController = TextEditingController();
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _scrollController = ScrollController();
  final _tts = LocalTtsService();
  final _stt = LocalSttService();
  final _projects = ProjectStore();
  Timer? _searchDebounce;
  Timer? _recTimer;
  int _recSeconds = 0;
  bool _checkedInitialWidth = false;

  bool _initializing = true;
  String? _dbPath;
  ApiProviderProfile? _profile;
  List<ApiProviderProfile> _profiles = const [];
  List<ApiSession> _sessions = const [];
  String? _activeSessionId;
  List<ChatMessageViewData> _messages = const [];
  List<ApiCompaction> _compactions = const [];
  List<ApiPromptPreset> _presets = const [];
  String? _activePresetId;
  List<ApiAgentProfile> _agents = const [];
  String? _activeAgentId;
  ApiContextBudgetReport? _budgetReport;
  List<_ActiveToolState> _liveTools = const [];
  _PendingApproval? _pendingApproval;
  String? _workspacePath;
  ApiWorkspaceRulesInfo? _workspaceRulesInfo;
  bool _loadWorkspaceRules = true;
  int _mcpToolCount = 0;
  List<ApiImageAttachment> _pendingImages = const [];
  int _undoCount = 0;

  List<ApiSearchHit> _searchHits = const [];
  bool _searching = false;
  bool _indexing = false;

  String _statusLine = 'Ready';
  ApiRobotHeadState _faceState = ApiRobotHeadState.idle;
  RobotHeadShape _faceShape = RobotHeadShape.rectangle;
  bool _faceAntenna = true;
  bool _faceShadow = true;
  int _speechPulseSeq = 0;
  double _chatFontSize = 14.5;
  bool _showPreviewTab = false;
  bool _autoPreview = true;
  PreviewDocument? _previewDoc;
  int _lastCompletionTokens = 0;
  bool _isStreaming = false;
  bool _isCompacting = false;
  int _nextLocalMsgKey = 0;
  final Map<String, ({int length, int hash, bool hasPreview})> _previewDetectCache = {};
  final Map<String, Uint8List> _pendingImageBytesCache = {};
  StreamSubscription<ApiAgentEvent>? _streamSub;
  Timer? _streamFlushTimer;
  int _pendingStreamIdx = -1;
  final StringBuffer _pendingTextDelta = StringBuffer();
  final StringBuffer _pendingReasoningDelta = StringBuffer();
  bool _scrollPending = false;
  final Stopwatch _turnWatch = Stopwatch();
  int? _firstTokenMs;
  int _streamedChars = 0;
  String? _telemetryLabel;

  @override
  void initState() {
    super.initState();
    _tts.onSpeechPulse = () {
      if (!mounted) return;
      setState(() => _speechPulseSeq++);
    };
    _tts.addListener(_onTtsStateChanged);
    _tts.loadPrefs();
    _stt.addListener(_onSttStateChanged);
    _stt.loadPrefs();
    _projects.addListener(_onProjectsChanged);
    _projects.load();
    _bootstrap();
  }

  void _onTtsStateChanged() {
    if (!mounted) return;
    setState(() {
      if (_tts.isSpeaking) {
        _faceState = ApiRobotHeadState.speaking;
      } else if (!_isStreaming && _faceState == ApiRobotHeadState.speaking) {
        _faceState = ApiRobotHeadState.idle;
      }
    });
  }

  Future<void> _toggleSpeakMessage(ChatMessageViewData msg) async {
    final key = 'msg_${msg.seq ?? msg.hashCode}';
    if (_tts.isSpeaking && _tts.activeKey == key) {
      await _tts.stop();
      return;
    }
    final err = await _tts.speak(msg.content, messageKey: key);
    if (err != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err)),
      );
    }
  }

  void _onProjectsChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _toggleFocusMode() {
    final anyOpen = _showLeftSidebar || _showRightInspector;
    setState(() {
      _showLeftSidebar = !anyOpen;
      _showRightInspector = !anyOpen;
    });
  }

  void _handleEscape() {
    if (_stt.isRecording) {
      unawaited(_toggleMic());
    } else if (_tts.isSpeaking) {
      unawaited(_tts.stop());
    } else if (_isStreaming) {
      _cancel();
    }
  }

  void _focusSearch() {
    if (!_showLeftSidebar) {
      setState(() => _showLeftSidebar = true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  String _formatRecTime(int secs) {
    final m = secs ~/ 60;
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _onSttStateChanged() {
    if (!mounted) return;
    if (_stt.isRecording && _recTimer == null) {
      _recSeconds = 0;
      _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_stt.isRecording) return;
        setState(() => _recSeconds++);
      });
    } else if (!_stt.isRecording && _recTimer != null) {
      _recTimer?.cancel();
      _recTimer = null;
      _recSeconds = 0;
    }
    setState(() {
      if (_stt.isRecording) {
        _faceState = ApiRobotHeadState.listening;
      } else if (_stt.isTranscribing) {
        _faceState = ApiRobotHeadState.thinking;
      } else if (!_isStreaming &&
          !_tts.isSpeaking &&
          (_faceState == ApiRobotHeadState.listening ||
              _faceState == ApiRobotHeadState.thinking)) {
        _faceState = ApiRobotHeadState.idle;
      }
    });
  }

  Future<void> _toggleMic() async {
    if (_stt.isTranscribing) return;
    if (_stt.isRecording) {
      unawaited(_tts.playChirp(ascending: false));
      final (text, err) = await _stt.stopAndTranscribe();
      if (!mounted) return;
      if (text != null && text.isNotEmpty) {
        final cur = _composerController.text.trim();
        _composerController.text = cur.isEmpty ? text : '$cur $text';
        _composerController.selection = TextSelection.fromPosition(
          TextPosition(offset: _composerController.text.length),
        );
      } else if (err != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      }
    } else {
      final err = await _stt.startRecording();
      if (!mounted) return;
      if (err != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      } else {
        unawaited(_tts.playChirp(ascending: true));
      }
    }
  }

  Future<void> _openTtsDialog() async {
    await showDialog<void>(
      context: context,
      builder: (_) => LocalTtsDialog(tts: _tts, stt: _stt),
    );
  }

  @override
  void dispose() {
    _tts.removeListener(_onTtsStateChanged);
    _tts.dispose();
    _stt.removeListener(_onSttStateChanged);
    _stt.dispose();
    _projects.removeListener(_onProjectsChanged);
    _projects.dispose();
    _recTimer?.cancel();
    _searchDebounce?.cancel();
    _streamFlushTimer?.cancel();
    _streamSub?.cancel();
    _composerController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final portable = await PortablePaths.loadPortableSettings();
      _chatFontSize = ((portable['artoo.chat_font_size'] as num?)?.toDouble() ??
              prefs.getDouble('artoo.chat_font_size') ??
              14.5)
          .clamp(12.0, 20.0);
      _autoPreview = (portable['artoo.auto_preview'] as bool?) ??
          prefs.getBool('artoo.auto_preview') ??
          true;
      final savedShape = prefs.getString('artoo.face_shape');
      if (savedShape != null) {
        _faceShape = RobotHeadShape.values.firstWhere(
          (s) => s.name == savedShape,
          orElse: () => RobotHeadShape.rectangle,
        );
      }
      _faceAntenna = prefs.getBool('artoo.face_antenna') ?? true;
      _faceShadow = prefs.getBool('artoo.face_shadow') ?? true;

      final dbPath = await widget.backend.initEngine();
      final profile = await widget.backend.getActiveProviderProfile();
      final profiles = await widget.backend.listProviderProfiles();
      final loadRules = await widget.backend.getLoadWorkspaceRules();
      final mcpTools = await widget.backend.listMcpTools();
      var sessions = await widget.backend.listSessions();
      if (sessions.isEmpty) {
        final created = await widget.backend.createSession(
          title: 'New Chat',
          mode: ApiAgentMode.chat,
        );
        sessions = [created];
      }
      final active = sessions.first;
      final presets = await widget.backend.listPromptPresets();
      final agents = await widget.backend.listAgents();
      final activeAgentId = await widget.backend.getSessionAgentId(active.id);
      final messages = await widget.backend.listMessages(active.id);
      final images = await widget.backend.listSessionImages(active.id);
      final compactions = await widget.backend.listCompactions(active.id);
      final budget = await widget.backend.getContextBudget(active.id);
      final rulesInfo =
          await widget.backend.getWorkspaceRulesInfo(active.workspacePath);
      final imgsBySeq = <int, List<ChatImageViewData>>{};
      for (final img in images) {
        imgsBySeq.putIfAbsent(img.seq, () => []).add(
              ChatImageViewData(mime: img.mime, dataBase64: img.dataBase64),
            );
      }
      if (!mounted) return;
      setState(() {
        _dbPath = dbPath;
        _profile = profile;
        _profiles = profiles.isEmpty ? [profile] : profiles;
        _loadWorkspaceRules = loadRules;
        _workspaceRulesInfo = rulesInfo;
        _mcpToolCount = mcpTools.length;
        _sessions = sessions;
        _activeSessionId = active.id;
        _mode = active.mode;
        _presets = presets;
        _activePresetId = active.systemPromptId;
        _agents = agents;
        _activeAgentId = activeAgentId;
        _workspacePath = active.workspacePath;
        _compactions = compactions;
        _budgetReport = budget;
        _messages = messages
            .map(
              (m) => ChatMessageViewData(
                seq: m.seq,
                role: m.role,
                content: m.content,
                reasoning: m.reasoningContent,
                tokenEstimate: m.tokenEstimate,
                pinned: m.pinned,
                images: imgsBySeq[m.seq] ?? const [],
              ),
            )
            .toList();
        _initializing = false;
        _statusLine = 'Loaded ${_messages.length} msg(s)';
      });
      _scrollToBottom();
      unawaited(_maybeShowOpenRouterOnboarding(profile));
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _faceState = ApiRobotHeadState.error;
        _statusLine = 'Init error: $err';
      });
    }
  }

  void _scrollToBottom({bool force = false}) {
    if (_scrollPending) return;
    _scrollPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollPending = false;
      if (!_scrollController.hasClients) return;
      final pos = _scrollController.position;
      if (force || (pos.maxScrollExtent - pos.pixels) < 220) {
        _scrollController.jumpTo(pos.maxScrollExtent);
      }
    });
  }

  void _applyPendingDeltasLocked() {
    final idx = _pendingStreamIdx;
    final hasText = _pendingTextDelta.isNotEmpty;
    final hasReason = _pendingReasoningDelta.isNotEmpty;
    if (!hasText && !hasReason) return;
    final tAdd = hasText ? _pendingTextDelta.toString() : '';
    final rAdd = hasReason ? _pendingReasoningDelta.toString() : '';
    _pendingTextDelta.clear();
    _pendingReasoningDelta.clear();
    if (idx >= 0 && _messages.length > idx) {
      final updated = List<ChatMessageViewData>.from(_messages);
      final cur = updated[idx];
      updated[idx] = cur.copyWith(
        content: hasText ? cur.content + tAdd : cur.content,
        reasoning: hasReason ? (cur.reasoning ?? '') + rAdd : cur.reasoning,
      );
      _messages = updated;
    }
  }

  void _scheduleStreamFlush() {
    if (_streamFlushTimer != null) return;
    _streamFlushTimer = Timer(const Duration(milliseconds: 45), () {
      _streamFlushTimer = null;
      if (!mounted) return;
      if (_pendingTextDelta.isEmpty && _pendingReasoningDelta.isEmpty) return;
      setState(() {
        _speechPulseSeq++;
        _updateTelemetry();
        _applyPendingDeltasLocked();
      });
      _scrollToBottom();
    });
  }

  void _flushStreamNow() {
    _streamFlushTimer?.cancel();
    _streamFlushTimer = null;
    _applyPendingDeltasLocked();
  }

  Future<void> _refreshSessions({String? selectId}) async {
    final sessions = await widget.backend.listSessions();
    if (!mounted) return;
    setState(() {
      _sessions = sessions;
      if (selectId != null) {
        _activeSessionId = selectId;
      } else if (_activeSessionId != null &&
          !sessions.any((s) => s.id == _activeSessionId)) {
        _activeSessionId = sessions.isNotEmpty ? sessions.first.id : null;
      }
    });
  }

  Future<void> _selectSession(ApiSession session) async {
    if (_isStreaming) return;
    final messages = await widget.backend.listMessages(session.id);
    final activeAgentId = await widget.backend.getSessionAgentId(session.id);
    final images = await widget.backend.listSessionImages(session.id);
    final compactions = await widget.backend.listCompactions(session.id);
    final budget = await widget.backend.getContextBudget(session.id);
    final rulesInfo =
        await widget.backend.getWorkspaceRulesInfo(session.workspacePath);
    final imgsBySeq = <int, List<ChatImageViewData>>{};
    for (final img in images) {
      imgsBySeq.putIfAbsent(img.seq, () => []).add(
            ChatImageViewData(mime: img.mime, dataBase64: img.dataBase64),
          );
    }
    if (!mounted) return;
    _previewDetectCache.clear();
    _pendingImageBytesCache.clear();
    setState(() {
      _activeSessionId = session.id;
      _mode = session.mode;
      _activePresetId = session.systemPromptId;
      _activeAgentId = activeAgentId;
      _workspacePath = session.workspacePath;
      _workspaceRulesInfo = rulesInfo;
      _liveTools = const [];
      _pendingApproval = null;
      _compactions = compactions;
      _budgetReport = budget;
      _messages = messages
          .map(
            (m) => ChatMessageViewData(
              seq: m.seq,
              role: m.role,
              content: m.content,
              reasoning: m.reasoningContent,
              tokenEstimate: m.tokenEstimate,
              pinned: m.pinned,
              images: imgsBySeq[m.seq] ?? const [],
            ),
          )
          .toList();
      _statusLine = '${session.title} • ${_messages.length} msg(s)';
      _faceState = ApiRobotHeadState.idle;
    });
    _scrollToBottom();
  }

  Future<void> _newSession({String? projectId}) async {
    if (_isStreaming) return;
    final targetProj = projectId != null
        ? _projects.projects.where((p) => p.id == projectId).firstOrNull
        : _projects.projectForSession(_activeSessionId);
    final folder = targetProj != null && targetProj.folderPath.isNotEmpty
        ? targetProj.folderPath
        : null;
    final created = await widget.backend.createSession(
      title: 'New Chat',
      mode: _mode,
      workspacePath: folder,
    );
    if (targetProj != null) {
      await _projects.assignSessionToProject(created.id, targetProj.id);
    }
    await _refreshSessions(selectId: created.id);
    final budget = await widget.backend.getContextBudget(created.id);
    if (!mounted) return;
    _previewDetectCache.clear();
    _pendingImageBytesCache.clear();
    setState(() {
      _messages = const [];
      _compactions = const [];
      _liveTools = const [];
      _pendingApproval = null;
      _activeAgentId = null;
      _budgetReport = budget;
      _lastCompletionTokens = 0;
      _statusLine = 'New chat created';
      _faceState = ApiRobotHeadState.idle;
    });
  }

  Future<void> _refreshBudgetAndCompactions(String sessionId) async {
    try {
      final compactions = await widget.backend.listCompactions(sessionId);
      final budget = await widget.backend.getContextBudget(sessionId);
      final undoCount = await widget.backend.getUndoCount(sessionId);
      if (!mounted || _activeSessionId != sessionId) return;
      setState(() {
        _compactions = compactions;
        _budgetReport = budget;
        _undoCount = undoCount;
      });
    } catch (_) {}
  }

  Future<void> _openPermissionRulesDialog() async {
    final rules = await widget.backend.getPermissionRules();
    final fallback = await widget.backend.getJsonToolFallback();
    if (!mounted) return;
    await showDialog<bool>(
      context: context,
      builder: (_) => PermissionRulesDialog(
        backend: widget.backend,
        initialRules: rules,
        initialJsonFallback: fallback,
      ),
    );
  }

  Future<void> _undoLastEdit() async {
    final sid = _activeSessionId;
    if (sid == null) return;
    try {
      final msg = await widget.backend.undoLastFileEdit(sid);
      await _refreshBudgetAndCompactions(sid);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$err')),
      );
    }
  }

  Future<void> _compactNow() async {
    final sid = _activeSessionId;
    if (sid == null || _isCompacting || _isStreaming) return;
    setState(() {
      _isCompacting = true;
      _faceState = ApiRobotHeadState.working;
      _statusLine = 'Summarizing chat…';
    });
    try {
      await for (final event in widget.backend.compactSession(sid)) {
        if (!mounted) return;
        _handleAgentEvent(event, streamingIdx: -1);
      }
      if (!mounted) return;
      await _refreshBudgetAndCompactions(sid);
      setState(() {
        _isCompacting = false;
        _faceState = ApiRobotHeadState.happy;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _isCompacting = false;
        _faceState = ApiRobotHeadState.idle;
        _statusLine = '$err';
      });
    }
  }

  Future<void> _openRequestPreview() async {
    final sid = _activeSessionId;
    if (sid == null) return;
    final draft = _composerController.text.trim();
    final json = await widget.backend.previewRequestJson(
      sid,
      draftUserText: draft.isEmpty ? null : draft,
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => RequestPreviewDialog(json: json),
    );
  }

  Future<void> _openBudgetAndPromptDialog() async {
    final presets = await widget.backend.listPromptPresets();
    final cfg = await widget.backend.getBudgetConfig();
    final prompt = await widget.backend.getBaseSystemPrompt();
    final memory = await widget.backend.getPinnedMemory();
    if (!mounted) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => BudgetAndPromptDialog(
        backend: widget.backend,
        sessionId: _activeSessionId,
        initialPresetId: _activePresetId,
        initialPresets: presets,
        initialConfig: cfg,
        initialPrompt: prompt,
        initialMemory: memory,
      ),
    );
    final refreshedPresets = await widget.backend.listPromptPresets();
    if (mounted) {
      setState(() => _presets = refreshedPresets);
    }
    if (saved == true && _activeSessionId != null) {
      await _refreshSessions(selectId: _activeSessionId);
      final cur = _sessions.where((s) => s.id == _activeSessionId);
      if (mounted && cur.isNotEmpty) {
        setState(() => _activePresetId = cur.first.systemPromptId);
      }
      await _refreshBudgetAndCompactions(_activeSessionId!);
    }
  }

  Future<void> _selectPromptPreset(String presetId) async {
    final sid = _activeSessionId;
    if (sid == null) return;
    await widget.backend.setSessionSystemPrompt(sid, presetId);
    if (!mounted) return;
    setState(() => _activePresetId = presetId);
    await _refreshSessions(selectId: sid);
    await _refreshBudgetAndCompactions(sid);
  }

  Future<void> _openAgentsDialog() async {
    final sid = _activeSessionId;
    await showDialog<String?>(
      context: context,
      builder: (_) => AgentsDialog(
        backend: widget.backend,
        sessionId: sid,
        activeAgentId: _activeAgentId,
        onTriggerLearn: () {
          if (_isStreaming) return;
          _composerController.text = '/learn';
          _send();
        },
      ),
    );
    final agents = await widget.backend.listAgents();
    final activeAgentId =
        sid != null ? await widget.backend.getSessionAgentId(sid) : null;
    if (!mounted) return;
    setState(() {
      _agents = agents;
      _activeAgentId = activeAgentId;
    });
    if (activeAgentId != null) {
      final match = agents.where((a) => a.id == activeAgentId);
      if (match.isNotEmpty) {
        final shape = RobotHeadShape.values.where(
          (s) => s.name == match.first.faceShape,
        );
        if (shape.isNotEmpty) {
          _setFaceShape(shape.first);
        }
      }
    }
    if (sid != null) {
      await _refreshBudgetAndCompactions(sid);
    }
  }

  Future<void> _selectAgentFromMenu(String value) async {
    if (value == '__manage__') {
      await _openAgentsDialog();
      return;
    }
    if (value == '__learn__') {
      if (_isStreaming) return;
      _composerController.text = '/learn';
      await _send();
      return;
    }
    final sid = _activeSessionId;
    if (sid == null) return;
    final nextId = value == '__none__' ? null : value;
    await widget.backend.setSessionAgent(sid, nextId);
    if (!mounted) return;
    setState(() => _activeAgentId = nextId);
    if (nextId != null) {
      final match = _agents.where((a) => a.id == nextId);
      if (match.isNotEmpty) {
        final agent = match.first;
        final modeMatch = ApiAgentMode.values.where(
          (m) => m.name == agent.defaultMode,
        );
        if (modeMatch.isNotEmpty && modeMatch.first != _mode) {
          await _changeMode(modeMatch.first);
        }
        final shapeMatch = RobotHeadShape.values.where(
          (s) => s.name == agent.faceShape,
        );
        if (shapeMatch.isNotEmpty) {
          _setFaceShape(shapeMatch.first);
        }
      }
    }
    await _refreshBudgetAndCompactions(sid);
  }

  Future<void> _inspectCompaction(ApiCompaction compaction) async {
    await showDialog<void>(
      context: context,
      builder: (_) => CompactionInspectDialog(
        compaction: compaction,
        onSave: (updated) async {
          await widget.backend.updateCompactionSummary(compaction.id, updated);
          if (_activeSessionId != null) {
            await _refreshBudgetAndCompactions(_activeSessionId!);
          }
        },
      ),
    );
  }

  Future<void> _renameSessionDialog(ApiSession session) async {
    final ctrl = TextEditingController(text: session.title);
    final newTitle = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Session'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Title'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newTitle == null || newTitle.isEmpty) return;
    await widget.backend.renameSession(session.id, newTitle);
    await _refreshSessions(selectId: _activeSessionId);
  }

  Future<void> _togglePinMessage(ChatMessageViewData msg) async {
    final sid = _activeSessionId;
    final seq = msg.seq;
    if (sid == null || seq == null) return;
    final nextPinned = !msg.pinned;
    await widget.backend.setMessagePinned(sid, seq, nextPinned);
    if (!mounted) return;
    setState(() {
      _messages = _messages
          .map((m) => m.seq == seq ? m.copyWith(pinned: nextPinned) : m)
          .toList();
    });
    await _refreshBudgetAndCompactions(sid);
  }

  Future<void> _forkFromMessage(ChatMessageViewData msg) async {
    final sid = _activeSessionId;
    final seq = msg.seq;
    if (sid == null || seq == null || _isStreaming) return;
    final forked = await widget.backend.forkSessionAt(sid, seq);
    await _refreshSessions(selectId: forked.id);
    await _selectSession(forked);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Forked new session "${forked.title}"'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _editAndRegenerate(ChatMessageViewData msg) async {
    final sid = _activeSessionId;
    final seq = msg.seq;
    if (sid == null || seq == null || _isStreaming) return;
    final ctrl = TextEditingController(text: msg.content);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit & Regenerate (#$seq)'),
        content: SizedBox(
          width: 480,
          child: TextField(
            controller: ctrl,
            minLines: 3,
            maxLines: 8,
            autofocus: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Regenerate'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (updated == null || updated.isEmpty) return;
    await widget.backend.deleteMessagesFrom(sid, seq);
    final kept = await widget.backend.listMessages(sid);
    final comps = await widget.backend.listCompactions(sid);
    if (!mounted) return;
    setState(() {
      _compactions = comps;
      _messages = kept
          .map(
            (m) => ChatMessageViewData(
              seq: m.seq,
              role: m.role,
              content: m.content,
              reasoning: m.reasoningContent,
              tokenEstimate: m.tokenEstimate,
              pinned: m.pinned,
            ),
          )
          .toList();
      _composerController.text = updated;
    });
    await _send();
  }

  Future<void> _retryAssistantMessage(ChatMessageViewData msg) async {
    final sid = _activeSessionId;
    final seq = msg.seq;
    if (sid == null || seq == null || _isStreaming) return;
    final idx = _messages.indexWhere((m) => m.seq == seq);
    if (idx <= 0) return;
    final userMsg = _messages[idx - 1];
    if (userMsg.role != 'user' || userMsg.seq == null) return;
    await widget.backend.deleteMessagesFrom(sid, userMsg.seq!);
    final kept = await widget.backend.listMessages(sid);
    final comps = await widget.backend.listCompactions(sid);
    if (!mounted) return;
    setState(() {
      _compactions = comps;
      _messages = kept
          .map(
            (m) => ChatMessageViewData(
              seq: m.seq,
              role: m.role,
              content: m.content,
              reasoning: m.reasoningContent,
              tokenEstimate: m.tokenEstimate,
              pinned: m.pinned,
            ),
          )
          .toList();
      _composerController.text = userMsg.content;
    });
    await _send();
  }

  Future<void> _deleteSession(ApiSession session) async {
    if (_isStreaming) return;
    await _projects.removeSession(session.id);
    await widget.backend.deleteSession(session.id);
    var sessions = await widget.backend.listSessions();
    if (sessions.isEmpty) {
      final created = await widget.backend.createSession(
        title: 'New Chat',
        mode: _mode,
      );
      sessions = [created];
    }
    if (!mounted) return;
    setState(() => _sessions = sessions);
    if (_activeSessionId == session.id ||
        !sessions.any((s) => s.id == _activeSessionId)) {
      await _selectSession(sessions.first);
    }
  }

  Future<void> _changeMode(ApiAgentMode mode) async {
    setState(() => _mode = mode);
    final sid = _activeSessionId;
    if (sid != null) {
      await widget.backend.setSessionMode(sid, mode);
      await _refreshSessions(selectId: sid);
      await _refreshBudgetAndCompactions(sid);
    }
  }

  Future<void> _editWorkspacePath() async {
    final sid = _activeSessionId;
    if (sid == null) return;
    final ctrl = TextEditingController(text: _workspacePath ?? '');
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Action Workspace Directory'),
        content: SizedBox(
          width: 460,
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: ctrl,
                  decoration: const InputDecoration(
                    labelText: 'Absolute path',
                    hintText: '/path/to/your/project',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                tooltip: 'Browse folder',
                onPressed: () async {
                  final path = await NativeFileDialog.pickDirectory(
                    dialogTitle: 'Select Action Workspace',
                  );
                  if (path != null) {
                    ctrl.text = path;
                  }
                },
                icon: const Icon(Icons.folder_open, size: 18),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Set Workspace'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (chosen == null) return;
    final value = chosen.isEmpty ? null : chosen;
    await widget.backend.setSessionWorkspace(sid, value);
    final rulesInfo = await widget.backend.getWorkspaceRulesInfo(value);
    await _refreshSessions(selectId: sid);
    await _refreshBudgetAndCompactions(sid);
    if (!mounted) return;
    setState(() {
      _workspacePath = value;
      _workspaceRulesInfo = rulesInfo;
    });
  }

  Future<void> _openMcpDialog() async {
    final count = await showDialog<int>(
      context: context,
      builder: (_) => McpServersDialog(backend: widget.backend),
    );
    final tools = await widget.backend.listMcpTools();
    final sid = _activeSessionId;
    if (sid != null) {
      await _refreshBudgetAndCompactions(sid);
    }
    if (!mounted) return;
    setState(() => _mcpToolCount = count ?? tools.length);
  }

  Future<void> _previewWorkspaceRules() async {
    final info = _workspaceRulesInfo;
    if (info == null) return;
    final p = context.palette;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('${info.fileName} (${info.tokenCount} tok)'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Auto-load in Plan & Build modes'),
                  value: _loadWorkspaceRules,
                  onChanged: (v) async {
                    await widget.backend.setLoadWorkspaceRules(v);
                    setState(() => _loadWorkspaceRules = v);
                    setLocal(() {});
                    if (_activeSessionId != null) {
                      await _refreshBudgetAndCompactions(_activeSessionId!);
                    }
                  },
                ),
                const SizedBox(height: 6),
                Text(
                  info.preview,
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    color: p.onSurface.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _attachImageToComposer() async {
    try {
      final path = await NativeFileDialog.pickImageFile(
        dialogTitle: 'Attach Image for Vision Model',
      );
      if (path == null) return;
      final file = File(path);
      if (!file.existsSync()) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > 4 * 1024 * 1024) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Image too large to attach (> 4 MB).'),
          ),
        );
        return;
      }
      final name = file.uri.pathSegments.last;
      final ext = name.split('.').last.toLowerCase();
      final mime = switch (ext) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'webp' => 'image/webp',
        'gif' => 'image/gif',
        _ => 'image/png',
      };
      final attachment = ApiImageAttachment(
        name: name,
        mime: mime,
        dataBase64: base64Encode(bytes),
      );
      if (!mounted) return;
      setState(() => _pendingImages = [..._pendingImages, attachment]);
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Image attach failed: $err')),
      );
    }
  }

  Future<void> _attachFileToComposer() async {
    try {
      final path = await NativeFileDialog.pickFile(
        dialogTitle: 'Attach Text or Code File',
      );
      if (path == null) return;
      final file = File(path);
      if (!file.existsSync()) return;
      final stat = await file.stat();
      if (stat.size > 256 * 1024) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('File too large to attach (> 256 KB).'),
          ),
        );
        return;
      }
      final text = await file.readAsString();
      final name = file.uri.pathSegments.last;
      final cur = _composerController.text;
      final snippet = '```$name\n${text.trimRight()}\n```\n';
      _composerController.text = cur.isEmpty ? snippet : '$cur\n$snippet';
      _composerController.selection = TextSelection.fromPosition(
        TextPosition(offset: _composerController.text.length),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Attach failed: $err')),
      );
    }
  }

  Future<void> _decideApproval(
    _PendingApproval req,
    ApiApprovalChoice choice,
  ) async {
    await widget.backend.respondToolApproval(req.callId, choice);
    if (!mounted) return;
    setState(() => _pendingApproval = null);
  }

  void _cycleActionMode() {
    final next = switch (_mode) {
      ApiAgentMode.plan => ApiAgentMode.build,
      ApiAgentMode.build => ApiAgentMode.plan,
      ApiAgentMode.chat => ApiAgentMode.plan,
    };
    _changeMode(next);
  }

  void _onSearchChanged(String raw) {
    _searchDebounce?.cancel();
    final q = raw.trim();
    if (q.isEmpty) {
      setState(() {
        _searchHits = const [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    _searchDebounce = Timer(const Duration(milliseconds: 220), () async {
      try {
        final hits = await widget.backend.searchTranscript(q);
        if (!mounted) return;
        setState(() {
          _searchHits = hits;
          _searching = false;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() => _searching = false);
      }
    });
  }

  void _handleAgentEvent(ApiAgentEvent event, {required int streamingIdx}) {
    // Coalesce high-frequency streaming text/reasoning tokens so the UI renders smoothly
    // at ~22 fps without flickering partial markdown or thrashing layout during tool calls.
    final isDelta = event.maybeWhen(
      textDelta: (delta) {
        _firstTokenMs ??= _turnWatch.elapsedMilliseconds;
        _streamedChars += delta.length;
        _pendingStreamIdx = streamingIdx;
        _pendingTextDelta.write(delta);
        _scheduleStreamFlush();
        return true;
      },
      reasoningDelta: (delta) {
        _firstTokenMs ??= _turnWatch.elapsedMilliseconds;
        _streamedChars += delta.length;
        _pendingStreamIdx = streamingIdx;
        _pendingReasoningDelta.write(delta);
        _scheduleStreamFlush();
        return true;
      },
      orElse: () => false,
    );
    if (isDelta) return;

    setState(() {
      _flushStreamNow();
      event.when(
        status: (msg) => _statusLine = msg,
        faceState: (state) => _faceState = state,
        userSaved: (seq, content, createdAt) {
          if (streamingIdx > 0 && _messages.length >= streamingIdx) {
            final updated = List<ChatMessageViewData>.from(_messages);
            updated[streamingIdx - 1] =
                updated[streamingIdx - 1].copyWith(seq: seq);
            _messages = updated;
          }
        },
        compactingStarted: () {
          _isCompacting = true;
          _statusLine = 'Summarizing chat…';
          _faceState = ApiRobotHeadState.working;
        },
        compactionCreated: (compaction) {
          _isCompacting = false;
          _compactions = [..._compactions, compaction];
        },
        budgetUpdated: (report) {
          _budgetReport = report;
        },
        toolCallStarted: (callId, toolName, argsJson) {
          _liveTools = [
            ..._liveTools,
            _ActiveToolState(
              callId: callId,
              toolName: toolName,
              argsJson: argsJson,
            ),
          ];
        },
        toolApprovalRequired:
            (callId, toolName, summary, argsJson, diffPreview) {
          _showPreviewTab = false;
          _pendingApproval = _PendingApproval(
            callId: callId,
            toolName: toolName,
            summary: summary,
            argsJson: argsJson,
            diffPreview: diffPreview,
          );
          _scrollToBottom(force: true);
        },
        toolCallFinished: (callId, toolName, ok, output, diffPreview, seq) {
          _pendingApproval = null;
          final idx = _liveTools.indexWhere((t) => t.callId == callId);
          final updated = _ActiveToolState(
            callId: callId,
            toolName: toolName,
            argsJson: idx >= 0 ? _liveTools[idx].argsJson : '',
            output: output,
            diffPreview: diffPreview,
            isRunning: false,
            ok: ok,
          );
          if (idx >= 0) {
            final copy = List<_ActiveToolState>.from(_liveTools);
            copy[idx] = updated;
            _liveTools = copy;
          } else {
            _liveTools = [..._liveTools, updated];
          }
        },
        textDelta: (delta) {
          _firstTokenMs ??= _turnWatch.elapsedMilliseconds;
          _streamedChars += delta.length;
          _speechPulseSeq++;
          _updateTelemetry();
          if (streamingIdx >= 0 && _messages.length > streamingIdx) {
            final updated = List<ChatMessageViewData>.from(_messages);
            final cur = updated[streamingIdx];
            updated[streamingIdx] = cur.copyWith(
              content: cur.content + delta,
            );
            _messages = updated;
          }
        },
        reasoningDelta: (delta) {
          _firstTokenMs ??= _turnWatch.elapsedMilliseconds;
          _streamedChars += delta.length;
          _speechPulseSeq++;
          _updateTelemetry();
          if (streamingIdx >= 0 && _messages.length > streamingIdx) {
            final updated = List<ChatMessageViewData>.from(_messages);
            final cur = updated[streamingIdx];
            updated[streamingIdx] = cur.copyWith(
              reasoning: (cur.reasoning ?? '') + delta,
            );
            _messages = updated;
          }
        },
        usage: (promptTokens, completionTokens) {
          _lastCompletionTokens = completionTokens;
          _updateTelemetry(finalTokens: completionTokens);
        },
        assistantSaved: (seq) {
          if (streamingIdx >= 0 && _messages.length > streamingIdx) {
            final updated = List<ChatMessageViewData>.from(_messages);
            updated[streamingIdx] = updated[streamingIdx].copyWith(
              seq: seq,
              isStreaming: false,
              tokenEstimate: _lastCompletionTokens,
            );
            _messages = updated;
          }
        },
        error: (msg) {
          final isOpenRouterAuth = (_profile?.baseUrl.toLowerCase().contains('openrouter.ai') ?? false) &&
              msg.contains('401') &&
              (msg.toLowerCase().contains('cookie auth') ||
                  msg.toLowerCase().contains('missing authentication') ||
                  (_profile?.apiKey.trim().isEmpty ?? true));
          final displayMsg = isOpenRouterAuth
              ? 'OpenRouter needs a free API key. Sign in at https://openrouter.ai and create one at https://openrouter.ai/keys, then paste it in Provider Settings (top-right model button). Or switch to a local server like Ollama / LM Studio.\n\nDetails: $msg'
              : msg;
          _statusLine = isOpenRouterAuth
              ? 'OpenRouter API key required — openrouter.ai/keys'
              : msg;
          _faceState = ApiRobotHeadState.error;
          _isStreaming = false;
          _isCompacting = false;
          if (streamingIdx >= 0 && _messages.length > streamingIdx) {
            final updated = List<ChatMessageViewData>.from(_messages);
            final cur = updated[streamingIdx];
            updated[streamingIdx] = cur.copyWith(
              content: cur.content.isEmpty
                  ? 'Error: $displayMsg'
                  : '${cur.content}\n\n[Error: $displayMsg]',
              isStreaming: false,
            );
            _messages = updated;
          }
        },
        done: () {
          _turnWatch.stop();
          _updateTelemetry(finalTokens: _lastCompletionTokens > 0 ? _lastCompletionTokens : null);
          _isStreaming = false;
          _isCompacting = false;
          if (streamingIdx >= 0 && _messages.length > streamingIdx) {
            final updated = List<ChatMessageViewData>.from(_messages);
            updated[streamingIdx] =
                updated[streamingIdx].copyWith(isStreaming: false);
            _messages = updated;
            final completed = updated[streamingIdx];
            final detected = PreviewDocument.detectFromMessage(
              completed.content,
              seq: completed.seq,
            );
            if (detected != null) {
              _previewDoc = detected;
              // Never yank local agent runs or pending approval prompts away from Chat!
              if (_autoPreview &&
                  detected.autoSwitch &&
                  _pendingApproval == null &&
                  _liveTools.isEmpty &&
                  _mode == ApiAgentMode.chat) {
                _showPreviewTab = true;
              }
            }
            if (_tts.autoSpeak && completed.content.trim().isNotEmpty) {
              unawaited(
                _tts.speak(
                  completed.content,
                  messageKey: 'msg_${completed.seq ?? completed.hashCode}',
                ),
              );
            }
          }
        },
      );
    });
  }

  Future<void> _indexEmbeddings() async {
    if (_indexing) return;
    setState(() => _indexing = true);
    try {
      final count = await widget.backend.indexMissingEmbeddings();
      final total = await widget.backend.getEmbeddingCount();
      if (!mounted) return;
      setState(() => _indexing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            count == 0
                ? 'Memory index up to date ($total embedded).'
                : 'Indexed $count new message(s) ($total total).',
          ),
        ),
      );
    } catch (err) {
      if (!mounted) return;
      setState(() => _indexing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Embedding index failed: $err')),
      );
    }
  }

  void _updateTelemetry({int? finalTokens}) {
    final elapsedMs = _turnWatch.elapsedMilliseconds;
    final ttftMs = _firstTokenMs;
    if (ttftMs == null) {
      _telemetryLabel = null;
      return;
    }
    final genSec = ((elapsedMs - ttftMs).clamp(50, 3600000)) / 1000.0;
    final tok = finalTokens ?? (_streamedChars / 4.0).round();
    final tps = tok / genSec;
    final ttftSec = ttftMs / 1000.0;
    _telemetryLabel =
        'TTFT ${ttftSec.toStringAsFixed(2)}s • ${tps.toStringAsFixed(1)} tok/s';
  }

  Future<void> _send() async {
    if (_isStreaming || _isCompacting) return;
    final text = _composerController.text.trim();
    final sid = _activeSessionId;
    if (text.isEmpty || sid == null) return;

    if (text.toLowerCase() == '/compact') {
      _composerController.clear();
      await _compactNow();
      return;
    }

    await _tts.stop();
    _composerController.clear();
    _turnWatch
      ..reset()
      ..start();
    _firstTokenMs = null;
    _streamedChars = 0;
    _lastCompletionTokens = 0;
    _telemetryLabel = null;
    final attachedImages = List<ApiImageAttachment>.from(_pendingImages);
    final bubbleImages = attachedImages
        .map(
          (a) => ChatImageViewData(
            mime: a.mime,
            dataBase64: a.dataBase64,
            name: a.name,
          ),
        )
        .toList();
    final streamingIdx = _messages.length + 1;
    final userLocalKey = 'opt_${_nextLocalMsgKey++}';
    final assistantLocalKey = 'opt_${_nextLocalMsgKey++}';
    setState(() {
      _pendingImages = const [];
      _pendingImageBytesCache.clear();
      _isStreaming = true;
      _liveTools = const [];
      _pendingApproval = null;
      _faceState = ApiRobotHeadState.thinking;
      _statusLine = 'Sending…';
      _messages = [
        ..._messages,
        ChatMessageViewData(
          localKey: userLocalKey,
          role: 'user',
          content: text,
          images: bubbleImages,
        ),
        ChatMessageViewData(
          localKey: assistantLocalKey,
          role: 'assistant',
          content: '',
          isStreaming: true,
        ),
      ];
    });
    _scrollToBottom();

    await _streamSub?.cancel();
    final stream = attachedImages.isEmpty
        ? widget.backend.sendMessage(sid, text)
        : widget.backend.sendMessageWithImages(sid, text, attachedImages);
    _streamSub = stream.listen(
      (event) {
        if (!mounted) return;
        _handleAgentEvent(event, streamingIdx: streamingIdx);
      },
      onError: (Object err) {
        if (!mounted) return;
        setState(() {
          _isStreaming = false;
          _isCompacting = false;
          _faceState = ApiRobotHeadState.error;
          _statusLine = 'Error: $err';
        });
      },
      onDone: () {
        if (!mounted) return;
        _refreshSessions(selectId: sid);
        _refreshBudgetAndCompactions(sid);
        setState(() {
          _isStreaming = false;
          _isCompacting = false;
        });
      },
    );
  }

  Future<void> _cancel() async {
    await widget.backend.cancelGeneration();
  }

  Future<void> _openAppSettings({int initialTab = 0}) async {
    await showDialog<void>(
      context: context,
      builder: (_) => AppSettingsDialog(
        backend: widget.backend,
        chatFontSize: _chatFontSize,
        onFontSizeChanged: _setChatFontSize,
        autoPreview: _autoPreview,
        onAutoPreviewChanged: _setAutoPreview,
        onOpenPermissionRules: _openPermissionRulesDialog,
        onOpenTts: _openTtsDialog,
        initialTab: initialTab,
      ),
    );
  }

  Future<void> _openExternalUrl(String url) async {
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

  Future<void> _maybeShowOpenRouterOnboarding(ApiProviderProfile profile) async {
    final isOpenRouter = profile.baseUrl.toLowerCase().contains('openrouter.ai');
    if (!isOpenRouter || profile.apiKey.trim().isNotEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final portable = await PortablePaths.loadPortableSettings();
    final hidden = (portable['artoo.hide_openrouter_tip'] as bool?) ??
        prefs.getBool('artoo.hide_openrouter_tip') ??
        false;
    if (hidden || !mounted) return;

    var dontShowAgain = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final p = ctx.palette;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => Dialog(
            backgroundColor: Colors.transparent,
            child: StyledSurface(
              width: 480,
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.key_outlined, color: p.accentB, size: 22),
                      const SizedBox(width: 8),
                      Text(
                        'Get Started with OpenRouter Free',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: p.onSurface,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Artoo defaults to OpenRouter\'s free router (openrouter/free).\n\n'
                    '1. Sign in at openrouter.ai\n'
                    '2. Create a free API key at openrouter.ai/keys\n'
                    '3. Paste the key into Provider Settings\n\n'
                    'Prefer offline? You can also switch Provider Settings to Ollama, LM Studio, or llama.cpp with no API key.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.48,
                      color: p.onSurface.withValues(alpha: 0.85),
                    ),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: dontShowAgain,
                    onChanged: (v) =>
                        setDialogState(() => dontShowAgain = v ?? false),
                    title: Text(
                      'Do not show this again',
                      style: TextStyle(fontSize: 12, color: p.onSurface),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () =>
                            _openExternalUrl('https://openrouter.ai/keys'),
                        icon: const Icon(Icons.open_in_new_rounded, size: 15),
                        label: const Text('openrouter.ai/keys'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          unawaited(_openSettings());
                        },
                        icon: const Icon(Icons.tune_rounded, size: 15),
                        label: const Text('Provider Settings'),
                      ),
                      StyledButton(
                        label: 'Got it',
                        icon: Icons.check,
                        compact: true,
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (dontShowAgain) {
      await prefs.setBool('artoo.hide_openrouter_tip', true);
      await PortablePaths.savePortableSetting(
        'artoo.hide_openrouter_tip',
        true,
      );
    }
  }

  Future<void> _openSettings() async {
    final initial = _profile ??
        const ApiProviderProfile(
          id: 'default',
          name: 'OpenRouter (Free)',
          baseUrl: 'https://openrouter.ai/api/v1',
          apiKey: '',
          model: 'openrouter/free',
          contextWindowTokens: 128000,
          maxOutputTokens: 4096,
          temperature: 0.7,
        );
    final updated = await showDialog<ApiProviderProfile>(
      context: context,
      builder: (_) => ProviderSettingsDialog(
        backend: widget.backend,
        initial: initial,
      ),
    );
    final profiles = await widget.backend.listProviderProfiles();
    if (!mounted) return;
    setState(() {
      if (profiles.isNotEmpty) {
        _profiles = profiles;
      }
      if (updated != null) {
        _profile = updated;
        _statusLine = 'Provider: ${updated.name} (${updated.model})';
      }
    });
    if (updated != null && _activeSessionId != null) {
      await _refreshBudgetAndCompactions(_activeSessionId!);
    }
  }

  Future<void> _switchProfile(String profileId) async {
    if (profileId == '__manage__') {
      await _openSettings();
      return;
    }
    try {
      final active = await widget.backend.setActiveProviderProfile(profileId);
      final profiles = await widget.backend.listProviderProfiles();
      if (!mounted) return;
      setState(() {
        _profile = active;
        _profiles = profiles.isEmpty ? [active] : profiles;
        _statusLine = 'Provider: ${active.name} (${active.model})';
      });
      if (_activeSessionId != null) {
        await _refreshBudgetAndCompactions(_activeSessionId!);
      }
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to switch profile: $err')),
      );
    }
  }

  Future<void> _createOrEditProject({ArtooProject? existing}) async {
    final result = await showDialog<({String name, String folderPath})>(
      context: context,
      builder: (_) => ProjectEditDialog(existing: existing),
    );
    if (result == null) return;
    if (existing == null) {
      await _projects.createProject(
        name: result.name,
        folderPath: result.folderPath,
      );
    } else {
      await _projects.updateProject(
        id: existing.id,
        name: result.name,
        folderPath: result.folderPath,
      );
    }
  }

  Future<void> _moveSessionToProject(ApiSession s, String? projectId) async {
    await _projects.assignSessionToProject(s.id, projectId);
    if (projectId != null) {
      final proj = _projects.projects.where((p) => p.id == projectId).firstOrNull;
      if (proj != null && proj.folderPath.isNotEmpty) {
        await widget.backend.setSessionWorkspace(s.id, proj.folderPath);
        if (_activeSessionId == s.id) {
          final rules =
              await widget.backend.getWorkspaceRulesInfo(proj.folderPath);
          if (mounted) {
            setState(() {
              _workspacePath = proj.folderPath;
              _workspaceRulesInfo = rules;
            });
          }
        }
        await _refreshSessions(selectId: _activeSessionId);
      }
    }
  }

  Future<void> _exportSpecificSession(
    ApiSession session, {
    required bool markdown,
  }) async {
    final data = markdown
        ? await widget.backend.exportSessionMarkdown(session.id)
        : await widget.backend.exportSessionJson(session.id);
    final ext = markdown ? 'md' : 'json';
    final fileName = '${slugifyExportName(session.title)}.$ext';
    try {
      final saved = await NativeFileDialog.saveFile(
        dialogTitle:
            markdown ? 'Export Chat Markdown' : 'Export Chat JSON',
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(data)),
      );
      if (saved != null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exported to ${saved.toFilePath()}')),
        );
        return;
      }
    } catch (_) {}
    await Clipboard.setData(ClipboardData(text: data));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          markdown
              ? 'Copied "${session.title}" Markdown to clipboard'
              : 'Copied "${session.title}" JSON to clipboard',
        ),
      ),
    );
  }

  Future<void> _exportProject(
    ArtooProject project, {
    required bool markdown,
  }) async {
    final members = _sessions
        .where((s) => project.sessionIds.contains(s.id))
        .toList();
    if (members.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No chats in this project yet.')),
      );
      return;
    }
    final ext = markdown ? 'md' : 'json';
    final String payload;
    if (markdown) {
      final buf = StringBuffer()
        ..writeln('# Project: ${project.name}')
        ..writeln();
      if (project.folderPath.isNotEmpty) {
        buf.writeln('**Folder:** `${project.folderPath}`\n');
      }
      for (final s in members) {
        buf
          ..writeln('---')
          ..writeln()
          ..writeln(await widget.backend.exportSessionMarkdown(s.id))
          ..writeln();
      }
      payload = buf.toString();
    } else {
      final exportedSessions = <dynamic>[];
      for (final s in members) {
        final raw = await widget.backend.exportSessionJson(s.id);
        try {
          exportedSessions.add(jsonDecode(raw));
        } catch (_) {
          exportedSessions.add({'id': s.id, 'title': s.title, 'raw': raw});
        }
      }
      payload = const JsonEncoder.withIndent('  ').convert({
        'project': project.toJson(),
        'exportedAt': DateTime.now().toUtc().toIso8601String(),
        'sessions': exportedSessions,
      });
    }
    final fileName = 'project-${slugifyExportName(project.name)}.$ext';
    try {
      final saved = await NativeFileDialog.saveFile(
        dialogTitle:
            markdown ? 'Export Project Markdown' : 'Export Project JSON',
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(payload)),
      );
      if (saved != null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exported project to ${saved.toFilePath()}')),
        );
        return;
      }
    } catch (_) {}
    await Clipboard.setData(ClipboardData(text: payload));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied project "${project.name}" .$ext to clipboard'),
      ),
    );
  }

  Future<void> _exportSession({required bool markdown}) async {
    final sid = _activeSessionId;
    if (sid == null) return;
    final active = _sessions.where((s) => s.id == sid).firstOrNull;
    if (active != null) {
      await _exportSpecificSession(active, markdown: markdown);
      return;
    }
    final data = markdown
        ? await widget.backend.exportSessionMarkdown(sid)
        : await widget.backend.exportSessionJson(sid);
    final ext = markdown ? 'md' : 'json';
    try {
      final saved = await NativeFileDialog.saveFile(
        dialogTitle: markdown ? 'Export Session Markdown' : 'Export Session JSON',
        fileName: 'artoo-session.$ext',
        bytes: Uint8List.fromList(utf8.encode(data)),
      );
      if (saved != null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved session to ${saved.toFilePath()}')),
        );
        return;
      }
    } catch (_) {
      // Fall back to clipboard if save dialog isn't available.
    }
    await Clipboard.setData(ClipboardData(text: data));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          markdown
              ? 'Copied session Markdown to clipboard'
              : 'Copied session JSON snapshot to clipboard',
        ),
      ),
    );
  }

  Future<void> _importSessionDialog() async {
    String? json;
    try {
      final path = await NativeFileDialog.pickFile(
        dialogTitle: 'Import Session JSON',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (path != null) {
        json = await File(path).readAsString();
      }
    } catch (_) {
      json = null;
    }

    if (json == null) {
      if (!mounted) return;
      final ctrl = TextEditingController();
      json = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Import Session JSON'),
          content: SizedBox(
            width: 440,
            child: TextField(
              controller: ctrl,
              minLines: 6,
              maxLines: 12,
              decoration: const InputDecoration(
                hintText: 'Paste exported Artoo JSON snapshot…',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(ctrl.text),
              child: const Text('Import'),
            ),
          ],
        ),
      );
      ctrl.dispose();
    }

    if (json == null || json.trim().isEmpty) return;
    try {
      final imported = await widget.backend.importSessionJson(json);
      await _refreshSessions(selectId: imported.id);
      await _selectSession(imported);
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Import failed: $err')),
      );
    }
  }

  Future<void> _setChatFontSize(double size) async {
    final next = size.clamp(11.0, 24.0);
    setState(() => _chatFontSize = next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('artoo.chat_font_size', next);
    await PortablePaths.savePortableSetting('artoo.chat_font_size', next);
  }

  Future<void> _setAutoPreview(bool enabled) async {
    setState(() => _autoPreview = enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('artoo.auto_preview', enabled);
    await PortablePaths.savePortableSetting('artoo.auto_preview', enabled);
  }

  void _openMessagePreview(ChatMessageViewData msg) {
    final detected = PreviewDocument.detectFromMessage(msg.content, seq: msg.seq) ??
        PreviewDocument(
          title: 'Document${msg.seq != null ? ' (#${msg.seq})' : ''}',
          kind: PreviewKind.markdown,
          content: msg.content,
          sourceSeq: msg.seq,
        );
    setState(() {
      _previewDoc = detected;
      _showPreviewTab = true;
    });
  }

  Future<void> _persistFacePrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('artoo.face_shape', _faceShape.name);
    await prefs.setBool('artoo.face_antenna', _faceAntenna);
    await prefs.setBool('artoo.face_shadow', _faceShadow);
  }

  void _setFaceShape(RobotHeadShape shape) {
    setState(() => _faceShape = shape);
    _persistFacePrefs();
  }

  Future<void> _openStressBuster() async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (_) => _StressBusterDialog(
        initialState: mapApiFaceState(_faceState),
        initialShape: _faceShape,
        initialAntenna: _faceAntenna,
        initialShadow: _faceShadow,
        onShapeChanged: _setFaceShape,
        onAntennaChanged: (v) {
          setState(() => _faceAntenna = v);
          _persistFacePrefs();
        },
        onShadowChanged: (v) {
          setState(() => _faceShadow = v);
          _persistFacePrefs();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (!_checkedInitialWidth) {
      _checkedInitialWidth = true;
      final w = MediaQuery.sizeOf(context).width;
      if (w > 0 && w < 1100) {
        _showLeftSidebar = false;
      }
      if (w > 0 && w < 900) {
        _showRightInspector = false;
      }
    }
    final isNarrow = MediaQuery.sizeOf(context).width < 900;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.tab, control: true):
            _cycleActionMode,
        const SingleActivator(LogicalKeyboardKey.backslash, control: true):
            _toggleFocusMode,
        const SingleActivator(
          LogicalKeyboardKey.keyM,
          control: true,
          shift: true,
        ): () => unawaited(_toggleMic()),
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _focusSearch,
        const SingleActivator(LogicalKeyboardKey.keyN, control: true):
            () => unawaited(_newSession()),
        const SingleActivator(LogicalKeyboardKey.escape): _handleEscape,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: StyledBackground(
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    _TopBar(
                      mode: _mode,
                      modelLabel: _profile?.model ?? 'Configure',
                      profiles: _profiles,
                      activeProfileId: _profile?.id,
                      onSwitchProfile: _switchProfile,
                      showMiniAvatar: !_showRightInspector,
                      faceState: mapApiFaceState(_faceState),
                      faceShape: _faceShape,
                      speechPulseSeq: _speechPulseSeq,
                      onOpenStressBuster: _openStressBuster,
                      onModeChanged: _changeMode,
                      onOpenSettings: _openSettings,
                      onOpenAppSettings: _openAppSettings,
                      onOpenAbout: () => _openAppSettings(initialTab: 3),
                      ttsSpeaking: _tts.isSpeaking,
                      ttsAutoSpeak: _tts.autoSpeak,
                      onOpenTts: _openTtsDialog,
                      onStopTts: () => _tts.stop(),
                      onToggleLeft: () => setState(() {
                        _showLeftSidebar = !_showLeftSidebar;
                        if (isNarrow && _showLeftSidebar) {
                          _showRightInspector = false;
                        }
                      }),
                      onToggleRight: () => setState(() {
                        _showRightInspector = !_showRightInspector;
                        if (isNarrow && _showRightInspector) {
                          _showLeftSidebar = false;
                        }
                      }),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: Row(
                        children: [
                          if (_showLeftSidebar) ...[
                            SizedBox(
                              width: 256,
                              child: StyledSurface(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            'Projects',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13.5,
                                              color: p.onSurface,
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'New Project (with folder)',
                                          style: IconButton.styleFrom(
                                            minimumSize: const Size(28, 28),
                                            padding: const EdgeInsets.all(4),
                                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          ),
                                          onPressed: () =>
                                              _createOrEditProject(),
                                          icon: const Icon(
                                            Icons.create_new_folder_outlined,
                                            size: 16,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Import JSON',
                                          style: IconButton.styleFrom(
                                            minimumSize: const Size(28, 28),
                                            padding: const EdgeInsets.all(4),
                                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          ),
                                          onPressed: _importSessionDialog,
                                          icon: const Icon(
                                            Icons.file_upload_outlined,
                                            size: 16,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'New Chat (Ctrl+N)',
                                          style: IconButton.styleFrom(
                                            minimumSize: const Size(28, 28),
                                            padding: const EdgeInsets.all(4),
                                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          ),
                                          onPressed: () => _newSession(),
                                          icon: const Icon(Icons.add, size: 17),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: TextField(
                                            controller: _searchController,
                                            focusNode: _searchFocusNode,
                                            onChanged: _onSearchChanged,
                                            decoration: InputDecoration(
                                              hintText:
                                                  'Search history… (Ctrl+K)',
                                              prefixIcon: Icon(
                                                Icons.search,
                                                size: 16,
                                                color: p.onSurface.withValues(
                                                  alpha: 0.6,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        IconButton(
                                          tooltip:
                                              'Index embeddings for hybrid search',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: _indexing
                                              ? null
                                              : _indexEmbeddings,
                                          icon: _indexing
                                              ? const SizedBox(
                                                  width: 14,
                                                  height: 14,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                  ),
                                                )
                                              : Icon(
                                                  Icons.hub_outlined,
                                                  size: 17,
                                                  color: p.accentB,
                                                ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Expanded(
                                      child: _searchController.text
                                              .trim()
                                              .isNotEmpty
                                          ? _buildSearchResults(p)
                                          : _buildSessionList(p),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            child: Column(
                              children: [
                                if (_mode != ApiAgentMode.chat) ...[
                                  StyledSurface(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 7,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.folder_open_outlined,
                                          size: 16,
                                          color: p.accentB,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            _workspacePath ??
                                                'No workspace selected (click Set)',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: p.onSurface.withValues(
                                                alpha: _workspacePath == null
                                                    ? 0.55
                                                    : 0.88,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 6,
                                            ),
                                            minimumSize: Size.zero,
                                            tapTargetSize:
                                                MaterialTapTargetSize.shrinkWrap,
                                          ),
                                          onPressed: _editWorkspacePath,
                                          child: const Text(
                                            'Set',
                                            style: TextStyle(fontSize: 11),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 9,
                                              vertical: 6,
                                            ),
                                            minimumSize: Size.zero,
                                            tapTargetSize:
                                                MaterialTapTargetSize.shrinkWrap,
                                          ),
                                          onPressed:
                                              _openPermissionRulesDialog,
                                          icon: const Icon(
                                            Icons.shield_outlined,
                                            size: 13,
                                          ),
                                          label: const Text(
                                            'Rules',
                                            style: TextStyle(fontSize: 11),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 9,
                                              vertical: 6,
                                            ),
                                            minimumSize: Size.zero,
                                            tapTargetSize:
                                                MaterialTapTargetSize.shrinkWrap,
                                          ),
                                          onPressed: _openMcpDialog,
                                          icon: const Icon(
                                            Icons.extension_outlined,
                                            size: 13,
                                          ),
                                          label: Text(
                                            _mcpToolCount > 0
                                                ? 'MCP ($_mcpToolCount)'
                                                : 'MCP',
                                            style:
                                                const TextStyle(fontSize: 11),
                                          ),
                                        ),
                                        if (_workspaceRulesInfo != null) ...[
                                          const SizedBox(width: 6),
                                          ActionChip(
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 4,
                                            ),
                                            avatar: Icon(
                                              Icons.rule_folder_outlined,
                                              size: 13,
                                              color: _loadWorkspaceRules
                                                  ? p.accentB
                                                  : p.onSurface.withValues(
                                                      alpha: 0.45,
                                                    ),
                                            ),
                                            label: Text(
                                              '${_workspaceRulesInfo!.fileName} (${_workspaceRulesInfo!.tokenCount}t)',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                decoration: _loadWorkspaceRules
                                                    ? null
                                                    : TextDecoration
                                                        .lineThrough,
                                              ),
                                            ),
                                            onPressed: _previewWorkspaceRules,
                                          ),
                                        ],
                                        if (_undoCount > 0) ...[
                                          const SizedBox(width: 6),
                                          OutlinedButton.icon(
                                            style: OutlinedButton.styleFrom(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 9,
                                                vertical: 6,
                                              ),
                                              minimumSize: Size.zero,
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                            onPressed: _undoLastEdit,
                                            icon: const Icon(
                                              Icons.undo_rounded,
                                              size: 13,
                                            ),
                                            label: Text(
                                              'Undo ($_undoCount)',
                                              style:
                                                  const TextStyle(fontSize: 11),
                                            ),
                                          ),
                                        ],
                                        if (_mode == ApiAgentMode.plan) ...[
                                          const SizedBox(width: 8),
                                          FilledButton.icon(
                                            style: FilledButton.styleFrom(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 6,
                                              ),
                                              minimumSize: Size.zero,
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                            onPressed: () =>
                                                _changeMode(ApiAgentMode.build),
                                            icon: const Icon(
                                              Icons.build_outlined,
                                              size: 13,
                                            ),
                                            label: const Text(
                                              'Switch to Build',
                                              style: TextStyle(fontSize: 11),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                ],
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Row(
                                    children: [
                                      SegmentedButton<bool>(
                                        style: const ButtonStyle(
                                          visualDensity: VisualDensity.compact,
                                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        segments: [
                                          const ButtonSegment(
                                            value: false,
                                            icon: Icon(Icons.chat_bubble_outline, size: 14),
                                            label: Text('Chat', style: TextStyle(fontSize: 11.5)),
                                          ),
                                          ButtonSegment(
                                            value: true,
                                            icon: const Icon(Icons.preview_outlined, size: 14),
                                            label: Text(
                                              _previewDoc != null
                                                  ? 'Preview •'
                                                  : 'Preview',
                                              style: const TextStyle(fontSize: 11.5),
                                            ),
                                          ),
                                        ],
                                        selected: {_showPreviewTab && _pendingApproval == null},
                                        onSelectionChanged: (s) =>
                                            setState(() => _showPreviewTab = s.first),
                                      ),
                                      const Spacer(),
                                      Text(
                                        'Text',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          color: p.onSurface.withValues(alpha: 0.7),
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      IconButton(
                                        tooltip: 'Smaller chat text',
                                        visualDensity: VisualDensity.compact,
                                        constraints: const BoxConstraints(),
                                        padding: const EdgeInsets.all(4),
                                        onPressed: () => _setChatFontSize(_chatFontSize - 1),
                                        icon: const Icon(Icons.text_decrease, size: 15),
                                      ),
                                      Text(
                                        '${_chatFontSize.round()}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: p.onSurface,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Larger chat text',
                                        visualDensity: VisualDensity.compact,
                                        constraints: const BoxConstraints(),
                                        padding: const EdgeInsets.all(4),
                                        onPressed: () => _setChatFontSize(_chatFontSize + 1),
                                        icon: const Icon(Icons.text_increase, size: 15),
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: IndexedStack(
                                    index: (_showPreviewTab && _pendingApproval == null) ? 1 : 0,
                                    children: [
                                      StyledSurface(
                                        variant: SurfaceVariant.inset,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 16,
                                          vertical: 12,
                                        ),
                                        child: _initializing
                                            ? const Center(
                                                child: CircularProgressIndicator(),
                                              )
                                            : _messages.isEmpty
                                                ? _EmptyChatPlaceholder(
                                                    model: _profile?.model ??
                                                        'openrouter/free',
                                                    baseUrl: _profile?.baseUrl ??
                                                        'https://openrouter.ai/api/v1',
                                                    showOpenRouterKeyHint: (_profile?.baseUrl.toLowerCase().contains('openrouter.ai') ?? false) &&
                                                        (_profile?.apiKey.trim().isEmpty ?? true),
                                                    onGetOpenRouterKey: () => _openExternalUrl('https://openrouter.ai/keys'),
                                                    onOpenSettings: _openSettings,
                                                  )
                                                : _buildChatList(),
                                      ),
                                      PreviewPane(
                                        document: _previewDoc,
                                        fontSize: _chatFontSize,
                                        autoPreview: _autoPreview,
                                        onAutoPreviewChanged: _setAutoPreview,
                                        onClose: () =>
                                            setState(() => _showPreviewTab = false),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!(_showPreviewTab && _pendingApproval == null)) ...[
                                const SizedBox(height: 12),
                                StyledSurface(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    8,
                                    10,
                                    8,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (_pendingImages.isNotEmpty) ...[
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: _pendingImages
                                              .asMap()
                                              .entries
                                              .map((entry) {
                                            final idx = entry.key;
                                            final img = entry.value;
                                            return Stack(
                                              children: [
                                                ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                  child: Image.memory(
                                                    _pendingImageBytesCache.putIfAbsent(
                                                      img.dataBase64,
                                                      () => base64Decode(img.dataBase64),
                                                    ),
                                                    width: 56,
                                                    height: 44,
                                                    fit: BoxFit.cover,
                                                    gaplessPlayback: true,
                                                  ),
                                                ),
                                                Positioned(
                                                  top: 1,
                                                  right: 1,
                                                  child: GestureDetector(
                                                    onTap: () => setState(() {
                                                      _pendingImageBytesCache.remove(img.dataBase64);
                                                      final copy =
                                                          List<ApiImageAttachment>.from(
                                                        _pendingImages,
                                                      )..removeAt(idx);
                                                      _pendingImages = copy;
                                                    }),
                                                    child: Container(
                                                      padding:
                                                          const EdgeInsets.all(
                                                        2,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: Colors.black
                                                            .withValues(
                                                          alpha: 0.72,
                                                        ),
                                                        shape: BoxShape.circle,
                                                      ),
                                                      child: const Icon(
                                                        Icons.close,
                                                        size: 11,
                                                        color: Colors.white,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            );
                                          }).toList(),
                                        ),
                                        const SizedBox(height: 6),
                                      ],
                                      Focus(
                                        onKeyEvent: (_, event) {
                                          if (event is KeyDownEvent &&
                                              event.logicalKey ==
                                                  LogicalKeyboardKey.enter &&
                                              !HardwareKeyboard
                                                  .instance.isShiftPressed) {
                                            _send();
                                            return KeyEventResult.handled;
                                          }
                                          return KeyEventResult.ignored;
                                        },
                                        child: TextField(
                                          controller: _composerController,
                                          keyboardType: TextInputType.multiline,
                                          textInputAction:
                                              TextInputAction.newline,
                                          minLines: 2,
                                          maxLines: 7,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            height: 1.4,
                                            color: p.onSurface,
                                          ),
                                          decoration: InputDecoration(
                                            hintText: _mode == ApiAgentMode.chat
                                                ? 'Message Artoo…'
                                                : _mode == ApiAgentMode.plan
                                                    ? 'Ask Artoo to explore and plan (read-only)…'
                                                    : 'Instruct Artoo to build and edit…',
                                            isDense: true,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                              horizontal: 4,
                                              vertical: 6,
                                            ),
                                            border: InputBorder.none,
                                            enabledBorder: InputBorder.none,
                                            focusedBorder: InputBorder.none,
                                            fillColor: Colors.transparent,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: SingleChildScrollView(
                                              scrollDirection: Axis.horizontal,
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                          IconButton(
                                            tooltip:
                                                'Attach text/code file (<=256 KB)',
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: const EdgeInsets.all(4),
                                            constraints: const BoxConstraints(),
                                            onPressed: _attachFileToComposer,
                                            icon: Icon(
                                              Icons.attach_file_rounded,
                                              size: 16,
                                              color: p.onSurface.withValues(
                                                alpha: 0.72,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          IconButton(
                                            tooltip:
                                                'Attach image for vision models (<=4 MB)',
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: const EdgeInsets.all(4),
                                            constraints: const BoxConstraints(),
                                            onPressed: _attachImageToComposer,
                                            icon: Icon(
                                              Icons.image_outlined,
                                              size: 16,
                                              color: p.onSurface.withValues(
                                                alpha: 0.72,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          PopupMenuButton<String>(
                                            tooltip: 'Dedicated Agent & Skill Memory',
                                            onSelected: _selectAgentFromMenu,
                                            itemBuilder: (_) => [
                                              PopupMenuItem(
                                                value: '__none__',
                                                child: Row(
                                                  children: [
                                                    const Expanded(
                                                      child: Text(
                                                        'No dedicated agent',
                                                        style: TextStyle(fontSize: 12.5),
                                                      ),
                                                    ),
                                                    if (_activeAgentId == null)
                                                      const Icon(Icons.check, size: 14),
                                                  ],
                                                ),
                                              ),
                                              for (final agent in _agents)
                                                PopupMenuItem(
                                                  value: agent.id,
                                                  child: Row(
                                                    children: [
                                                      Expanded(
                                                        child: Text(
                                                          agent.name,
                                                          style: const TextStyle(fontSize: 12.5),
                                                        ),
                                                      ),
                                                      Text(
                                                        '~${agent.tokenCount}t',
                                                        style: TextStyle(
                                                          fontSize: 10.5,
                                                          color: p.onSurface.withValues(alpha: 0.5),
                                                        ),
                                                      ),
                                                      if (agent.id == _activeAgentId) ...[
                                                        const SizedBox(width: 6),
                                                        const Icon(Icons.check, size: 14),
                                                      ],
                                                    ],
                                                  ),
                                                ),
                                              const PopupMenuDivider(),
                                              const PopupMenuItem(
                                                value: '__learn__',
                                                child: Row(
                                                  children: [
                                                    Icon(Icons.auto_stories_outlined, size: 14),
                                                    SizedBox(width: 8),
                                                    Text('Learn from chat (/learn)', style: TextStyle(fontSize: 12.5)),
                                                  ],
                                                ),
                                              ),
                                              const PopupMenuItem(
                                                value: '__manage__',
                                                child: Row(
                                                  children: [
                                                    Icon(Icons.smart_toy_outlined, size: 14),
                                                    SizedBox(width: 8),
                                                    Text('Manage Agents…', style: TextStyle(fontSize: 12.5)),
                                                  ],
                                                ),
                                              ),
                                            ],
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: _activeAgentId != null
                                                    ? p.accentB.withValues(alpha: 0.18)
                                                    : p.onSurface.withValues(alpha: 0.06),
                                                borderRadius: BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: _activeAgentId != null
                                                      ? p.accentB.withValues(alpha: 0.55)
                                                      : p.onSurface.withValues(alpha: 0.1),
                                                ),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons.smart_toy_outlined,
                                                    size: 13,
                                                    color: p.accentB,
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Text(
                                                    _activeAgentId == null
                                                        ? 'Agent'
                                                        : _agents
                                                            .firstWhere(
                                                              (a) => a.id == _activeAgentId,
                                                              orElse: () => const ApiAgentProfile(
                                                                id: '',
                                                                name: 'Agent',
                                                                description: '',
                                                                systemPrompt: '',
                                                                skillMemory: '',
                                                                tokenCount: 0,
                                                                defaultMode: 'build',
                                                                allowedMcpIds: [],
                                                                faceShape: 'rectangle',
                                                                updatedAt: 0,
                                                              ),
                                                            )
                                                            .name,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w600,
                                                      color: _activeAgentId != null
                                                          ? p.accentB
                                                          : p.onSurface.withValues(alpha: 0.85),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          if (_presets.isNotEmpty)
                                            PopupMenuButton<String>(
                                              tooltip: 'System prompt preset',
                                              onSelected: _selectPromptPreset,
                                              itemBuilder: (_) => [
                                                for (final preset in _presets)
                                                  PopupMenuItem(
                                                    value: preset.id,
                                                    child: Row(
                                                      children: [
                                                        Expanded(
                                                          child: Text(
                                                            preset.name,
                                                            style:
                                                                const TextStyle(
                                                              fontSize: 12.5,
                                                            ),
                                                          ),
                                                        ),
                                                        Text(
                                                          '${preset.tokenCount}t',
                                                          style: TextStyle(
                                                            fontSize: 10.5,
                                                            color: p.onSurface
                                                                .withValues(
                                                              alpha: 0.5,
                                                            ),
                                                          ),
                                                        ),
                                                        if (preset.id ==
                                                            _activePresetId) ...[
                                                          const SizedBox(
                                                            width: 6,
                                                          ),
                                                          const Icon(
                                                            Icons.check,
                                                            size: 14,
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                  ),
                                              ],
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 4,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: p.onSurface.withValues(
                                                    alpha: 0.06,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                  border: Border.all(
                                                    color:
                                                        p.onSurface.withValues(
                                                      alpha: 0.1,
                                                    ),
                                                  ),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      Icons.psychology_outlined,
                                                      size: 13,
                                                      color: p.accentB,
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Text(
                                                      _presets
                                                          .firstWhere(
                                                            (pr) =>
                                                                pr.id ==
                                                                _activePresetId,
                                                            orElse: () =>
                                                                _presets.first,
                                                          )
                                                          .name,
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: p.onSurface
                                                            .withValues(
                                                          alpha: 0.85,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          const SizedBox(width: 6),
                                          InkWell(
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            onTap: () => _tts.savePrefs(
                                              autoSpeak: !_tts.autoSpeak,
                                            ),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: _tts.autoSpeak
                                                    ? p.accentB.withValues(
                                                        alpha: 0.18,
                                                      )
                                                    : p.onSurface.withValues(
                                                        alpha: 0.06,
                                                      ),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: _tts.autoSpeak
                                                      ? p.accentB.withValues(
                                                          alpha: 0.55,
                                                        )
                                                      : p.onSurface.withValues(
                                                          alpha: 0.1,
                                                        ),
                                                ),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    _tts.autoSpeak
                                                        ? Icons.volume_up_rounded
                                                        : Icons.volume_off_outlined,
                                                    size: 13,
                                                    color: _tts.autoSpeak
                                                        ? p.accentB
                                                        : p.onSurface.withValues(
                                                            alpha: 0.65,
                                                          ),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Text(
                                                    'Auto-speak',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: _tts.autoSpeak
                                                          ? p.accentB
                                                          : p.onSurface
                                                              .withValues(
                                                              alpha: 0.78,
                                                            ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            'Enter send • Shift+Enter newline • /compact • /learn',
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              color: p.onSurface.withValues(
                                                alpha: 0.45,
                                              ),
                                            ),
                                          ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          if (!_isStreaming) ...[
                                            if (_stt.isRecording)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  right: 2,
                                                ),
                                                child: Text(
                                                  _formatRecTime(_recSeconds),
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                    color: Colors.redAccent,
                                                  ),
                                                ),
                                              ),
                                            Tooltip(
                                              message: _stt.isRecording
                                                  ? 'Stop & transcribe (Ctrl+Shift+M / Esc)'
                                                  : _stt.isTranscribing
                                                      ? 'Transcribing offline…'
                                                      : _stt.isReady
                                                          ? 'Voice input ready (Ctrl+Shift+M)'
                                                          : 'Voice input (TinyASR setup needed)',
                                              child: Stack(
                                                clipBehavior: Clip.none,
                                                children: [
                                                  IconButton(
                                                    onPressed:
                                                        _stt.isTranscribing
                                                            ? null
                                                            : _toggleMic,
                                                    icon: Icon(
                                                      _stt.isRecording
                                                          ? Icons
                                                              .stop_circle_outlined
                                                          : _stt.isTranscribing
                                                              ? Icons
                                                                  .hourglass_top_rounded
                                                              : Icons
                                                                  .mic_none_rounded,
                                                      size: 20,
                                                      color: _stt.isRecording
                                                          ? Colors.redAccent
                                                          : null,
                                                    ),
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                  ),
                                                  if (_stt.isReady &&
                                                      !_stt.isRecording &&
                                                      !_stt.isTranscribing)
                                                    Positioned(
                                                      right: 7,
                                                      top: 7,
                                                      child: Container(
                                                        width: 6,
                                                        height: 6,
                                                        decoration:
                                                            const BoxDecoration(
                                                          color: Colors
                                                              .greenAccent,
                                                          shape:
                                                              BoxShape.circle,
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                          ],
                                          if (_isStreaming)
                                            StyledButton(
                                              label: 'Stop',
                                              icon: Icons.stop_rounded,
                                              compact: true,
                                              onPressed: _cancel,
                                            )
                                          else
                                            StyledButton(
                                              label: 'Send',
                                              icon: Icons.arrow_upward_rounded,
                                              compact: true,
                                              onPressed: _send,
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                ],
                              ],
                            ),
                          ),
                          if (_showRightInspector) ...[
                            const SizedBox(width: 12),
                            SizedBox(
                              width: 272,
                              child: Column(
                                children: [
                                  StyledSurface(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Tooltip(
                                          message:
                                              'Click to hop & spin • Double-click to maximize',
                                          child: RobotHeadWidget(
                                            state: mapApiFaceState(_faceState),
                                            shape: _faceShape,
                                            size: 132,
                                            antenna: _faceAntenna,
                                            floorShadow: _faceShadow,
                                            speechPulseSeq: _speechPulseSeq,
                                            onDoubleTap: _openStressBuster,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _statusLine,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: p.onSurface.withValues(
                                              alpha: 0.65,
                                            ),
                                          ),
                                        ),
                                        if (_telemetryLabel != null) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            _telemetryLabel!,
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              fontFamily: 'monospace',
                                              color: p.accentB.withValues(
                                                alpha: 0.85,
                                              ),
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 4,
                                          runSpacing: 4,
                                          alignment: WrapAlignment.center,
                                          children: [
                                            for (final s
                                                in RobotHeadShape.values)
                                              ChoiceChip(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                labelPadding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 4,
                                                ),
                                                label: Text(
                                                  switch (s) {
                                                    RobotHeadShape.rectangle =>
                                                      'Rect',
                                                    RobotHeadShape.square =>
                                                      'Square',
                                                    RobotHeadShape.circle =>
                                                      'Circle',
                                                    RobotHeadShape.hexagon =>
                                                      'Hex',
                                                  },
                                                  style: const TextStyle(
                                                    fontSize: 10,
                                                  ),
                                                ),
                                                selected: _faceShape == s,
                                                onSelected: (_) =>
                                                    _setFaceShape(s),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Expanded(
                                    child: StyledSurface(
                                      padding: const EdgeInsets.all(14),
                                      child: SingleChildScrollView(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            ContextBudgetPanel(
                                              report: _budgetReport,
                                              isCompacting: _isCompacting,
                                              onCompactNow: _compactNow,
                                              onInspectRequest:
                                                  _openRequestPreview,
                                              onTuneBudgets:
                                                  _openBudgetAndPromptDialog,
                                            ),
                                            const SizedBox(height: 10),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: [
                                                OutlinedButton.icon(
                                                  style:
                                                      OutlinedButton.styleFrom(
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 10,
                                                      vertical: 6,
                                                    ),
                                                    minimumSize: Size.zero,
                                                    tapTargetSize:
                                                        MaterialTapTargetSize
                                                            .shrinkWrap,
                                                  ),
                                                  onPressed: () =>
                                                      _exportSession(
                                                    markdown: false,
                                                  ),
                                                  icon: const Icon(
                                                    Icons.data_object,
                                                    size: 13,
                                                  ),
                                                  label: const Text(
                                                    'JSON',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                    ),
                                                  ),
                                                ),
                                                OutlinedButton.icon(
                                                  style:
                                                      OutlinedButton.styleFrom(
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 10,
                                                      vertical: 6,
                                                    ),
                                                    minimumSize: Size.zero,
                                                    tapTargetSize:
                                                        MaterialTapTargetSize
                                                            .shrinkWrap,
                                                  ),
                                                  onPressed: () =>
                                                      _exportSession(
                                                    markdown: true,
                                                  ),
                                                  icon: const Icon(
                                                    Icons.description_outlined,
                                                    size: 13,
                                                  ),
                                                  label: const Text(
                                                    'MD',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            if (_dbPath != null) ...[
                                              const SizedBox(height: 10),
                                              Text(
                                                _dbPath!,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 9.5,
                                                  color: p.onSurface.withValues(
                                                    alpha: 0.42,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  bool _hasPreviewForMessage(ChatMessageViewData m) {
    if (m.role != 'assistant' || m.isStreaming || m.content.isEmpty) {
      return false;
    }
    final cacheKey = m.localKey ?? 'seq_${m.seq ?? m.hashCode}';
    final len = m.content.length;
    final hash = m.content.hashCode;
    final hit = _previewDetectCache[cacheKey];
    if (hit != null && hit.length == len && hit.hash == hash) {
      return hit.hasPreview;
    }
    final hasPreview =
        PreviewDocument.detectFromMessage(m.content, seq: m.seq) != null;
    _previewDetectCache[cacheKey] = (
      length: len,
      hash: hash,
      hasPreview: hasPreview,
    );
    return hasPreview;
  }

  Widget _buildChatList() {
    final byEndSeq = <int, ApiCompaction>{};
    for (final c in _compactions) {
      byEndSeq[c.endSeq] = c;
    }

    final items = <Widget>[];
    final pendingToolGroup = <ToolActivityEntry>[];

    void flushToolGroup({bool isLive = false, String? groupKey}) {
      if (pendingToolGroup.isEmpty) return;
      // Keep a stable ToolActivityGroupCard key during live agent runs so rapid tool calls
      // never flip widget types or flicker the chat stream.
      items.add(
        RepaintBoundary(
          key: ValueKey(isLive ? 'live_tool_group' : 'tool_group_${groupKey ?? items.length}'),
          child: ToolActivityGroupCard(
            entries: List.of(pendingToolGroup),
          ),
        ),
      );
      pendingToolGroup.clear();
    }

    for (final m in _messages) {
      if (m.role == 'tool') {
        pendingToolGroup.add(
          ToolActivityEntry(
            toolName: 'tool_result (#${m.seq ?? '-'})',
            output: m.content,
            ok: !m.content.startsWith('ERROR:') &&
                !m.content.startsWith('DENIED:'),
          ),
        );
      } else {
        flushToolGroup(groupKey: '${m.localKey ?? m.seq ?? items.length}');
        final stableId = m.localKey ?? 'seq_${m.seq ?? m.hashCode}';
        final msgKey = 'msg_${m.seq ?? m.hashCode}';
        items.add(
          RepaintBoundary(
            key: ValueKey('bubble_$stableId'),
            child: MessageBubble(
              message: m,
              fontSize: _chatFontSize,
              onTogglePin: () => _togglePinMessage(m),
              onFork: () => _forkFromMessage(m),
              onEdit: m.role == 'user' ? () => _editAndRegenerate(m) : null,
              onRetry: m.role == 'assistant'
                  ? () => _retryAssistantMessage(m)
                  : null,
              isSpeaking: _tts.isSpeaking && _tts.activeKey == msgKey,
              onSpeak:
                  m.role == 'assistant' ? () => _toggleSpeakMessage(m) : null,
              onPreview: _hasPreviewForMessage(m)
                  ? () => _openMessagePreview(m)
                  : null,
            ),
          ),
        );
      }
      final seq = m.seq;
      if (seq != null && byEndSeq.containsKey(seq)) {
        flushToolGroup(groupKey: 'pre_comp_$seq');
        final comp = byEndSeq[seq]!;
        items.add(
          RepaintBoundary(
            key: ValueKey('comp_${comp.id}'),
            child: CompactionDivider(
              compaction: comp,
              onTap: () => _inspectCompaction(comp),
            ),
          ),
        );
      }
    }

    for (final t in _liveTools) {
      pendingToolGroup.add(
        ToolActivityEntry(
          toolName: t.toolName,
          argsJson: t.argsJson,
          output: t.output,
          diffPreview: t.diffPreview,
          isRunning: t.isRunning,
          ok: t.ok,
        ),
      );
    }
    flushToolGroup(isLive: true);

    if (_pendingApproval != null) {
      final req = _pendingApproval!;
      items.add(
        ToolApprovalCard(
          callId: req.callId,
          toolName: req.toolName,
          summary: req.summary,
          argsJson: req.argsJson,
          diffPreview: req.diffPreview,
          onDecision: (choice) => _decideApproval(req, choice),
        ),
      );
    }

    if (_isCompacting) {
      items.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Center(
            child: Chip(
              avatar: const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              label: const Text(
                'Summarizing chat…',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ),
        ),
      );
    }

    return ListView.builder(
      key: const PageStorageKey('artoo_chat_list'),
      controller: _scrollController,
      itemCount: items.length,
      itemBuilder: (_, idx) => items[idx],
    );
  }

  Widget _buildSessionTile(ApiSession s, AppPalette p) {
    final selected = s.id == _activeSessionId;
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: selected
            ? p.accentA.withValues(alpha: 0.18)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: selected
            ? Border.all(color: p.accentA.withValues(alpha: 0.45))
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          dense: true,
          contentPadding: const EdgeInsets.only(left: 10, right: 2),
          title: Text(
            s.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: p.onSurface,
            ),
          ),
          subtitle: Text(
            '${s.mode.name.toUpperCase()} • ${s.messageCount} msg',
            style: TextStyle(
              fontSize: 10.5,
              color: p.onSurface.withValues(alpha: 0.52),
            ),
          ),
          onTap: () => _selectSession(s),
          trailing: PopupMenuButton<String>(
            tooltip: 'Chat actions',
            padding: EdgeInsets.zero,
            icon: Icon(
              Icons.more_vert,
              size: 15,
              color: p.onSurface.withValues(alpha: 0.52),
            ),
            onSelected: (val) async {
              if (val == 'rename') {
                await _renameSessionDialog(s);
              } else if (val == 'export_md') {
                await _exportSpecificSession(s, markdown: true);
              } else if (val == 'export_json') {
                await _exportSpecificSession(s, markdown: false);
              } else if (val == 'delete') {
                await _deleteSession(s);
              } else if (val == 'move:__none__') {
                await _moveSessionToProject(s, null);
              } else if (val.startsWith('move:')) {
                await _moveSessionToProject(s, val.substring(5));
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'rename', child: Text('Rename')),
              const PopupMenuItem(
                value: 'export_md',
                child: Text('Export Markdown (.md)'),
              ),
              const PopupMenuItem(
                value: 'export_json',
                child: Text('Export JSON (.json)'),
              ),
              if (_projects.projects.isNotEmpty) ...[
                const PopupMenuDivider(),
                const PopupMenuItem(
                  enabled: false,
                  child: Text('Move to project', style: TextStyle(fontSize: 11)),
                ),
                for (final proj in _projects.projects)
                  PopupMenuItem(
                    value: 'move:${proj.id}',
                    child: Text('📁 ${proj.name}'),
                  ),
                const PopupMenuItem(
                  value: 'move:__none__',
                  child: Text('Ungrouped'),
                ),
              ],
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSessionList(AppPalette p) {
    final projects = _projects.projects;
    if (projects.isEmpty) {
      return ListView.builder(
        itemCount: _sessions.length,
        itemBuilder: (_, idx) => _buildSessionTile(_sessions[idx], p),
      );
    }

    final groupedIds = <String>{};
    for (final proj in projects) {
      groupedIds.addAll(proj.sessionIds);
    }
    final ungrouped =
        _sessions.where((s) => !groupedIds.contains(s.id)).toList();

    return ListView(
      children: [
        for (final proj in projects) ...[
          Builder(
            builder: (_) {
              final members = _sessions
                  .where((s) => proj.sessionIds.contains(s.id))
                  .toList();
              final folderLabel = proj.folderPath.isEmpty
                  ? 'No folder set'
                  : proj.folderPath.split('/').where((s) => s.isNotEmpty).lastOrNull ??
                      proj.folderPath;
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  color: p.onSurface.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: p.onSurface.withValues(alpha: 0.08),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _projects.updateProject(
                        id: proj.id,
                        collapsed: !proj.collapsed,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              proj.collapsed
                                  ? Icons.chevron_right_rounded
                                  : Icons.expand_more_rounded,
                              size: 16,
                              color: p.onSurface.withValues(alpha: 0.7),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.folder_outlined,
                              size: 14,
                              color: p.accentB,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    proj.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: p.onSurface,
                                    ),
                                  ),
                                  Text(
                                    '$folderLabel • ${members.length}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      color:
                                          p.onSurface.withValues(alpha: 0.5),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'New chat in ${proj.name}',
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(),
                              padding: const EdgeInsets.all(3),
                              icon: const Icon(Icons.add, size: 15),
                              onPressed: () =>
                                  _newSession(projectId: proj.id),
                            ),
                            PopupMenuButton<String>(
                              tooltip: 'Project actions',
                              padding: EdgeInsets.zero,
                              icon: Icon(
                                Icons.more_horiz,
                                size: 15,
                                color: p.onSurface.withValues(alpha: 0.6),
                              ),
                              onSelected: (v) async {
                                if (v == 'edit') {
                                  await _createOrEditProject(existing: proj);
                                } else if (v == 'export_md') {
                                  await _exportProject(proj, markdown: true);
                                } else if (v == 'export_json') {
                                  await _exportProject(proj, markdown: false);
                                } else if (v == 'delete') {
                                  await _projects.deleteProject(proj.id);
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text('Edit name / folder'),
                                ),
                                PopupMenuItem(
                                  value: 'export_md',
                                  child: Text('Export project (.md)'),
                                ),
                                PopupMenuItem(
                                  value: 'export_json',
                                  child: Text('Export project (.json)'),
                                ),
                                PopupMenuDivider(),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Delete project (keep chats)'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (!proj.collapsed && members.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 0, 4, 4),
                        child: Column(
                          children: [
                            for (final s in members) _buildSessionTile(s, p),
                          ],
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
        if (ungrouped.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
            child: Text(
              'General',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: p.onSurface.withValues(alpha: 0.5),
              ),
            ),
          ),
          for (final s in ungrouped) _buildSessionTile(s, p),
        ],
      ],
    );
  }

  Widget _buildSearchResults(AppPalette p) {
    if (_searching) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_searchHits.isEmpty) {
      return Center(
        child: Text(
          'No matches',
          style: TextStyle(
            fontSize: 12,
            color: p.onSurface.withValues(alpha: 0.55),
          ),
        ),
      );
    }
    return ListView.builder(
      itemCount: _searchHits.length,
      itemBuilder: (_, idx) {
        final hit = _searchHits[idx];
        final badge = switch (hit.matchSource) {
          'hybrid' => 'HYBRID',
          'semantic' => 'VEC',
          _ => 'FTS',
        };
        final badgeColor = switch (hit.matchSource) {
          'hybrid' => context.semanticColors.success,
          'semantic' => p.accentA,
          _ => p.accentB,
        };
        return ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  '${hit.sessionTitle} • #${hit.seq}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: p.accentB,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ),
          subtitle: Text(
            hit.snippet,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: p.onSurface.withValues(alpha: 0.72),
            ),
          ),
          onTap: () {
            final match = _sessions.where((s) => s.id == hit.sessionId);
            if (match.isNotEmpty) {
              _selectSession(match.first);
            }
          },
        );
      },
    );
  }
}

class _TopBar extends StatelessWidget {
  final ApiAgentMode mode;
  final String modelLabel;
  final List<ApiProviderProfile> profiles;
  final String? activeProfileId;
  final ValueChanged<String> onSwitchProfile;
  final bool showMiniAvatar;
  final RobotFaceState faceState;
  final RobotHeadShape faceShape;
  final int speechPulseSeq;
  final VoidCallback onOpenStressBuster;
  final ValueChanged<ApiAgentMode> onModeChanged;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenAppSettings;
  final VoidCallback onOpenAbout;
  final bool ttsSpeaking;
  final bool ttsAutoSpeak;
  final VoidCallback onOpenTts;
  final VoidCallback onStopTts;
  final VoidCallback onToggleLeft;
  final VoidCallback onToggleRight;

  const _TopBar({
    required this.mode,
    required this.modelLabel,
    required this.profiles,
    required this.activeProfileId,
    required this.onSwitchProfile,
    required this.showMiniAvatar,
    required this.faceState,
    required this.faceShape,
    required this.speechPulseSeq,
    required this.onOpenStressBuster,
    required this.onModeChanged,
    required this.onOpenSettings,
    required this.onOpenAppSettings,
    required this.onOpenAbout,
    required this.ttsSpeaking,
    required this.ttsAutoSpeak,
    required this.onOpenTts,
    required this.onStopTts,
    required this.onToggleLeft,
    required this.onToggleRight,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isNarrow = MediaQuery.sizeOf(context).width < 900;
    final gap = isNarrow
        ? const SizedBox(width: 8)
        : const Spacer();
    final row = Row(
      children: [
          IconButton(
            tooltip: 'Toggle sessions sidebar',
            onPressed: onToggleLeft,
            icon: const Icon(Icons.menu),
          ),
          if (showMiniAvatar) ...[
            Tooltip(
              message: 'Click to hop • Double-click to maximize',
              child: RobotHeadWidget(
                state: faceState,
                shape: faceShape,
                size: 38,
                antenna: false,
                floorShadow: false,
                speechPulseSeq: speechPulseSeq,
                onDoubleTap: onOpenStressBuster,
              ),
            ),
            const SizedBox(width: 6),
          ] else
            const SizedBox(width: 4),
          Text(
            'Artoo',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 18,
              color: p.onSurface,
            ),
          ),
          gap,
          SegmentedButton<ApiAgentMode>(
            segments: const [
              ButtonSegment(value: ApiAgentMode.chat, label: Text('Chat')),
              ButtonSegment(value: ApiAgentMode.plan, label: Text('Plan')),
              ButtonSegment(value: ApiAgentMode.build, label: Text('Build')),
            ],
            selected: {mode},
            onSelectionChanged: (s) => onModeChanged(s.first),
          ),
          gap,
          if (profiles.length > 1)
            PopupMenuButton<String>(
              tooltip: 'Switch provider profile',
              onSelected: onSwitchProfile,
              itemBuilder: (_) => [
                for (final prof in profiles)
                  PopupMenuItem<String>(
                    value: prof.id,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                prof.name,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                prof.model,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: p.onSurface.withValues(alpha: 0.55),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (prof.id == activeProfileId)
                          const Icon(Icons.check, size: 15),
                      ],
                    ),
                  ),
                const PopupMenuDivider(),
                const PopupMenuItem<String>(
                  value: '__manage__',
                  child: Row(
                    children: [
                      Icon(Icons.tune, size: 15),
                      SizedBox(width: 8),
                      Text(
                        'Manage profiles…',
                        style: TextStyle(fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ],
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: p.onSurface.withValues(alpha: 0.28),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.tune, size: 15, color: p.accentB),
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 160),
                      child: Text(
                        modelLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: p.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.arrow_drop_down,
                      size: 16,
                      color: p.onSurface.withValues(alpha: 0.72),
                    ),
                  ],
                ),
              ),
            )
          else
            OutlinedButton.icon(
              onPressed: onOpenSettings,
              icon: const Icon(Icons.tune, size: 15),
              label: Text(
                modelLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          const SizedBox(width: 4),
          IconButton.outlined(
            tooltip: ttsSpeaking
                ? 'Stop speaking'
                : 'Local TTS settings${ttsAutoSpeak ? ' (auto-speak on)' : ''}',
            visualDensity: VisualDensity.compact,
            style: ttsSpeaking
                ? IconButton.styleFrom(
                    backgroundColor: p.accentB.withValues(alpha: 0.22),
                    side: BorderSide(color: p.accentB, width: 1.4),
                  )
                : null,
            onPressed: ttsSpeaking ? onStopTts : onOpenTts,
            icon: Icon(
              ttsSpeaking
                  ? Icons.stop_rounded
                  : ttsAutoSpeak
                      ? Icons.volume_up_rounded
                      : Icons.volume_up_outlined,
              size: 19,
              color: (ttsSpeaking || ttsAutoSpeak)
                  ? p.accentB
                  : p.onSurface.withValues(alpha: 0.9),
            ),
          ),
          const ThemeCycleButton(),
          const ThemeMenuButton(),
          IconButton(
            tooltip: 'About Artoo & hanudash.in',
            onPressed: onOpenAbout,
            icon: const Icon(Icons.info_outline),
          ),
          IconButton(
            tooltip: 'Settings (Font size, Tools, Skills, Folders & About)',
            onPressed: onOpenAppSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
          IconButton(
            tooltip: 'Toggle agent & context panel',
            onPressed: onToggleRight,
            icon: const Icon(Icons.view_sidebar_outlined),
          ),
        ],
      );
    return StyledSurface(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: isNarrow
          ? SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: row,
            )
          : row,
    );
  }
}

class _StressBusterDialog extends StatefulWidget {
  final RobotFaceState initialState;
  final RobotHeadShape initialShape;
  final bool initialAntenna;
  final bool initialShadow;
  final ValueChanged<RobotHeadShape> onShapeChanged;
  final ValueChanged<bool> onAntennaChanged;
  final ValueChanged<bool> onShadowChanged;

  const _StressBusterDialog({
    required this.initialState,
    required this.initialShape,
    required this.initialAntenna,
    required this.initialShadow,
    required this.onShapeChanged,
    required this.onAntennaChanged,
    required this.onShadowChanged,
  });

  @override
  State<_StressBusterDialog> createState() => _StressBusterDialogState();
}

class _StressBusterDialogState extends State<_StressBusterDialog> {
  late RobotFaceState _state;
  late RobotHeadShape _shape;
  late bool _antenna;
  late bool _shadow;
  RobotTrick _trick = RobotTrick.none;
  int _pokeCount = 0;

  @override
  void initState() {
    super.initState();
    _state = widget.initialState;
    _shape = widget.initialShape;
    _antenna = widget.initialAntenna;
    _shadow = widget.initialShadow;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final size = MediaQuery.sizeOf(context);
    final headSize = (size.shortestSide * 0.48).clamp(210.0, 380.0);

    return Dialog.fullscreen(
      backgroundColor: Colors.transparent,
      child: StyledBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Row(
                  children: [
                    const GradientTitle('Artoo Stress Buster', size: 22),
                    const SizedBox(width: 10),
                    if (_pokeCount > 0)
                      Text(
                        '$_pokeCount boop${_pokeCount == 1 ? '' : 's'}',
                        style: TextStyle(
                          fontSize: 12,
                          color: p.accentB,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    const Spacer(),
                    Text(
                      'Double-click background or head to return',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: p.onSurface.withValues(alpha: 0.55),
                      ),
                    ),
                    const SizedBox(width: 10),
                    IconButton.outlined(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.fullscreen_exit_rounded),
                    ),
                  ],
                ),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onDoubleTap: () => Navigator.of(context).pop(),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: RobotTrickStage(
                          state: _state,
                          shape: _shape,
                          headSize: headSize,
                          antenna: _antenna,
                          floorShadow: _shadow,
                          trick: _trick,
                          onPoke: () => setState(() => _pokeCount++),
                          onDoubleTap: () => Navigator.of(context).pop(),
                        ),
                      ),
                    ),
                  ),
                ),
                StyledSurface(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final tr in RobotTrick.values)
                            ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              avatar: Icon(tr.icon, size: 14),
                              label: Text(
                                tr.label,
                                style: const TextStyle(fontSize: 11),
                              ),
                              selected: _trick == tr,
                              onSelected: (_) => setState(() => _trick = tr),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final st in RobotFaceState.values)
                            ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                st.name,
                                style: const TextStyle(fontSize: 11),
                              ),
                              selected: _state == st,
                              onSelected: (_) => setState(() => _state = st),
                            ),
                          const SizedBox(width: 6),
                          for (final sh in RobotHeadShape.values)
                            ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                switch (sh) {
                                  RobotHeadShape.rectangle => 'Rect',
                                  RobotHeadShape.square => 'Square',
                                  RobotHeadShape.circle => 'Circle',
                                  RobotHeadShape.hexagon => 'Hex',
                                },
                                style: const TextStyle(fontSize: 11),
                              ),
                              selected: _shape == sh,
                              onSelected: (_) {
                                setState(() => _shape = sh);
                                widget.onShapeChanged(sh);
                              },
                            ),
                          FilterChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text(
                              'Antenna',
                              style: TextStyle(fontSize: 11),
                            ),
                            selected: _antenna,
                            onSelected: (v) {
                              setState(() => _antenna = v);
                              widget.onAntennaChanged(v);
                            },
                          ),
                          FilterChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text(
                              'Shadow',
                              style: TextStyle(fontSize: 11),
                            ),
                            selected: _shadow,
                            onSelected: (v) {
                              setState(() => _shadow = v);
                              widget.onShadowChanged(v);
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyChatPlaceholder extends StatelessWidget {
  final String model;
  final String baseUrl;
  final bool showOpenRouterKeyHint;
  final VoidCallback onGetOpenRouterKey;
  final VoidCallback onOpenSettings;

  const _EmptyChatPlaceholder({
    required this.model,
    required this.baseUrl,
    required this.showOpenRouterKeyHint,
    required this.onGetOpenRouterKey,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const GradientTitle('Artoo', size: 36),
            const SizedBox(height: 8),
            Text(
              'Model: $model\n$baseUrl',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: p.onSurface.withValues(alpha: 0.68),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (showOpenRouterKeyHint)
                  OutlinedButton.icon(
                    onPressed: onGetOpenRouterKey,
                    icon: const Icon(Icons.key_outlined, size: 16),
                    label: const Text('Get Free OpenRouter Key'),
                  ),
                OutlinedButton.icon(
                  onPressed: onOpenSettings,
                  icon: const Icon(Icons.settings_outlined, size: 16),
                  label: const Text('Configure Provider / Endpoint'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
