import 'package:xml/xml.dart';

import 'parsed_document.dart';

/// Parses XHTML / HTML content into structured [DocumentBlock] lists,
/// extracting inline styles, images, internal anchors, footnotes, and RTL hints.
class HtmlBlockParser {
  static final RegExp _rtlCharPattern = RegExp(
    r'[\u0590-\u08FF\uFB1D-\uFDFD\uFE70-\uFEFC]',
  );

  static BookTextDirection detectDirectionFromText(String text) {
    if (text.isEmpty) return BookTextDirection.ltr;
    final sample = text.length > 600 ? text.substring(0, 600) : text;
    final rtlMatches = _rtlCharPattern.allMatches(sample).length;
    final latinMatches = RegExp(r'[A-Za-z]').allMatches(sample).length;
    return rtlMatches > latinMatches && rtlMatches >= 8
        ? BookTextDirection.rtl
        : BookTextDirection.ltr;
  }

  /// Parses HTML/XHTML into blocks plus discovered inline footnotes (`id -> text`).
  static ({
    List<DocumentBlock> blocks,
    Map<String, String> footnotes,
    BookTextDirection direction,
  }) parse(
    String html, {
    String Function(String rawSrc)? imageKeyResolver,
  }) {
    final cleaned = sanitizeToParseableXml(html);
    final footnotes = <String, String>{};
    final blocks = <DocumentBlock>[];
    var detectedDir = BookTextDirection.ltr;

    try {
      final doc = XmlDocument.parse(cleaned);
      final rootDir = doc.rootElement.getAttribute('dir')?.toLowerCase();
      if (rootDir == 'rtl') detectedDir = BookTextDirection.rtl;

      final body = doc.descendants
              .whereType<XmlElement>()
              .where((e) => e.name.local.toLowerCase() == 'body')
              .firstOrNull ??
          doc.rootElement;
      if (body.getAttribute('dir')?.toLowerCase() == 'rtl') {
        detectedDir = BookTextDirection.rtl;
      }

      // First pass: collect footnote definitions (aside epub:type="footnote" or id starting with fn/note).
      for (final el in body.descendants.whereType<XmlElement>()) {
        final id = el.getAttribute('id');
        if (id == null || id.isEmpty) continue;
        final epubType = el.attributes
            .where((a) => a.name.local == 'type')
            .map((a) => a.value.toLowerCase())
            .firstOrNull;
        final isNoteTag = el.name.local == 'aside' ||
            (epubType != null &&
                (epubType.contains('footnote') || epubType.contains('endnote'))) ||
            RegExp(r'^(fn|note|footnote)[-_]?\d+', caseSensitive: false)
                .hasMatch(id);
        if (isNoteTag) {
          final txt = _collapseWhitespace(el.innerText);
          if (txt.isNotEmpty) footnotes[id] = txt;
        }
      }

      final pendingAnchors = <String>[];
      _addElementAnchors(body, pendingAnchors);
      _walkContainer(body, blocks, imageKeyResolver, pendingAnchors);
    } catch (_) {
      // Tolerant regex fallback for malformed real-world HTML.
      final fallbackBlocks = _fallbackParseHtml(html, imageKeyResolver);
      blocks.addAll(fallbackBlocks);
    }

    if (detectedDir == BookTextDirection.ltr) {
      final combined = blocks.take(12).map((b) => b.plainText).join(' ');
      detectedDir = detectDirectionFromText(combined);
    }

    return (blocks: blocks, footnotes: footnotes, direction: detectedDir);
  }

  static void _addElementAnchors(XmlElement el, List<String> target) {
    final id = el.getAttribute('id')?.trim();
    if (id != null && id.isNotEmpty && !target.contains(id)) {
      target.add(id);
    }
    final name = el.getAttribute('name')?.trim();
    if (name != null && name.isNotEmpty && !target.contains(name)) {
      target.add(name);
    }
  }

  static List<String> _collectDescendantAnchors(XmlElement el) {
    final found = <String>[];
    _addElementAnchors(el, found);
    for (final desc in el.descendants.whereType<XmlElement>()) {
      _addElementAnchors(desc, found);
    }
    return found;
  }

  static DocumentBlock _attachAnchors(
    DocumentBlock block,
    List<String> pendingAnchors, {
    List<String> elementAnchors = const [],
  }) {
    if (pendingAnchors.isEmpty && elementAnchors.isEmpty) return block;
    final all = <String>[];
    void addUnique(String? id) {
      final trimmed = id?.trim();
      if (trimmed != null && trimmed.isNotEmpty && !all.contains(trimmed)) {
        all.add(trimmed);
      }
    }

    for (final id in pendingAnchors) {
      addUnique(id);
    }
    pendingAnchors.clear();
    addUnique(block.anchorId);
    for (final id in block.extraAnchorIds) {
      addUnique(id);
    }
    for (final id in elementAnchors) {
      addUnique(id);
    }
    if (all.isEmpty) return block;
    return DocumentBlock(
      type: block.type,
      runs: block.runs,
      imageKey: block.imageKey,
      caption: block.caption,
      anchorId: all.first,
      extraAnchorIds: all.length > 1 ? all.sublist(1) : const [],
    );
  }

  static void _walkContainer(
    XmlElement element,
    List<DocumentBlock> out,
    String Function(String)? imageKeyResolver,
    List<String> pendingAnchors,
  ) {
    final inlineBuffer = <TextRun>[];

    void flushInline() {
      final normalized = _normalizeRuns(inlineBuffer);
      inlineBuffer.clear();
      if (normalized.isNotEmpty) {
        out.add(
          _attachAnchors(
            DocumentBlock(type: DocumentBlockType.paragraph, runs: normalized),
            pendingAnchors,
          ),
        );
      }
    }

    for (final node in element.children) {
      if (node is XmlText) {
        final text = node.value;
        if (text.trim().isNotEmpty) {
          inlineBuffer.add(TextRun(text: text));
        }
        continue;
      }
      if (node is! XmlElement) continue;
      final tag = node.name.local.toLowerCase();
      if (tag == 'script' || tag == 'style' || tag == 'head') {
        continue;
      }
      if (tag == 'nav') {
        if (node.getAttribute('hidden') != null) continue;
        final epubType = node.attributes
            .where((a) => a.name.local == 'type')
            .map((a) => a.value.toLowerCase())
            .firstOrNull;
        if (epubType == 'landmarks' || epubType == 'page-list') {
          continue;
        }
        flushInline();
        _addElementAnchors(node, pendingAnchors);
        _walkContainer(node, out, imageKeyResolver, pendingAnchors);
        continue;
      }

      switch (tag) {
        case 'h1':
        case 'h2':
        case 'h3':
        case 'h4':
        case 'h5':
        case 'h6':
          flushInline();
          final anchors = _collectDescendantAnchors(node);
          final runs = _collectInlineRuns(node);
          if (runs.isNotEmpty) {
            final type = switch (tag) {
              'h1' => DocumentBlockType.heading1,
              'h2' => DocumentBlockType.heading2,
              _ => DocumentBlockType.heading3,
            };
            out.add(
              _attachAnchors(
                DocumentBlock(type: type, runs: runs),
                pendingAnchors,
                elementAnchors: anchors,
              ),
            );
          } else {
            pendingAnchors.addAll(anchors);
          }
        case 'p':
          flushInline();
          final anchors = _collectDescendantAnchors(node);
          // Extract any images embedded inside the paragraph first.
          for (final img in node.descendants
              .whereType<XmlElement>()
              .where((e) => e.name.local.toLowerCase() == 'img')) {
            _addImageBlock(img, out, imageKeyResolver, pendingAnchors);
          }
          final runs = _collectInlineRuns(node);
          if (runs.isNotEmpty) {
            out.add(
              _attachAnchors(
                DocumentBlock(
                  type: DocumentBlockType.paragraph,
                  runs: runs,
                ),
                pendingAnchors,
                elementAnchors: anchors,
              ),
            );
          } else {
            pendingAnchors.addAll(anchors);
          }
        case 'blockquote':
          flushInline();
          final anchors = _collectDescendantAnchors(node);
          final runs = _collectInlineRuns(node);
          if (runs.isNotEmpty) {
            out.add(
              _attachAnchors(
                DocumentBlock(
                  type: DocumentBlockType.blockquote,
                  runs: runs,
                ),
                pendingAnchors,
                elementAnchors: anchors,
              ),
            );
          } else {
            pendingAnchors.addAll(anchors);
          }
        case 'pre':
          flushInline();
          final anchors = _collectDescendantAnchors(node);
          final codeText = node.innerText.trimRight();
          if (codeText.isNotEmpty) {
            out.add(
              _attachAnchors(
                DocumentBlock(
                  type: DocumentBlockType.code,
                  runs: [TextRun(text: codeText, monospace: true)],
                ),
                pendingAnchors,
                elementAnchors: anchors,
              ),
            );
          } else {
            pendingAnchors.addAll(anchors);
          }
        case 'li':
          flushInline();
          _addElementAnchors(node, pendingAnchors);
          final hasNestedList = node.children.whereType<XmlElement>().any((c) {
            final t = c.name.local.toLowerCase();
            return t == 'ol' || t == 'ul';
          });
          if (hasNestedList) {
            final directRuns = <TextRun>[];
            final itemAnchors = <String>[];
            for (final child in node.children) {
              if (child is XmlElement) {
                final cTag = child.name.local.toLowerCase();
                if (cTag == 'ol' || cTag == 'ul') {
                  final normalized = _normalizeRuns(directRuns);
                  directRuns.clear();
                  if (normalized.isNotEmpty) {
                    out.add(
                      _attachAnchors(
                        DocumentBlock(
                          type: DocumentBlockType.listItem,
                          runs: normalized,
                        ),
                        pendingAnchors,
                        elementAnchors: itemAnchors,
                      ),
                    );
                    itemAnchors.clear();
                  }
                  _addElementAnchors(child, pendingAnchors);
                  _walkContainer(child, out, imageKeyResolver, pendingAnchors);
                  continue;
                }
                itemAnchors.addAll(_collectDescendantAnchors(child));
                directRuns.addAll(_collectInlineRunsFromNode(child));
              } else if (child is XmlText) {
                final t = child.value.replaceAll(RegExp(r'\s+'), ' ');
                if (t.trim().isNotEmpty) {
                  directRuns.add(TextRun(text: t));
                }
              }
            }
            final remaining = _normalizeRuns(directRuns);
            if (remaining.isNotEmpty) {
              out.add(
                _attachAnchors(
                  DocumentBlock(
                    type: DocumentBlockType.listItem,
                    runs: remaining,
                  ),
                  pendingAnchors,
                  elementAnchors: itemAnchors,
                ),
              );
            }
          } else {
            final anchors = _collectDescendantAnchors(node);
            final runs = _collectInlineRuns(node);
            if (runs.isNotEmpty) {
              out.add(
                _attachAnchors(
                  DocumentBlock(
                    type: DocumentBlockType.listItem,
                    runs: runs,
                  ),
                  pendingAnchors,
                  elementAnchors: anchors,
                ),
              );
            } else {
              pendingAnchors.addAll(anchors);
            }
          }
        case 'img':
        case 'image':
          flushInline();
          _addElementAnchors(node, pendingAnchors);
          _addImageBlock(node, out, imageKeyResolver, pendingAnchors);
        case 'hr':
        case 'pagebreak':
          flushInline();
          _addElementAnchors(node, pendingAnchors);
          out.add(const DocumentBlock(type: DocumentBlockType.divider));
        case 'div':
        case 'section':
        case 'article':
        case 'main':
        case 'ul':
        case 'ol':
        case 'dl':
        case 'dt':
        case 'dd':
        case 'center':
        case 'figure':
        case 'aside':
        case 'header':
        case 'footer':
        case 'table':
        case 'thead':
        case 'tbody':
        case 'tr':
        case 'td':
        case 'th':
          flushInline();
          _addElementAnchors(node, pendingAnchors);
          _walkContainer(node, out, imageKeyResolver, pendingAnchors);
        default:
          // Preserve inline anchors like <a id="ch2"/> or <a name="sec1"/>
          pendingAnchors.addAll(_collectDescendantAnchors(node));
          inlineBuffer.addAll(_collectInlineRunsFromNode(node));
      }
    }

    flushInline();
  }

  static void _addImageBlock(
    XmlElement img,
    List<DocumentBlock> out,
    String Function(String)? imageKeyResolver,
    List<String> pendingAnchors,
  ) {
    final src = img.getAttribute('src') ??
        img.attributes
            .where((a) => a.name.local == 'href')
            .map((a) => a.value)
            .firstOrNull;
    if (src == null || src.trim().isEmpty) return;
    final key = imageKeyResolver != null ? imageKeyResolver(src) : src;
    final alt = img.getAttribute('alt')?.trim();
    out.add(
      _attachAnchors(
        DocumentBlock(
          type: DocumentBlockType.image,
          imageKey: key,
          caption: (alt != null && alt.isNotEmpty) ? alt : null,
        ),
        pendingAnchors,
      ),
    );
  }

  static List<TextRun> _collectInlineRunsFromNode(XmlElement element) {
    final tag = element.name.local.toLowerCase();
    final isBold = tag == 'b' || tag == 'strong';
    final isItalic = tag == 'i' || tag == 'em' || tag == 'cite';
    final isUnderline = tag == 'u' || tag == 'ins';
    final isMonospace = tag == 'code' || tag == 'tt' || tag == 'kbd';
    String? linkHref;
    String? footnoteId;
    if (tag == 'a') {
      final rawHref = element.getAttribute('href');
      if (rawHref != null && rawHref.isNotEmpty) {
        linkHref = rawHref;
        final epubType = element.attributes
            .where((a) => a.name.local == 'type')
            .map((a) => a.value.toLowerCase())
            .firstOrNull;
        final hashIdx = rawHref.indexOf('#');
        final targetId = hashIdx >= 0 ? rawHref.substring(hashIdx + 1) : null;
        if (targetId != null &&
            targetId.isNotEmpty &&
            (epubType?.contains('noteref') == true ||
                RegExp(r'^(fn|note|footnote)', caseSensitive: false)
                    .hasMatch(targetId) ||
                element.parentElement?.name.local.toLowerCase() == 'sup')) {
          footnoteId = targetId;
        }
      }
    }
    return _collectInlineRuns(
      element,
      bold: isBold,
      italic: isItalic,
      underline: isUnderline,
      monospace: isMonospace,
      footnoteId: footnoteId,
      linkHref: linkHref,
    );
  }

  static List<TextRun> _collectInlineRuns(
    XmlNode node, {
    bool bold = false,
    bool italic = false,
    bool underline = false,
    bool monospace = false,
    String? footnoteId,
    String? linkHref,
  }) {
    final out = <TextRun>[];

    void visit(
      XmlNode current,
      bool b,
      bool i,
      bool u,
      bool m,
      String? fn,
      String? href,
    ) {
      if (current is XmlText) {
        final t = current.value.replaceAll(RegExp(r'\s+'), ' ');
        if (t.isNotEmpty) {
          out.add(
            TextRun(
              text: t,
              bold: b,
              italic: i,
              underline: u,
              monospace: m,
              footnoteId: fn,
              linkHref: href,
            ),
          );
        }
        return;
      }
      if (current is! XmlElement) return;
      final tag = current.name.local.toLowerCase();
      if (tag == 'br') {
        out.add(const TextRun(text: '\n'));
        return;
      }
      if (tag == 'img' || tag == 'script' || tag == 'style') return;

      final nextB = b || tag == 'b' || tag == 'strong';
      final nextI = i || tag == 'i' || tag == 'em' || tag == 'cite';
      final nextU = u || tag == 'u' || tag == 'ins';
      final nextM = m || tag == 'code' || tag == 'tt' || tag == 'kbd';

      var nextFn = fn;
      var nextHref = href;
      if (tag == 'a') {
        final rawHref = current.getAttribute('href');
        if (rawHref != null && rawHref.isNotEmpty) {
          nextHref = rawHref;
          final epubType = current.attributes
              .where((a) => a.name.local == 'type')
              .map((a) => a.value.toLowerCase())
              .firstOrNull;
          final hashIdx = rawHref.indexOf('#');
          final targetId = hashIdx >= 0 ? rawHref.substring(hashIdx + 1) : null;
          if (targetId != null &&
              targetId.isNotEmpty &&
              (epubType?.contains('noteref') == true ||
                  RegExp(r'^(fn|note|footnote)', caseSensitive: false)
                      .hasMatch(targetId) ||
                  current.parentElement?.name.local.toLowerCase() == 'sup')) {
            nextFn = targetId;
          }
        }
      }

      for (final child in current.children) {
        visit(child, nextB, nextI, nextU, nextM, nextFn, nextHref);
      }
    }

    for (final child in node.children) {
      visit(child, bold, italic, underline, monospace, footnoteId, linkHref);
    }
    return _normalizeRuns(out);
  }

  static List<TextRun> _normalizeRuns(List<TextRun> runs) {
    if (runs.isEmpty) return const [];
    final trimmed = <TextRun>[];
    for (var idx = 0; idx < runs.length; idx++) {
      var t = runs[idx].text;
      if (idx == 0) t = t.trimLeft();
      if (idx == runs.length - 1) t = t.trimRight();
      if (t.isEmpty) continue;
      trimmed.add(
        TextRun(
          text: t,
          bold: runs[idx].bold,
          italic: runs[idx].italic,
          underline: runs[idx].underline,
          monospace: runs[idx].monospace,
          footnoteId: runs[idx].footnoteId,
          linkHref: runs[idx].linkHref,
        ),
      );
    }
    return trimmed;
  }

  static String sanitizeToParseableXml(String html, {bool wrapFragment = true}) {
    var s = html;
    // Strip UTF-8 BOM if present.
    if (s.startsWith('\uFEFF')) {
      s = s.substring(1);
    }
    // Remove DOCTYPE & XML declarations that often reference external DTDs.
    s = s.replaceAll(RegExp(r'<!DOCTYPE[^>]*>', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'<\?xml[^>]*\?>', caseSensitive: false), '');
    // Replace common HTML named entities that XML parser doesn't know.
    s = decodeHtmlNamedEntitiesForXml(s);
    // Escape bare '&' that aren't valid XML entities.
    s = s.replaceAll(
      RegExp(r'&(?!#(?:\d+|x[0-9a-fA-F]+);|(?:amp|lt|gt|quot|apos);)'),
      '&amp;',
    );
    // Self-close common HTML5 void tags if not already closed.
    s = s.replaceAllMapped(
      RegExp(
        r'<(br|hr|img|meta|link|input|area|base|col|embed|param|source|track|wbr)(\b[^<>]*?)(?<!/)>',
        caseSensitive: false,
      ),
      (m) => '<${m[1]}${m[2]}/>',
    );
    // Wrap fragment if no <html> root exists.
    if (wrapFragment && !RegExp(r'<html\b', caseSensitive: false).hasMatch(s)) {
      s = '<html><body>$s</body></html>';
    }
    return s;
  }

  static String decodeHtmlNamedEntitiesForXml(String input) {
    const replacements = {
      '&nbsp;': '&#160;',
      '&ensp;': '&#8194;',
      '&emsp;': '&#8195;',
      '&thinsp;': '&#8201;',
      '&zwnj;': '&#8204;',
      '&zwj;': '&#8205;',
      '&lrm;': '&#8206;',
      '&rlm;': '&#8207;',
      '&mdash;': '&#8212;',
      '&ndash;': '&#8211;',
      '&hellip;': '&#8230;',
      '&lsquo;': '&#8216;',
      '&rsquo;': '&#8217;',
      '&ldquo;': '&#8220;',
      '&rdquo;': '&#8221;',
      '&laquo;': '&#171;',
      '&raquo;': '&#187;',
      '&copy;': '&#169;',
      '&reg;': '&#174;',
      '&trade;': '&#8482;',
      '&bull;': '&#8226;',
      '&middot;': '&#183;',
      '&times;': '&#215;',
      '&deg;': '&#176;',
      '&sect;': '&#167;',
      '&para;': '&#182;',
      '&minus;': '&#8722;',
      '&plusmn;': '&#177;',
      '&frac12;': '&#189;',
      '&frac14;': '&#188;',
      '&frac34;': '&#190;',
      '&eacute;': '&#233;',
      '&egrave;': '&#232;',
      '&ecirc;': '&#234;',
      '&aacute;': '&#225;',
      '&agrave;': '&#224;',
      '&acirc;': '&#226;',
      '&uuml;': '&#252;',
      '&ouml;': '&#246;',
      '&auml;': '&#228;',
      '&ntilde;': '&#241;',
      '&ccedil;': '&#231;',
      '&szlig;': '&#223;',
    };
    var out = input;
    replacements.forEach((k, v) => out = out.replaceAll(k, v));
    return out;
  }

  static List<DocumentBlock> _fallbackParseHtml(
    String html,
    String Function(String)? imageKeyResolver,
  ) {
    var body = html;
    final bodyMatch = RegExp(
      r'<body[^>]*>([\s\S]*?)</body>',
      caseSensitive: false,
    ).firstMatch(html);
    if (bodyMatch != null) body = bodyMatch.group(1)!;

    body = body
        .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), '')
        .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), '');

    final blocks = <DocumentBlock>[];
    final tokenPattern = RegExp(
      r'<(h[1-6]|p|blockquote|li|hr|img|a)\b([^>]*?)(?:/>|>([\s\S]*?)</\1>)',
      caseSensitive: false,
    );
    final pendingAnchors = <String>[];

    List<String> extractAttrsAnchors(String attrs, String innerHtml) {
      final found = <String>[];
      final rx = RegExp(
        r'''\b(?:id|name)\s*=\s*["']([^"']+)["']''',
        caseSensitive: false,
      );
      for (final m in rx.allMatches('$attrs $innerHtml')) {
        final v = m.group(1)!.trim();
        if (v.isNotEmpty && !found.contains(v)) found.add(v);
      }
      return found;
    }

    List<TextRun> extractRunsWithLinks(String innerHtml) {
      final linkRx = RegExp(
        r'''<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)</a>''',
        caseSensitive: false,
      );
      final matches = linkRx.allMatches(innerHtml).toList();
      if (matches.isEmpty) {
        final plain = stripHtmlTags(innerHtml);
        return plain.isEmpty ? const [] : [TextRun(text: plain)];
      }
      final runs = <TextRun>[];
      var cursor = 0;
      for (final m in matches) {
        if (m.start > cursor) {
          final before = stripHtmlTags(innerHtml.substring(cursor, m.start));
          if (before.isNotEmpty) runs.add(TextRun(text: '$before '));
        }
        final href = decodeAllEntities(m.group(1)!.trim());
        final label = stripHtmlTags(m.group(2) ?? '');
        if (label.isNotEmpty) {
          runs.add(TextRun(text: label, linkHref: href));
        }
        cursor = m.end;
      }
      if (cursor < innerHtml.length) {
        final after = stripHtmlTags(innerHtml.substring(cursor));
        if (after.isNotEmpty) runs.add(TextRun(text: ' $after'));
      }
      return _normalizeRuns(runs);
    }

    for (final match in tokenPattern.allMatches(body)) {
      final tag = match.group(1)!.toLowerCase();
      final attrs = match.group(2) ?? '';
      final innerRaw = match.group(3) ?? '';
      if (tag == 'hr') {
        blocks.add(const DocumentBlock(type: DocumentBlockType.divider));
        continue;
      }
      if (tag == 'a') {
        final anchors = extractAttrsAnchors(attrs, '');
        pendingAnchors.addAll(anchors);
        final hrefMatch = RegExp(
          r'''\bhref\s*=\s*["']([^"']+)["']''',
          caseSensitive: false,
        ).firstMatch(attrs);
        final label = stripHtmlTags(innerRaw);
        if (hrefMatch != null && label.isNotEmpty) {
          blocks.add(
            _attachAnchors(
              DocumentBlock(
                type: DocumentBlockType.paragraph,
                runs: [
                  TextRun(
                    text: label,
                    linkHref: decodeAllEntities(hrefMatch.group(1)!.trim()),
                  ),
                ],
              ),
              pendingAnchors,
            ),
          );
        }
        continue;
      }
      if (tag == 'img') {
        final srcMatch = RegExp(r'''src=["']([^"']+)["']''', caseSensitive: false)
            .firstMatch(match.group(0)!);
        if (srcMatch != null) {
          final rawSrc = srcMatch.group(1)!;
          final key =
              imageKeyResolver != null ? imageKeyResolver(rawSrc) : rawSrc;
          blocks.add(
            _attachAnchors(
              DocumentBlock(type: DocumentBlockType.image, imageKey: key),
              pendingAnchors,
            ),
          );
        }
        continue;
      }

      final anchors = extractAttrsAnchors(attrs, innerRaw);
      final runs = extractRunsWithLinks(innerRaw);
      if (runs.isEmpty) {
        pendingAnchors.addAll(anchors);
        continue;
      }
      final type = switch (tag) {
        'h1' => DocumentBlockType.heading1,
        'h2' => DocumentBlockType.heading2,
        'h3' || 'h4' || 'h5' || 'h6' => DocumentBlockType.heading3,
        'blockquote' => DocumentBlockType.blockquote,
        'li' => DocumentBlockType.listItem,
        _ => DocumentBlockType.paragraph,
      };
      blocks.add(
        _attachAnchors(
          DocumentBlock(type: type, runs: runs),
          pendingAnchors,
          elementAnchors: anchors,
        ),
      );
    }

    if (blocks.isEmpty) {
      final plain = stripHtmlTags(body);
      for (final para in plain.split(RegExp(r'\n{2,}'))) {
        final cleaned = para.trim();
        if (cleaned.isNotEmpty) {
          blocks.add(
            DocumentBlock(
              type: DocumentBlockType.paragraph,
              runs: [TextRun(text: cleaned)],
            ),
          );
        }
      }
    }
    return blocks;
  }

  static String stripHtmlTags(String html) {
    var text = html
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), '');
    text = decodeAllEntities(text);
    return _collapseWhitespace(text);
  }

  static String decodeAllEntities(String input) {
    var out = input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&mdash;', '—')
        .replaceAll('&ndash;', '–')
        .replaceAll('&hellip;', '…')
        .replaceAll('&lsquo;', '‘')
        .replaceAll('&rsquo;', '’')
        .replaceAll('&ldquo;', '“')
        .replaceAll('&rdquo;', '”');
    out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1)!);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
    out = out.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m.group(1)!, radix: 16);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
    return out;
  }

  static String _collapseWhitespace(String value) =>
      value.replaceAll(RegExp(r'[ \t\r\f]+'), ' ').trim();
}
