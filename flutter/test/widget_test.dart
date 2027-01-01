import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:artoo/app/app_shell.dart';
import 'package:artoo/core/artoo_backend.dart';
import 'package:artoo/features/preview/preview_pane.dart';
import 'package:artoo/features/projects/project_store.dart';
import 'package:artoo/features/voice/local_tts_service.dart';
import 'package:artoo/src/rust/api.dart';
import 'package:artoo/themes/app_themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBackend implements ArtooBackend {
  final List<ApiSession> _sessions = [];
  final Map<String, List<ApiMessage>> _messages = {};
  final Map<String, List<ApiCompaction>> _compactions = {};
  ApiContextBudgetConfig _budgetConfig = const ApiContextBudgetConfig(
    systemShare: 0.12,
    toolsShare: 0.10,
    memoryShare: 0.10,
    summaryShare: 0.15,
    tailShare: 0.48,
    safetyMarginShare: 0.05,
    compactionThreshold: 0.85,
    minVerbatimMessages: 2,
  );
  final List<ApiPromptPreset> _presets = [
    const ApiPromptPreset(
      id: 'default',
      name: 'Default Assistant',
      content: 'You are Artoo.',
      tokenCount: 5,
      updatedAt: 1,
    ),
    const ApiPromptPreset(
      id: 'coder',
      name: 'Systems Architect',
      content: 'Favor idiomatic Rust.',
      tokenCount: 6,
      updatedAt: 1,
    ),
  ];
  String _systemPrompt = 'You are Artoo.';
  String _pinnedMemory = '';
  ApiProviderProfile _profile = const ApiProviderProfile(
    id: 'default',
    name: 'Mock',
    baseUrl: 'http://127.0.0.1:11434/v1',
    apiKey: '',
    model: 'mock-model',
    contextWindowTokens: 16384,
    maxOutputTokens: 2048,
    temperature: 0.5,
  );

  @override
  Future<String> initEngine() async => ':memory:';

  @override
  Future<String> engineVersion() async => 'test';

  @override
  Future<ApiSession> createSession({
    String? title,
    required ApiAgentMode mode,
    String? workspacePath,
  }) async {
    final s = ApiSession(
      id: 's-${_sessions.length + 1}',
      title: title ?? 'New Chat',
      mode: mode,
      workspacePath: workspacePath,
      messageCount: 0,
      createdAt: 1,
      updatedAt: 1,
    );
    _sessions.insert(0, s);
    _messages[s.id] = [];
    _compactions[s.id] = [];
    return s;
  }

  @override
  Future<List<ApiSession>> listSessions() async => List.of(_sessions);

  @override
  Future<void> renameSession(String sessionId, String title) async {}

  @override
  Future<void> setSessionMode(String sessionId, ApiAgentMode mode) async {
    final i = _sessions.indexWhere((s) => s.id == sessionId);
    if (i >= 0) {
      final old = _sessions[i];
      _sessions[i] = ApiSession(
        id: old.id,
        title: old.title,
        mode: mode,
        workspacePath: old.workspacePath,
        messageCount: old.messageCount,
        createdAt: old.createdAt,
        updatedAt: old.updatedAt,
      );
    }
  }

  String? _lastApprovalCallId;
  ApiApprovalChoice? _lastApprovalChoice;
  List<ApiPermissionRule> _rules = const [];
  bool _jsonFallback = false;

  @override
  Future<List<ApiPermissionRule>> getPermissionRules() async =>
      List.of(_rules);

  @override
  Future<void> savePermissionRules(List<ApiPermissionRule> rules) async {
    _rules = List.of(rules);
  }

  @override
  Future<bool> getJsonToolFallback() async => _jsonFallback;

  @override
  Future<void> setJsonToolFallback(bool enabled) async {
    _jsonFallback = enabled;
  }

  @override
  Future<int> getUndoCount(String sessionId) async => 0;

  @override
  Future<String> undoLastFileEdit(String sessionId) async => 'Undone';

  @override
  Future<void> setSessionWorkspace(
    String sessionId,
    String? workspacePath,
  ) async {
    final i = _sessions.indexWhere((s) => s.id == sessionId);
    if (i >= 0) {
      final old = _sessions[i];
      _sessions[i] = ApiSession(
        id: old.id,
        title: old.title,
        mode: old.mode,
        workspacePath: workspacePath,
        messageCount: old.messageCount,
        createdAt: old.createdAt,
        updatedAt: old.updatedAt,
      );
    }
  }

  @override
  Future<void> setSessionSystemPrompt(
    String sessionId,
    String? presetId,
  ) async {
    final i = _sessions.indexWhere((s) => s.id == sessionId);
    if (i >= 0) {
      final old = _sessions[i];
      _sessions[i] = ApiSession(
        id: old.id,
        title: old.title,
        mode: old.mode,
        workspacePath: old.workspacePath,
        systemPromptId: presetId,
        messageCount: old.messageCount,
        createdAt: old.createdAt,
        updatedAt: old.updatedAt,
      );
    }
  }

  @override
  Future<List<ApiPromptPreset>> listPromptPresets() async => List.of(_presets);

  @override
  Future<ApiPromptPreset> savePromptPreset({
    String? id,
    required String name,
    required String content,
  }) async {
    final pid = id ?? 'p-${_presets.length + 1}';
    final preset = ApiPromptPreset(
      id: pid,
      name: name,
      content: content,
      tokenCount: 5,
      updatedAt: 2,
    );
    _presets.removeWhere((p) => p.id == pid);
    _presets.add(preset);
    return preset;
  }

  @override
  Future<void> deletePromptPreset(String presetId) async {
    _presets.removeWhere((p) => p.id == presetId);
  }

  @override
  Future<bool> respondToolApproval(
    String callId,
    ApiApprovalChoice choice, {
    String? feedback,
  }) async {
    _lastApprovalCallId = callId;
    _lastApprovalChoice = choice;
    return true;
  }

  @override
  Future<void> deleteSession(String sessionId) async {
    _sessions.removeWhere((s) => s.id == sessionId);
    _messages.remove(sessionId);
    _compactions.remove(sessionId);
  }

  @override
  Future<void> setMessagePinned(
    String sessionId,
    int seq,
    bool pinned,
  ) async {
    final list = _messages[sessionId];
    if (list == null) return;
    final i = list.indexWhere((m) => m.seq == seq);
    if (i >= 0) {
      final old = list[i];
      list[i] = ApiMessage(
        seq: old.seq,
        sessionId: old.sessionId,
        role: old.role,
        content: old.content,
        reasoningContent: old.reasoningContent,
        tokenEstimate: old.tokenEstimate,
        pinned: pinned,
        createdAt: old.createdAt,
      );
    }
  }

  @override
  Future<ApiSession> forkSessionAt(
    String sessionId,
    int upToSeq, {
    String? newTitle,
  }) async {
    final forked = await createSession(
      title: newTitle ?? 'Fork #$upToSeq',
      mode: ApiAgentMode.chat,
    );
    final src = (_messages[sessionId] ?? const [])
        .where((m) => m.seq <= upToSeq)
        .toList();
    _messages[forked.id] = src;
    return forked;
  }

  @override
  Future<void> deleteMessagesFrom(String sessionId, int fromSeq) async {
    _messages[sessionId]?.removeWhere((m) => m.seq >= fromSeq);
    _compactions[sessionId]?.removeWhere((c) => c.endSeq >= fromSeq);
  }

  @override
  Future<List<ApiMessage>> listMessages(String sessionId) async =>
      List.of(_messages[sessionId] ?? []);

  @override
  Future<List<ApiCompaction>> listCompactions(String sessionId) async =>
      List.of(_compactions[sessionId] ?? []);

  @override
  Future<void> updateCompactionSummary(
    String compactionId,
    String summaryText,
  ) async {}

  @override
  Future<ApiContextBudgetReport> getContextBudget(String sessionId) async {
    final msgs = _messages[sessionId] ?? const [];
    final comps = _compactions[sessionId] ?? const [];
    final archived = comps.isEmpty ? 0 : comps.last.endSeq;
    final tail = msgs.where((m) => m.seq > archived).length;
    return ApiContextBudgetReport(
      totalContextWindow: 16384,
      reservedOutputTokens: 2048,
      safetyMarginTokens: 819,
      usableInputBudget: 13517,
      systemTokens: 80,
      toolsTokens: 0,
      memoryTokens: _pinnedMemory.isEmpty ? 0 : 12,
      summaryTokens: comps.isEmpty ? 0 : 25,
      tailTokens: tail * 10,
      currentTurnTokens: 0,
      systemCap: 1622,
      toolsCap: 1351,
      memoryCap: 1351,
      summaryCap: 2027,
      tailCap: 6488,
      memoryTruncated: false,
      totalUsedTokens: 80 + (comps.isEmpty ? 0 : 25) + tail * 10,
      fillRatio: (80 + tail * 10) / 13517,
      compactionThreshold: _budgetConfig.compactionThreshold,
      needsCompaction: false,
      calibrationFactor: 1.0,
      totalTranscriptMessages: msgs.length,
      sentVerbatimMessages: tail,
      compactedMessages: msgs.length - tail,
      activeCompactionEndSeq: comps.isEmpty ? null : comps.last.endSeq,
    );
  }

  @override
  Future<String> previewRequestJson(
    String sessionId, {
    String? draftUserText,
  }) async =>
      '{"model":"mock-model","messages":[]}';

  @override
  Future<ApiContextBudgetConfig> getBudgetConfig() async => _budgetConfig;

  @override
  Future<void> saveBudgetConfig(ApiContextBudgetConfig config) async {
    _budgetConfig = config;
  }

  @override
  Future<String> getBaseSystemPrompt() async => _systemPrompt;

  @override
  Future<void> saveBaseSystemPrompt(String prompt) async {
    _systemPrompt = prompt;
  }

  @override
  Future<String> getPinnedMemory() async => _pinnedMemory;

  @override
  Future<void> savePinnedMemory(String memory) async {
    _pinnedMemory = memory;
  }

  @override
  Stream<ApiAgentEvent> compactSession(String sessionId) async* {
    final msgs = _messages[sessionId] ?? [];
    final endSeq = msgs.isEmpty ? 1 : msgs.first.seq;
    yield const ApiAgentEvent.compactingStarted();
    final comp = ApiCompaction(
      id: 'c-1',
      sessionId: sessionId,
      startSeq: 1,
      endSeq: endSeq,
      summaryText: 'Summary of earlier turn',
      tokensBefore: 100,
      tokensAfter: 25,
      modelUsed: 'mock-model',
      createdAt: 3,
    );
    _compactions.putIfAbsent(sessionId, () => []).add(comp);
    yield ApiAgentEvent.compactionCreated(compaction: comp);
    yield ApiAgentEvent.budgetUpdated(
      report: await getContextBudget(sessionId),
    );
    yield const ApiAgentEvent.done();
  }

  @override
  Future<List<ApiSearchHit>> searchTranscript(
    String query, {
    String? sessionId,
  }) async =>
      const [];

  @override
  Future<int> indexMissingEmbeddings({String? sessionId}) async => 0;

  @override
  Future<int> getEmbeddingCount() async => 0;

  @override
  Future<String> exportSessionJson(String sessionId) async => '{}';

  @override
  Future<String> exportSessionMarkdown(String sessionId) async => '# chat';

  @override
  Future<ApiSession> importSessionJson(String json) =>
      createSession(title: 'Imported', mode: ApiAgentMode.chat);

  final List<ApiProviderProfile> _profiles = [
    const ApiProviderProfile(
      id: 'default',
      name: 'Mock',
      baseUrl: 'http://127.0.0.1:11434/v1',
      apiKey: '',
      model: 'mock-model',
      contextWindowTokens: 16384,
      maxOutputTokens: 2048,
      temperature: 0.5,
    ),
    const ApiProviderProfile(
      id: 'coder',
      name: 'Coder',
      baseUrl: 'http://127.0.0.1:11434/v1',
      apiKey: '',
      model: 'mock-coder',
      contextWindowTokens: 32768,
      maxOutputTokens: 4096,
      temperature: 0.2,
    ),
  ];
  final List<ApiMcpServerConfig> _mcpServers = [];
  ApiToolSettings _toolSettings = const ApiToolSettings(
    nativeToolCalling: true,
    autoApproveReads: true,
    autoApproveSafeShell: false,
    accessiblePaths: [],
  );

  @override
  Future<ApiToolSettings> getToolSettings() async => _toolSettings;

  @override
  Future<void> saveToolSettings(ApiToolSettings settings) async {
    _toolSettings = settings;
  }

  @override
  Future<ApiArtooPathsInfo> getArtooPathsInfo() async => const ApiArtooPathsInfo(
        dataDir: '/tmp/artoo_data',
        skillsDir: '/tmp/artoo_data/skills',
        dbPath: '/tmp/artoo_data/transcripts.db',
        skillFiles: ['README.md'],
      );

  final List<ApiAgentProfile> _agents = [
    const ApiAgentProfile(
      id: 'agent_coder',
      name: 'Coding Specialist',
      description: 'Builds and reviews code.',
      systemPrompt: 'Write clean code.',
      skillMemory: '',
      tokenCount: 4,
      defaultMode: 'build',
      allowedMcpIds: [],
      faceShape: 'hexagon',
      updatedAt: 1,
    ),
  ];
  final Map<String, String> _sessionAgents = {};
  bool _loadWorkspaceRules = true;

  @override
  Future<List<ApiAgentProfile>> listAgents() async => List.of(_agents);

  @override
  Future<ApiAgentProfile> saveAgent(ApiAgentProfile agent) async {
    final idx = _agents.indexWhere((a) => a.id == agent.id);
    if (idx >= 0) {
      _agents[idx] = agent;
    } else {
      _agents.add(agent);
    }
    return agent;
  }

  @override
  Future<void> deleteAgent(String agentId) async {
    _agents.removeWhere((a) => a.id == agentId);
    _sessionAgents.removeWhere((_, v) => v == agentId);
  }

  @override
  Future<String?> getSessionAgentId(String sessionId) async =>
      _sessionAgents[sessionId];

  @override
  Future<void> setSessionAgent(String sessionId, String? agentId) async {
    if (agentId == null || agentId.isEmpty) {
      _sessionAgents.remove(sessionId);
    } else {
      _sessionAgents[sessionId] = agentId;
    }
  }

  @override
  Future<List<ApiProviderProfile>> listProviderProfiles() async =>
      List.of(_profiles);

  @override
  Future<ApiProviderProfile> getActiveProviderProfile() async => _profile;

  @override
  Future<ApiProviderProfile> getProviderProfile(String profileId) async =>
      _profiles.firstWhere((p) => p.id == profileId, orElse: () => _profile);

  @override
  Future<ApiProviderProfile> setActiveProviderProfile(String profileId) async {
    _profile = await getProviderProfile(profileId);
    return _profile;
  }

  @override
  Future<void> deleteProviderProfile(String profileId) async {
    _profiles.removeWhere((p) => p.id == profileId);
  }

  @override
  Future<bool> saveProviderProfile(
    ApiProviderProfile profile, {
    bool setActive = true,
  }) async {
    final idx = _profiles.indexWhere((p) => p.id == profile.id);
    if (idx >= 0) {
      _profiles[idx] = profile;
    } else {
      _profiles.add(profile);
    }
    if (setActive) _profile = profile;
    return true;
  }

  @override
  Future<List<String>> fetchModels(ApiProviderProfile profile) async =>
      const ['mock-model', 'mock-coder'];

  @override
  Future<bool> getLoadWorkspaceRules() async => _loadWorkspaceRules;

  @override
  Future<void> setLoadWorkspaceRules(bool enabled) async {
    _loadWorkspaceRules = enabled;
  }

  @override
  Future<ApiWorkspaceRulesInfo?> getWorkspaceRulesInfo(
    String? workspacePath,
  ) async =>
      null;

  @override
  Future<List<ApiMcpServerConfig>> listMcpServers() async =>
      List.of(_mcpServers);

  @override
  Future<void> saveMcpServer(ApiMcpServerConfig server) async {
    final idx = _mcpServers.indexWhere((s) => s.id == server.id);
    if (idx >= 0) {
      _mcpServers[idx] = server;
    } else {
      _mcpServers.add(server);
    }
  }

  @override
  Future<void> deleteMcpServer(String serverId) async {
    _mcpServers.removeWhere((s) => s.id == serverId);
  }

  @override
  Future<ApiMcpServerStatus> refreshMcpServer(String serverId) async =>
      ApiMcpServerStatus(
        serverId: serverId,
        name: serverId,
        connected: false,
        toolCount: 0,
      );

  @override
  Future<List<ApiMcpServerStatus>> getMcpStatuses() async => const [];

  @override
  Future<List<ApiMcpToolInfo>> listMcpTools() async => const [];

  @override
  Future<List<ApiMessageImageRef>> listSessionImages(String sessionId) async =>
      const [];

  @override
  Stream<ApiAgentEvent> sendMessageWithImages(
    String sessionId,
    String userText,
    List<ApiImageAttachment> images,
  ) =>
      sendMessage(sessionId, userText);

  @override
  Stream<ApiAgentEvent> sendMessage(String sessionId, String userText) async* {
    final msgs = _messages.putIfAbsent(sessionId, () => []);
    final seq = msgs.length + 1;
    msgs.add(
      ApiMessage(
        seq: seq,
        sessionId: sessionId,
        role: 'user',
        content: userText,
        tokenEstimate: 5,
        pinned: false,
        createdAt: 1,
      ),
    );
    yield ApiAgentEvent.userSaved(seq: seq, content: userText, createdAt: 1);
    yield const ApiAgentEvent.faceState(state: ApiRobotHeadState.speaking);
    yield const ApiAgentEvent.textDelta(
      delta: '## Hello\n\n```rust\nfn main() {}\n```',
    );
    yield const ApiAgentEvent.usage(promptTokens: 40, completionTokens: 12);
    msgs.add(
      ApiMessage(
        seq: seq + 1,
        sessionId: sessionId,
        role: 'assistant',
        content: '## Hello\n\n```rust\nfn main() {}\n```',
        tokenEstimate: 12,
        pinned: false,
        createdAt: 2,
      ),
    );
    yield ApiAgentEvent.assistantSaved(seq: seq + 1);
    yield const ApiAgentEvent.done();
  }

  @override
  Future<bool> cancelGeneration() async => true;
}

void main() {
  test('stripMarkdownForSpeech removes code blocks and markdown noise', () {
    final out = stripMarkdownForSpeech(
      '## Hi!\nCheck **this** `code` and [docs](https://example.com).\n```rust\nfn main() {}\n```',
    );
    expect(out, 'Hi! Check this code and docs. code block.');
  });

  test('Supertonic 3 args default to sid 7 and Droid FX transforms PCM16 cleanly', () {
    final args = buildSupertonicArgs(
      modelDir: '/tmp/supertonic-3',
      sid: 7,
      speed: 1.0,
      outputWav: '/tmp/out.wav',
      text: 'नमस्ते आरटू',
    );
    expect(args, contains('--sid=7'));
    expect(args, contains('--supertonic-voice-style=/tmp/supertonic-3/voice.bin'));
    expect(args.last, 'नमस्ते आरटू');

    final chirp = generateDroidChirpPcm16(sampleRate: 22050, ascending: true);
    expect(chirp.lengthInBytes, greaterThan(4000));
    final fx = applyDroidFxToPcm16(chirp, sampleRate: 22050);
    expect(fx.lengthInBytes, chirp.lengthInBytes);

    // Build a minimal valid RIFF/WAVE header wrapping the chirp and verify parser.
    final wav = BytesBuilder()
      ..add('RIFF'.codeUnits)
      ..add((ByteData(4)..setUint32(0, 36 + chirp.lengthInBytes, Endian.little)).buffer.asUint8List())
      ..add('WAVEfmt '.codeUnits)
      ..add((ByteData(4)..setUint32(0, 16, Endian.little)).buffer.asUint8List())
      ..add((ByteData(2)..setUint16(0, 1, Endian.little)).buffer.asUint8List())
      ..add((ByteData(2)..setUint16(0, 1, Endian.little)).buffer.asUint8List())
      ..add((ByteData(4)..setUint32(0, 22050, Endian.little)).buffer.asUint8List())
      ..add((ByteData(4)..setUint32(0, 44100, Endian.little)).buffer.asUint8List())
      ..add((ByteData(2)..setUint16(0, 2, Endian.little)).buffer.asUint8List())
      ..add((ByteData(2)..setUint16(0, 16, Endian.little)).buffer.asUint8List())
      ..add('data'.codeUnits)
      ..add((ByteData(4)..setUint32(0, chirp.lengthInBytes, Endian.little)).buffer.asUint8List())
      ..add(chirp);
    final parsed = parseWavPcm16(wav.toBytes());
    expect(parsed, isNotNull);
    expect(parsed!.$1, 22050);
    expect(parsed.$2.lengthInBytes, chirp.lengthInBytes);
  });

  test('ProjectStore persists projects, folder paths, and chat assignments', () async {
    SharedPreferences.setMockInitialValues({});
    final store = ProjectStore();
    await store.load();
    final proj = await store.createProject(
      name: 'Sample Project',
      folderPath: '/home/user/projects/sample-app',
    );
    await store.assignSessionToProject('s-1', proj.id);
    await store.assignSessionToProject('s-2', proj.id);
    expect(store.projectForSession('s-1')?.id, proj.id);
    expect(slugifyExportName('hanuVerse VR: Day 1!'), 'hanuverse-vr-day-1');

    final reloaded = ProjectStore();
    await reloaded.load();
    expect(reloaded.projects.length, 1);
    expect(reloaded.projects.first.folderPath, '/home/user/projects/sample-app');
    expect(reloaded.projects.first.sessionIds, containsAll(['s-1', 's-2']));
  });

  test('Liquid Glass theme is default and Geru Folk stays available', () {
    expect(AppPalettes.all.first.id, 'liquid_glass');
    expect(AppPalettes.byId('missing-id').id, 'liquid_glass');
    final liquid = buildAppTheme(AppPalettes.liquidGlass);
    expect(liquid.extension<AppStyleTokens>()?.palette.id, 'liquid_glass');
    expect(liquid.textSelectionTheme.selectionColor, isNotNull);

    final geru = AppPalettes.byId('geru_folk');
    expect(geru.name, 'Geru Folk');
    expect(geru.kind, SurfaceKind.folk);
    final built = buildAppTheme(geru);
    expect(built.extension<AppStyleTokens>()?.palette.id, 'geru_folk');
    expect(built.textSelectionTheme.selectionColor, isNotNull);
  });

  test('LocalTtsService falls back when saved engine is unavailable', () {
    final tts = LocalTtsService();
    tts.engine = LocalTtsEngine.piperHi;
    tts.availableEngines = const [LocalTtsEngine.spdSay];
    expect(tts.resolveEngine('Hello world'), LocalTtsEngine.spdSay);
  });

  test('PreviewDocument detects HTML pages and substantial markdown', () {
    final htmlDoc = PreviewDocument.detectFromMessage(
      'Here you go:\n```html\n<!DOCTYPE html><html><body><h1>Hello</h1><p>World page preview test</p></body></html>\n```',
      seq: 3,
    );
    expect(htmlDoc, isNotNull);
    expect(htmlDoc!.kind, PreviewKind.html);

    final mdDoc = PreviewDocument.detectFromMessage(
      '# Architecture Overview\n\n${'This section explains the component layout in detail. ' * 10}',
      seq: 4,
    );
    expect(mdDoc, isNotNull);
    expect(mdDoc!.kind, PreviewKind.markdown);
  });

  testWidgets(
      'Artoo streams chat, compacts with wavy divider, and previews request',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final backend = _FakeBackend();

    await tester.pumpWidget(
      AppThemeScope(
        builder: (_, theme) => MaterialApp(
          theme: theme,
          home: AppShell(backend: backend),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.text('Plan'));
    await tester.pump(const Duration(milliseconds: 100));
    expect((await backend.listSessions()).first.mode, ApiAgentMode.plan);
    expect(find.text('Switch to Build'), findsOneWidget);

    await tester.tap(find.text('Switch to Build'));
    await tester.pump(const Duration(milliseconds: 100));
    expect((await backend.listSessions()).first.mode, ApiAgentMode.build);

    // Switch provider profile via top-bar dropdown.
    await tester.tap(find.text('mock-model'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Coder').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('mock-coder'), findsOneWidget);

    // Open MCP servers dialog from workspace bar.
    await tester.tap(find.text('MCP'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('MCP Tool Servers'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Switch RobotHead shape using original robot-heads shapes.
    expect(find.text('Rect'), findsOneWidget);
    expect(find.text('Square'), findsOneWidget);
    expect(find.text('Circle'), findsOneWidget);
    expect(find.text('Hex'), findsOneWidget);
    await tester.tap(find.text('Circle'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Hex'));
    await tester.pump(const Duration(milliseconds: 100));

    // Double-click the robot head card to open the Stress Buster dialog.
    final headFinder = find.byTooltip(
      'Click to hop & spin • Double-click to maximize',
    );
    await tester.tap(headFinder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(headFinder);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Artoo Stress Buster'), findsOneWidget);
    expect(find.text('Antenna'), findsOneWidget);
    expect(find.text('Shadow'), findsOneWidget);
    expect(find.text('Dance'), findsOneWidget);
    expect(find.text('Meditate'), findsOneWidget);
    expect(find.text('Cuteness'), findsOneWidget);
    expect(find.text('Flower Shower'), findsOneWidget);
    expect(find.text('Exercise'), findsOneWidget);
    expect(find.text('Pet Tricks'), findsOneWidget);

    // Cycle through a couple of tricks to verify limbs & particle FX render cleanly.
    await tester.tap(find.text('Dance'));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(find.text('Flower Shower'));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(find.text('Meditate'));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(find.text('Pet Tricks'));
    await tester.pump(const Duration(milliseconds: 120));

    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Artoo Stress Buster'), findsNothing);

    await tester.enterText(find.byType(TextField).last, 'Test message');
    await tester.tap(find.text('Send'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Test message'), findsOneWidget);
    expect(find.text('Hello'), findsOneWidget);
    expect(find.text('rust'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Read aloud'), findsOneWidget);
    expect(find.text('Auto-speak'), findsOneWidget);
    expect(find.textContaining('Shift+Enter newline'), findsOneWidget);
    expect(find.text('Default Assistant'), findsOneWidget);

    // Pin the first message.
    await tester.tap(find.byTooltip('Pin message (kept across compaction)').first);
    await tester.pump(const Duration(milliseconds: 100));
    expect((await backend.listMessages((await backend.listSessions()).first.id)).first.pinned, isTrue);

    await tester.tap(find.text('Compact'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('Chat summarized (#1–#1'), findsOneWidget);

    await tester.tap(find.text('Inspect'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Next Model Request Preview'), findsOneWidget);
    expect(backend._lastApprovalCallId, isNull);
    expect(backend._lastApprovalChoice, isNull);
  });
}
