import '../../../core/models/book.dart';
import 'epub_engine.dart';
import 'fb2_engine.dart';
import 'markup_document_engine.dart';
import 'office_ebook_engine.dart';
import 'parsed_document.dart';
import 'txt_engine.dart';

enum DocumentRenderKind {
  reflowable,
  pdf,
  comic,
}

/// Dispatches any [Book] to the appropriate format engine.
abstract final class DocumentEngineFactory {
  static DocumentRenderKind renderKindFor(BookFormat format) {
    return switch (format) {
      BookFormat.pdf => DocumentRenderKind.pdf,
      BookFormat.cbz || BookFormat.cbr => DocumentRenderKind.comic,
      _ => DocumentRenderKind.reflowable,
    };
  }

  static Future<ParsedBookDocument> loadReflowable(Book book) {
    return switch (book.fileFormat) {
      BookFormat.epub => EpubEngine.parseFile(book.filePath),
      BookFormat.txt => TxtEngine.parseFile(book.filePath),
      BookFormat.fb2 => Fb2Engine.parseFile(book.filePath),
      BookFormat.html => MarkupDocumentEngine.parseHtmlFile(book.filePath),
      BookFormat.md => MarkupDocumentEngine.parseMarkdownFile(book.filePath),
      BookFormat.rtf => MarkupDocumentEngine.parseRtfFile(book.filePath),
      BookFormat.docx => OfficeAndMobiEngine.parseDocxFile(book.filePath),
      BookFormat.odt => OfficeAndMobiEngine.parseOdtFile(book.filePath),
      BookFormat.mobi ||
      BookFormat.azw3 =>
        OfficeAndMobiEngine.parseMobiFile(book.filePath),
      _ => TxtEngine.parseFile(book.filePath),
    };
  }
}
