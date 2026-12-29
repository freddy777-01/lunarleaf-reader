import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../../core/database/database.dart';
import '../../library/data/book_import_service.dart';
import '../models/sync_models.dart';

/// Built-in local Wi-Fi HTTP upload server so users can drag-and-drop e-books
/// wirelessly from any desktop or mobile browser on the same Wi-Fi network
/// directly into their LunarLeaf Shelf.
class WifiTransferService extends ChangeNotifier {
  WifiTransferService({
    required AppDatabase database,
    required this.uploadDirectoryProvider,
    required this.coversDirectoryProvider,
    this.onBookImported,
  }) : _db = database;

  final AppDatabase _db;
  final Future<Directory> Function() uploadDirectoryProvider;
  final Future<Directory> Function() coversDirectoryProvider;
  final VoidCallback? onBookImported;

  HttpServer? _server;
  String? _serverUrl;
  String? _localIp;
  int? _port;
  String? _lastError;
  final List<WifiTransferredBook> _receivedBooks = [];

  bool get isRunning => _server != null;
  String? get serverUrl => _serverUrl;
  String? get localIp => _localIp;
  int? get port => _port;
  String? get lastError => _lastError;
  List<WifiTransferredBook> get receivedBooks =>
      List.unmodifiable(_receivedBooks);

  /// Starts the local HTTP transfer server (defaulting to port 8088, falling
  /// back to an ephemeral port if 8088 is already occupied).
  Future<void> start({int preferredPort = 8088}) async {
    if (_server != null) return;
    _lastError = null;
    try {
      HttpServer server;
      try {
        server = await HttpServer.bind(
          InternetAddress.anyIPv4,
          preferredPort,
          shared: true,
        );
      } on SocketException {
        server = await HttpServer.bind(
          InternetAddress.anyIPv4,
          0,
          shared: true,
        );
      }

      _server = server;
      _port = server.port;
      _localIp = await resolveLocalIpv4() ?? '127.0.0.1';
      _serverUrl = 'http://$_localIp:$_port';
      server.listen(
        _handleRequest,
        onError: (Object err) {
          _lastError = err.toString();
          notifyListeners();
        },
      );
      notifyListeners();
    } catch (e) {
      _lastError = 'Could not start Wi-Fi server: $e';
      notifyListeners();
    }
  }

  /// Stops the HTTP server cleanly.
  Future<void> stop() async {
    final s = _server;
    _server = null;
    _serverUrl = null;
    _port = null;
    if (s != null) {
      await s.close(force: true);
    }
    notifyListeners();
  }

  /// Resolves the device's non-loopback LAN IPv4 address (preferring 192.168.x.x / 10.x.x.x).
  static Future<String?> resolveLocalIpv4() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      String? fallback;
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('192.168.') || ip.startsWith('10.')) {
            return ip;
          }
          fallback ??= ip;
        }
      }
      return fallback;
    } catch (_) {
      return null;
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final path = request.uri.path;
    try {
      if (request.method == 'GET' && (path == '/' || path == '/index.html')) {
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.html
          ..write(_buildWebUploadPageHtml());
        await request.response.close();
        return;
      }

      if (request.method == 'GET' && path == '/api/books') {
        final books = await _db.books.query();
        final payload = books
            .map(
              (b) => {
                'id': b.id,
                'title': b.title,
                'author': b.author,
                'format': b.fileFormat.name.toUpperCase(),
                'sizeBytes': b.fileSizeBytes,
                'progress': (b.progress * 100).round(),
              },
            )
            .toList();
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'books': payload}));
        await request.response.close();
        return;
      }

      if (request.method == 'POST' && path == '/upload') {
        await _handleBookUpload(request);
        return;
      }

      request.response
        ..statusCode = HttpStatus.notFound
        ..write('Not found');
      await request.response.close();
    } catch (e) {
      try {
        request.response
          ..statusCode = HttpStatus.internalServerError
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'ok': false, 'error': e.toString()}));
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> _handleBookUpload(HttpRequest request) async {
    final rawName = request.uri.queryParameters['filename'] ??
        request.headers.value('x-filename') ??
        'uploaded_book.epub';
    final safeName = p
        .basename(Uri.decodeComponent(rawName))
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
        .trim();

    if (safeName.isEmpty || !BookImportService.isSupportedFilePath(safeName)) {
      request.response
        ..statusCode = HttpStatus.badRequest
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'ok': false,
            'error': 'Unsupported file format: $safeName',
          }),
        );
      await request.response.close();
      return;
    }

    final uploadDir = await uploadDirectoryProvider();
    if (!await uploadDir.exists()) {
      await uploadDir.create(recursive: true);
    }

    var targetPath = p.join(uploadDir.path, safeName);
    var suffix = 1;
    final stem = p.basenameWithoutExtension(safeName);
    final ext = p.extension(safeName);
    while (File(targetPath).existsSync()) {
      targetPath = p.join(uploadDir.path, '${stem}_$suffix$ext');
      suffix++;
    }

    final file = File(targetPath);
    final sink = file.openWrite();
    var writtenBytes = 0;
    try {
      await for (final chunk in request) {
        sink.add(chunk);
        writtenBytes += chunk.length;
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (writtenBytes == 0) {
      if (await file.exists()) await file.delete();
      request.response
        ..statusCode = HttpStatus.badRequest
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'ok': false, 'error': 'Empty file upload.'}));
      await request.response.close();
      return;
    }

    final importService = BookImportService(
      database: _db,
      coversDirectoryProvider: coversDirectoryProvider,
    );
    final result = await importService.importFile(targetPath);
    if (result.error != null) {
      request.response
        ..statusCode = HttpStatus.unprocessableEntity
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'ok': false, 'error': result.error}));
      await request.response.close();
      return;
    }

    _receivedBooks.insert(
      0,
      WifiTransferredBook(
        fileName: safeName,
        title: result.book?.title ?? stem,
        sizeBytes: writtenBytes,
        receivedAt: DateTime.now(),
        wasDuplicate: result.wasDuplicate,
      ),
    );
    onBookImported?.call();
    notifyListeners();

    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.json
      ..write(
        jsonEncode({
          'ok': true,
          'title': result.book?.title ?? stem,
          'wasDuplicate': result.wasDuplicate,
          'sizeBytes': writtenBytes,
        }),
      );
    await request.response.close();
  }

  static String _buildWebUploadPageHtml() => '''
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>LunarLeaf Reader · Wi-Fi Book Transfer</title>
<style>
  :root { color-scheme: light dark; }
  body {
    font-family: system-ui, -apple-system, Segoe UI, Roboto, sans-serif;
    max-width: 720px; margin: 0 auto; padding: 28px 18px;
    background: #141716; color: #eceae4;
  }
  h1 { margin: 0 0 6px; font-size: 1.55rem; color: #f5c16c; }
  p.sub { margin: 0 0 22px; color: #a7b0aa; font-size: 0.95rem; }
  .drop {
    border: 2px dashed #5d8b6f; border-radius: 16px; padding: 36px 20px;
    text-align: center; background: #1d2220; cursor: pointer;
    transition: background .15s, border-color .15s;
  }
  .drop.drag { background: #26312c; border-color: #f5c16c; }
  .btn {
    display: inline-block; margin-top: 12px; padding: 10px 20px;
    border-radius: 999px; background: #5d8b6f; color: #fff;
    font-weight: 600; border: none; cursor: pointer;
  }
  #status { margin-top: 18px; font-size: 0.92rem; }
  .item {
    display: flex; justify-content: space-between; align-items: center;
    padding: 10px 14px; margin-top: 8px; border-radius: 10px;
    background: #1d2220; border: 1px solid #2b332f;
  }
  .ok { color: #86efac; } .err { color: #fca5a5; }
  h2 { margin-top: 28px; font-size: 1.05rem; color: #cfd6d1; }
  .meta { color: #95a09a; font-size: 0.82rem; }
</style>
</head>
<body>
  <h1>LunarLeaf Reader · Wi-Fi Transfer</h1>
  <p class="sub">Drop EPUB, PDF, CBZ, FB2, MOBI, AZW3, TXT, DOCX, or MD files below to send them straight to your phone.</p>
  <div id="drop" class="drop">
    <div><strong>Drag &amp; drop e-books here</strong></div>
    <button class="btn" onclick="document.getElementById('picker').click()">Choose Files</button>
    <input id="picker" type="file" multiple hidden />
  </div>
  <div id="status"></div>
  <h2>Books on Shelf (<span id="count">0</span>)</h2>
  <div id="library"></div>
<script>
const drop = document.getElementById('drop');
const picker = document.getElementById('picker');
const statusEl = document.getElementById('status');

['dragenter','dragover'].forEach(ev => drop.addEventListener(ev, e => { e.preventDefault(); drop.classList.add('drag'); }));
['dragleave','drop'].forEach(ev => drop.addEventListener(ev, e => { e.preventDefault(); drop.classList.remove('drag'); }));
drop.addEventListener('drop', e => uploadFiles(e.dataTransfer.files));
picker.addEventListener('change', e => uploadFiles(e.target.files));

async function uploadFiles(files) {
  for (const file of files) {
    const row = document.createElement('div');
    row.className = 'item';
    row.innerHTML = '<span>' + file.name + '</span><span>Uploading...</span>';
    statusEl.prepend(row);
    try {
      const resp = await fetch('/upload?filename=' + encodeURIComponent(file.name), {
        method: 'POST',
        body: file
      });
      const data = await resp.json();
      if (data.ok) {
        row.lastChild.className = 'ok';
        row.lastChild.textContent = data.wasDuplicate ? 'Already in shelf' : 'Imported!';
      } else {
        row.lastChild.className = 'err';
        row.lastChild.textContent = data.error || 'Failed';
      }
    } catch (err) {
      row.lastChild.className = 'err';
      row.lastChild.textContent = 'Network error';
    }
  }
  loadLibrary();
}

async function loadLibrary() {
  try {
    const r = await fetch('/api/books');
    const data = await r.json();
    const books = data.books || [];
    document.getElementById('count').textContent = books.length;
    document.getElementById('library').innerHTML = books.map(b =>
      '<div class="item"><div><strong>' + b.title + '</strong><div class="meta">' +
      (b.author || 'Unknown Author') + ' · ' + b.format + '</div></div>' +
      '<span class="meta">' + b.progress + '%</span></div>'
    ).join('');
  } catch (_) {}
}
loadLibrary();
</script>
</body>
</html>
''';

  @override
  void dispose() {
    unawaited(stop());
    super.dispose();
  }
}
