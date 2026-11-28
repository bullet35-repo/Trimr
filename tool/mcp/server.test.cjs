'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const readline = require('node:readline');
const path = require('node:path');
const { tools, validate, dispatch } = require('./server.cjs');

test('schemas reject raw commands, unknown parameters and out-of-range edits', () => {
  const schema = tools.find(t => t.name === 'trimr_apply_edits').inputSchema;
  const args = { projectId: 'p', expectedRevision: 1, edits: [{ op: 'volume', clipId: 'v', value: .5 }] };
  assert.equal(validate(schema, args), true);
  assert.equal(validate(schema, { ...args, command: 'ffmpeg' }), false);
  assert.equal(validate(schema, { ...args, edits: [{ op: 'shell', clipId: 'v' }] }), false);
  assert.equal(validate(schema, { ...args, edits: [{ op: 'volume', clipId: 'v', value: 3 }] }), false);
  assert.equal(validate(schema, { ...args, expectedRevision: -1 }), false);
});

test('initialization negotiates version and exposes editing tools', async () => {
  const hello = await dispatch({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '2025-06-18' } });
  assert.equal(hello.result.protocolVersion, '2025-06-18');
  const list = await dispatch({ jsonrpc: '2.0', id: 2, method: 'tools/list' });
  assert.equal(list.result.tools.length, 8);
  assert.equal((await dispatch({ jsonrpc: '2.0', id: 3, method: 'tools/call', params: { name: 'shell' } })).error.code, -32602);
});

test('stdio emits JSON-RPC only, handles notifications and malformed JSON', { timeout: 10000 }, async () => {
  const child = spawn(process.execPath, [path.join(__dirname, 'server.cjs')]);
  const lines = [];
  const reader = readline.createInterface({ input: child.stdout });
  reader.on('line', line => lines.push(JSON.parse(line)));
  let stderr = ''; child.stderr.on('data', chunk => { stderr += chunk; });
  const exited = new Promise(resolve => child.on('exit', resolve));
  child.stdin.write('{broken\n');
  child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '2024-11-05' } }) + '\n');
  child.stdin.write(JSON.stringify({ jsonrpc: '2.0', method: 'notifications/initialized' }) + '\n');
  child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id: 2, method: 'tools/list' }) + '\n');
  child.stdin.end();
  assert.equal(await exited, 0);
  assert.equal(stderr, '');
  assert.equal(lines.length, 3);
  assert.equal(lines[0].error.code, -32700);
  assert.equal(lines[1].result.protocolVersion, '2024-11-05');
  assert.equal(lines[2].result.tools.length, 8);
});
