import 'package:flutter/material.dart';

import '../../../core/database/database.dart';
import '../../../core/models/models.dart';
import '../../library/presentation/library_controller.dart';
import '../../library/presentation/widgets/book_cover_widget.dart';
import '../../reader/presentation/reader_launcher.dart';
import '../services/privacy_lock_controller.dart';
import 'app_lock_screen.dart';

/// Hidden password-protected Private Shelf Vault showing only `is_hidden = 1`
/// books that are concealed from the main bookshelf, search, and home widgets.
class PrivateShelfScreen extends StatefulWidget {
  const PrivateShelfScreen({
    super.key,
    required this.libraryController,
  });

  final LibraryController libraryController;

  /// Prompts for the Private Shelf passcode (or biometric) if configured,
  /// then opens [PrivateShelfScreen].
  static Future<void> openProtected(
    BuildContext context, {
    required LibraryController libraryController,
  }) async {
    final privacy = PrivacyLockScope.maybeOf(context);
    if (privacy != null && privacy.config.isPrivateShelfProtected) {
      final canBio =
          privacy.config.biometricEnabled && privacy.biometricAvailable;
      final unlocked = await showPasscodeVerifyDialog(
        context,
        title: 'Unlock Private Shelf',
        kind: privacy.config.hasPrivateShelfPasscode
            ? privacy.config.privateShelfKind
            : privacy.config.lockKind,
        onVerify: privacy.verifyPrivateShelfPasscode,
        onBiometric: canBio ? privacy.unlockPrivateShelfWithBiometrics : null,
      );
      if (!unlocked || !context.mounted) return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PrivateShelfScreen(
          libraryController: libraryController,
        ),
      ),
    );
  }

  @override
  State<PrivateShelfScreen> createState() => _PrivateShelfScreenState();
}

class _PrivateShelfScreenState extends State<PrivateShelfScreen> {
  List<Book> _hiddenBooks = const [];
  bool _loading = true;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _loadHidden();
    }
  }

  Future<void> _loadHidden() async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final books = await db.books.getHiddenBooks();
    if (!mounted) return;
    setState(() {
      _hiddenBooks = books;
      _loading = false;
    });
  }

  Future<void> _unhideBook(Book book) async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return;
    await db.books.setHidden(book.id, isHidden: false);
    await widget.libraryController.refresh();
    await _loadHidden();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Moved "${book.title}" back to main Shelf.')),
    );
  }

  Future<void> _addBooksToVault() async {
    final visibleBooks = await widget.libraryController.fetchAllLibraryBooks();
    if (!mounted) return;

    if (visibleBooks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No visible books available on the main Shelf.'),
        ),
      );
      return;
    }

    final selected = <String>{};
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.72,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Hide Books in Private Shelf',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      FilledButton(
                        key: const ValueKey('confirm_hide_books_button'),
                        onPressed: selected.isEmpty
                            ? null
                            : () => Navigator.of(ctx).pop(true),
                        child: Text('Hide (${selected.length})'),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: visibleBooks.length,
                    itemBuilder: (_, index) {
                      final book = visibleBooks[index];
                      return CheckboxListTile(
                        value: selected.contains(book.id),
                        title: Text(
                          book.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: book.author.isNotEmpty
                            ? Text(
                                book.author,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              )
                            : null,
                        onChanged: (v) => setSheetState(() {
                          if (v == true) {
                            selected.add(book.id);
                          } else {
                            selected.remove(book.id);
                          }
                        }),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (confirmed != true || selected.isEmpty || !mounted) return;
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return;
    await db.books.setHiddenMany(selected.toList(), isHidden: true);
    await widget.libraryController.refresh();
    await _loadHidden();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      key: const ValueKey('private_shelf_screen'),
      appBar: AppBar(
        title: const Text('Private Shelf Vault'),
        actions: [
          IconButton(
            key: const ValueKey('private_shelf_add_books'),
            tooltip: 'Hide books in Private Shelf',
            onPressed: _addBooksToVault,
            icon: const Icon(Icons.add_circle_outline_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _hiddenBooks.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 56,
                          color: scheme.primary.withValues(alpha: 0.72),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Private Shelf is empty',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Books placed here stay hidden from your main Shelf, search, Continue Reading banner, and home screen widgets.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          key: const ValueKey('private_shelf_empty_add_button'),
                          onPressed: _addBooksToVault,
                          icon: const Icon(Icons.visibility_off_outlined),
                          label: const Text('Hide Books Here'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  itemCount: _hiddenBooks.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final book = _hiddenBooks[index];
                    final pct = (book.progress * 100).round();
                    return Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        leading: BookCoverWidget(
                          book: book,
                          width: 44,
                          height: 62,
                          borderRadius: 6,
                          showFormatBadge: false,
                        ),
                        title: Text(
                          book.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          book.author.isNotEmpty
                              ? '${book.author} · $pct%'
                              : '${book.fileFormat.name.toUpperCase()} · $pct%',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: IconButton(
                          key: ValueKey('unhide_book_${book.id}'),
                          tooltip: 'Restore to main Shelf',
                          onPressed: () => _unhideBook(book),
                          icon: const Icon(Icons.visibility_outlined),
                        ),
                        onTap: () async {
                          await ReaderLauncher.openBook(context, book);
                          await _loadHidden();
                        },
                      ),
                    );
                  },
                ),
    );
  }
}
