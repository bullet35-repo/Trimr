import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/automation/data/editor_control_bridge.dart';
import 'package:trimr/features/automation/domain/timeline_edit_batch.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';

TimelineState fixture() => TimelineState(clips: [
      VideoClip(
          id: 'video',
          filePath: '/private/source.mp4',
          timelineStart: Duration.zero,
          duration: const Duration(seconds: 10),
          layerIndex: 0)
    ]);

void main() {
  test(
      'AI batch splits, fades and moves atomically; invalid later edit preserves original',
      () {
    final source = fixture();
    final next = TimelineEditBatch.apply(source, [
      {'op': 'split', 'clipId': 'video', 'atMs': 5000, 'newClipId': 'right'},
      {'op': 'fades', 'clipId': 'right', 'videoInMs': 500, 'audioOutMs': 750},
      {'op': 'move', 'clipId': 'right', 'startMs': 2000, 'layerIndex': 0},
    ]);
    expect(next.clips.length, 2);
    expect(next.clips.firstWhere((c) => c.id == 'right').style.fadeIn,
        const Duration(milliseconds: 500));
    expect(next.clips.firstWhere((c) => c.id == 'video').layerIndex, 1);
    expect(source.clips.length, 1);
    expect(
        () => TimelineEditBatch.apply(source, [
              {'op': 'volume', 'clipId': 'video', 'value': .5},
              {'op': 'trim', 'clipId': 'video', 'trimStartMs': 20000},
            ]),
        throwsArgumentError);
    expect(source.clips.single.volume, 1);
    expect(
        () => TimelineEditBatch.apply(source, [
              {'op': 'shell', 'clipId': 'video'}
            ]),
        throwsArgumentError);
    expect(() => TimelineEditBatch.time(double.nan), throwsArgumentError);
  });

  test(
      'bridge requires token, rejects browser origins, rotates credentials on restart',
      () async {
    var calls = 0;
    final bridge = EditorControlBridge((tool, args) {
      calls++;
      return {'ok': true};
    });
    final client = HttpClient();
    addTearDown(() async {
      client.close(force: true);
      await bridge.stop();
    });
    await bridge.start(port: 0);
    final token = bridge.token!;
    Future<int> request(String? token, {bool origin = false}) async {
      final req = await client
          .postUrl(Uri.parse('http://127.0.0.1:${bridge.port}/command'));
      if (token != null) req.headers.set('Authorization', 'Bearer $token');
      if (origin) req.headers.set('Origin', 'https://example.com');
      req.write(jsonEncode({'tool': 'test', 'arguments': {}}));
      final response = await req.close();
      await response.drain<void>();
      return response.statusCode;
    }

    expect(await request(null), 401);
    expect(await request(token, origin: true), 403);
    expect(await request(token), 200);
    expect(calls, 1);
    await bridge.stop();
    await bridge.start(port: 0);
    expect(bridge.token, isNot(token));
    expect(await request(token), 401);
  });

  test(
      'real MCP stdio -> HTTP bridge -> atomic timeline edit and stale revision rejection',
      () async {
    var state = fixture();
    var revision = 0;
    final bridge = EditorControlBridge((tool, args) {
      if (tool == 'trimr_get_project') {
        return {
          'projectId': 'test',
          'revision': revision,
          'clipCount': state.clips.length
        };
      }
      if (args['projectId'] != 'test' || args['expectedRevision'] != revision) {
        throw StateError('Revision changed.');
      }
      state = TimelineEditBatch.apply(state, args['edits'] as List);
      return {
        'projectId': 'test',
        'revision': ++revision,
        'clipCount': state.clips.length
      };
    });
    await bridge.start(port: 0);
    final process = await Process.start('node', [
      'tool/mcp/server.cjs'
    ], environment: {
      'TRIMR_TOKEN': bridge.token!,
      'TRIMR_PORT': '${bridge.port}',
    });
    final lines = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()));
    final errors = process.stderr.transform(utf8.decoder).join();
    addTearDown(() async {
      await process.stdin.close();
      process.kill();
      await lines.cancel();
      await bridge.stop();
    });
    var id = 0;
    Future<Map<String, dynamic>> rpc(
        String method, Map<String, dynamic> params) async {
      process.stdin.writeln(jsonEncode(
          {'jsonrpc': '2.0', 'id': ++id, 'method': method, 'params': params}));
      await process.stdin.flush();
      expect(await lines.moveNext().timeout(const Duration(seconds: 10)), true);
      return jsonDecode(lines.current) as Map<String, dynamic>;
    }

    final hello = await rpc('initialize', {
      'protocolVersion': '2025-06-18',
      'capabilities': {},
      'clientInfo': {'name': 'test', 'version': '1'}
    });
    expect((hello['result'] as Map)['protocolVersion'], '2025-06-18');
    final tools = await rpc('tools/list', {});
    expect(((tools['result'] as Map)['tools'] as List).length, 8);
    final read =
        await rpc('tools/call', {'name': 'trimr_get_project', 'arguments': {}});
    expect((read['result'] as Map)['isError'], isNull);
    final args = {
      'projectId': 'test',
      'expectedRevision': 0,
      'edits': [
        {'op': 'split', 'clipId': 'video', 'atMs': 4000, 'newClipId': 'second'},
      ]
    };
    final applied = await rpc(
        'tools/call', {'name': 'trimr_apply_edits', 'arguments': args});
    expect((applied['result'] as Map)['isError'], isNull);
    expect(state.clips.length, 2);
    expect(revision, 1);
    final stale = await rpc(
        'tools/call', {'name': 'trimr_apply_edits', 'arguments': args});
    expect((stale['result'] as Map)['isError'], true);
    expect(revision, 1);
    await process.stdin.close();
    expect(await process.exitCode.timeout(const Duration(seconds: 10)), 0);
    expect(await errors, isEmpty);
  }, timeout: const Timeout(Duration(seconds: 30)));
}
