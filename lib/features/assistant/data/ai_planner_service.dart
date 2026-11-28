import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../domain/ai_edit_plan.dart';

class AiBackendConnection {
  AiBackendConnection(
      {required String url, required this.token, required this.provider})
      : url = Uri.parse(url.trim()) {
    final local = ['127.0.0.1', 'localhost', '::1'].contains(this.url.host);
    if ((this.url.scheme != 'https' && !(local && this.url.scheme == 'http')) ||
        this.url.host.isEmpty ||
        this.url.userInfo.isNotEmpty ||
        this.url.hasQuery ||
        this.url.hasFragment ||
        (this.url.path != '' && this.url.path != '/') ||
        token.trim().length < 32 ||
        !['openai', 'claude'].contains(provider)) {
      throw ArgumentError(
          'Use an HTTPS server URL (or local development server) and a backend access token of at least 32 characters.');
    }
  }
  final Uri url;
  final String token, provider;
}

abstract interface class AiPlanner {
  Future<AiEditPlan> propose(
      {required AiBackendConnection connection,
      required String prompt,
      required AiEditorContext context,
      required List<Map<String, String>> history});
  void cancel();
}

class HttpAiPlanner implements AiPlanner {
  HttpAiPlanner({HttpClient Function()? clientFactory})
      : _create = clientFactory ?? HttpClient.new;
  final HttpClient Function() _create;
  HttpClient? _client;
  @override
  Future<AiEditPlan> propose(
      {required AiBackendConnection connection,
      required String prompt,
      required AiEditorContext context,
      required List<Map<String, String>> history}) async {
    if (prompt.trim().isEmpty || prompt.length > 2000) {
      throw ArgumentError('Write a prompt of 1–2000 characters.');
    }
    final client = _create();
    _client = client;
    try {
      return await (() async {
        final request =
            await client.postUrl(connection.url.resolve('/v1/plan'));
        request.followRedirects = false;
        request.headers.contentType = ContentType.json;
        request.headers.set(HttpHeaders.authorizationHeader,
            'Bearer ${connection.token.trim()}');
        final payload = jsonEncode({
          'provider': connection.provider,
          'prompt': prompt,
          'project': context.toJson(),
          'history': history
        });
        if (utf8.encode(payload).length > 240000) {
          throw ArgumentError('This timeline is too large for an AI request.');
        }
        request.write(payload);
        final response = await request.close();
        final bytes = <int>[];
        await for (final chunk in response) {
          if (bytes.length + chunk.length > 262144) {
            throw const FormatException('AI response is too large.');
          }
          bytes.addAll(chunk);
        }
        final body = jsonDecode(utf8.decode(bytes));
        if (response.statusCode != 200) {
          final error = body is Map ? body['error'] : null;
          throw StateError(error is String
              ? error
              : 'AI backend returned HTTP ${response.statusCode}.');
        }
        if (body is! Map ||
            body['plan'] is! Map ||
            body['projectId'] != context.projectId ||
            body['revision'] != context.revision) {
          throw const FormatException(
              'AI response does not match this project.');
        }
        final plan =
            AiEditPlan.fromJson(Map<String, dynamic>.from(body['plan'] as Map));
        plan.preview(
            context); // Same validation as Apply; never trust model output.
        return plan;
      })()
          .timeout(const Duration(seconds: 90));
    } on SocketException {
      throw StateError(
          'Cannot reach the AI backend. Check the server URL and connection.');
    } on TimeoutException {
      throw StateError('AI request timed out. Your timeline was not changed.');
    } finally {
      client.close(force: true);
      if (identical(_client, client)) _client = null;
    }
  }

  @override
  void cancel() {
    _client?.close(force: true);
    _client = null;
  }
}
