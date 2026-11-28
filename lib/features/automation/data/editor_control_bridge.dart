import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

typedef EditorCommandHandler = FutureOr<Map<String, dynamic>> Function(
    String tool, Map<String, dynamic> args);

/// Private loopback bridge. The desktop stdio MCP adapter reaches this via ADB.
/// No arbitrary files, shell commands, or FFmpeg strings are accepted.
class EditorControlBridge {
  EditorControlBridge(this.handle);
  final EditorCommandHandler handle;
  HttpServer? _server;
  String? _token;
  bool _handling = false;
  String? get token => _token;
  int? get port => _server?.port;
  bool get enabled => _server != null;

  Future<void> start({int port = 48765}) async {
    if (enabled) return;
    final random = Random.secure();
    final token =
        base64Url.encode(List.generate(32, (_) => random.nextInt(256)));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port,
        shared: false);
    server.idleTimeout = const Duration(seconds: 15);
    _token = token;
    _server = server;
    server.listen(
        (request) => unawaited(_serve(request, token).catchError((Object _) {
              // Disabling the bridge force-closes pending sockets.
            })));
  }

  bool _matches(String? supplied, String expected) {
    if (supplied == null || supplied.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < expected.length; i++) {
      diff |= supplied.codeUnitAt(i) ^ expected.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<void> _serve(HttpRequest request, String sessionToken) async {
    var acquired = false;
    try {
      if (_token != sessionToken ||
          !_matches(request.headers.value(HttpHeaders.authorizationHeader),
              'Bearer $sessionToken')) {
        request.response.statusCode = HttpStatus.unauthorized;
        return;
      }
      if (request.method != 'POST' ||
          request.uri.path != '/command' ||
          request.headers.value('origin') != null) {
        request.response.statusCode = HttpStatus.forbidden;
        return;
      }
      if (_handling) {
        request.response.statusCode = HttpStatus.conflict;
        request.response.write(jsonEncode({
          'error':
              'Another command is running. Retry after reading project state.'
        }));
        return;
      }
      _handling = true;
      acquired = true;
      var length = 0;
      final bytes = <int>[];
      await for (final chunk in request.timeout(const Duration(seconds: 10))) {
        length += chunk.length;
        if (length > 65536) throw ArgumentError('Request too large.');
        bytes.addAll(chunk);
      }
      final body = jsonDecode(utf8.decode(bytes));
      if (body is! Map ||
          body['tool'] is! String ||
          body['arguments'] is! Map) {
        throw ArgumentError('Invalid command.');
      }
      // Re-check after the body has arrived: disabling revokes pending requests.
      if (_token != sessionToken) throw StateError('Connection was disabled.');
      final result = await handle(body['tool'] as String,
          Map<String, dynamic>.from(body['arguments'] as Map));
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(result));
    } catch (error) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode(
          {'error': error is ArgumentError ? '${error.message}' : '$error'}));
    } finally {
      if (acquired) _handling = false;
      await request.response.close();
    }
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    _token = null;
    await server?.close(force: true);
  }
}
