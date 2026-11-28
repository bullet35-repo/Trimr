'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createGateway, generatePlan } = require('./server.cjs');
const { sanitizeRequest, normalizePlan, outputSchema } = require('./contract.cjs');

const plan = () => ({ message: 'Add a fade to the selected video.', edits: [{ op: 'fades', clipId: 'v', videoInMs: 500 }], seekMs: null, export: false });
const request = provider => ({ provider, prompt: 'Fade this video in', history: [], project: {
  projectId: 'p', revision: 3, selectedClipId: 'v', playheadMs: 0, durationMs: 5000,
  canvasWidth: 16, canvasHeight: 9, clips: [{ id: 'v', label: 'Video', startMs: 0,
    durationMs: 5000, isAudio: false, hasAudio: true, filePath: '/private/video.mp4',
    style: { x: 0, opacity: 1, filePath: '/private/hidden' } }],
} });
const openaiResponse = value => new Response(JSON.stringify({ status: 'completed', output: [{ type: 'message', content: [{ type: 'output_text', text: JSON.stringify(value) }] }] }), { status: 200 });

test('context strips file paths; unsupported actions are rejected; optional nulls normalize', () => {
  const sanitized = sanitizeRequest(request('openai'));
  assert.equal(JSON.stringify(sanitized).includes('/private'), false);
  assert.equal(sanitized.project.selectedClipId, 'v');
  assert.throws(() => normalizePlan({ ...plan(), edits: [{ op: 'shell', clipId: 'v', command: 'rm' }] }));
  assert.deepEqual(normalizePlan({ ...plan(), edits: [{ ...plan().edits[0], audioInMs: null }] }), plan());
  assert.equal(JSON.stringify(outputSchema).includes('oneOf'), false);
});

test('OpenAI adapter uses Responses strict JSON output without storing the response', async () => {
  let captured;
  const result = await generatePlan(sanitizeRequest(request('openai')), { key: 'fake-key', model: 'configured-openai-model' }, {
    fetchImpl: async (url, options) => { captured = { url, ...options }; return openaiResponse(plan()); },
  });
  assert.equal(captured.url, 'https://api.openai.com/v1/responses');
  const body = JSON.parse(captured.body);
  assert.equal(body.model, 'configured-openai-model'); assert.equal(body.store, false);
  assert.equal(body.text.format.strict, true);
  assert.deepEqual(result, plan());
});

test('Claude adapter uses Messages output_config and rejects incomplete output', async () => {
  let captured;
  const result = await generatePlan(sanitizeRequest(request('claude')), { key: 'fake', model: 'configured-claude-model' }, {
    fetchImpl: async (url, options) => {
      captured = { url, ...options };
      return new Response(JSON.stringify({ stop_reason: 'end_turn', content: [{ type: 'text', text: JSON.stringify(plan()) }] }));
    },
  });
  assert.equal(captured.url, 'https://api.anthropic.com/v1/messages');
  assert.equal(JSON.parse(captured.body).output_config.format.type, 'json_schema');
  assert.equal(captured.headers['anthropic-version'], '2023-06-01');
  assert.deepEqual(result, plan());
  await assert.rejects(generatePlan(sanitizeRequest(request('claude')), { key: 'fake', model: 'model' }, {
    fetchImpl: async () => new Response(JSON.stringify({ stop_reason: 'max_tokens', content: [] })),
  }), /did not complete/);
});

test('gateway authenticates, validates provider results and echoes project revision', { timeout: 10000 }, async t => {
  const token = 'x'.repeat(48); let calls = 0;
  const server = createGateway({ token, providers: { openai: { key: 'fake', model: 'model' } },
    fetchImpl: async () => { calls++; return openaiResponse(plan()); }, limitPerMinute: 4 });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => { server.closeAllConnections(); server.close(); });
  const endpoint = `http://127.0.0.1:${server.address().port}/v1/plan`;
  const post = (body, auth = token) => fetch(endpoint, { method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${auth}` }, body: JSON.stringify(body) });
  assert.equal((await post(request('openai'), 'bad')).status, 401);
  assert.equal(calls, 0);
  const response = await post(request('openai'));
  assert.equal(response.status, 200);
  const data = await response.json();
  assert.equal(data.revision, 3); assert.equal(data.projectId, 'p'); assert.deepEqual(data.plan, plan());
  assert.equal((await post(request('claude'))).status, 503);
  const invalid = await post({ ...request('openai'), prompt: '' });
  assert.equal(invalid.status, 400);
  assert.equal(calls, 1);
});

test('gateway aborts an upstream request when its caller cancels', { timeout: 10000 }, async t => {
  const token = 'x'.repeat(48);
  let start; const started = new Promise(resolve => { start = resolve; });
  let stopped; const aborted = new Promise(resolve => { stopped = resolve; });
  const server = createGateway({ token, providers: { openai: { key: 'fake', model: 'model' } },
    fetchImpl: async (_, options) => new Promise((resolve, reject) => {
      start(); options.signal.addEventListener('abort', () => { stopped(); reject(Error('cancelled')); }, { once: true });
    }) });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => { server.closeAllConnections(); server.close(); });
  const controller = new AbortController();
  const sending = fetch(`http://127.0.0.1:${server.address().port}/v1/plan`, { method: 'POST', signal: controller.signal,
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` }, body: JSON.stringify(request('openai')) });
  const rejected = assert.rejects(sending);
  await started; controller.abort(); await rejected;
  await aborted;
});
