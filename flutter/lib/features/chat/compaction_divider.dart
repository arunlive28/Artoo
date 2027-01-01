import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../src/rust/api.dart';
import '../../themes/app_themes.dart';

/// AnythingLLM-style wavy divider showing where older turns were summarized
/// for the model context window while remaining fully visible on disk and UI.
class CompactionDivider extends StatelessWidget {
  final ApiCompaction compaction;
  final VoidCallback onTap;

  const CompactionDivider({
    super.key,
    required this.compaction,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final saved = compaction.tokensBefore - compaction.tokensAfter;
    final label = saved > 0
        ? 'Chat summarized (#${compaction.startSeq}–#${compaction.endSeq}, saved $saved tok)'
        : 'Chat summarized (#${compaction.startSeq}–#${compaction.endSeq})';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Row(
          children: [
            Expanded(
              child: CustomPaint(
                size: const Size(double.infinity, 10),
                painter: _WavePainter(p.accentB.withValues(alpha: 0.45)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: p.accentB.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: p.accentB.withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.auto_awesome, size: 12, color: p.accentB),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: p.accentB,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: CustomPaint(
                size: const Size(double.infinity, 10),
                painter: _WavePainter(p.accentB.withValues(alpha: 0.45)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  final Color color;
  _WavePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;

    final path = Path();
    final midY = size.height / 2;
    for (double x = 0; x <= size.width; x += 2) {
      final y = midY + math.sin(x * 0.22) * 2.8;
      if (x == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _WavePainter oldDelegate) =>
      oldDelegate.color != color;
}

class CompactionInspectDialog extends StatefulWidget {
  final ApiCompaction compaction;
  final Future<void> Function(String updatedText) onSave;

  const CompactionInspectDialog({
    super.key,
    required this.compaction,
    required this.onSave,
  });

  @override
  State<CompactionInspectDialog> createState() =>
      _CompactionInspectDialogState();
}

class _CompactionInspectDialogState extends State<CompactionInspectDialog> {
  late final TextEditingController _ctrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.compaction.summaryText);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final c = widget.compaction;

    return Dialog(
      backgroundColor: Colors.transparent,
      child: StyledSurface(
        width: 580,
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Compacted Summary (#${c.startSeq}–#${c.endSeq})',
                  style: TextStyle(
                    fontSize: 16,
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
            Text(
              'Model: ${c.modelUsed} • ${c.tokensBefore} → ${c.tokensAfter} tok',
              style: TextStyle(
                fontSize: 11.5,
                color: p.onSurface.withValues(alpha: 0.62),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ctrl,
              minLines: 8,
              maxLines: 16,
              decoration: const InputDecoration(
                labelText: 'Rolling summary sent to model',
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Close'),
                ),
                const SizedBox(width: 8),
                StyledButton(
                  label: _saving ? 'Saving…' : 'Save Edit',
                  icon: Icons.check,
                  onPressed: _saving
                      ? null
                      : () async {
                          setState(() => _saving = true);
                          await widget.onSave(_ctrl.text);
                          if (!context.mounted) return;
                          Navigator.of(context).pop();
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
