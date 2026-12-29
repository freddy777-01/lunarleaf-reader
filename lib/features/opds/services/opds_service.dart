import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../../../core/utils/html_text_formatter.dart';
import '../../library/data/book_import_service.dart';
import '../models/opds_models.dart';

/// Parses and fetches OPDS 1.2 (Atom XML) and OPDS 2.0 (Readium JSON) catalogs,
/// resolves OpenSearch templates, supports HTTP Basic Auth, and downloads books
/// directly into the LunarLeaf library.
class OpdsService {
  OpdsService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Map<String, String> _buildHeaders({
    String? username,
    String? password,
    String accept =
        'application/atom+xml, application/opds+json, application/xml, application/json, */*',
  }) {
    final headers = <String, String>{
      'Accept': accept,
      'User-Agent': 'LunarLeafReader/1.0 (OPDS Client)',
    };
    if (username != null &&
        username.trim().isNotEmpty &&
        password != null &&
        password.isNotEmpty) {
      final token = base64Encode(utf8.encode('${username.trim()}:$password'));
      headers['Authorization'] = 'Basic $token';
    }
    return headers;
  }

  /// Fetches and parses an OPDS 1.2 or 2.0 catalog feed from [url].
  Future<OpdsFeed> fetchFeed(
    String url, {
    String? username,
    String? password,
  }) async {
    final uri = Uri.parse(url.trim());
    final response = await _client
        .get(
          uri,
          headers: _buildHeaders(username: username, password: password),
        )
        .timeout(const Duration(seconds: 25));

    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const HttpException(
        'Authentication required or denied (HTTP 401/403). Check feed credentials.',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException(
        'Catalog server returned HTTP ${response.statusCode}.',
      );
    }

    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    final contentType = response.headers['content-type'] ?? '';
    return parseFeed(
      body,
      baseUrl: response.request?.url.toString() ?? url,
      contentType: contentType,
    );
  }

  /// Resolves a search query URL using either a direct `{searchTerms}` template
  /// or an OpenSearch XML descriptor (`application/opensearchdescription+xml`).
  Future<String?> resolveSearchUrl(
    OpdsFeed feed,
    String query, {
    String? username,
    String? password,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return null;

    var template = feed.searchTemplateUrl;
    if ((template == null || template.isEmpty) &&
        feed.openSearchDescriptorUrl != null) {
      try {
        final descUri = Uri.parse(feed.openSearchDescriptorUrl!);
        final resp = await _client
            .get(
              descUri,
              headers: _buildHeaders(username: username, password: password),
            )
            .timeout(const Duration(seconds: 15));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final xmlStr = utf8.decode(resp.bodyBytes, allowMalformed: true);
          template = parseOpenSearchTemplate(
            xmlStr,
            baseUrl: descUri.toString(),
          );
        }
      } catch (_) {
        // Ignore descriptor errors and return null gracefully.
      }
    }

    if (template == null || template.isEmpty) return null;
    final normalized = template
        .replaceAll('%7B', '{')
        .replaceAll('%7D', '}')
        .replaceAll('%7b', '{')
        .replaceAll('%7d', '}');
    final encoded = Uri.encodeQueryComponent(trimmed);
    if (normalized.contains('{searchTerms}')) {
      return normalized
          .replaceAll('{searchTerms}', encoded)
          .replaceAll(RegExp(r'\{[^}]+\??\}'), '');
    }
    final sep = normalized.contains('?') ? '&' : '?';
    return '$normalized${sep}query=$encoded';
  }

  /// Downloads an acquisition link into [downloadDir] and imports it via [importService].
  Future<ImportResult> downloadAndImportBook({
    required OpdsEntry entry,
    required OpdsAcquisitionLink link,
    required Directory downloadDir,
    required BookImportService importService,
    String? username,
    String? password,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    if (!await downloadDir.exists()) {
      await downloadDir.create(recursive: true);
    }

    final uri = Uri.parse(link.href);
    final request = http.Request('GET', uri);
    request.headers.addAll(
      _buildHeaders(
        username: username,
        password: password,
        accept: '*/*',
      ),
    );

    final streamed = await _client
        .send(request)
        .timeout(const Duration(seconds: 45));
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw HttpException(
        'Download failed with HTTP ${streamed.statusCode}.',
      );
    }

    final safeBase = _sanitizeFileName(
      entry.title.isNotEmpty ? entry.title : 'opds_book',
    );
    final ext = _resolveDownloadExtension(link, streamed.headers);
    final targetPath = _uniqueFilePath(downloadDir.path, safeBase, ext);
    final file = File(targetPath);
    final sink = file.openWrite();

    var received = 0;
    final total = streamed.contentLength;
    try {
      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    return importService.importFile(targetPath);
  }

  /// Pure parser for both OPDS 1.2 (Atom XML) and OPDS 2.0 (JSON) feeds.
  static OpdsFeed parseFeed(
    String rawBody, {
    required String baseUrl,
    String contentType = '',
  }) {
    final trimmed = rawBody.trimLeft();
    final isJson = contentType.toLowerCase().contains('json') ||
        trimmed.startsWith('{');
    if (isJson) {
      return _parseOpds2Json(trimmed, baseUrl: baseUrl);
    }
    return _parseOpds1AtomXml(trimmed, baseUrl: baseUrl);
  }

  /// Parses an OpenSearch descriptor XML to find the Atom/OPDS search URL template.
  static String? parseOpenSearchTemplate(
    String xmlText, {
    required String baseUrl,
  }) {
    try {
      final doc = XmlDocument.parse(xmlText);
      String? fallback;
      for (final urlEl in doc.descendants.whereType<XmlElement>()) {
        if (urlEl.localName.toLowerCase() != 'url') continue;
        final template = urlEl.getAttribute('template');
        if (template == null || template.trim().isEmpty) continue;
        final type = (urlEl.getAttribute('type') ?? '').toLowerCase();
        final resolved = resolveUrl(baseUrl, template.trim())
            .replaceAll('%7B', '{')
            .replaceAll('%7D', '}')
            .replaceAll('%7b', '{')
            .replaceAll('%7d', '}');
        if (type.contains('atom') || type.contains('opds')) {
          return resolved;
        }
        fallback ??= resolved;
      }
      return fallback;
    } catch (_) {
      return null;
    }
  }

  static OpdsFeed _parseOpds1AtomXml(
    String xmlText, {
    required String baseUrl,
  }) {
    final doc = XmlDocument.parse(xmlText);
    final root = doc.rootElement;

    final feedTitle = _firstChildText(root, 'title') ?? 'OPDS Catalog';
    final feedSubtitle = _firstChildText(root, 'subtitle');

    String? nextPageUrl;
    String? prevPageUrl;
    String? searchTemplateUrl;
    String? openSearchUrl;

    for (final link in _childElements(root, 'link')) {
      final href = link.getAttribute('href')?.trim();
      if (href == null || href.isEmpty) continue;
      final rel = (link.getAttribute('rel') ?? '').toLowerCase();
      final type = (link.getAttribute('type') ?? '').toLowerCase();
      final resolved = resolveUrl(baseUrl, href);

      if (rel == 'next') {
        nextPageUrl ??= resolved;
      } else if (rel == 'previous' || rel == 'prev') {
        prevPageUrl ??= resolved;
      } else if (rel == 'search') {
        if (type.contains('opensearchdescription')) {
          openSearchUrl ??= resolved;
        } else if (resolved.contains('{searchTerms}') ||
            type.contains('atom') ||
            type.contains('opds')) {
          searchTemplateUrl ??= resolved;
        } else {
          openSearchUrl ??= resolved;
        }
      }
    }

    final entries = <OpdsEntry>[];
    for (final entryEl in _childElements(root, 'entry')) {
      final id = _firstChildText(entryEl, 'id') ??
          'entry_${entries.length}_${baseUrl.hashCode}';
      final title = (_firstChildText(entryEl, 'title') ?? 'Untitled').trim();

      final authors = <String>[];
      for (final authorEl in _childElements(entryEl, 'author')) {
        final name = _firstChildText(authorEl, 'name')?.trim();
        if (name != null && name.isNotEmpty) {
          authors.add(name);
        }
      }

      final rawSummary = _firstChildText(entryEl, 'summary') ??
          _firstChildText(entryEl, 'content') ??
          '';
      final summary = HtmlTextFormatter.toPlainText(rawSummary);

      final categories = <String>[];
      for (final catEl in _childElements(entryEl, 'category')) {
        final label = (catEl.getAttribute('label') ??
                catEl.getAttribute('term') ??
                '')
            .trim();
        if (label.isNotEmpty) categories.add(label);
      }

      String? coverUrl;
      String? thumbnailUrl;
      String? navigationUrl;
      final acquisitions = <OpdsAcquisitionLink>[];

      for (final link in _childElements(entryEl, 'link')) {
        final href = link.getAttribute('href')?.trim();
        if (href == null || href.isEmpty) continue;
        final rel = (link.getAttribute('rel') ?? '').toLowerCase();
        final type = (link.getAttribute('type') ?? '').toLowerCase();
        final linkTitle = link.getAttribute('title')?.trim();
        final resolved = resolveUrl(baseUrl, href);

        if (rel.contains('opds-spec.org/image/thumbnail') ||
            rel == 'x-stanza-cover-image-thumbnail') {
          thumbnailUrl ??= resolved;
        } else if (rel.contains('opds-spec.org/image') ||
            rel == 'x-stanza-cover-image') {
          coverUrl ??= resolved;
        } else if (rel.contains('opds-spec.org/acquisition') &&
            !rel.contains('/buy') &&
            !rel.contains('/borrow') &&
            !rel.contains('/subscribe')) {
          if (_isSupportedAcquisitionType(type, resolved)) {
            acquisitions.add(
              OpdsAcquisitionLink(
                href: resolved,
                mimeType: type.isEmpty ? 'application/epub+zip' : type,
                title: linkTitle,
                rel: rel,
              ),
            );
          }
        } else if (type.contains('application/atom+xml') ||
            type.contains('application/opds+json') ||
            rel == 'subsection' ||
            rel == 'http://opds-spec.org/sort/popular' ||
            rel == 'http://opds-spec.org/sort/new') {
          navigationUrl ??= resolved;
        }
      }

      entries.add(
        OpdsEntry(
          id: id,
          title: title,
          author: authors.join(', '),
          summary: summary,
          coverUrl: coverUrl,
          thumbnailUrl: thumbnailUrl,
          navigationUrl: navigationUrl,
          acquisitionLinks: acquisitions,
          categories: categories,
          language: _firstChildText(entryEl, 'language'),
          publisher: _firstChildText(entryEl, 'publisher'),
          updatedAt: _firstChildText(entryEl, 'updated'),
        ),
      );
    }

    return OpdsFeed(
      title: feedTitle.trim(),
      subtitle: feedSubtitle?.trim(),
      url: baseUrl,
      entries: entries,
      nextPageUrl: nextPageUrl,
      prevPageUrl: prevPageUrl,
      searchTemplateUrl: searchTemplateUrl,
      openSearchDescriptorUrl: openSearchUrl,
      isOpds2: false,
    );
  }

  static OpdsFeed _parseOpds2Json(
    String jsonText, {
    required String baseUrl,
  }) {
    final decoded = jsonDecode(jsonText) as Map<String, dynamic>;
    final metadata = (decoded['metadata'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final title = _extractLocalizedString(metadata['title']) ?? 'OPDS Catalog';
    final subtitle = _extractLocalizedString(metadata['subtitle']);

    String? nextPageUrl;
    String? prevPageUrl;
    String? searchTemplateUrl;

    final rootLinks = (decoded['links'] as List?) ?? const [];
    for (final raw in rootLinks.whereType<Map>()) {
      final link = raw.cast<String, dynamic>();
      final href = (link['href'] as String?)?.trim();
      if (href == null || href.isEmpty) continue;
      final rels = _extractStringList(link['rel']);
      final resolved = resolveUrl(baseUrl, href);
      if (rels.contains('next')) {
        nextPageUrl ??= resolved;
      } else if (rels.contains('previous') || rels.contains('prev')) {
        prevPageUrl ??= resolved;
      } else if (rels.contains('search')) {
        searchTemplateUrl ??= resolved;
      }
    }

    final entries = <OpdsEntry>[];

    // 1. Navigation items
    final navigation = (decoded['navigation'] as List?) ?? const [];
    for (final raw in navigation.whereType<Map>()) {
      final nav = raw.cast<String, dynamic>();
      final href = (nav['href'] as String?)?.trim();
      if (href == null || href.isEmpty) continue;
      final navTitle = (nav['title'] as String?)?.trim() ?? 'Browse';
      entries.add(
        OpdsEntry(
          id: 'nav_${entries.length}_$href',
          title: navTitle,
          navigationUrl: resolveUrl(baseUrl, href),
        ),
      );
    }

    // 2. Publications
    final publications = (decoded['publications'] as List?) ?? const [];
    for (final raw in publications.whereType<Map>()) {
      entries.add(_parseOpds2Publication(raw.cast<String, dynamic>(), baseUrl));
    }

    // 3. Groups (flatten group navigation or publications cleanly)
    final groups = (decoded['groups'] as List?) ?? const [];
    for (final rawGroup in groups.whereType<Map>()) {
      final group = rawGroup.cast<String, dynamic>();
      final groupMeta =
          (group['metadata'] as Map?)?.cast<String, dynamic>() ?? const {};
      final groupTitle =
          _extractLocalizedString(groupMeta['title']) ?? 'Collection';
      final groupLinks = (group['links'] as List?) ?? const [];
      String? selfHref;
      for (final rawLink in groupLinks.whereType<Map>()) {
        final l = rawLink.cast<String, dynamic>();
        final h = (l['href'] as String?)?.trim();
        if (h != null && h.isNotEmpty) {
          selfHref = resolveUrl(baseUrl, h);
          break;
        }
      }
      final groupPubs = (group['publications'] as List?) ?? const [];
      final groupNav = (group['navigation'] as List?) ?? const [];
      if (selfHref != null && groupPubs.isEmpty && groupNav.isEmpty) {
        entries.add(
          OpdsEntry(
            id: 'grp_${entries.length}_$selfHref',
            title: groupTitle,
            navigationUrl: selfHref,
          ),
        );
      } else {
        for (final navItem in groupNav.whereType<Map>()) {
          final nav = navItem.cast<String, dynamic>();
          final href = (nav['href'] as String?)?.trim();
          if (href == null || href.isEmpty) continue;
          entries.add(
            OpdsEntry(
              id: 'grpnav_${entries.length}_$href',
              title: (nav['title'] as String?)?.trim() ?? groupTitle,
              summary: groupTitle,
              navigationUrl: resolveUrl(baseUrl, href),
            ),
          );
        }
        for (final pubItem in groupPubs.whereType<Map>()) {
          entries.add(
            _parseOpds2Publication(pubItem.cast<String, dynamic>(), baseUrl),
          );
        }
      }
    }

    return OpdsFeed(
      title: title,
      subtitle: subtitle,
      url: baseUrl,
      entries: entries,
      nextPageUrl: nextPageUrl,
      prevPageUrl: prevPageUrl,
      searchTemplateUrl: searchTemplateUrl,
      isOpds2: true,
    );
  }

  static OpdsEntry _parseOpds2Publication(
    Map<String, dynamic> pub,
    String baseUrl,
  ) {
    final meta =
        (pub['metadata'] as Map?)?.cast<String, dynamic>() ?? const {};
    final id = (meta['identifier'] as String?) ?? 'pub_${pub.hashCode}';
    final title = _extractLocalizedString(meta['title']) ?? 'Untitled';
    final authors = _extractOpds2Contributors(meta['author']);
    final summary = HtmlTextFormatter.toPlainText(
      _extractLocalizedString(meta['description']) ?? '',
    );

    String? coverUrl;
    String? thumbUrl;
    final images = (pub['images'] as List?) ?? const [];
    for (final rawImg in images.whereType<Map>()) {
      final img = rawImg.cast<String, dynamic>();
      final href = (img['href'] as String?)?.trim();
      if (href == null || href.isEmpty) continue;
      final resolved = resolveUrl(baseUrl, href);
      final width = (img['width'] as num?)?.toInt();
      if (width != null && width <= 320) {
        thumbUrl ??= resolved;
      } else {
        coverUrl ??= resolved;
      }
    }

    final acquisitions = <OpdsAcquisitionLink>[];
    final links = (pub['links'] as List?) ?? const [];
    for (final rawLink in links.whereType<Map>()) {
      final link = rawLink.cast<String, dynamic>();
      final href = (link['href'] as String?)?.trim();
      if (href == null || href.isEmpty) continue;
      final rels = _extractStringList(link['rel']);
      final type = ((link['type'] as String?) ?? '').toLowerCase();
      final resolved = resolveUrl(baseUrl, href);
      if (rels.any((r) => r.contains('acquisition')) &&
          !rels.any((r) => r.contains('/buy') || r.contains('/borrow'))) {
        if (_isSupportedAcquisitionType(type, resolved)) {
          acquisitions.add(
            OpdsAcquisitionLink(
              href: resolved,
              mimeType: type.isEmpty ? 'application/epub+zip' : type,
              title: link['title'] as String?,
              rel: rels.join(' '),
            ),
          );
        }
      }
    }

    return OpdsEntry(
      id: id,
      title: title,
      author: authors.join(', '),
      summary: summary,
      coverUrl: coverUrl,
      thumbnailUrl: thumbUrl,
      acquisitionLinks: acquisitions,
      language: _extractStringList(meta['language']).firstOrNull,
      publisher: _extractOpds2Contributors(meta['publisher']).firstOrNull,
    );
  }

  static bool _isSupportedAcquisitionType(String mimeType, String href) {
    final m = mimeType.toLowerCase();
    final u = href.toLowerCase();
    if (m.contains('epub') ||
        m.contains('pdf') ||
        m.contains('cbz') ||
        m.contains('cbr') ||
        m.contains('fb2') ||
        m.contains('mobipocket') ||
        m.contains('text/plain') ||
        m.contains('application/octet-stream')) {
      return true;
    }
    return BookImportService.isSupportedFilePath(u.split('?').first);
  }

  static String resolveUrl(String baseUrl, String href) {
    try {
      return Uri.parse(baseUrl).resolve(href).toString();
    } catch (_) {
      return href;
    }
  }

  static Iterable<XmlElement> _childElements(
    XmlElement parent,
    String localName,
  ) {
    final target = localName.toLowerCase();
    return parent.children
        .whereType<XmlElement>()
        .where((e) => e.localName.toLowerCase() == target);
  }

  static String? _firstChildText(XmlElement parent, String localName) {
    for (final child in _childElements(parent, localName)) {
      final txt = child.innerText.trim();
      if (txt.isNotEmpty) return txt;
    }
    return null;
  }

  static String? _extractLocalizedString(dynamic value) {
    if (value is String) return value.trim();
    if (value is Map && value.isNotEmpty) {
      final en = value['en'];
      if (en is String) return en.trim();
      final first = value.values.first;
      if (first is String) return first.trim();
    }
    return null;
  }

  static List<String> _extractStringList(dynamic value) {
    if (value is String) return [value.toLowerCase()];
    if (value is List) {
      return value.whereType<String>().map((s) => s.toLowerCase()).toList();
    }
    return const [];
  }

  static List<String> _extractOpds2Contributors(dynamic value) {
    if (value is String) return [value];
    if (value is Map) {
      final name = _extractLocalizedString(value['name']);
      return name != null ? [name] : const [];
    }
    if (value is List) {
      final out = <String>[];
      for (final item in value) {
        out.addAll(_extractOpds2Contributors(item));
      }
      return out;
    }
    return const [];
  }

  static String _sanitizeFileName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return 'book';
    return cleaned.length > 64 ? cleaned.substring(0, 64).trim() : cleaned;
  }

  static String _resolveDownloadExtension(
    OpdsAcquisitionLink link,
    Map<String, String> headers,
  ) {
    final disp = headers['content-disposition'] ?? '';
    final fnMatch = RegExp(r'filename="?([^";]+)"?', caseSensitive: false)
        .firstMatch(disp);
    if (fnMatch != null) {
      final ext = p.extension(fnMatch.group(1)!.trim()).toLowerCase();
      if (ext.isNotEmpty && BookImportService.isSupportedFilePath('a$ext')) {
        return ext;
      }
    }
    final uriPath = Uri.tryParse(link.href)?.path ?? '';
    final urlExt = p.extension(uriPath).toLowerCase();
    if (urlExt.isNotEmpty &&
        BookImportService.isSupportedFilePath('a$urlExt')) {
      return urlExt;
    }
    return link.fileExtension;
  }

  static String _uniqueFilePath(String dir, String baseName, String ext) {
    var candidate = p.join(dir, '$baseName$ext');
    var counter = 1;
    while (File(candidate).existsSync()) {
      candidate = p.join(dir, '${baseName}_$counter$ext');
      counter++;
    }
    return candidate;
  }

  void dispose() => _client.close();
}
