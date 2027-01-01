import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;

import '../../themes/app_themes.dart';

class ChatImageViewData {
  final String mime;
  final String dataBase64;
  final String? name;

  const ChatImageViewData({
    required this.mime,
    required this.dataBase64,
    this.name,
  });
}

class ChatMessageViewData {
  final String? localKey;
  final int? seq;
  final String role;
  final String content;
  final String? reasoning;
  final int tokenEstimate;
  final bool pinned;
  final bool isStreaming;
  final List<ChatImageViewData> images;

  const ChatMessageViewData({
    this.localKey,
    this.seq,
    required this.role,
    required this.content,
    this.reasoning,
    this.tokenEstimate = 0,
    this.pinned = false,
    this.isStreaming = false,
    this.images = const [],
  });

  ChatMessageViewData copyWith({
    String? localKey,
    int? seq,
    String? content,
    String? reasoning,
    int? tokenEstimate,
    bool? pinned,
    bool? isStreaming,
    List<ChatImageViewData>? images,
  }) {
    return ChatMessageViewData(
      localKey: localKey ?? this.localKey,
      seq: seq ?? this.seq,
      role: role,
      content: content ?? this.content,
      reasoning: reasoning ?? this.reasoning,
      tokenEstimate: tokenEstimate ?? this.tokenEstimate,
      pinned: pinned ?? this.pinned,
      isStreaming: isStreaming ?? this.isStreaming,
      images: images ?? this.images,
    );
  }
}

class MessageBubble extends StatefulWidget {
  final ChatMessageViewData message;
  final double fontSize;
  final VoidCallback? onTogglePin;
  final VoidCallback? onFork;
  final VoidCallback? onEdit;
  final VoidCallback? onRetry;
  final VoidCallback? onSpeak;
  final VoidCallback? onPreview;
  final bool isSpeaking;

  const MessageBubble({
    super.key,
    required this.message,
    this.fontSize = 14.5,
    this.onTogglePin,
    this.onFork,
    this.onEdit,
    this.onRetry,
    this.onSpeak,
    this.onPreview,
    this.isSpeaking = false,
  });

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble> {
  bool _showReasoning = false;
  bool _hovered = false;
  final Map<String, Uint8List?> _decodedImages = {};

  Uint8List? _decodeCached(String dataBase64) {
    if (_decodedImages.containsKey(dataBase64)) {
      return _decodedImages[dataBase64];
    }
    Uint8List? bytes;
    try {
      bytes = base64Decode(dataBase64);
    } catch (_) {
      bytes = null;
    }
    _decodedImages[dataBase64] = bytes;
    return bytes;
  }

  @override
  void didUpdateWidget(covariant MessageBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message.images != widget.message.images) {
      final activeKeys = widget.message.images.map((i) => i.dataBase64).toSet();
      _decodedImages.removeWhere((k, _) => !activeKeys.contains(k));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final msg = widget.message;
    final isUser = msg.role == 'user';
    final hasReasoning =
        msg.reasoning != null && msg.reasoning!.trim().isNotEmpty;

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxCardWidth = isUser
            ? (constraints.maxWidth * 0.86).clamp(0.0, 820.0)
            : constraints.maxWidth.clamp(0.0, 960.0);
        final showActionsBright = _hovered || msg.pinned || widget.isSpeaking;
        return MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: Align(
            alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: isUser ? 0 : mathMinWidth(constraints.maxWidth, 960.0),
                maxWidth: maxCardWidth,
              ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: StyledSurface(
                width: isUser ? null : double.infinity,
                variant: isUser ? SurfaceVariant.raised : SurfaceVariant.inset,
                enableBlur: false,
                borderColor: msg.pinned
                    ? context.semanticColors.warning.withValues(alpha: 0.7)
                    : isUser
                        ? p.accentA.withValues(alpha: 0.45)
                        : p.onSurface.withValues(alpha: 0.08),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Row(
                  children: [
                    Text(
                      isUser ? 'You' : 'Artoo',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: isUser ? p.accentB : p.accentA,
                      ),
                    ),
                    if (msg.seq != null) ...[
                      const SizedBox(width: 6),
                      Text(
                        '#${msg.seq}',
                        style: TextStyle(
                          fontSize: 10,
                          color: p.onSurface.withValues(alpha: 0.42),
                        ),
                      ),
                    ],
                    if (msg.tokenEstimate > 0) ...[
                      const SizedBox(width: 6),
                      Text(
                        '~${msg.tokenEstimate} tok',
                        style: TextStyle(
                          fontSize: 10,
                          color: p.onSurface.withValues(alpha: 0.42),
                        ),
                      ),
                    ],
                    if (msg.pinned) ...[
                      const SizedBox(width: 6),
                      Icon(
                        Icons.push_pin,
                        size: 11,
                        color: context.semanticColors.warning,
                      ),
                    ],
                    const Spacer(),
                    if (!msg.isStreaming && msg.seq != null) ...[
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 140),
                        opacity: showActionsBright ? 1.0 : 0.30,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                      if (widget.onTogglePin != null)
                        _BubbleIconAction(
                          tooltip: msg.pinned
                              ? 'Unpin message'
                              : 'Pin message (kept across compaction)',
                          icon: msg.pinned
                              ? Icons.push_pin
                              : Icons.push_pin_outlined,
                          color: msg.pinned
                              ? context.semanticColors.warning
                              : p.onSurface.withValues(alpha: 0.45),
                          onTap: widget.onTogglePin!,
                        ),
                      if (widget.onFork != null)
                        _BubbleIconAction(
                          tooltip: 'Fork chat from here',
                          icon: Icons.call_split_rounded,
                          color: p.onSurface.withValues(alpha: 0.45),
                          onTap: widget.onFork!,
                        ),
                      if (isUser && widget.onEdit != null)
                        _BubbleIconAction(
                          tooltip: 'Edit & regenerate',
                          icon: Icons.edit_outlined,
                          color: p.onSurface.withValues(alpha: 0.45),
                          onTap: widget.onEdit!,
                        ),
                      if (!isUser && widget.onRetry != null)
                        _BubbleIconAction(
                          tooltip: 'Retry reply',
                          icon: Icons.refresh_rounded,
                          color: p.onSurface.withValues(alpha: 0.45),
                          onTap: widget.onRetry!,
                        ),
                          ],
                        ),
                      ),
                    ],
                    if (!isUser && !msg.isStreaming && msg.content.isNotEmpty && widget.onPreview != null) ...[
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: widget.onPreview!,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: p.accentA.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: p.accentA.withValues(alpha: 0.42),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.preview_outlined,
                                size: 13,
                                color: p.onSurface.withValues(alpha: 0.9),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Preview',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: p.onSurface.withValues(alpha: 0.9),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    if (!isUser && !msg.isStreaming && msg.content.isNotEmpty && widget.onSpeak != null) ...[
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: widget.onSpeak!,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: widget.isSpeaking
                                ? p.accentB.withValues(alpha: 0.22)
                                : p.onSurface.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: widget.isSpeaking
                                  ? p.accentB.withValues(alpha: 0.65)
                                  : p.onSurface.withValues(alpha: 0.16),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                widget.isSpeaking
                                    ? Icons.stop_rounded
                                    : Icons.volume_up_outlined,
                                size: 14,
                                color: widget.isSpeaking
                                    ? p.accentB
                                    : p.onSurface.withValues(alpha: 0.9),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                widget.isSpeaking ? 'Stop' : 'Read aloud',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: widget.isSpeaking
                                      ? p.accentB
                                      : p.onSurface.withValues(alpha: 0.9),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    if (msg.content.isNotEmpty)
                      _BubbleIconAction(
                        tooltip: 'Copy message',
                        icon: Icons.copy_rounded,
                        color: p.onSurface.withValues(alpha: 0.45),
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: msg.content));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Copied message'),
                              duration: Duration(seconds: 1),
                            ),
                          );
                        },
                      ),
                  ],
                ),
                if (hasReasoning) ...[
                  const SizedBox(height: 6),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () =>
                        setState(() => _showReasoning = !_showReasoning),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.onSurface.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _showReasoning
                                ? Icons.expand_less
                                : Icons.expand_more,
                            size: 14,
                            color: p.accentB,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Reasoning',
                            style: TextStyle(
                              fontSize: 11,
                              color: p.onSurface.withValues(alpha: 0.72),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_showReasoning) ...[
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: p.onSurface.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        msg.reasoning!,
                        style: TextStyle(
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                          color: p.onSurface.withValues(alpha: 0.68),
                        ),
                      ),
                    ),
                  ],
                ],
                if (msg.images.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: msg.images.map((img) {
                      final bytes = _decodeCached(img.dataBase64);
                      if (bytes == null) return const SizedBox.shrink();
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(
                          bytes,
                          width: 148,
                          height: 112,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 6),
                if (msg.content.isEmpty && msg.isStreaming)
                  Text(
                    hasReasoning ? 'Thinking…' : '…',
                    style: TextStyle(
                      fontSize: widget.fontSize,
                      fontStyle: hasReasoning ? FontStyle.italic : FontStyle.normal,
                      color: p.onSurface.withValues(alpha: 0.6),
                    ),
                  )
                else if (isUser)
                  SelectableText(
                    msg.content,
                    style: TextStyle(
                      fontSize: widget.fontSize,
                      height: 1.54,
                      color: p.onSurface,
                    ),
                  )
                else if (msg.isStreaming)
                  // Render lightweight plain Text while streaming to prevent incomplete
                  // Markdown AST flicker and broken bullet-only repaints during rapid tool calls.
                  Text(
                    msg.content,
                    style: TextStyle(
                      fontSize: widget.fontSize,
                      height: 1.54,
                      color: p.onSurface,
                    ),
                  )
                else
                  _RichMarkdownBody(text: msg.content, fontSize: widget.fontSize),
              ],
            ),
          ),
        ),
      ),
      ),
    );
      },
    );
  }
}

double mathMinWidth(double a, double b) => a < b ? a : b;

class _BubbleIconAction extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _BubbleIconAction({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Icon(icon, size: 13, color: color),
        ),
      ),
    );
  }
}

class _RichMarkdownBody extends StatefulWidget {
  final String text;
  final double fontSize;
  const _RichMarkdownBody({required this.text, required this.fontSize});

  @override
  State<_RichMarkdownBody> createState() => _RichMarkdownBodyState();
}

class _RichMarkdownBodyState extends State<_RichMarkdownBody> {
  Widget? _cached;
  String? _cachedText;
  double? _cachedFontSize;
  String? _cachedPaletteId;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (_cached != null &&
        _cachedText == widget.text &&
        _cachedFontSize == widget.fontSize &&
        _cachedPaletteId == p.id) {
      return _cached!;
    }
    final codeBg = p.isDark
        ? Colors.black.withValues(alpha: 0.42)
        : Colors.black.withValues(alpha: 0.08);
    final codeFg = p.isDark
        ? const Color(0xFFFFE5B4)
        : p.onSurface;

    final styleSheet = MarkdownStyleSheet(
      p: TextStyle(fontSize: widget.fontSize, height: 1.54, color: p.onSurface),
      h1: TextStyle(
        fontSize: widget.fontSize + 6.5,
        fontWeight: FontWeight.w800,
        color: p.onSurface,
      ),
      h2: TextStyle(
        fontSize: widget.fontSize + 3.5,
        fontWeight: FontWeight.w700,
        color: p.onSurface,
      ),
      h3: TextStyle(
        fontSize: widget.fontSize + 1.5,
        fontWeight: FontWeight.w700,
        color: p.onSurface,
      ),
      strong: TextStyle(fontWeight: FontWeight.w700, color: p.onSurface),
      em: TextStyle(fontStyle: FontStyle.italic, color: p.onSurface),
      a: TextStyle(
        color: p.accentB,
        decoration: TextDecoration.underline,
        decorationColor: p.accentB.withValues(alpha: 0.72),
      ),
      code: TextStyle(
        fontFamily: 'monospace',
        fontSize: widget.fontSize - 1.2,
        color: codeFg,
        backgroundColor: codeBg,
      ),
      codeblockDecoration: const BoxDecoration(),
      codeblockPadding: EdgeInsets.zero,
      blockquote: TextStyle(
        fontSize: widget.fontSize - 0.5,
        color: p.onSurface.withValues(alpha: 0.9),
        fontStyle: FontStyle.italic,
      ),
      blockquoteDecoration: BoxDecoration(
        color: p.onSurface.withValues(alpha: 0.06),
        border: Border(
          left: BorderSide(color: p.accentB, width: 3),
        ),
        borderRadius: BorderRadius.circular(4),
      ),
      tableHead: TextStyle(
        fontSize: widget.fontSize - 1.5,
        fontWeight: FontWeight.w700,
        color: p.onSurface,
      ),
      tableBody: TextStyle(fontSize: widget.fontSize - 1.5, color: p.onSurface),
      tableBorder: TableBorder.all(
        color: p.onSurface.withValues(alpha: 0.16),
        width: 1,
      ),
      tableCellsPadding:
          const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: p.onSurface.withValues(alpha: 0.14)),
        ),
      ),
      listBullet: TextStyle(color: p.accentB, fontSize: 13.5),
    );

    final built = MarkdownBody(
      data: widget.text,
      selectable: true,
      extensionSet: md.ExtensionSet.gitHubFlavored,
      styleSheet: styleSheet,
      builders: {
        'pre': _CopyableCodeBlockBuilder(palette: p),
      },
      onTapLink: (_, href, _) {
        if (href == null || href.isEmpty) return;
        Clipboard.setData(ClipboardData(text: href));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Copied link: $href'),
            duration: const Duration(seconds: 2),
          ),
        );
      },
    );
    _cached = built;
    _cachedText = widget.text;
    _cachedFontSize = widget.fontSize;
    _cachedPaletteId = p.id;
    return built;
  }
}

class _CopyableCodeBlockBuilder extends MarkdownElementBuilder {
  final AppPalette palette;
  _CopyableCodeBlockBuilder({required this.palette});

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final rawText = element.textContent;
    String lang = '';
    final children = element.children;
    if (children != null && children.isNotEmpty) {
      final first = children.first;
      if (first is md.Element && first.tag == 'code') {
        final cls = first.attributes['class'] ?? '';
        if (cls.startsWith('language-')) {
          lang = cls.substring('language-'.length).trim();
        }
      }
    }
    return _CodeBlockCard(
      code: rawText.trimRight(),
      language: lang,
      palette: palette,
    );
  }
}

class _CodeBlockCard extends StatelessWidget {
  final String code;
  final String language;
  final AppPalette palette;

  const _CodeBlockCard({
    required this.code,
    required this.language,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final bg = p.isDark
        ? Colors.black.withValues(alpha: 0.38)
        : Colors.black.withValues(alpha: 0.055);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.onSurface.withValues(alpha: 0.14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: p.onSurface.withValues(alpha: 0.05),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(9)),
            ),
            child: Row(
              children: [
                Text(
                  language.isEmpty ? 'code' : language,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    fontFamily: 'monospace',
                    color: p.accentB,
                  ),
                ),
                const Spacer(),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: code));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Copied code block'),
                        duration: Duration(seconds: 1),
                      ),
                    );
                  },
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.copy_rounded,
                          size: 12,
                          color: p.onSurface.withValues(alpha: 0.72),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Copy',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: p.onSurface.withValues(alpha: 0.72),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(10),
            child: SelectableText(
              code,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12.2,
                height: 1.42,
                color: p.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
