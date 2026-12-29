import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'html_block_parser.dart';
import 'parsed_document.dart';
import 'toc_detector.dart';

/// Full EPUB 2 & EPUB 3 parser supporting spine chapters, nested TOC (NCX & Nav),
/// in-book HTML TOC detection, inline images, pop-up footnotes, and RTL text direction.
class EpubEngine {
  static final RegExp _html5VoidTagPattern = RegExp(
    r'<(area|base|br|col|embed|hr|img|input|link|meta|param|source|track|wbr)\b([^<>]*?)(?<!/)>',
    caseSensitive: false,
  );

  static Future<ParsedBookDocument> parseFile(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    return parseBytes(
      bytes,
      fallbackTitle: p.basenameWithoutExtension(filePath),
    );
  }

  static ParsedBookDocument parseBytes(
    List<int> bytes, {
    String fallbackTitle = 'Untitled EPUB',
  }) {
    final archive = ZipDecoder().decodeBytes(bytes);

    ArchiveFile? findEntry(String entryPath) {
      final normalized = TocDetector.safeDecodeUri(entryPath)
          .replaceAll('\\', '/')
          .replaceFirst(RegExp(r'^\./'), '');
      for (final file in archive) {
        if (file.name.replaceAll('\\', '/') == normalized) return file;
      }
      final lower = normalized.toLowerCase();
      for (final file in archive) {
        if (file.name.toLowerCase().replaceAll('\\', '/') == lower) {
          return file;
        }
      }
      return null;
    }

    String? opfPath;
    final container = findEntry('META-INF/container.xml');
    if (container != null) {
      final doc = XmlDocument.parse(
        utf8.decode(container.content as List<int>, allowMalformed: true),
      );
      opfPath = _findFirstDescendantByLocal(doc, 'rootfile')
          ?.getAttribute('full-path');
    }
    opfPath ??= archive
        .where((f) => f.name.toLowerCase().endsWith('.opf'))
        .map((f) => f.name)
        .firstOrNull;

    if (opfPath == null) {
      throw const FormatException(
        'Invalid EPUB: missing OPF package document.',
      );
    }

    final opfFile = findEntry(opfPath);
    if (opfFile == null) {
      throw FormatException('Invalid EPUB: OPF not found at $opfPath.');
    }

    final opfDir = p.posix.dirname(opfPath.replaceAll('\\', '/'));
    String resolveRel(String baseDir, String href) {
      final cleanHref = TocDetector.safeDecodeUri(
        href.split('#').first,
      ).replaceAll('\\', '/');
      if (baseDir == '.' || baseDir.isEmpty) {
        return p.posix.normalize(cleanHref);
      }
      return p.posix.normalize(p.posix.join(baseDir, cleanHref));
    }

    final opfDoc = XmlDocument.parse(
      utf8.decode(opfFile.content as List<int>, allowMalformed: true),
    );

    String? firstMeta(String localName) {
      for (final el in opfDoc.descendants.whereType<XmlElement>()) {
        if (el.name.local == localName && el.innerText.trim().isNotEmpty) {
          return el.innerText.trim();
        }
      }
      return null;
    }

    final title = firstMeta('title') ?? fallbackTitle;
    final author = firstMeta('creator') ?? '';

    final spineEl = _findFirstDescendantByLocal(opfDoc, 'spine');
    final pageProgressionDir = spineEl
        ?.getAttribute('page-progression-direction')
        ?.toLowerCase();
    var bookDir = pageProgressionDir == 'rtl'
        ? BookTextDirection.rtl
        : BookTextDirection.ltr;

    // Build manifest lookup id -> (href, mediaType, properties)
    final manifest =
        <String, ({String href, String mediaType, String props})>{};
    String? navHref;
    String? ncxHref;
    final images = <String, Uint8List>{};

    for (final item in _findAllByLocal(opfDoc, 'item')) {
      final id = item.getAttribute('id');
      final href = item.getAttribute('href');
      final mediaType = item.getAttribute('media-type') ?? '';
      final props = item.getAttribute('properties') ?? '';
      if (id == null || href == null) continue;

      final resolvedHref = resolveRel(opfDir, href);
      manifest[id] = (href: resolvedHref, mediaType: mediaType, props: props);

      if (props.split(RegExp(r'\s+')).contains('nav')) {
        navHref = resolvedHref;
      } else if (mediaType == 'application/x-dtbncx+xml' ||
          resolvedHref.toLowerCase().endsWith('.ncx')) {
        ncxHref = resolvedHref;
      } else if (mediaType.startsWith('image/')) {
        final imgFile = findEntry(resolvedHref);
        if (imgFile != null && imgFile.isFile) {
          images[resolvedHref] = Uint8List.fromList(
            imgFile.content as List<int>,
          );
        }
      }
    }

    // Prefer explicit <spine toc="..."> manifest reference for EPUB 2 NCX.
    final spineTocId = spineEl?.getAttribute('toc');
    if (spineTocId != null && manifest.containsKey(spineTocId)) {
      ncxHref = manifest[spineTocId]!.href;
    }

    // Check EPUB 2 <guide><reference type="toc" href="..."/> if present.
    String? guideTocHref;
    final guideEl = _findFirstDescendantByLocal(opfDoc, 'guide');
    if (guideEl != null) {
      for (final ref in _findChildrenByLocal(guideEl, 'reference')) {
        final refType = ref.getAttribute('type')?.toLowerCase().trim();
        final refHref = ref.getAttribute('href');
        if (refType == 'toc' && refHref != null && refHref.isNotEmpty) {
          guideTocHref = resolveRel(opfDir, refHref);
          break;
        }
      }
    }

    // Extract spine chapter hrefs in reading order.
    final spineHrefs = <String>[];
    if (spineEl != null) {
      for (final ref in _findChildrenByLocal(spineEl, 'itemref')) {
        final idref = ref.getAttribute('idref');
        final item = idref != null ? manifest[idref] : null;
        if (item != null) {
          spineHrefs.add(item.href);
        }
      }
    }
    if (spineHrefs.isEmpty) {
      for (final entry in manifest.values) {
        if (entry.mediaType.contains('html')) {
          spineHrefs.add(entry.href);
        }
      }
    }

    // Parse chapters.
    final chapters = <DocumentChapter>[];
    final hrefToChapterIdx = <String, int>{};
    final globalFootnotes = <String, String>{};

    for (var i = 0; i < spineHrefs.length; i++) {
      final href = spineHrefs[i];
      final entry = findEntry(href);
      if (entry == null || !entry.isFile) continue;

      final chapterDir = p.posix.dirname(href);
      final rawHtml = utf8.decode(
        entry.content as List<int>,
        allowMalformed: true,
      );
      final parsed = HtmlBlockParser.parse(
        rawHtml,
        imageKeyResolver: (rawSrc) => resolveRel(chapterDir, rawSrc),
      );

      if (parsed.blocks.isEmpty) continue;
      if (parsed.direction == BookTextDirection.rtl) {
        bookDir = BookTextDirection.rtl;
      }

      final headingTitle = parsed.blocks
          .where(
            (b) =>
                b.type == DocumentBlockType.heading1 ||
                b.type == DocumentBlockType.heading2,
          )
          .map((b) => b.plainText.trim())
          .firstWhere((t) => t.isNotEmpty, orElse: () => '');

      final chapterIndex = chapters.length;
      hrefToChapterIdx[TocDetector.normalizePath(href)] = chapterIndex;
      globalFootnotes.addAll(parsed.footnotes);

      chapters.add(
        DocumentChapter(
          index: chapterIndex,
          title: headingTitle.isNotEmpty
              ? headingTitle
              : 'Chapter ${chapterIndex + 1}',
          blocks: parsed.blocks,
          sourceHref: href,
          footnotes: parsed.footnotes,
        ),
      );
    }

    // Parse nested TOC (EPUB 3 Nav -> EPUB 2 NCX -> <guide type="toc"> -> in-book links -> chapters).
    var toc = <TocEntry>[];
    if (navHref != null) {
      final navEntry = findEntry(navHref);
      if (navEntry != null) {
        toc = _parseEpub3Nav(
          utf8.decode(navEntry.content as List<int>, allowMalformed: true),
          p.posix.dirname(navHref),
          hrefToChapterIdx,
        );
      }
    }
    if (toc.isEmpty && ncxHref != null) {
      final ncxEntry = findEntry(ncxHref);
      if (ncxEntry != null) {
        toc = _parseEpub2Ncx(
          utf8.decode(ncxEntry.content as List<int>, allowMalformed: true),
          p.posix.dirname(ncxHref),
          hrefToChapterIdx,
        );
      }
    }
    if (toc.isEmpty && guideTocHref != null) {
      final guideEntry = findEntry(guideTocHref);
      if (guideEntry != null) {
        toc = TocDetector.extractFromHtmlTocPage(
          html: utf8.decode(
            guideEntry.content as List<int>,
            allowMalformed: true,
          ),
          baseDir: p.posix.dirname(guideTocHref),
          resolveTarget: (rawHref, baseDir) {
            final resolved = TocDetector.resolveHref(baseDir, rawHref);
            final idx = hrefToChapterIdx[resolved.normalizedPath];
            if (idx == null) return null;
            return (chapterIndex: idx, anchorId: resolved.anchorId);
          },
        );
      }
    }
    if (toc.isEmpty && chapters.isNotEmpty) {
      final provisional = ParsedBookDocument(
        title: title,
        author: author,
        direction: bookDir,
        chapters: chapters,
        toc: const [],
        images: images,
        globalFootnotes: globalFootnotes,
      );
      toc = TocDetector.detectFromInBookLinks(provisional);
    }
    if (toc.isEmpty) {
      toc = [
        for (final ch in chapters)
          TocEntry(title: ch.title, chapterIndex: ch.index),
      ];
    }

    // Apply nicer TOC titles back to chapters that only had generic titles.
    final titleByChapter = <int, String>{};
    void indexToc(List<TocEntry> entries) {
      for (final e in entries) {
        titleByChapter.putIfAbsent(e.chapterIndex, () => e.title);
        indexToc(e.children);
      }
    }

    indexToc(toc);

    final finalChapters = [
      for (final ch in chapters)
        DocumentChapter(
          index: ch.index,
          title: titleByChapter[ch.index] ?? ch.title,
          blocks: ch.blocks,
          sourceHref: ch.sourceHref,
          footnotes: ch.footnotes,
        ),
    ];

    return ParsedBookDocument(
      title: title,
      author: author,
      direction: bookDir,
      chapters: finalChapters,
      toc: toc,
      images: images,
      globalFootnotes: globalFootnotes,
    );
  }

  static Iterable<XmlElement> _findAllByLocal(XmlNode root, String local) {
    final target = local.toLowerCase();
    return root.descendants.whereType<XmlElement>().where(
          (el) => el.name.local.toLowerCase() == target,
        );
  }

  static XmlElement? _findFirstDescendantByLocal(XmlNode root, String local) {
    return _findAllByLocal(root, local).firstOrNull;
  }

  static Iterable<XmlElement> _findChildrenByLocal(
    XmlElement parent,
    String local,
  ) {
    final target = local.toLowerCase();
    return parent.childElements.where(
      (el) => el.name.local.toLowerCase() == target,
    );
  }

  static XmlElement? _findFirstChildByLocal(XmlElement parent, String local) {
    return _findChildrenByLocal(parent, local).firstOrNull;
  }

  static String _sanitizeHtmlForXml(String html) {
    var s = html.replaceAll(
      RegExp(r'<!DOCTYPE[^>]*>', caseSensitive: false),
      '',
    );
    s = HtmlBlockParser.decodeHtmlNamedEntitiesForXml(s);
    s = s.replaceAllMapped(
      _html5VoidTagPattern,
      (m) => '<${m.group(1)}${m.group(2)}/>',
    );
    return s;
  }

  static List<TocEntry> _parseEpub3Nav(
    String navXml,
    String navDir,
    Map<String, int> hrefToChapterIdx,
  ) {
    try {
      final doc = XmlDocument.parse(_sanitizeHtmlForXml(navXml));
      XmlElement? tocNav;
      for (final nav in _findAllByLocal(doc, 'nav')) {
        final typeAttr = nav.attributes
            .where((a) => a.name.local.toLowerCase() == 'type')
            .map((a) => a.value.toLowerCase())
            .firstOrNull;
        if (typeAttr != null &&
            typeAttr.split(RegExp(r'\s+')).contains('toc')) {
          tocNav = nav;
          break;
        }
      }
      tocNav ??= _findFirstDescendantByLocal(doc, 'nav');
      final ol = tocNav != null
          ? _findFirstDescendantByLocal(tocNav, 'ol')
          : null;
      if (ol == null) return const [];

      XmlElement? findOwnAnchor(XmlElement li) {
        XmlElement? search(XmlElement el) {
          for (final child in el.childElements) {
            final name = child.name.local.toLowerCase();
            if (name == 'ol' || name == 'ul' || name == 'li') continue;
            if (name == 'a') return child;
            final nested = search(child);
            if (nested != null) return nested;
          }
          return null;
        }

        return search(li);
      }

      XmlElement? findOwnNestedList(XmlElement li) {
        XmlElement? search(XmlElement el) {
          for (final child in el.childElements) {
            final name = child.name.local.toLowerCase();
            if (name == 'ol' || name == 'ul') return child;
            if (name == 'li') continue;
            final nested = search(child);
            if (nested != null) return nested;
          }
          return null;
        }

        return search(li);
      }

      String extractOwnHeaderText(XmlElement li) {
        final buf = StringBuffer();
        void collect(XmlNode node) {
          if (node is XmlText) {
            buf.write(node.value);
          } else if (node is XmlElement) {
            final name = node.name.local.toLowerCase();
            if (name == 'ol' || name == 'ul' || name == 'li') return;
            for (final child in node.children) {
              collect(child);
            }
          }
        }

        for (final child in li.children) {
          collect(child);
        }
        return buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      }

      List<TocEntry> parseOl(XmlElement listEl) {
        final result = <TocEntry>[];
        for (final li in _findChildrenByLocal(listEl, 'li')) {
          final nestedOl = findOwnNestedList(li);
          final children = nestedOl != null
              ? parseOl(nestedOl)
              : const <TocEntry>[];
          final a = findOwnAnchor(li);

          if (a != null) {
            final label = a.innerText.replaceAll(RegExp(r'\s+'), ' ').trim();
            final rawHref = a.getAttribute('href') ?? '';
            final resolved = TocDetector.resolveHref(navDir, rawHref);
            final chapterIdx = hrefToChapterIdx[resolved.normalizedPath] ??
                (children.isNotEmpty ? children.first.chapterIndex : 0);
            if (label.isNotEmpty) {
              result.add(
                TocEntry(
                  title: label,
                  chapterIndex: chapterIdx,
                  anchorId: resolved.anchorId,
                  children: children,
                ),
              );
            }
          } else if (children.isNotEmpty) {
            final label = extractOwnHeaderText(li);
            if (label.isNotEmpty) {
              result.add(
                TocEntry(
                  title: label,
                  chapterIndex: children.first.chapterIndex,
                  children: children,
                ),
              );
            } else {
              result.addAll(children);
            }
          }
        }
        return result;
      }

      return parseOl(ol);
    } catch (_) {
      return const [];
    }
  }

  static List<TocEntry> _parseEpub2Ncx(
    String ncxXml,
    String ncxDir,
    Map<String, int> hrefToChapterIdx,
  ) {
    try {
      final doc = XmlDocument.parse(
        HtmlBlockParser.decodeHtmlNamedEntitiesForXml(
          ncxXml.replaceAll(
            RegExp(r'<!DOCTYPE[^>]*>', caseSensitive: false),
            '',
          ),
        ),
      );
      final navMap = _findFirstDescendantByLocal(doc, 'navMap');
      if (navMap == null) return const [];

      List<TocEntry> parseNavPoints(XmlElement parent) {
        final result = <TocEntry>[];
        for (final np in _findChildrenByLocal(parent, 'navPoint')) {
          final navLabel = _findFirstChildByLocal(np, 'navLabel');
          final textEl = navLabel != null
              ? _findFirstChildByLocal(navLabel, 'text')
              : null;
          final label =
              textEl?.innerText.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
          final contentEl = _findFirstChildByLocal(np, 'content');
          final src = contentEl?.getAttribute('src') ?? '';
          final resolved = TocDetector.resolveHref(ncxDir, src);
          final children = parseNavPoints(np);
          final chapterIdx = hrefToChapterIdx[resolved.normalizedPath] ??
              (children.isNotEmpty ? children.first.chapterIndex : 0);
          if (label.isNotEmpty) {
            result.add(
              TocEntry(
                title: label,
                chapterIndex: chapterIdx,
                anchorId: resolved.anchorId,
                children: children,
              ),
            );
          }
        }
        return result;
      }

      return parseNavPoints(navMap);
    } catch (_) {
      return const [];
    }
  }
}
