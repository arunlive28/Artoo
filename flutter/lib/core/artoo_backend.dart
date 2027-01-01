import '../src/rust/api.dart' as rust;

abstract class ArtooBackend {
  Future<String> initEngine();
  Future<String> engineVersion();
  Future<rust.ApiSession> createSession({
    String? title,
    required rust.ApiAgentMode mode,
    String? workspacePath,
  });
  Future<List<rust.ApiSession>> listSessions();
  Future<void> renameSession(String sessionId, String title);
  Future<void> setSessionMode(String sessionId, rust.ApiAgentMode mode);
  Future<void> setSessionWorkspace(String sessionId, String? workspacePath);
  Future<void> setSessionSystemPrompt(String sessionId, String? presetId);
  Future<List<rust.ApiPromptPreset>> listPromptPresets();
  Future<rust.ApiPromptPreset> savePromptPreset({
    String? id,
    required String name,
    required String content,
  });
  Future<void> deletePromptPreset(String presetId);
  Future<bool> respondToolApproval(
    String callId,
    rust.ApiApprovalChoice choice, {
    String? feedback,
  });
  Future<List<rust.ApiPermissionRule>> getPermissionRules();
  Future<void> savePermissionRules(List<rust.ApiPermissionRule> rules);
  Future<bool> getJsonToolFallback();
  Future<void> setJsonToolFallback(bool enabled);
  Future<int> getUndoCount(String sessionId);
  Future<String> undoLastFileEdit(String sessionId);
  Future<void> deleteSession(String sessionId);
  Future<void> setMessagePinned(String sessionId, int seq, bool pinned);
  Future<rust.ApiSession> forkSessionAt(
    String sessionId,
    int upToSeq, {
    String? newTitle,
  });
  Future<void> deleteMessagesFrom(String sessionId, int fromSeq);
  Future<List<rust.ApiMessage>> listMessages(String sessionId);
  Future<List<rust.ApiCompaction>> listCompactions(String sessionId);
  Future<void> updateCompactionSummary(
    String compactionId,
    String summaryText,
  );
  Future<rust.ApiContextBudgetReport> getContextBudget(String sessionId);
  Future<String> previewRequestJson(
    String sessionId, {
    String? draftUserText,
  });
  Future<rust.ApiContextBudgetConfig> getBudgetConfig();
  Future<void> saveBudgetConfig(rust.ApiContextBudgetConfig config);
  Future<String> getBaseSystemPrompt();
  Future<void> saveBaseSystemPrompt(String prompt);
  Future<String> getPinnedMemory();
  Future<void> savePinnedMemory(String memory);
  Stream<rust.ApiAgentEvent> compactSession(String sessionId);
  Future<List<rust.ApiSearchHit>> searchTranscript(
    String query, {
    String? sessionId,
  });
  Future<int> indexMissingEmbeddings({String? sessionId});
  Future<int> getEmbeddingCount();
  Future<String> exportSessionJson(String sessionId);
  Future<String> exportSessionMarkdown(String sessionId);
  Future<rust.ApiSession> importSessionJson(String json);
  Future<List<rust.ApiProviderProfile>> listProviderProfiles();
  Future<rust.ApiProviderProfile> getActiveProviderProfile();
  Future<rust.ApiProviderProfile> getProviderProfile(String profileId);
  Future<rust.ApiProviderProfile> setActiveProviderProfile(String profileId);
  Future<void> deleteProviderProfile(String profileId);
  Future<bool> saveProviderProfile(
    rust.ApiProviderProfile profile, {
    bool setActive = true,
  });
  Future<List<String>> fetchModels(rust.ApiProviderProfile profile);
  Future<bool> getLoadWorkspaceRules();
  Future<void> setLoadWorkspaceRules(bool enabled);
  Future<rust.ApiWorkspaceRulesInfo?> getWorkspaceRulesInfo(
    String? workspacePath,
  );
  Future<rust.ApiToolSettings> getToolSettings();
  Future<void> saveToolSettings(rust.ApiToolSettings settings);
  Future<rust.ApiArtooPathsInfo> getArtooPathsInfo();
  Future<List<rust.ApiAgentProfile>> listAgents();
  Future<rust.ApiAgentProfile> saveAgent(rust.ApiAgentProfile agent);
  Future<void> deleteAgent(String agentId);
  Future<String?> getSessionAgentId(String sessionId);
  Future<void> setSessionAgent(String sessionId, String? agentId);
  Future<List<rust.ApiMcpServerConfig>> listMcpServers();
  Future<void> saveMcpServer(rust.ApiMcpServerConfig server);
  Future<void> deleteMcpServer(String serverId);
  Future<rust.ApiMcpServerStatus> refreshMcpServer(String serverId);
  Future<List<rust.ApiMcpServerStatus>> getMcpStatuses();
  Future<List<rust.ApiMcpToolInfo>> listMcpTools();
  Future<List<rust.ApiMessageImageRef>> listSessionImages(String sessionId);
  Stream<rust.ApiAgentEvent> sendMessage(String sessionId, String userText);
  Stream<rust.ApiAgentEvent> sendMessageWithImages(
    String sessionId,
    String userText,
    List<rust.ApiImageAttachment> images,
  );
  Future<bool> cancelGeneration();
}

class RustArtooBackend implements ArtooBackend {
  const RustArtooBackend();

  @override
  Future<String> initEngine() => rust.initEngine();

  @override
  Future<String> engineVersion() => rust.engineVersion();

  @override
  Future<rust.ApiSession> createSession({
    String? title,
    required rust.ApiAgentMode mode,
    String? workspacePath,
  }) =>
      rust.createSession(title: title, mode: mode, workspacePath: workspacePath);

  @override
  Future<List<rust.ApiSession>> listSessions() => rust.listSessions();

  @override
  Future<void> renameSession(String sessionId, String title) =>
      rust.renameSession(sessionId: sessionId, title: title);

  @override
  Future<void> setSessionMode(String sessionId, rust.ApiAgentMode mode) =>
      rust.setSessionMode(sessionId: sessionId, mode: mode);

  @override
  Future<void> setSessionWorkspace(String sessionId, String? workspacePath) =>
      rust.setSessionWorkspace(
        sessionId: sessionId,
        workspacePath: workspacePath,
      );

  @override
  Future<void> setSessionSystemPrompt(String sessionId, String? presetId) =>
      rust.setSessionSystemPrompt(
        sessionId: sessionId,
        presetId: presetId,
      );

  @override
  Future<List<rust.ApiPromptPreset>> listPromptPresets() =>
      rust.listPromptPresets();

  @override
  Future<rust.ApiPromptPreset> savePromptPreset({
    String? id,
    required String name,
    required String content,
  }) =>
      rust.savePromptPreset(id: id, name: name, content: content);

  @override
  Future<void> deletePromptPreset(String presetId) =>
      rust.deletePromptPreset(presetId: presetId);

  @override
  Future<bool> respondToolApproval(
    String callId,
    rust.ApiApprovalChoice choice, {
    String? feedback,
  }) =>
      rust.respondToolApproval(
        callId: callId,
        choice: choice,
        feedback: feedback,
      );

  @override
  Future<List<rust.ApiPermissionRule>> getPermissionRules() =>
      rust.getPermissionRules();

  @override
  Future<void> savePermissionRules(List<rust.ApiPermissionRule> rules) =>
      rust.savePermissionRules(rules: rules);

  @override
  Future<bool> getJsonToolFallback() => rust.getJsonToolFallback();

  @override
  Future<void> setJsonToolFallback(bool enabled) =>
      rust.setJsonToolFallback(enabled: enabled);

  @override
  Future<int> getUndoCount(String sessionId) =>
      rust.getUndoCount(sessionId: sessionId);

  @override
  Future<String> undoLastFileEdit(String sessionId) =>
      rust.undoLastFileEdit(sessionId: sessionId);

  @override
  Future<void> deleteSession(String sessionId) =>
      rust.deleteSession(sessionId: sessionId);

  @override
  Future<void> setMessagePinned(String sessionId, int seq, bool pinned) =>
      rust.setMessagePinned(sessionId: sessionId, seq: seq, pinned: pinned);

  @override
  Future<rust.ApiSession> forkSessionAt(
    String sessionId,
    int upToSeq, {
    String? newTitle,
  }) =>
      rust.forkSessionAt(
        sessionId: sessionId,
        upToSeq: upToSeq,
        newTitle: newTitle,
      );

  @override
  Future<void> deleteMessagesFrom(String sessionId, int fromSeq) =>
      rust.deleteMessagesFrom(sessionId: sessionId, fromSeq: fromSeq);

  @override
  Future<List<rust.ApiMessage>> listMessages(String sessionId) =>
      rust.listMessages(sessionId: sessionId);

  @override
  Future<List<rust.ApiCompaction>> listCompactions(String sessionId) =>
      rust.listCompactions(sessionId: sessionId);

  @override
  Future<void> updateCompactionSummary(
    String compactionId,
    String summaryText,
  ) =>
      rust.updateCompactionSummary(
        compactionId: compactionId,
        summaryText: summaryText,
      );

  @override
  Future<rust.ApiContextBudgetReport> getContextBudget(String sessionId) =>
      rust.getContextBudget(sessionId: sessionId);

  @override
  Future<String> previewRequestJson(
    String sessionId, {
    String? draftUserText,
  }) =>
      rust.previewRequestJson(
        sessionId: sessionId,
        draftUserText: draftUserText,
      );

  @override
  Future<rust.ApiContextBudgetConfig> getBudgetConfig() =>
      rust.getBudgetConfig();

  @override
  Future<void> saveBudgetConfig(rust.ApiContextBudgetConfig config) =>
      rust.saveBudgetConfig(config: config);

  @override
  Future<String> getBaseSystemPrompt() => rust.getBaseSystemPrompt();

  @override
  Future<void> saveBaseSystemPrompt(String prompt) =>
      rust.saveBaseSystemPrompt(prompt: prompt);

  @override
  Future<String> getPinnedMemory() => rust.getPinnedMemory();

  @override
  Future<void> savePinnedMemory(String memory) =>
      rust.savePinnedMemory(memory: memory);

  @override
  Stream<rust.ApiAgentEvent> compactSession(String sessionId) =>
      rust.compactSession(sessionId: sessionId);

  @override
  Future<List<rust.ApiSearchHit>> searchTranscript(
    String query, {
    String? sessionId,
  }) =>
      rust.searchTranscript(query: query, sessionId: sessionId, limit: 30);

  @override
  Future<int> indexMissingEmbeddings({String? sessionId}) =>
      rust.indexMissingEmbeddings(sessionId: sessionId);

  @override
  Future<int> getEmbeddingCount() => rust.getEmbeddingCount();

  @override
  Future<String> exportSessionJson(String sessionId) =>
      rust.exportSessionJson(sessionId: sessionId);

  @override
  Future<String> exportSessionMarkdown(String sessionId) =>
      rust.exportSessionMarkdown(sessionId: sessionId);

  @override
  Future<rust.ApiSession> importSessionJson(String json) =>
      rust.importSessionJson(json: json);

  @override
  Future<List<rust.ApiProviderProfile>> listProviderProfiles() =>
      rust.listProviderProfiles();

  @override
  Future<rust.ApiProviderProfile> getActiveProviderProfile() =>
      rust.getActiveProviderProfile();

  @override
  Future<rust.ApiProviderProfile> getProviderProfile(String profileId) =>
      rust.getProviderProfile(profileId: profileId);

  @override
  Future<rust.ApiProviderProfile> setActiveProviderProfile(String profileId) =>
      rust.setActiveProviderProfile(profileId: profileId);

  @override
  Future<void> deleteProviderProfile(String profileId) =>
      rust.deleteProviderProfile(profileId: profileId);

  @override
  Future<bool> saveProviderProfile(
    rust.ApiProviderProfile profile, {
    bool setActive = true,
  }) =>
      rust.saveProviderProfile(profile: profile, setActive: setActive);

  @override
  Future<List<String>> fetchModels(rust.ApiProviderProfile profile) =>
      rust.fetchModels(profile: profile);

  @override
  Future<bool> getLoadWorkspaceRules() => rust.getLoadWorkspaceRules();

  @override
  Future<void> setLoadWorkspaceRules(bool enabled) =>
      rust.setLoadWorkspaceRules(enabled: enabled);

  @override
  Future<rust.ApiWorkspaceRulesInfo?> getWorkspaceRulesInfo(
    String? workspacePath,
  ) =>
      rust.getWorkspaceRulesInfo(workspacePath: workspacePath);

  @override
  Future<rust.ApiToolSettings> getToolSettings() => rust.getToolSettings();

  @override
  Future<void> saveToolSettings(rust.ApiToolSettings settings) =>
      rust.saveToolSettings(settings: settings);

  @override
  Future<rust.ApiArtooPathsInfo> getArtooPathsInfo() =>
      rust.getArtooPathsInfo();

  @override
  Future<List<rust.ApiAgentProfile>> listAgents() => rust.listAgents();

  @override
  Future<rust.ApiAgentProfile> saveAgent(rust.ApiAgentProfile agent) =>
      rust.saveAgent(agent: agent);

  @override
  Future<void> deleteAgent(String agentId) =>
      rust.deleteAgent(agentId: agentId);

  @override
  Future<String?> getSessionAgentId(String sessionId) =>
      rust.getSessionAgentId(sessionId: sessionId);

  @override
  Future<void> setSessionAgent(String sessionId, String? agentId) =>
      rust.setSessionAgent(sessionId: sessionId, agentId: agentId);

  @override
  Future<List<rust.ApiMcpServerConfig>> listMcpServers() =>
      rust.listMcpServers();

  @override
  Future<void> saveMcpServer(rust.ApiMcpServerConfig server) =>
      rust.saveMcpServer(server: server);

  @override
  Future<void> deleteMcpServer(String serverId) =>
      rust.deleteMcpServer(serverId: serverId);

  @override
  Future<rust.ApiMcpServerStatus> refreshMcpServer(String serverId) =>
      rust.refreshMcpServer(serverId: serverId);

  @override
  Future<List<rust.ApiMcpServerStatus>> getMcpStatuses() =>
      rust.getMcpStatuses();

  @override
  Future<List<rust.ApiMcpToolInfo>> listMcpTools() => rust.listMcpTools();

  @override
  Future<List<rust.ApiMessageImageRef>> listSessionImages(String sessionId) =>
      rust.listSessionImages(sessionId: sessionId);

  @override
  Stream<rust.ApiAgentEvent> sendMessage(String sessionId, String userText) =>
      rust.sendMessage(sessionId: sessionId, userText: userText);

  @override
  Stream<rust.ApiAgentEvent> sendMessageWithImages(
    String sessionId,
    String userText,
    List<rust.ApiImageAttachment> images,
  ) =>
      rust.sendMessageWithImages(
        sessionId: sessionId,
        userText: userText,
        images: images,
      );

  @override
  Future<bool> cancelGeneration() => rust.cancelGeneration();
}
