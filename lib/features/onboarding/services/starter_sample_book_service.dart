import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/constants/app_brand.dart';
import '../../../core/database/database.dart';
import '../../../core/models/book.dart';
import '../../library/data/book_import_service.dart';
import 'onboarding_service.dart';

/// Builds and imports LunarLeaf Reader's bundled starter sample EPUB on first
/// launch so new users immediately have a rich multi-chapter book (with cover
/// art, headings, blockquotes, inline illustration, and interactive pop-up
/// footnotes) ready to read.
class StarterSampleBookService {
  static const String sampleFileName = 'LunarLeaf_Starter_Guide_and_Stories.epub';

  /// Fallback 1×1 warm-gold PNG used only if asset loading is unavailable in
  /// headless unit tests.
  static final Uint8List _fallbackPng = Uint8List.fromList(const [
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53,
    0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41,
    0x54, 0x08, 0xD7, 0x63, 0xF8, 0xCF, 0xC0, 0x00,
    0x00, 0x03, 0x01, 0x01, 0x00, 0x18, 0xDD, 0x8D,
    0xB0, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
    0x44, 0xAE, 0x42, 0x60, 0x82,
  ]);

  /// Seeds the starter EPUB once on first launch (only when the database has
  /// never been seeded and currently has no books, unless [force] is true).
  static Future<Book?> seedIfFirstLaunch({
    required AppDatabase database,
    Future<Directory> Function()? booksDirectoryProvider,
    Future<Directory> Function()? coversDirectoryProvider,
    Future<Uint8List?> Function()? coverImageProvider,
    bool force = false,
  }) async {
    final onboarding = OnboardingService(database);
    if (!force) {
      final alreadySeeded = await onboarding.hasSeededSampleBook();
      if (alreadySeeded) return null;
      final existingCount = await database.books.count(includeHidden: true);
      if (existingCount > 0) {
        await onboarding.markSampleBookSeeded();
        return null;
      }
    }

    final booksDir = await (booksDirectoryProvider?.call() ??
        _defaultSubdir('books'));
    if (!await booksDir.exists()) {
      await booksDir.create(recursive: true);
    }

    final epubPath = p.join(booksDir.path, sampleFileName);
    final coverBytes = await _loadCoverBytes(coverImageProvider);
    final epubBytes = buildSampleEpubBytes(coverPng: coverBytes);
    await File(epubPath).writeAsBytes(epubBytes, flush: true);

    final importer = BookImportService(
      database: database,
      coversDirectoryProvider:
          coversDirectoryProvider ?? () => _defaultSubdir('covers'),
    );
    final batch = await importer.importFiles([epubPath]);
    await onboarding.markSampleBookSeeded();

    if (batch.imported.isNotEmpty) {
      return batch.imported.first;
    }
    return database.books.findByFilePath(epubPath);
  }

  static Future<Directory> _defaultSubdir(String name) async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory(p.join(docs.path, name));
  }

  static Future<Uint8List> _loadCoverBytes(
    Future<Uint8List?> Function()? provider,
  ) async {
    if (provider != null) {
      final custom = await provider();
      if (custom != null && custom.isNotEmpty) return custom;
    }
    try {
      final data = await rootBundle.load(AppBrand.logoDarkAsset);
      return data.buffer.asUint8List();
    } catch (_) {
      return _fallbackPng;
    }
  }

  /// Generates a complete, valid EPUB 3 archive in memory with cover art,
  /// nested TOC, 3 rich chapters, headings, blockquotes, an inline emblem
  /// illustration (long-pressable to zoom), and interactive pop-up footnotes.
  static Uint8List buildSampleEpubBytes({Uint8List? coverPng}) {
    final imgBytes = coverPng ?? _fallbackPng;
    final archive = Archive();

    void addText(String path, String content, {bool compress = true}) {
      final bytes = utf8.encode(content);
      final file = ArchiveFile(path, bytes.length, bytes);
      if (!compress) {
        file.compression = CompressionType.none;
      }
      archive.addFile(file);
    }

    // EPUB spec requires `mimetype` first and stored uncompressed.
    addText('mimetype', 'application/epub+zip', compress: false);

    addText('META-INF/container.xml', '''<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''');

    addText('OEBPS/content.opf', '''<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="uid">urn:lunarleaf:starter-guide-v1</dc:identifier>
    <dc:title>LunarLeaf Reader Guide &amp; Stories</dc:title>
    <dc:creator>LunarLeaf Editorial</dc:creator>
    <dc:language>en</dc:language>
    <dc:publisher>LunarLeaf</dc:publisher>
    <dc:description>An interactive starter book for LunarLeaf Reader: explore gestures, highlights, pop-up footnotes, image zoom, night themes, and enjoy two cozy short stories.</dc:description>
    <meta name="cover" content="cover-image"/>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="cover-image" href="images/cover.png" media-type="image/png" properties="cover-image"/>
    <item id="ch1" href="ch1_guide.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch2" href="ch2_magi.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch3" href="ch3_stars.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine>
    <itemref idref="ch1"/>
    <itemref idref="ch2"/>
    <itemref idref="ch3"/>
  </spine>
</package>''');

    addText('OEBPS/nav.xhtml', '''<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
  <head><title>Table of Contents</title></head>
  <body>
    <nav epub:type="toc">
      <h1>Contents</h1>
      <ol>
        <li><a href="ch1_guide.xhtml">1. Welcome to LunarLeaf Reader</a></li>
        <li><a href="ch2_magi.xhtml">2. The Gift of the Magi</a></li>
        <li><a href="ch3_stars.xhtml">3. The Midnight Library of Stars</a></li>
      </ol>
    </nav>
  </body>
</html>''');

    archive.addFile(
      ArchiveFile('OEBPS/images/cover.png', imgBytes.length, imgBytes),
    );

    addText('OEBPS/ch1_guide.xhtml', '''<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
  <head><title>Welcome to LunarLeaf Reader</title></head>
  <body>
    <h1>Welcome to LunarLeaf Reader</h1>
    <blockquote>“A room without books is like a body without a soul.” — Marcus Tullius Cicero</blockquote>
    <p>Thank you for choosing <b>LunarLeaf Reader</b>! This interactive starter book is ready for you to test highlights, pop-up footnotes, typography, themes, Read Aloud, and fullscreen image zoom right away.</p>
    <h2>Try These Quick Gestures</h2>
    <p><b>Tap the center</b> of any page to show or hide the top and bottom reading bars. In Paginated mode, tap or swipe left and right to turn pages with realistic 3D Page Curl, Slide, Flip, or Fade transitions.<a epub:type="noteref" href="#fn1">[1]</a></p>
    <p><b>Slide along the left edge</b> up or down to smoothly adjust screen brightness with the floating Lunar Lumina dock—even while reading in Continuous Vertical Scroll mode. You can customize either screen edge anytime under <i>Controls &amp; Gestures</i>.</p>
    <img src="images/cover.png" alt="LunarLeaf Emblem — long-press this illustration to open fullscreen zoom!"/>
    <h2>Highlights, Bookmarks &amp; Dictionaries</h2>
    <p><b>Long-press any paragraph</b> to highlight text in six curated colors, attach a personal note, create a shareable Quote Card, or look up definitions in your offline glossary or installed phone dictionary apps.<a epub:type="noteref" href="#fn2">[2]</a></p>
    <p>Tap the <b>Bookmark icon</b> on the bottom bar to fold a realistic dog-ear corner onto the page. Switch between <i>Day</i>, <i>Sepia</i>, <i>Night</i>, <i>Warm Night</i>, and <i>AMOLED Black</i> themes with one tap on the sun/moon icon.</p>
    <h2>Import Your Own Library</h2>
    <p>Use the <b>+ Import</b> button on your Shelf, browse local directories in <b>My Files</b>, send books wirelessly via <b>Wi-Fi Transfer</b>, or connect <b>Google Drive</b>, <b>Dropbox</b>, and <b>OPDS</b> catalogs in <b>Net Library</b>.</p>
    <aside id="fn1" epub:type="footnote">
      <p><b>Tip:</b> You can re-open the visual 3×3 Tap-Zone Map anytime from the floating Controls button on the right edge of the reader.</p>
    </aside>
    <aside id="fn2" epub:type="footnote">
      <p><b>Pro Tip:</b> Long-press any inline diagram, chart, or cartoon in EPUB, FB2, DOCX, Comic, or PDF books to zoom up to 6×, rotate 90°, or invert bright backgrounds at night.</p>
    </aside>
  </body>
</html>''');

    addText('OEBPS/ch2_magi.xhtml', '''<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
  <head><title>The Gift of the Magi</title></head>
  <body>
    <h1>The Gift of the Magi</h1>
    <p><i>By O. Henry (1905 — Public Domain Classic)</i></p>
    <p>One dollar and eighty-seven cents. That was all. And sixty cents of it was in pennies. Pennies saved one and two at a time by bulldozing the grocer and the vegetable man and the butcher until one’s cheeks burned with the silent imputation of parsimony that such close dealing implied. Three times Della counted it. One dollar and eighty-seven cents. And the next day would be Christmas.</p>
    <p>There was clearly nothing to do but flop down on the shabby little couch and howl. So Della did it. Which instigates the moral reflection that life is made up of sobs, sniffles, and smiles, with sniffles predominating.</p>
    <p>While the mistress of the home is gradually subsiding from the first stage to the second, take a look at the home. A furnished flat at eight dollars per week. It did not exactly beggar description, but it certainly had that word on the lookout for the mendicancy squad.</p>
    <p>Now, there were two possessions of the James Dillingham Youngs in which they both took a mighty pride. One was Jim’s gold watch that had been his father’s and his grandfather’s. The other was Della’s hair. Had the Queen of Sheba lived in the flat across the airshaft, Della would have let her hair hang out the window some day to dry just to depreciate Her Majesty’s jewels and gifts.<a epub:type="noteref" href="#fn_magi">[1]</a></p>
    <p>So now Della’s beautiful hair fell about her, rippling and shining like a cascade of brown waters. It reached below her knee and made itself almost a garment for her. And then she did it up again nervously and quickly. Once she faltered for a minute and stood still while a tear or two splashed on the worn red carpet.</p>
    <p>On went her old brown jacket; on went her old brown hat. With a whirl of skirts and with the brilliant sparkle still in her eyes, she fluttered out the door and down the stairs to the street. Where she stopped the sign read: “Mme. Sofronie. Hair Goods of All Kinds.” Twenty dollars she received for her shining treasure, and for the next two hours she tripped by on rosy wings, ransacking the stores for Jim’s present.</p>
    <p>She found it at last. It surely had been made for Jim and no one else. It was a platinum fob chain, simple and chaste in design, properly proclaiming its value by substance alone and not by meretricious ornamentation—as all good things should do. Twenty-one dollars they took from her for it, and she hurried home with the eighty-seven cents.</p>
    <p>When Jim stepped inside the door that evening, his eyes were fixed upon Della with an expression she could not read. Neither anger, nor surprise, nor disapproval—he simply stared at her with that peculiar expression on his face. At last he drew a package from his overcoat pocket and threw it upon the table: The Combs—the set of combs, side and back, that Della had worshipped long in a Broadway window.</p>
    <blockquote>“Dell,” said he, “let’s put our Christmas presents away and keep ’em a while. They’re too nice to use just at present. I sold the watch to get the money to buy your combs.”</blockquote>
    <p>The magi, as you know, were wise men—wonderfully wise men—who brought gifts to the Babe in the manger. And here I have lamely related to you the uneventful chronicle of two foolish children in a flat who most unwisely sacrificed for each other the greatest treasures of their house. But in a last word to the wise of these days let it be said that of all who give gifts these two were the wisest. Everywhere they are wisest. They are the magi.</p>
    <aside id="fn_magi" epub:type="footnote">
      <p><b>Literary Note:</b> Published in 1905 by William Sydney Porter under his pen name O. Henry, <i>The Gift of the Magi</i> remains one of the most beloved twist-ending short stories in world literature.</p>
    </aside>
  </body>
</html>''');

    addText('OEBPS/ch3_stars.xhtml', '''<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
  <head><title>The Midnight Library of Stars</title></head>
  <body>
    <h1>The Midnight Library of Stars</h1>
    <p>Above the quiet coastal town of Alden, where fog curled softly around cedar rooftops, stood a lighthouse that no longer guided ships. Instead, its spiral timber shelves held four thousand paperbacks, handwritten journals, and dog-eared atlases collected by an elderly cartographer named Clara.</p>
    <p>Every evening after sunset, Clara dimmed the lantern to a warm amber glow so the pages never glared against the dark sea outside. She believed that reading at night deserved a gentleness of its own—a slower rhythm where sentences could breathe and thoughts could settle like dew on leaves.</p>
    <blockquote>“Every book you finish leaves a small lantern lit along the road behind you.”</blockquote>
    <p>Visitors who climbed the narrow stairs often asked how she remembered passages from so many volumes. Clara would smile, point to a slender ribbon resting in the margin, and open her notebook of folded corners and quiet reflections. Some stories were meant to be raced through on a sunlit afternoon; others revealed their finest secrets only when read one peaceful page at a time.</p>
    <p>Whenever you open a new chapter in <b>LunarLeaf Reader</b>, may your reading space feel just as calm, focused, and uniquely yours. Happy reading!</p>
  </body>
</html>''');

    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }
}
