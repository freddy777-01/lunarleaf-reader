/// Models for OPDS 1.2 (Atom XML) and OPDS 2.0 (Readium JSON) catalogs.
class OpdsCatalogConfig {
  const OpdsCatalogConfig({
    required this.id,
    required this.name,
    required this.url,
    this.description = '',
    this.username,
    this.password,
    this.isBuiltIn = false,
  });

  final String id;
  final String name;
  final String url;
  final String description;
  final String? username;
  final String? password;
  final bool isBuiltIn;

  bool get hasCredentials =>
      username != null &&
      username!.trim().isNotEmpty &&
      password != null &&
      password!.isNotEmpty;

  OpdsCatalogConfig copyWith({
    String? id,
    String? name,
    String? url,
    String? description,
    String? username,
    String? password,
    bool? isBuiltIn,
  }) {
    return OpdsCatalogConfig(
      id: id ?? this.id,
      name: name ?? this.name,
      url: url ?? this.url,
      description: description ?? this.description,
      username: username ?? this.username,
      password: password ?? this.password,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        'description': description,
        'username': username,
        'password': password,
        'isBuiltIn': isBuiltIn,
      };

  factory OpdsCatalogConfig.fromJson(Map<String, dynamic> json) {
    return OpdsCatalogConfig(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'OPDS Catalog',
      url: (json['url'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      username: json['username'] as String?,
      password: json['password'] as String?,
      isBuiltIn: (json['isBuiltIn'] as bool?) ?? false,
    );
  }

  static const String customCatalogsStorageKey = 'opds_custom_catalogs_v1';

  /// Built-in public-domain OPDS catalogs preloaded in Net Library.
  static const List<OpdsCatalogConfig> builtInCatalogs = [
    OpdsCatalogConfig(
      id: 'opds_standard_ebooks',
      name: 'Standard Ebooks',
      url: 'https://standardebooks.org/feeds/opds',
      description:
          'Carefully typeset, free, and open-source public-domain editions.',
      isBuiltIn: true,
    ),
    OpdsCatalogConfig(
      id: 'opds_project_gutenberg',
      name: 'Project Gutenberg',
      url: 'https://m.gutenberg.org/ebooks.opds/',
      description:
          'Over 70,000 free classic e-books in EPUB, Kindle, and plain text.',
      isBuiltIn: true,
    ),
    OpdsCatalogConfig(
      id: 'opds_feedbooks',
      name: 'Feedbooks Public Domain',
      url: 'https://catalog.feedbooks.com/publicdomain/browse/top.atom',
      description:
          'Curated public-domain classics ready for immediate EPUB download.',
      isBuiltIn: true,
    ),
    OpdsCatalogConfig(
      id: 'opds_internet_archive',
      name: 'Internet Archive Books',
      url: 'https://bookserver.archive.org/catalog/',
      description: 'Open digital library of public-domain books and texts.',
      isBuiltIn: true,
    ),
  ];
}

class OpdsAcquisitionLink {
  const OpdsAcquisitionLink({
    required this.href,
    required this.mimeType,
    this.title,
    this.rel,
  });

  final String href;
  final String mimeType;
  final String? title;
  final String? rel;

  String get formatLabel {
    final lower = mimeType.toLowerCase();
    final urlLower = href.toLowerCase();
    if (lower.contains('epub') || urlLower.endsWith('.epub')) return 'EPUB';
    if (lower.contains('pdf') || urlLower.endsWith('.pdf')) return 'PDF';
    if (lower.contains('cbz') || urlLower.endsWith('.cbz')) return 'CBZ';
    if (lower.contains('cbr') || urlLower.endsWith('.cbr')) return 'CBR';
    if (lower.contains('fb2') || urlLower.contains('.fb2')) return 'FB2';
    if (lower.contains('mobipocket') ||
        urlLower.endsWith('.mobi') ||
        urlLower.endsWith('.azw3')) {
      return 'MOBI';
    }
    if (lower.contains('text/plain') || urlLower.endsWith('.txt')) return 'TXT';
    if (lower.contains('html')) return 'HTML';
    return 'BOOK';
  }

  String get fileExtension {
    return switch (formatLabel) {
      'EPUB' => '.epub',
      'PDF' => '.pdf',
      'CBZ' => '.cbz',
      'CBR' => '.cbr',
      'FB2' => '.fb2',
      'MOBI' => '.mobi',
      'TXT' => '.txt',
      'HTML' => '.html',
      _ => '.epub',
    };
  }
}

class OpdsEntry {
  const OpdsEntry({
    required this.id,
    required this.title,
    this.author = '',
    this.summary = '',
    this.coverUrl,
    this.thumbnailUrl,
    this.navigationUrl,
    this.acquisitionLinks = const [],
    this.categories = const [],
    this.language,
    this.publisher,
    this.updatedAt,
  });

  final String id;
  final String title;
  final String author;
  final String summary;
  final String? coverUrl;
  final String? thumbnailUrl;
  final String? navigationUrl;
  final List<OpdsAcquisitionLink> acquisitionLinks;
  final List<String> categories;
  final String? language;
  final String? publisher;
  final String? updatedAt;

  bool get isNavigation =>
      acquisitionLinks.isEmpty &&
      navigationUrl != null &&
      navigationUrl!.isNotEmpty;

  String? get displayImageUrl => thumbnailUrl ?? coverUrl;

  /// Picks the preferred acquisition link (EPUB first, then PDF, FB2, TXT, etc.).
  OpdsAcquisitionLink? get preferredDownload {
    if (acquisitionLinks.isEmpty) return null;
    const priority = ['EPUB', 'PDF', 'CBZ', 'FB2', 'MOBI', 'TXT', 'HTML'];
    for (final fmt in priority) {
      for (final link in acquisitionLinks) {
        if (link.formatLabel == fmt) return link;
      }
    }
    return acquisitionLinks.first;
  }
}

class OpdsFeed {
  const OpdsFeed({
    required this.title,
    required this.url,
    required this.entries,
    this.subtitle,
    this.nextPageUrl,
    this.prevPageUrl,
    this.searchTemplateUrl,
    this.openSearchDescriptorUrl,
    this.isOpds2 = false,
  });

  final String title;
  final String url;
  final List<OpdsEntry> entries;
  final String? subtitle;
  final String? nextPageUrl;
  final String? prevPageUrl;
  final String? searchTemplateUrl;
  final String? openSearchDescriptorUrl;
  final bool isOpds2;

  bool get supportsSearch =>
      (searchTemplateUrl != null && searchTemplateUrl!.isNotEmpty) ||
      (openSearchDescriptorUrl != null && openSearchDescriptorUrl!.isNotEmpty);
}
