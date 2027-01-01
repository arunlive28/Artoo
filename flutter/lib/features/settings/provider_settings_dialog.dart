import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/artoo_backend.dart';
import '../../src/rust/api.dart';
import '../../themes/app_themes.dart';

class ProviderSettingsDialog extends StatefulWidget {
  final ArtooBackend backend;
  final ApiProviderProfile initial;

  const ProviderSettingsDialog({
    super.key,
    required this.backend,
    required this.initial,
  });

  @override
  State<ProviderSettingsDialog> createState() => _ProviderSettingsDialogState();
}

class _ProviderSettingsDialogState extends State<ProviderSettingsDialog> {
  late String _editingId;
  List<ApiProviderProfile> _profiles = const [];
  bool _loadingProfiles = true;

  late final TextEditingController _name;
  late final TextEditingController _baseUrl;
  late final TextEditingController _apiKey;
  late final TextEditingController _model;
  late final TextEditingController _compactionModel;
  late final TextEditingController _embeddingModel;
  late final TextEditingController _ctxWindow;
  late final TextEditingController _maxOutput;
  late double _temperature;

  bool _fetching = false;
  bool _saving = false;
  List<String> _models = const [];
  String? _status;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _editingId = widget.initial.id;
    _name = TextEditingController();
    _baseUrl = TextEditingController();
    _apiKey = TextEditingController();
    _model = TextEditingController();
    _compactionModel = TextEditingController();
    _embeddingModel = TextEditingController();
    _ctxWindow = TextEditingController();
    _maxOutput = TextEditingController();
    _applyProfile(widget.initial);
    _loadProfiles();
  }

  void _applyProfile(ApiProviderProfile p) {
    _editingId = p.id;
    _name.text = p.name;
    _baseUrl.text = p.baseUrl;
    _apiKey.text = p.apiKey;
    _model.text = p.model;
    _compactionModel.text = p.compactionModel ?? '';
    _embeddingModel.text = p.embeddingModel ?? '';
    _ctxWindow.text = p.contextWindowTokens.toString();
    _maxOutput.text = p.maxOutputTokens.toString();
    _temperature = p.temperature.clamp(0.0, 2.0);
    _models = const [];
  }

  Future<void> _loadProfiles() async {
    try {
      final list = await widget.backend.listProviderProfiles();
      if (!mounted) return;
      setState(() {
        _profiles = list.isEmpty ? [widget.initial] : list;
        _loadingProfiles = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _profiles = [widget.initial];
        _loadingProfiles = false;
      });
    }
  }

  Future<void> _selectProfile(String id) async {
    try {
      final loaded = await widget.backend.getProviderProfile(id);
      if (!mounted) return;
      setState(() {
        _applyProfile(loaded);
        _status = null;
      });
    } catch (_) {
      final match = _profiles.where((p) => p.id == id);
      if (match.isNotEmpty && mounted) {
        setState(() {
          _applyProfile(match.first);
          _status = null;
        });
      }
    }
  }

  void _createNew({
    String name = 'New Provider',
    String baseUrl = 'http://127.0.0.1:11434/v1',
    String model = 'llama3.2',
    int ctxWindow = 32768,
  }) {
    final newId = 'profile_${DateTime.now().millisecondsSinceEpoch}';
    final draft = ApiProviderProfile(
      id: newId,
      name: name,
      baseUrl: baseUrl,
      apiKey: '',
      model: model,
      contextWindowTokens: ctxWindow,
      maxOutputTokens: 4096,
      temperature: 0.7,
    );
    setState(() {
      _profiles = [..._profiles, draft];
      _applyProfile(draft);
      _status = 'Draft profile created — click Save & Use to persist.';
      _statusIsError = false;
    });
  }

  void _duplicateCurrent() {
    final cur = _buildProfile();
    final copyId = 'profile_${DateTime.now().millisecondsSinceEpoch}';
    final copy = ApiProviderProfile(
      id: copyId,
      name: '${cur.name} Copy',
      baseUrl: cur.baseUrl,
      apiKey: cur.apiKey,
      model: cur.model,
      compactionModel: cur.compactionModel,
      embeddingModel: cur.embeddingModel,
      contextWindowTokens: cur.contextWindowTokens,
      maxOutputTokens: cur.maxOutputTokens,
      temperature: cur.temperature,
    );
    setState(() {
      _profiles = [..._profiles, copy];
      _applyProfile(copy);
      _status = 'Duplicated profile — click Save & Use to persist.';
      _statusIsError = false;
    });
  }

  Future<void> _deleteCurrent() async {
    if (_profiles.length <= 1) return;
    final id = _editingId;
    try {
      await widget.backend.deleteProviderProfile(id);
    } catch (_) {
      // Unsaved draft — safe to remove from local list only.
    }
    if (!mounted) return;
    final nextList = _profiles.where((p) => p.id != id).toList();
    setState(() {
      _profiles = nextList;
      if (nextList.isNotEmpty) {
        _applyProfile(nextList.first);
      }
      _status = 'Deleted profile.';
      _statusIsError = false;
    });
    if (nextList.isNotEmpty) {
      await _selectProfile(nextList.first.id);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _baseUrl.dispose();
    _apiKey.dispose();
    _model.dispose();
    _compactionModel.dispose();
    _embeddingModel.dispose();
    _ctxWindow.dispose();
    _maxOutput.dispose();
    super.dispose();
  }

  ApiProviderProfile _buildProfile() {
    final comp = _compactionModel.text.trim();
    final embed = _embeddingModel.text.trim();
    return ApiProviderProfile(
      id: _editingId,
      name: _name.text.trim().isEmpty ? 'Default' : _name.text.trim(),
      baseUrl: _baseUrl.text.trim(),
      apiKey: _apiKey.text.trim(),
      model: _model.text.trim(),
      compactionModel: comp.isEmpty ? null : comp,
      embeddingModel: embed.isEmpty ? null : embed,
      contextWindowTokens: int.tryParse(_ctxWindow.text.trim()) ?? 32768,
      maxOutputTokens: int.tryParse(_maxOutput.text.trim()) ?? 4096,
      temperature: _temperature,
    );
  }

  int? _extractNCtx(dynamic json, String activeModel) {
    if (json is Map) {
      final direct = (json['default_generation_settings']?['n_ctx'] ??
          json['n_ctx'] ??
          json['context_length'] ??
          json['max_context_length']) as num?;
      if (direct != null && direct > 0) return direct.toInt();

      final meta = json['meta'];
      if (meta is Map) {
        final metaCtx = (meta['n_ctx'] ?? meta['n_ctx_train']) as num?;
        if (metaCtx != null && metaCtx > 0) return metaCtx.toInt();
      }

      // OpenAI / llama-swap / vLLM / LM Studio `/v1/models` list.
      final data = json['data'];
      if (data is List) {
        Map? match;
        for (final item in data) {
          if (item is Map && item['id']?.toString() == activeModel) {
            match = item;
            break;
          }
        }
        match ??= data.length == 1 && data.first is Map ? data.first as Map : null;
        if (match != null) {
          return _extractNCtx(match, activeModel);
        }
      }
    } else if (json is List && json.isNotEmpty && json.first is Map) {
      final slotCtx = (json.first['n_ctx'] as num?)?.toInt();
      if (slotCtx != null && slotCtx > 0) return slotCtx;
    }
    return null;
  }

  Future<void> _detectLlamaCtx() async {
    final base = _baseUrl.text.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) return;
    final modelId = _model.text.trim();
    final apiKey = _apiKey.text.trim();
    setState(() {
      _fetching = true;
      _status = 'Detecting context window (llama.cpp / llama-swap / models)…';
      _statusIsError = false;
    });
    try {
      final uri = Uri.parse(base);
      final rootOrigin = '${uri.scheme}://${uri.authority}';
      final encodedModel = Uri.encodeComponent(modelId);
      final urls = <String>[
        if (modelId.isNotEmpty) ...[
          '$rootOrigin/upstream/$encodedModel/props',
          '$rootOrigin/upstream/$encodedModel/slots',
        ],
        '$rootOrigin/props',
        '$rootOrigin/slots',
        '$base/models',
      ];
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
      int? detected;
      String? sourceUrl;
      for (final url in urls) {
        try {
          final req = await client.getUrl(Uri.parse(url));
          if (apiKey.isNotEmpty) {
            req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
          }
          final res = await req.close().timeout(const Duration(seconds: 5));
          if (res.statusCode == 200) {
            final body = await res.transform(utf8.decoder).join();
            final json = jsonDecode(body);
            final found = _extractNCtx(json, modelId);
            if (found != null) {
              detected = found;
              sourceUrl = Uri.parse(url).path;
              break;
            }
          } else {
            await res.drain<void>();
          }
        } catch (_) {}
      }
      client.close(force: true);
      if (!mounted) return;
      if (detected != null) {
        setState(() {
          _ctxWindow.text = detected.toString();
          _fetching = false;
          _status = 'Detected context window: $detected tokens (via $sourceUrl).';
          _statusIsError = false;
        });
      } else {
        setState(() {
          _fetching = false;
          _status =
              'Could not auto-detect n_ctx from $rootOrigin (for llama-swap, ensure model name matches and is loaded — or use quick chips below).';
          _statusIsError = false;
        });
      }
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _fetching = false;
        _status = 'Detect failed: $err';
        _statusIsError = true;
      });
    }
  }

  Future<void> _fetchModels() async {
    setState(() {
      _fetching = true;
      _status = 'Querying /models…';
      _statusIsError = false;
    });
    try {
      final list = await widget.backend.fetchModels(_buildProfile());
      if (!mounted) return;
      setState(() {
        _models = list;
        _fetching = false;
        _status = list.isEmpty
            ? 'Connected, no models returned.'
            : 'Loaded ${list.length} model(s).';
        _statusIsError = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _fetching = false;
        _status = 'Failed: $err';
        _statusIsError = true;
      });
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final profile = _buildProfile();
      final inKeyring =
          await widget.backend.saveProviderProfile(profile, setActive: true);
      if (!mounted) return;
      if (profile.apiKey.trim().isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              inKeyring
                  ? 'API key stored securely in OS keyring.'
                  : 'OS keyring unavailable — saved locally in SQLite.',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      Navigator.of(context).pop(profile);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _status = 'Save failed: $err';
        _statusIsError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final sem = context.semanticColors;

    return Dialog(
      backgroundColor: Colors.transparent,
      child: StyledSurface(
        width: 560,
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Provider Profiles',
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
              const SizedBox(height: 8),
              if (!_loadingProfiles) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final prof in _profiles)
                      ChoiceChip(
                        label: Text(
                          prof.name,
                          style: const TextStyle(fontSize: 11),
                        ),
                        selected: prof.id == _editingId,
                        onSelected: (_) => _selectProfile(prof.id),
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.add, size: 14),
                      label: const Text('New', style: TextStyle(fontSize: 11)),
                      onPressed: () => _createNew(),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.copy_outlined, size: 13),
                      label: const Text(
                        'Duplicate',
                        style: TextStyle(fontSize: 11),
                      ),
                      onPressed: _duplicateCurrent,
                    ),
                    if (_profiles.length > 1)
                      ActionChip(
                        avatar: Icon(
                          Icons.delete_outline,
                          size: 13,
                          color: sem.danger,
                        ),
                        label: Text(
                          'Delete',
                          style: TextStyle(fontSize: 11, color: sem.danger),
                        ),
                        onPressed: _deleteCurrent,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Presets:',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: p.onSurface.withValues(alpha: 0.55),
                      ),
                    ),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text(
                        'Ollama',
                        style: TextStyle(fontSize: 10.5),
                      ),
                      onPressed: () => _createNew(
                        name: 'Ollama',
                        baseUrl: 'http://127.0.0.1:11434/v1',
                        model: 'qwen2.5-coder:14b',
                        ctxWindow: 32768,
                      ),
                    ),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text(
                        'LM Studio',
                        style: TextStyle(fontSize: 10.5),
                      ),
                      onPressed: () => _createNew(
                        name: 'LM Studio',
                        baseUrl: 'http://127.0.0.1:1234/v1',
                        model: 'local-model',
                        ctxWindow: 32768,
                      ),
                    ),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text(
                        'OpenRouter',
                        style: TextStyle(fontSize: 10.5),
                      ),
                      onPressed: () => _createNew(
                        name: 'OpenRouter (Free)',
                        baseUrl: 'https://openrouter.ai/api/v1',
                        model: 'openrouter/free',
                        ctxWindow: 128000,
                      ),
                    ),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text(
                        'OpenAI',
                        style: TextStyle(fontSize: 10.5),
                      ),
                      onPressed: () => _createNew(
                        name: 'OpenAI',
                        baseUrl: 'https://api.openai.com/v1',
                        model: 'gpt-4o-mini',
                        ctxWindow: 128000,
                      ),
                    ),
                  ],
                ),
                const Divider(height: 20),
              ],
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Profile name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _baseUrl,
                decoration: const InputDecoration(
                  labelText: 'Base URL',
                  hintText: 'http://127.0.0.1:11434/v1',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _apiKey,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'API Key (optional for local servers)',
                ),
              ),
              if (_baseUrl.text.toLowerCase().contains('openrouter.ai')) ...[
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () {
                      const url = 'https://openrouter.ai/keys';
                      if (Platform.isLinux) {
                        Process.start('xdg-open', [url], mode: ProcessStartMode.detached);
                      }
                      setState(() {
                        _status = 'Sign in on OpenRouter and create a key at $url';
                        _statusIsError = false;
                      });
                    },
                    icon: const Icon(Icons.open_in_new_rounded, size: 14),
                    label: const Text(
                      'Get a free OpenRouter key at openrouter.ai/keys',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _model,
                      decoration: const InputDecoration(
                        labelText: 'Model',
                        hintText: 'llama3.2 / gpt-4o / qwen2.5-coder',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _fetching ? null : _fetchModels,
                    icon: _fetching
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh, size: 16),
                    label: const Text('Fetch Models'),
                  ),
                ],
              ),
              if (_models.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _models.take(12).map((m) {
                    return ActionChip(
                      label: Text(m, style: const TextStyle(fontSize: 11)),
                      onPressed: () => setState(() => _model.text = m),
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _compactionModel,
                decoration: const InputDecoration(
                  labelText: 'Compaction model override (optional)',
                  hintText: 'Defaults to active model',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _embeddingModel,
                decoration: const InputDecoration(
                  labelText: 'Embedding model for hybrid memory (optional)',
                  hintText: 'nomic-embed-text / text-embedding-3-small',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctxWindow,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Context Window (tokens)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton(
                    onPressed: _fetching ? null : _detectLlamaCtx,
                    child: const Text('Detect n_ctx', style: TextStyle(fontSize: 11.5)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _maxOutput,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Max Output Tokens',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Quick window:',
                    style: TextStyle(fontSize: 10.5, color: p.onSurface.withValues(alpha: 0.55)),
                  ),
                  for (final preset in const [
                    ('8K', 8192),
                    ('16K', 16384),
                    ('32K', 32768),
                    ('64K', 65536),
                    ('128K', 131072),
                  ])
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(preset.$1, style: const TextStyle(fontSize: 10.5)),
                      onPressed: () => setState(() => _ctxWindow.text = preset.$2.toString()),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    'Temperature: ${_temperature.toStringAsFixed(2)}',
                    style: TextStyle(fontSize: 12, color: p.onSurface),
                  ),
                  Expanded(
                    child: Slider(
                      value: _temperature,
                      min: 0.0,
                      max: 2.0,
                      divisions: 40,
                      onChanged: (v) => setState(() => _temperature = v),
                    ),
                  ),
                ],
              ),
              if (_status != null) ...[
                const SizedBox(height: 4),
                Text(
                  _status!,
                  style: TextStyle(
                    fontSize: 12,
                    color: _statusIsError ? sem.danger : sem.success,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 10),
                  StyledButton(
                    label: _saving ? 'Saving…' : 'Save & Use',
                    icon: Icons.check,
                    onPressed: _saving ? null : _save,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
