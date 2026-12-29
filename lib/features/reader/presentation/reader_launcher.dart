import 'package:flutter/material.dart';

import '../../../core/models/book.dart';
import '../engines/document_engine_factory.dart';
import '../services/quick_read_service.dart';
import 'comic_reader_screen.dart';
import 'pdf_reader_screen.dart';
import 'reflowable_reader_screen.dart';

/// Routes any [Book] (or ephemeral Quick Read file) to the appropriate reader
/// screen (Reflowable, PDF, or Comic).
abstract final class ReaderLauncher {
  static Future<void> openBook(
    BuildContext context,
    Book book, {
    bool isQuickRead = false,
  }) {
    final kind = DocumentEngineFactory.renderKindFor(book.fileFormat);
    final Widget screen = switch (kind) {
      DocumentRenderKind.pdf => PdfReaderScreen(
          book: book,
          isQuickRead: isQuickRead,
        ),
      DocumentRenderKind.comic => ComicReaderScreen(
          book: book,
          isQuickRead: isQuickRead,
        ),
      DocumentRenderKind.reflowable => ReflowableReaderScreen(
          book: book,
          isQuickRead: isQuickRead,
        ),
    };

    return Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => screen),
    );
  }

  /// Opens a local file directly in **Quick Read Mode** without inserting it
  /// into the Shelf database or tracking reading progress/statistics.
  static Future<void> openQuickReadFile(
    BuildContext context,
    String filePath,
  ) {
    final ephemeral = QuickReadService.buildEphemeralBook(filePath);
    return openBook(context, ephemeral, isQuickRead: true);
  }
}
