import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../../core/native_file_dialog.dart';
import '../../themes/app_themes.dart';

enum PreviewKind {
  markdown('Markdown', Icons.article_outlined),
  html('Web Page', Icons.public_rounded),
  svg('SVG', Icons.draw_outlined),
  json('JSON', Icons.data_object_rounded),
  image('Image', Icons.image_outlined),
  text('Document', Icons.description_outlined);

  final String label;
  final IconData icon;
  const PreviewKind(this.label, this.icon);
}

class PreviewDocument {
  final String title;
  final PreviewKind kind;
  final String content;
  final String? filePath;
  final int? sourceSeq;
  final bool autoSwitch;

  const PreviewDocument({
    required this.title,
    required this.kind,
    required this.content,
    this.filePath,
    this.sourceSeq,
    this.autoSwitch = true,
  });

  static final RegExp _fenceRe = RegExp(r'```([a-zA-Z0-9_-]*)\s*\n([\s\S]*?)```');
  static final RegExp _headingRe = RegExp(r'^#{1,3}\s+\S', multiLine: true);

  /// Detects previewable HTML, SVG, JSON, or rich Markdown documents from an
  /// assistant response. Returns `null` for short casual replies.
  static PreviewDocument? detectFromMessage(String raw, {int? seq}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    // Fenced ```html / ```svg / ```markdown / ```md / ```json blocks
    for (final m in _fenceRe.allMatches(trimmed)) {
      final lang = (m.group(1) ?? '').toLowerCase();
      final body = (m.group(2) ?? '').trim();
      if (body.length < 40) continue;
      if (lang == 'html' || lang == 'htm' || body.contains('<!DOCTYPE html') || body.contains('<html')) {
        return PreviewDocument(
          title: 'Web Page${seq != null ? ' (#$seq)' : ''}',
          kind: PreviewKind.html,
          content: body,
          sourceSeq: seq,
        );
      }
      if (lang == 'svg' || (body.startsWith('<svg') && body.endsWith('</svg>'))) {
        return PreviewDocument(
          title: 'SVG Graphic${seq != null ? ' (#$seq)' : ''}',
          kind: PreviewKind.svg,
          content: body,
          sourceSeq: seq,
        );
      }
      if (lang == 'markdown' || lang == 'md') {
        return PreviewDocument(
          title: 'Document${seq != null ? ' (#$seq)' : ''}',
          kind: PreviewKind.markdown,
          content: body,
          sourceSeq: seq,
        );
      }
      if (lang == 'json' && body.length > 120) {
        return PreviewDocument(
          title: 'JSON${seq != null ? ' (#$seq)' : ''}',
          kind: PreviewKind.json,
          content: body,
          sourceSeq: seq,
        );
      }
    }

    // Raw HTML document without fences
    if (trimmed.contains('<!DOCTYPE html') ||
        (trimmed.contains('<html') && trimmed.contains('</html>'))) {
      return PreviewDocument(
        title: 'Web Page${seq != null ? ' (#$seq)' : ''}',
        kind: PreviewKind.html,
        content: trimmed,
        sourceSeq: seq,
      );
    }

    // Substantial Markdown document (headings / tables / lists / >= 420 chars)
    final hasHeading = _headingRe.hasMatch(trimmed);
    final hasTable = trimmed.contains('\n|') && trimmed.contains('---');
    if ((hasHeading || hasTable) && trimmed.length >= 380) {
      return PreviewDocument(
        title: 'Markdown Doc${seq != null ? ' (#$seq)' : ''}',
        kind: PreviewKind.markdown,
        content: trimmed,
        sourceSeq: seq,
        autoSwitch: false,
      );
    }

    return null;
  }
}

class PreviewPane extends StatefulWidget {
  final PreviewDocument? document;
  final double fontSize;
  final bool autoPreview;
  final ValueChanged<bool> onAutoPreviewChanged;
  final VoidCallback onClose;

  const PreviewPane({
    super.key,
    required this.document,
    required this.fontSize,
    required this.autoPreview,
    required this.onAutoPreviewChanged,
    required this.onClose,
  });

  @override
  State<PreviewPane> createState() => _PreviewPaneState();
}

class _PreviewPaneState extends State<PreviewPane> {
  bool _showSource = false;
  PreviewDocument? _localDoc;

  Future<void> _pickLocalFile() async {
    final path = await NativeFileDialog.pickFile(
      dialogTitle: 'Open Document or Image in Preview',
    );
    if (path == null || path.isEmpty) return;
    final lower = path.toLowerCase();
    final name = path.split(Platform.pathSeparator).last;
    if (lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.bmp')) {
      setState(() {
        _showSource = false;
        _localDoc = PreviewDocument(
          title: name,
          kind: PreviewKind.image,
          content: '',
          filePath: path,
        );
      });
      return;
    }
    try {
      final text = await File(path).readAsString();
      final kind = lower.endsWith('.html') || lower.endsWith('.htm')
          ? PreviewKind.html
          : lower.endsWith('.svg')
              ? PreviewKind.svg
              : lower.endsWith('.json')
                  ? PreviewKind.json
                  : lower.endsWith('.md') || lower.endsWith('.markdown')
                      ? PreviewKind.markdown
                      : PreviewKind.text;
      if (!mounted) return;
      setState(() {
        _showSource = false;
        _localDoc = PreviewDocument(
          title: name,
          kind: kind,
          content: text,
          filePath: path,
        );
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open file: $e')),
      );
    }
  }

  Future<void> _openInBrowser(PreviewDocument doc) async {
    if (doc.filePath != null && File(doc.filePath!).existsSync()) {
      if (Platform.isLinux) {
        await Process.start('xdg-open', [doc.filePath!], mode: ProcessStartMode.detached);
      }
      return;
    }
    final ext = switch (doc.kind) {
      PreviewKind.html => 'html',
      PreviewKind.svg => 'svg',
      PreviewKind.markdown => 'md',
      PreviewKind.json => 'json',
      PreviewKind.image => 'png',
      PreviewKind.text => 'txt',
    };
    final tmp = File(
      '${Directory.systemTemp.path}/artoo_preview_${DateTime.now().millisecondsSinceEpoch}.$ext',
    );
    await tmp.writeAsString(doc.content);
    if (Platform.isLinux) {
      await Process.start('xdg-open', [tmp.path], mode: ProcessStartMode.detached);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Opened preview in default app: ${tmp.path}'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// Simple readable text extraction for inline HTML preview.
  String _htmlToReadableMarkdown(String html) {
    var s = html;
    s = s.replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), '');
    s = s.replaceAllMapped(
      RegExp(r'<h1[^>]*>([\s\S]*?)</h1>', caseSensitive: false),
      (m) => '\n# ${_stripTags(m.group(1) ?? '')}\n',
    );
    s = s.replaceAllMapped(
      RegExp(r'<h2[^>]*>([\s\S]*?)</h2>', caseSensitive: false),
      (m) => '\n## ${_stripTags(m.group(1) ?? '')}\n',
    );
    s = s.replaceAllMapped(
      RegExp(r'<h3[^>]*>([\s\S]*?)</h3>', caseSensitive: false),
      (m) => '\n### ${_stripTags(m.group(1) ?? '')}\n',
    );
    s = s.replaceAllMapped(
      RegExp(r'<li[^>]*>([\s\S]*?)</li>', caseSensitive: false),
      (m) => '- ${_stripTags(m.group(1) ?? '')}\n',
    );
    s = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    s = s.replaceAll(RegExp(r'</p>', caseSensitive: false), '\n\n');
    s = _stripTags(s);
    s = s.replaceAll('&amp;', '&').replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&nbsp;', ' ');
    return s.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  String _stripTags(String s) => s.replaceAll(RegExp(r'<[^>]+>'), '').trim();

  @override
  void didUpdateWidget(PreviewPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.document != oldWidget.document && widget.document != null) {
      _localDoc = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final doc = _localDoc ?? widget.document;

    return StyledSurface(
      variant: SurfaceVariant.inset,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                doc?.kind.icon ?? Icons.preview_outlined,
                size: 18,
                color: p.accentB,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  doc == null ? 'Document Preview' : '${doc.title} • ${doc.kind.label}',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: p.onSurface,
                  ),
                ),
              ),
              FilterChip(
                visualDensity: VisualDensity.compact,
                label: const Text('Auto', style: TextStyle(fontSize: 10.5)),
                selected: widget.autoPreview,
                onSelected: widget.onAutoPreviewChanged,
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: _pickLocalFile,
                icon: const Icon(Icons.file_open_outlined, size: 14),
                label: const Text('Open File', style: TextStyle(fontSize: 11)),
              ),
              if (doc != null) ...[
                const SizedBox(width: 6),
                if (doc.kind == PreviewKind.html || doc.kind == PreviewKind.markdown)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => setState(() => _showSource = !_showSource),
                    icon: Icon(
                      _showSource ? Icons.visibility_outlined : Icons.code,
                      size: 14,
                    ),
                    label: Text(
                      _showSource ? 'Rendered' : 'Source',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => _openInBrowser(doc),
                  icon: const Icon(Icons.open_in_browser, size: 14),
                  label: Text(
                    doc.kind == PreviewKind.html || doc.kind == PreviewKind.svg
                        ? 'Open in Browser'
                        : 'Open File',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Copy content',
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: doc.content));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Copied preview content'),
                        duration: Duration(seconds: 1),
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 16),
                ),
              ],
              IconButton(
                tooltip: 'Back to Chat',
                visualDensity: VisualDensity.compact,
                onPressed: widget.onClose,
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
          const Divider(height: 16),
          Expanded(
            child: doc == null
                ? Center(
                    child: Text(
                      'Generate an HTML page, SVG, JSON, or Markdown document — or click Preview on any reply — to inspect it here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: widget.fontSize - 0.5,
                        color: p.onSurface.withValues(alpha: 0.65),
                      ),
                    ),
                  )
                : doc.kind == PreviewKind.image && doc.filePath != null
                    ? InteractiveViewer(
                        minScale: 0.25,
                        maxScale: 8.0,
                        child: Center(
                          child: Image.file(
                            File(doc.filePath!),
                            fit: BoxFit.contain,
                          ),
                        ),
                      )
                    : SingleChildScrollView(
                    padding: const EdgeInsets.all(6),
                    child: _showSource || doc.kind == PreviewKind.json || doc.kind == PreviewKind.svg
                        ? SelectableText(
                            doc.content,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: widget.fontSize - 1,
                              height: 1.5,
                              color: p.onSurface,
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (doc.kind == PreviewKind.html) ...[
                                Container(
                                  width: double.infinity,
                                  margin: const EdgeInsets.only(bottom: 12),
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: p.accentB.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: p.accentB.withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Text(
                                    'Inline readable view shown below. Click "Open in Browser" for full CSS & JavaScript rendering.',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: p.onSurface,
                                    ),
                                  ),
                                ),
                              ],
                              MarkdownBody(
                                data: doc.kind == PreviewKind.html
                                    ? _htmlToReadableMarkdown(doc.content)
                                    : doc.content,
                                selectable: true,
                                styleSheet: MarkdownStyleSheet(
                                  p: TextStyle(
                                    fontSize: widget.fontSize,
                                    height: 1.6,
                                    color: p.onSurface,
                                  ),
                                  h1: TextStyle(
                                    fontSize: widget.fontSize + 8,
                                    fontWeight: FontWeight.w800,
                                    color: p.onSurface,
                                  ),
                                  h2: TextStyle(
                                    fontSize: widget.fontSize + 5,
                                    fontWeight: FontWeight.w700,
                                    color: p.onSurface,
                                  ),
                                  h3: TextStyle(
                                    fontSize: widget.fontSize + 2,
                                    fontWeight: FontWeight.w700,
                                    color: p.onSurface,
                                  ),
                                  code: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: widget.fontSize - 1,
                                    color: p.onSurface,
                                    backgroundColor: Colors.black.withValues(alpha: p.isDark ? 0.38 : 0.08),
                                  ),
                                  listBullet: TextStyle(
                                    fontSize: widget.fontSize,
                                    color: p.accentB,
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}
