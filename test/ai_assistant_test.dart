import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/assistant/data/ai_planner_service.dart';
import 'package:trimr/features/assistant/domain/ai_edit_plan.dart';
import 'package:trimr/features/assistant/presentation/ai_assistant_controller.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';

class FakeAiPlanner implements AiPlanner {
  final requests = <Completer<AiEditPlan>>[];
  var cancelled = false;
  @override
  void cancel() {
    cancelled = true;
  }

  @override
  Future<AiEditPlan> propose(
      {required AiBackendConnection connection,
      required String prompt,
      required AiEditorContext context,
      required List<Map<String, String>> history}) {
    final result = Completer<AiEditPlan>();
    requests.add(result);
    return result.future;
  }
}

AiEditorContext aiFixture({int revision = 0}) => AiEditorContext(
    projectId: 'p',
    revision: revision,
    selectedClipId: 'v',
    state: TimelineState(clips: [
      VideoClip(
          id: 'v',
          filePath: '/private/source.mp4',
          timelineStart: Duration.zero,
          duration: const Duration(seconds: 10),
          layerIndex: 0)
    ]));
AiEditPlan fadePlan() =>
    AiEditPlan(message: 'Fade in over half a second.', edits: [
      {'op': 'fades', 'clipId': 'v', 'videoInMs': 500}
    ]);

void main() {
  test(
      'plans preview without mutation and reject unknown clips or invalid timing',
      () {
    final context = aiFixture();
    final preview = fadePlan().preview(context);
    expect(
        preview.clips.single.style.fadeIn, const Duration(milliseconds: 500));
    expect(context.state.clips.single.style.fadeIn, Duration.zero);
    expect(jsonEncode(context.toJson()), isNot(contains('/private')));
    expect(
        () => AiEditPlan(message: '', edits: [
              {'op': 'delete', 'clipId': 'unknown'}
            ]).preview(context),
        throwsArgumentError);
    expect(
        () => AiEditPlan(
                message: '', edits: [], seek: const Duration(seconds: 11))
            .preview(context),
        throwsArgumentError);
    expect(
        () => AiBackendConnection(
            url: 'http://public.example', token: 'x' * 32, provider: 'openai'),
        throwsArgumentError);
  });

  test(
      'approval is explicit; cancelled and stale generation results never apply',
      () async {
    var context = aiFixture();
    var applied = 0;
    final planner = FakeAiPlanner();
    final c = AiAssistantController(
        planner: planner,
        readContext: () => context,
        apply: (_, __) {
          applied++;
        },
        undo: () {},
        readExport: () => null,
        cancelExport: () async {});
    addTearDown(c.dispose);
    c.configure(AiBackendConnection(
        url: 'http://127.0.0.1:8787', token: 'x' * 32, provider: 'openai'));
    final request = c.send('Fade in');
    planner.requests.last.complete(fadePlan());
    await request;
    expect(applied, 0);
    expect(c.pending, isNotNull);
    c.applyPending();
    expect(applied, 1);
    expect(c.pending, isNull);
    final cancelled = c.send('Fade out');
    c.cancel();
    planner.requests.last.complete(fadePlan());
    await cancelled;
    expect(c.pending, isNull);
    expect(applied, 1);
    final stale = c.send('Fade in');
    context = aiFixture(revision: 1);
    planner.requests.last.complete(fadePlan());
    await stale;
    expect(c.pending, isNull);
    expect(c.error, contains('project changed'));
    final valid = c.send('Fade in');
    planner.requests.last.complete(fadePlan());
    await valid;
    context = aiFixture(revision: 2);
    c.applyPending();
    expect(applied, 1);
    expect(c.error, contains('project changed'));
  });

  test(
      'HTTP planner sends metadata and token, validates response context and reports failures',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var calls = 0;
    server.listen((request) async {
      expect(request.headers.value('authorization'), 'Bearer ${'x' * 32}');
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      expect(jsonEncode(body), isNot(contains('/private')));
      expect(body['provider'], 'claude');
      calls++;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'projectId': 'p',
        'revision': calls == 1 ? 0 : 99,
        'plan': {
          'message': 'Fade.',
          'edits': [
            {'op': 'fades', 'clipId': 'v', 'videoInMs': 500}
          ],
          'seekMs': null,
          'export': false
        }
      }));
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    final planner = HttpAiPlanner();
    addTearDown(planner.cancel);
    final connection = AiBackendConnection(
        url: 'http://127.0.0.1:${server.port}',
        token: 'x' * 32,
        provider: 'claude');
    final plan = await planner.propose(
        connection: connection,
        prompt: 'Fade',
        context: aiFixture(),
        history: []);
    expect(plan.edits.length, 1);
    await expectLater(
        planner.propose(
            connection: connection,
            prompt: 'Fade',
            context: aiFixture(),
            history: []),
        throwsFormatException);
  });
}
