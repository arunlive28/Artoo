import 'package:flutter/material.dart';

import '../../src/rust/api.dart';
import '../../themes/app_themes.dart';

class ToolActivityEntry {
  final String toolName;
  final String argsJson;
  final String? output;
  final String? diffPreview;
  final bool isRunning;
  final bool ok;

  const ToolActivityEntry({
    required this.toolName,
    this.argsJson = '',
    this.output,
    this.diffPreview,
    this.isRunning = false,
    this.ok = true,
  });
}

/// Groups consecutive tool calls into a compact collapsible pill strip so long
/// agent runs don't clutter the main chat window while keeping every call one
/// click away to review.
class ToolActivityGroupCard extends StatefulWidget {
  final List<ToolActivityEntry> entries;

  const ToolActivityGroupCard({super.key, required this.entries});

  @override
  State<ToolActivityGroupCard> createState() => _ToolActivityGroupCardState();
}

class _ToolActivityGroupCardState extends State<ToolActivityGroupCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final sem = context.semanticColors;
    final total = widget.entries.length;
    final runningCount = widget.entries.where((e) => e.isRunning).length;
    final errCount = widget.entries.where((e) => !e.isRunning && !e.ok).length;
    final accent = runningCount > 0
        ? sem.info
        : errCount > 0
            ? sem.danger
            : sem.success;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: StyledSurface(
        variant: SurfaceVariant.inset,
        borderColor: accent.withValues(alpha: 0.32),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              child: Row(
                children: [
                  if (runningCount > 0)
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2, color: accent),
                    )
                  else
                    Icon(
                      errCount > 0 ? Icons.warning_amber_rounded : Icons.handyman_outlined,
                      size: 14,
                      color: accent,
                    ),
                  const SizedBox(width: 7),
                  Text(
                    runningCount > 0
                        ? '$total tool call${total == 1 ? '' : 's'} ($runningCount running)…'
                        : '$total tool call${total == 1 ? '' : 's'}${errCount > 0 ? ' • $errCount failed' : ' • ok'}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: p.onSurface.withValues(alpha: 0.88),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    _expanded ? 'Hide' : 'Review',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: p.accentB,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 16,
                    color: p.onSurface.withValues(alpha: 0.6),
                  ),
                ],
              ),
            ),
            if (_expanded) ...[
              const SizedBox(height: 6),
              for (final e in widget.entries)
                ToolCallCard(
                  toolName: e.toolName,
                  argsJson: e.argsJson,
                  output: e.output,
                  diffPreview: e.diffPreview,
                  isRunning: e.isRunning,
                  ok: e.ok,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class ToolCallCard extends StatefulWidget {
  final String toolName;
  final String argsJson;
  final String? output;
  final String? diffPreview;
  final bool isRunning;
  final bool ok;

  const ToolCallCard({
    super.key,
    required this.toolName,
    this.argsJson = '',
    this.output,
    this.diffPreview,
    this.isRunning = false,
    this.ok = true,
  });

  @override
  State<ToolCallCard> createState() => _ToolCallCardState();
}

class _ToolCallCardState extends State<ToolCallCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final sem = context.semanticColors;
    final accent = widget.isRunning
        ? sem.info
        : widget.ok
            ? sem.success
            : sem.danger;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: StyledSurface(
        variant: SurfaceVariant.inset,
        borderColor: accent.withValues(alpha: 0.38),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              child: Row(
                children: [
                  if (widget.isRunning)
                    SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: accent,
                      ),
                    )
                  else
                    Icon(
                      widget.ok
                          ? Icons.check_circle_outline
                          : Icons.error_outline,
                      size: 15,
                      color: accent,
                    ),
                  const SizedBox(width: 8),
                  Text(
                    widget.toolName,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: p.onSurface,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 16,
                    color: p.onSurface.withValues(alpha: 0.6),
                  ),
                ],
              ),
            ),
            if (widget.diffPreview != null &&
                widget.diffPreview!.isNotEmpty) ...[
              const SizedBox(height: 6),
              DiffPreviewBox(diff: widget.diffPreview!),
            ],
            if (_expanded) ...[
              if (widget.argsJson.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'Args: ${widget.argsJson}',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    color: p.onSurface.withValues(alpha: 0.65),
                  ),
                ),
              ],
              if (widget.output != null && widget.output!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 220),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color:
                        Colors.black.withValues(alpha: p.isDark ? 0.35 : 0.06),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      widget.output!,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: p.onSurface,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class ToolApprovalCard extends StatelessWidget {
  final String callId;
  final String toolName;
  final String summary;
  final String argsJson;
  final String? diffPreview;
  final void Function(ApiApprovalChoice choice) onDecision;

  const ToolApprovalCard({
    super.key,
    required this.callId,
    required this.toolName,
    required this.summary,
    required this.argsJson,
    this.diffPreview,
    required this.onDecision,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final sem = context.semanticColors;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: StyledSurface(
        borderColor: sem.warning.withValues(alpha: 0.75),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.shield_outlined, size: 17, color: sem.warning),
                const SizedBox(width: 8),
                Text(
                  'Permission required: $toolName',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: p.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              summary,
              style: TextStyle(
                fontSize: 12,
                color: p.onSurface.withValues(alpha: 0.85),
              ),
            ),
            if (diffPreview != null && diffPreview!.isNotEmpty) ...[
              const SizedBox(height: 8),
              DiffPreviewBox(diff: diffPreview!),
            ] else if (argsJson.isNotEmpty) ...[
              const SizedBox(height: 6),
              SelectableText(
                argsJson,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  color: p.onSurface.withValues(alpha: 0.7),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.icon(
                  onPressed: () => onDecision(ApiApprovalChoice.allowOnce),
                  icon: const Icon(Icons.check, size: 15),
                  label: const Text('Allow Once'),
                ),
                OutlinedButton.icon(
                  onPressed: () => onDecision(ApiApprovalChoice.allowSession),
                  icon: const Icon(Icons.verified_user_outlined, size: 15),
                  label: const Text('Allow for Session'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: sem.danger,
                  ),
                  onPressed: () => onDecision(ApiApprovalChoice.deny),
                  icon: const Icon(Icons.close, size: 15),
                  label: const Text('Deny'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class DiffPreviewBox extends StatelessWidget {
  final String diff;
  const DiffPreviewBox({super.key, required this.diff});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final sem = context.semanticColors;

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxHeight: 200),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: p.isDark ? 0.35 : 0.05),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.onSurface.withValues(alpha: 0.12)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in diff.split('\n'))
              Container(
                width: double.infinity,
                color: line.startsWith('+ ')
                    ? sem.diffAddBg
                    : line.startsWith('- ')
                        ? sem.diffRemoveBg
                        : Colors.transparent,
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                child: Text(
                  line,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    color: p.onSurface,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
