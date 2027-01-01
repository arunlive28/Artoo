import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/artoo_backend.dart';
import '../../src/rust/api.dart';
import '../../themes/app_themes.dart';

/// Displays the real-time stacked context-window budget bar, slot token
/// counts, calibration factor, and controls to compact, inspect, or tune.
class ContextBudgetPanel extends StatelessWidget {
  final ApiContextBudgetReport? report;
  final bool isCompacting;
  final VoidCallback onCompactNow;
  final VoidCallback onInspectRequest;
  final VoidCallback onTuneBudgets;

  const ContextBudgetPanel({
    super.key,
    required this.report,
    required this.isCompacting,
    required this.onCompactNow,
    required this.onInspectRequest,
    required this.onTuneBudgets,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final sem = context.semanticColors;
    final r = report;

    if (r == null) {
      return Text(
        'Context budget loading…',
        style: TextStyle(
          fontSize: 11,
          color: p.onSurface.withValues(alpha: 0.6),
        ),
      );
    }

    final pct = (r.fillRatio * 100).clamp(0.0, 999.0);
    final thresholdPct = (r.compactionThreshold * 100).round();
    final budget = r.usableInputBudget.clamp(1, 1 << 30).toDouble();

    final segments = [
      _BarSegment('Sys', r.systemTokens, r.systemCap, p.accentA),
      _BarSegment('Tools', r.toolsTokens, r.toolsCap, sem.info),
      _BarSegment(
        'Mem',
        r.memoryTokens,
        r.memoryCap,
        r.memoryTruncated ? sem.danger : sem.success,
      ),
      _BarSegment('Sum', r.summaryTokens, r.summaryCap, sem.warning),
      _BarSegment(
        'Tail',
        r.tailTokens + r.currentTurnTokens,
        r.tailCap,
        p.accentB,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Context Window',
              style: TextStyle(fontWeight: FontWeight.w700, color: p.onSurface),
            ),
            const Spacer(),
            Text(
              '${pct.toStringAsFixed(0)}%',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: r.fillRatio >= r.compactionThreshold
                    ? sem.warning
                    : p.accentB,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          'Usable: ${r.usableInputBudget} / ${r.totalContextWindow} window (compact @ $thresholdPct%)',
          style: TextStyle(
            fontSize: 10,
            color: p.onSurface.withValues(alpha: 0.62),
          ),
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Container(
            height: 11,
            width: double.infinity,
            color: p.onSurface.withValues(alpha: 0.1),
            child: LayoutBuilder(
              builder: (_, constraints) {
                final totalW = constraints.maxWidth;
                return Stack(
                  children: [
                    Row(
                      children: [
                        for (final seg in segments)
                          if (seg.tokens > 0)
                            Container(
                              width: ((seg.tokens / budget) * totalW)
                                  .clamp(2.0, totalW),
                              height: 11,
                              color: seg.color,
                            ),
                      ],
                    ),
                    Positioned(
                      left: (r.compactionThreshold.clamp(0.05, 0.98) * totalW) -
                          1,
                      top: 0,
                      bottom: 0,
                      child: Container(
                        width: 2,
                        color: p.onSurface.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${r.totalUsedTokens} / ${r.usableInputBudget} tok (compact @ $thresholdPct%)',
          style: TextStyle(
            fontSize: 10.5,
            color: p.onSurface.withValues(alpha: 0.7),
          ),
        ),
        Text(
          'Sent ${r.sentVerbatimMessages} / ${r.totalTranscriptMessages} msgs (${r.compactedMessages} archived) • cal ${r.calibrationFactor.toStringAsFixed(2)}×',
          style: TextStyle(
            fontSize: 10,
            color: p.onSurface.withValues(alpha: 0.54),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final seg in segments)
              if (seg.tokens > 0)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: seg.color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Text(
                      '${seg.label} ${seg.tokens}/${seg.cap}',
                      style: TextStyle(
                        fontSize: 9.5,
                        color: seg.tokens > seg.cap
                            ? sem.warning
                            : p.onSurface.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                ),
          ],
        ),
        if (r.memoryTruncated) ...[
          const SizedBox(height: 4),
          Text(
            'Pinned memory capped to fit budget',
            style: TextStyle(fontSize: 9.5, color: sem.warning),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: isCompacting ? null : onCompactNow,
              icon: isCompacting
                  ? const SizedBox(
                      width: 11,
                      height: 11,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.compress, size: 13),
              label: Text(
                isCompacting ? 'Summarizing…' : 'Compact',
                style: const TextStyle(fontSize: 11),
              ),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onInspectRequest,
              icon: const Icon(Icons.visibility_outlined, size: 13),
              label: const Text('Inspect', style: TextStyle(fontSize: 11)),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onTuneBudgets,
              icon: const Icon(Icons.tune, size: 13),
              label: const Text('Prompt', style: TextStyle(fontSize: 11)),
            ),
          ],
        ),
      ],
    );
  }
}

class _BarSegment {
  final String label;
  final int tokens;
  final int cap;
  final Color color;
  const _BarSegment(this.label, this.tokens, this.cap, this.color);
}

class BudgetAndPromptDialog extends StatefulWidget {
  final ArtooBackend backend;
  final String? sessionId;
  final String? initialPresetId;
  final List<ApiPromptPreset> initialPresets;
  final ApiContextBudgetConfig initialConfig;
  final String initialPrompt;
  final String initialMemory;

  const BudgetAndPromptDialog({
    super.key,
    required this.backend,
    required this.sessionId,
    required this.initialPresetId,
    required this.initialPresets,
    required this.initialConfig,
    required this.initialPrompt,
    required this.initialMemory,
  });

  @override
  State<BudgetAndPromptDialog> createState() => _BudgetAndPromptDialogState();
}

class _BudgetAndPromptDialogState extends State<BudgetAndPromptDialog> {
  late final TextEditingController _presetNameCtrl;
  late final TextEditingController _promptCtrl;
  late final TextEditingController _memoryCtrl;
  late List<ApiPromptPreset> _presets;
  String? _selectedPresetId;
  late double _systemShare;
  late double _toolsShare;
  late double _memoryShare;
  late double _summaryShare;
  late double _tailShare;
  late double _safetyShare;
  late double _threshold;
  late int _minVerbatim;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _presets = List.of(widget.initialPresets);
    _selectedPresetId = widget.initialPresetId;
    final selected = _presets.where((p) => p.id == _selectedPresetId);
    final activePreset = selected.isNotEmpty
        ? selected.first
        : (_presets.isNotEmpty ? _presets.first : null);
    _selectedPresetId = activePreset?.id;
    _presetNameCtrl = TextEditingController(
      text: activePreset?.name ?? 'Default Assistant',
    );
    _promptCtrl = TextEditingController(
      text: activePreset?.content ?? widget.initialPrompt,
    );
    _memoryCtrl = TextEditingController(text: widget.initialMemory);
    final cfg = widget.initialConfig;
    _systemShare = cfg.systemShare.clamp(0.05, 0.4);
    _toolsShare = cfg.toolsShare.clamp(0.02, 0.35);
    _memoryShare = cfg.memoryShare.clamp(0.02, 0.35);
    _summaryShare = cfg.summaryShare.clamp(0.05, 0.4);
    _tailShare = cfg.tailShare.clamp(0.15, 0.8);
    _safetyShare = cfg.safetyMarginShare.clamp(0.0, 0.2);
    _threshold = cfg.compactionThreshold.clamp(0.4, 0.96);
    _minVerbatim = cfg.minVerbatimMessages.clamp(2, 20);
  }

  void _normalizeShares() {
    final sum = _systemShare +
        _toolsShare +
        _memoryShare +
        _summaryShare +
        _tailShare +
        _safetyShare;
    if (sum <= 0) return;
    setState(() {
      _systemShare /= sum;
      _toolsShare /= sum;
      _memoryShare /= sum;
      _summaryShare /= sum;
      _tailShare /= sum;
      _safetyShare /= sum;
    });
  }

  @override
  void dispose() {
    _presetNameCtrl.dispose();
    _promptCtrl.dispose();
    _memoryCtrl.dispose();
    super.dispose();
  }

  void _selectPreset(ApiPromptPreset preset) {
    setState(() {
      _selectedPresetId = preset.id;
      _presetNameCtrl.text = preset.name;
      _promptCtrl.text = preset.content;
    });
  }

  void _newPreset() {
    setState(() {
      _selectedPresetId = null;
      _presetNameCtrl.text = 'Custom Preset';
    });
  }

  Future<void> _deleteSelectedPreset() async {
    final id = _selectedPresetId;
    if (id == null) return;
    await widget.backend.deletePromptPreset(id);
    final refreshed = await widget.backend.listPromptPresets();
    if (!mounted) return;
    setState(() {
      _presets = refreshed;
      final next = refreshed.isNotEmpty ? refreshed.first : null;
      _selectedPresetId = next?.id;
      _presetNameCtrl.text = next?.name ?? 'Default Assistant';
      _promptCtrl.text = next?.content ?? widget.initialPrompt;
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final savedPreset = await widget.backend.savePromptPreset(
      id: _selectedPresetId,
      name: _presetNameCtrl.text.trim().isEmpty
          ? 'Custom Preset'
          : _presetNameCtrl.text.trim(),
      content: _promptCtrl.text,
    );
    if (widget.sessionId != null) {
      await widget.backend.setSessionSystemPrompt(
        widget.sessionId!,
        savedPreset.id,
      );
    }
    await widget.backend.saveBudgetConfig(
      ApiContextBudgetConfig(
        systemShare: _systemShare,
        toolsShare: _toolsShare,
        memoryShare: _memoryShare,
        summaryShare: _summaryShare,
        tailShare: _tailShare,
        safetyMarginShare: _safetyShare,
        compactionThreshold: _threshold,
        minVerbatimMessages: _minVerbatim,
      ),
    );
    await widget.backend.saveBaseSystemPrompt(_promptCtrl.text);
    await widget.backend.savePinnedMemory(_memoryCtrl.text);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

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
                    'System Prompt Presets & Budget',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: p.onSurface,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in _presets)
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        '${preset.name} (${preset.tokenCount}t)',
                        style: const TextStyle(fontSize: 11),
                      ),
                      selected: _selectedPresetId == preset.id,
                      onSelected: (_) => _selectPreset(preset),
                    ),
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.add, size: 14),
                    label: const Text('New', style: TextStyle(fontSize: 11)),
                    onPressed: _newPreset,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _presetNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Preset Name',
                      ),
                    ),
                  ),
                  if (_selectedPresetId != null && _presets.length > 1) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Delete preset',
                      onPressed: _deleteSelectedPreset,
                      icon: Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: context.semanticColors.danger,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _promptCtrl,
                minLines: 4,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText:
                      'Prompt Content (mode addendum auto-appended per turn)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _memoryCtrl,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: 'Pinned Memory (always included in context)',
                  hintText: 'Key rules, preferences, facts…',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(
                    'Auto-compact threshold: ${(_threshold * 100).round()}%',
                    style: TextStyle(fontSize: 12, color: p.onSurface),
                  ),
                  Expanded(
                    child: Slider(
                      value: _threshold,
                      min: 0.4,
                      max: 0.96,
                      divisions: 28,
                      onChanged: (v) => setState(() => _threshold = v),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Text(
                    'Recent verbatim messages kept: $_minVerbatim',
                    style: TextStyle(fontSize: 12, color: p.onSurface),
                  ),
                  Expanded(
                    child: Slider(
                      value: _minVerbatim.toDouble(),
                      min: 2,
                      max: 20,
                      divisions: 18,
                      onChanged: (v) =>
                          setState(() => _minVerbatim = v.round()),
                    ),
                  ),
                ],
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Row(
                  children: [
                    Text(
                      'Per-Slot Budget Shares',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: p.onSurface,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${((_systemShare + _toolsShare + _memoryShare + _summaryShare + _tailShare + _safetyShare) * 100).round()}%',
                      style: TextStyle(
                        fontSize: 11,
                        color: p.accentB,
                      ),
                    ),
                  ],
                ),
                children: [
                  _shareSlider('System', _systemShare, 0.05, 0.4, (v) => setState(() => _systemShare = v)),
                  _shareSlider('Tools', _toolsShare, 0.02, 0.35, (v) => setState(() => _toolsShare = v)),
                  _shareSlider('Memory', _memoryShare, 0.02, 0.35, (v) => setState(() => _memoryShare = v)),
                  _shareSlider('Summary', _summaryShare, 0.05, 0.4, (v) => setState(() => _summaryShare = v)),
                  _shareSlider('Verbatim Tail', _tailShare, 0.15, 0.8, (v) => setState(() => _tailShare = v)),
                  _shareSlider('Safety Margin', _safetyShare, 0.0, 0.2, (v) => setState(() => _safetyShare = v)),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _normalizeShares,
                      icon: const Icon(Icons.balance, size: 14),
                      label: const Text('Normalize to 100%', style: TextStyle(fontSize: 11)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  StyledButton(
                    label: _saving ? 'Saving…' : 'Save & Apply',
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
  Widget _shareSlider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) {
    return Row(
      children: [
        SizedBox(
          width: 110,
          child: Text(
            '$label: ${(value * 100).round()}%',
            style: const TextStyle(fontSize: 11.5),
          ),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class RequestPreviewDialog extends StatelessWidget {
  final String json;
  const RequestPreviewDialog({super.key, required this.json});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Dialog(
      backgroundColor: Colors.transparent,
      child: StyledSurface(
        width: 680,
        height: 520,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Next Model Request Preview',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: p.onSurface,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Copy JSON',
                  icon: const Icon(Icons.copy_rounded, size: 17),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: json));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Copied request JSON')),
                    );
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: p.isDark ? 0.35 : 0.06),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    json,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      color: p.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
