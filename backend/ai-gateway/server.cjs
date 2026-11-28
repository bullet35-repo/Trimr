'use strict';
const http = require('node:http');
const crypto = require('node:crypto');
const { outputSchema, normalizePlan, sanitizeRequest, systemPrompt } = require('./contract.cjs');

async function generatePlan(request, provider, { fetchImpl = fetch, signal } = {}) {
  const content = JSON.stringify({ prompt: request.prompt, project: request.project, conversation: request.history });
  const openai = request.provider === 'openai';
  const url = openai ? 'https://api.openai.com/v1/responses' : 'https://api.anthropic.com/v1/messages';
  const body = openai ? {
    model: provider.model, store: false, max_output_tokens: 8192,
    instructions: systemPrompt, input: [{ role: 'user', content }],
    text: { format: { type: 'json_schema', name: 'trimr_edit_plan', strict: true, schema: outputSchema } },
  } : {
    model: provider.model, max_tokens: 8192, system: systemPrompt,
    messages: [{ role: 'user', content }], output_config: { format: { type: 'json_schema', schema: outputSchema } },
  };
  const response = await fetchImpl(url, { method: 'POST', signal, redirect: 'error',
    headers: openai ? { 'Content-Type': 'application/json', Authorization: `Bearer ${provider.key}` }
      : { 'Content-Type': 'application/json', 'x-api-key': provider.key, 'anthropic-version': '2023-06-01' },
    body: JSON.stringify(body) });
  if (!response.ok) throw Error(`AI provider rejected the request (HTTP ${response.status}). Check backend credentials, model support and quota.`);
  const data = await response.json();
  let text;
  if (openai) {
    if (data.status !== 'completed') throw Error('AI did not complete the plan. No changes were applied.');
    const content = (data.output || []).filter(item => item.type === 'message').flatMap(item => item.content || []);
    if (content.some(c => c.type === 'refusal')) throw Error('AI declined this request. No changes were applied.');
    text = content.filter(c => c.type === 'output_text').map(c => c.text).join('');
  } else {
    if (data.stop_reason !== 'end_turn') throw Error('AI did not complete the plan. No changes were applied.');
    text = (data.content || []).filter(c => c.type === 'text').map(c => c.text).join('');
  }
  if (typeof text !== 'string' || text.length > 131072) throw Error('AI returned an invalid or oversized plan.');
  return normalizePlan(JSON.parse(text));
}

function createGateway({ token, providers = {}, fetchImpl = fetch, limitPerMinute = 12 } = {}) {
  if (typeof token !== 'string' || token.length < 32) throw Error('Set TRIMR_AI_TOKEN to a private random token of at least 32 characters.');
  let active = 0; let requests = 0; let windowStart = Date.now();
  return http.createServer(async (req, res) => {
    const send = (status, value) => {
      if (res.destroyed) return;
      res.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
      res.end(JSON.stringify(value));
    };
    const supplied = Buffer.from(req.headers.authorization || '');
    const expected = Buffer.from(`Bearer ${token}`);
    if (supplied.length !== expected.length || !crypto.timingSafeEqual(supplied, expected)) return send(401, { error: 'Backend access token is incorrect.' });
    if (req.headers.origin) return send(403, { error: 'Browser requests are not supported.' });
    if (req.url === '/health' && req.method === 'GET') return send(200, { status: 'ok', providers: Object.keys(providers).filter(p => providers[p]?.key && providers[p]?.model) });
    if (req.url !== '/v1/plan' || req.method !== 'POST') return send(404, { error: 'Not found.' });
    if (Date.now() - windowStart > 60000) { requests = 0; windowStart = Date.now(); }
    if (active >= 2 || ++requests > limitPerMinute) return send(429, { error: 'AI backend is busy or rate limited. Try again later.' });
    active++;
    const abort = new AbortController();
    const timeout = setTimeout(() => abort.abort(), 75000);
    res.once('close', () => { if (!res.writableEnded) abort.abort(); });
    let upstream = false;
    try {
      if (!req.headers['content-type']?.startsWith('application/json')) return send(415, { error: 'Use application/json.' });
      const chunks = []; let size = 0;
      for await (const chunk of req) {
        size += chunk.length;
        if (size > 245760) return send(413, { error: 'Project context is too large.' });
        chunks.push(chunk);
      }
      const request = sanitizeRequest(JSON.parse(Buffer.concat(chunks).toString('utf8')));
      const provider = providers[request.provider];
      if (!provider?.key || !provider?.model) return send(503, { error: `${request.provider === 'claude' ? 'Claude' : 'OpenAI'} is not configured on this backend. Configure its API key and model on the server.` });
      upstream = true;
      const plan = await generatePlan(request, provider, { fetchImpl, signal: abort.signal });
      return send(200, { projectId: request.project.projectId, revision: request.project.revision, plan });
    } catch (error) {
      return send(upstream ? 502 : 400, { error: abort.signal.aborted ? 'AI request cancelled or timed out. No changes were applied.'
        : upstream && (error instanceof SyntaxError || error instanceof TypeError) ? 'AI provider returned an unreadable response. No changes were applied.'
          : upstream ? error.message : 'Invalid prompt or project context.' });
    } finally { clearTimeout(timeout); active--; }
  });
}

if (require.main === module) {
  try {
    const server = createGateway({ token: process.env.TRIMR_AI_TOKEN, providers: {
      openai: { key: process.env.OPENAI_API_KEY, model: process.env.OPENAI_MODEL },
      claude: { key: process.env.ANTHROPIC_API_KEY, model: process.env.CLAUDE_MODEL },
    } });
    server.requestTimeout = 15000; server.headersTimeout = 10000;
    const port = Number(process.env.PORT || 8787);
    if (!Number.isInteger(port) || port < 1024 || port > 65535) throw Error('Invalid PORT.');
    server.on('error', () => { process.stderr.write('Could not start the AI gateway. Check its host and port.\n'); process.exitCode = 1; });
    server.listen(port, process.env.HOST || '127.0.0.1', () => process.stderr.write(`Trimr AI gateway listening on port ${port}. Provider credentials stay on the server.\n`));
  } catch (error) { process.stderr.write(`${error.message}\n`); process.exitCode = 1; }
}
module.exports = { createGateway, generatePlan };
