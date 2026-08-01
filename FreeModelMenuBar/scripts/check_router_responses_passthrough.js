#!/usr/bin/env node
// End-to-end test: Responses-to-Responses passthrough.
// 模拟一个原生支持 /v1/responses 协议的上游服务器，
// 验证 router_sidecar 将请求原样透传（仅替换 model），并把上游 SSE 流直通给客户端。
const http = require('http');
const { spawn } = require('child_process');
const path = require('path');

function fail(message) {
  console.error(`router-passthrough-check-fail: ${message}`);
  process.exit(1);
}

function listen(server) {
  return new Promise((resolve) => {
    server.listen(0, '127.0.0.1', () => resolve(server.address().port));
  });
}

function requestStream(options, body) {
  return new Promise((resolve, reject) => {
    const req = http.request(options, (res) => {
      let data = '';
      res.on('data', (chunk) => { data += chunk; });
      res.on('end', () => resolve({ statusCode: res.statusCode, headers: res.headers, body: data }));
    });
    req.on('error', reject);
    req.write(body);
    req.end();
  });
}

(async () => {
  let upstreamHits = 0;
  let receivedModel = null;
  let receivedCustomField = null;
  let receivedInstructions = null;
  let receivedTools = null;

  // ── 原生 Responses 上游 ──
  const upstream = http.createServer((req, res) => {
    if (req.method !== 'POST' || req.url !== '/v1/responses') {
      res.writeHead(404);
      res.end('not found');
      return;
    }
    let body = '';
    req.on('data', (c) => { body += c; });
    req.on('end', () => {
      upstreamHits += 1;
      const payload = JSON.parse(body);
      receivedModel = payload.model;
      receivedCustomField = payload.x_custom_field;
      receivedInstructions = payload.instructions;
      receivedTools = payload.tools;

      res.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache' });
      // 模拟原生 Responses SSE 事件流
      res.write(`event: response.created\ndata: ${JSON.stringify({ type: 'response.created', sequence_number: 0, response: { object: 'response', status: 'in_progress' } })}\n\n`);
      res.write(`event: response.output_text.delta\ndata: ${JSON.stringify({ type: 'response.output_text.delta', sequence_number: 1, delta: 'hello' })}\n\n`);
      res.write(`event: response.completed\ndata: ${JSON.stringify({ type: 'response.completed', sequence_number: 2, response: { object: 'response', status: 'completed', output_text: 'hello', usage: { input_tokens: 1, output_tokens: 1, total_tokens: 2 } } })}\n\n`);
      res.end();
    });
  });

  const upstreamPort = await listen(upstream);
  const proxy = http.createServer();
  const proxyPort = await listen(proxy);
  proxy.close();

  const sidecarPath = path.join(__dirname, '..', 'FreeModelMenuBar', 'router_sidecar.js');
  const child = spawn(process.execPath, [sidecarPath], {
    env: {
      ...process.env,
      PORT: String(proxyPort),
      UPSTREAM_BASE_URL: `http://127.0.0.1:${upstreamPort}/v1/responses`,
      UPSTREAM_API_KEY: 'test-key',
      UPSTREAM_MODEL: 'real-responses-model',
      ROUTE_MODEL: 'codex-mini'
    },
    stdio: ['ignore', 'pipe', 'pipe']
  });

  let stderr = '';
  child.stderr.on('data', (chunk) => { stderr += chunk.toString(); });

  try {
    await new Promise((resolve, reject) => {
      const timeout = setTimeout(() => reject(new Error('sidecar did not start')), 3000);
      child.stdout.on('data', (chunk) => {
        if (chunk.toString().includes('Server listening')) {
          clearTimeout(timeout);
          resolve();
        }
      });
    });

    const response = await requestStream({
      hostname: '127.0.0.1',
      port: proxyPort,
      path: '/v1/responses',
      method: 'POST',
      headers: { 'Content-Type': 'application/json' }
    }, JSON.stringify({
      model: 'codex-mini',
      input: 'hi',
      stream: true,
      instructions: 'be brief',
      x_custom_field: 'kept-as-is',
      tools: [{ type: 'function', name: 'f', function: { name: 'f' } }]
    }));

    if (response.statusCode !== 200) {
      fail(`expected 200, got ${response.statusCode}: ${response.body}`);
    }
    if (!String(response.headers['content-type'] || '').includes('text/event-stream')) {
      fail('expected text/event-stream content type');
    }
    if (upstreamHits !== 1) {
      fail(`expected one upstream hit, got ${upstreamHits}`);
    }

    // ── 透传断言：model 替换为上游模型名，其余字段原样保留 ──
    if (receivedModel !== 'real-responses-model') {
      fail(`model should be replaced with upstream model, got ${receivedModel}`);
    }
    if (receivedCustomField !== 'kept-as-is') {
      fail(`x_custom_field should pass through untouched, got ${receivedCustomField}`);
    }
    if (receivedInstructions !== 'be brief') {
      fail(`instructions should pass through untouched, got ${receivedInstructions}`);
    }
    if (!Array.isArray(receivedTools) || receivedTools.length !== 1) {
      fail(`tools should pass through untouched, got ${JSON.stringify(receivedTools)}`);
    }

    // ── 直通断言：客户端应收到与原样上游一致的事件流 ──
    if (!response.body.includes('response.created') ||
        !response.body.includes('response.output_text.delta') ||
        !response.body.includes('response.completed')) {
      fail(`SSE stream should be passed through verbatim, got: ${response.body}`);
    }
    if (response.body.includes('codex-mini')) {
      fail('passthrough stream should be verbatim, but contains route model codex-mini');
    }

    console.log('router-responses-passthrough-check-pass');
  } catch (error) {
    fail(`${error.message}${stderr ? `\n${stderr}` : ''}`);
  } finally {
    child.kill();
    upstream.close();
  }
})();
