import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

class ComicPageEntry {
  const ComicPageEntry({
    required this.index,
    required this.name,
    required this.bytes,
  });

  final int index;
  final String name;
  final Uint8List bytes;
}

class ComicArchiveDocument {
  const ComicArchiveDocument({
    required this.title,
    required this.pages,
  });

  final String title;
  final List<ComicPageEntry> pages;
}

/// Loads CBZ (ZIP) comic archives with natural numeric page sorting and detects
/// CBR (RAR) archives cleanly (handling ZIP-misnamed-as-CBR automatically).
class ComicArchiveEngine {
  static const Set<String> _imageExtensions = {
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.gif',
    '.bmp',
  };

  static Future<ComicArchiveDocument> openFile(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    return openBytes(
      bytes,
      fallbackTitle: p.basenameWithoutExtension(filePath).replaceAll('_', ' '),
    );
  }

  static ComicArchiveDocument openBytes(
    List<int> bytes, {
    String fallbackTitle = 'Untitled Comic',
  }) {
    // Detect ZIP magic header (PK\x03\x04) — supports both .cbz and ZIP archives renamed .cbr.
    if (bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        (bytes[2] == 0x03 || bytes[2] == 0x05)) {
      return _decodeZipComic(bytes, fallbackTitle);
    }

    // Detect RAR4 / RAR5 signature ("Rar!\x1A\x07").
    if (bytes.length >= 7 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x61 &&
        bytes[2] == 0x72 &&
        bytes[3] == 0x21 &&
        bytes[4] == 0x1A &&
        bytes[5] == 0x07) {
      throw const FormatException(
        'Native RAR (.cbr) decompression requires the platform unrar library. '
        'Convert to .cbz (ZIP) or enable the native CBR bridge to read this archive.',
      );
    }

    throw const FormatException('Unrecognized comic archive format.');
  }

  static ComicArchiveDocument _decodeZipComic(
    List<int> bytes,
    String title,
  ) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final imageEntries = archive
        .where(
          (f) =>
              f.isFile &&
              !f.name.startsWith('__MACOSX') &&
              !p.basename(f.name).startsWith('.') &&
              _imageExtensions.contains(p.extension(f.name).toLowerCase()),
        )
        .toList()
      ..sort((a, b) => naturalCompare(a.name, b.name));

    if (imageEntries.isEmpty) {
      throw const FormatException('Comic archive contains no readable images.');
    }

    final pages = <ComicPageEntry>[
      for (var i = 0; i < imageEntries.length; i++)
        ComicPageEntry(
          index: i,
          name: p.basename(imageEntries[i].name),
          bytes: Uint8List.fromList(imageEntries[i].content as List<int>),
        ),
    ];

    return ComicArchiveDocument(title: title, pages: pages);
  }

  /// Natural alphanumeric comparator so `page2.jpg` sorts before `page10.jpg`.
  static int naturalCompare(String a, String b) {
    final tokenPattern = RegExp(r'(\d+|\D+)');
    final aTokens = tokenPattern.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
    final bTokens = tokenPattern.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();

    final minLen = aTokens.length < bTokens.length ? aTokens.length : bTokens.length;
    for (var i = 0; i < minLen; i++) {
      final ta = aTokens[i];
      final tb = bTokens[i];
      final na = int.tryParse(ta);
      final nb = int.tryParse(tb);
      if (na != null && nb != null) {
        final cmp = na.compareTo(nb);
        if (cmp != 0) return cmp;
      } else {
        final cmp = ta.compareTo(tb);
        if (cmp != 0) return cmp;
      }
    }
    return aTokens.length.compareTo(bTokens.length);
  }
}
