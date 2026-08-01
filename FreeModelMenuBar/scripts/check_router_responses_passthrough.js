#!/usr/bin/env node
// End-to-end test: Responses-to-Responses translation adapter.
// 模拟一个原生支持 /responses 协议的上游服务器（DeepSeek 风格：平铺 function 结构），
// 验证 router_sidecar 把 Codex 的嵌套 function 结构翻译成上游期望的平铺结构，
// 并把上游 SSE 流直通给客户端。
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
  let receivedToolChoice = null;

  // ── 原生 Responses 上游（DeepSeek 风格，URL 无 /v1）──
  const upstream = http.createServer((req, res) => {
    if (req.method !== 'POST' || req.url !== '/responses') {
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
      receivedToolChoice = payload.tool_choice;

      // 校验上游收到的是平铺 function 结构（DeepSeek 期望）
      const t0 = payload.tools && payload.tools[0];
      if (t0 && t0.type === 'function' && (!t0.name || t0.function)) {
        fail(`upstream received nested function tool, expected flat: ${JSON.stringify(t0)}`);
      }

      res.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache' });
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
      // 无 /v1 前缀，验证 detectProtocol 识别 /responses
      UPSTREAM_BASE_URL: `http://127.0.0.1:${upstreamPort}/responses`,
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
      // Codex 风格：嵌套 function 结构 + custom apply_patch + web_search_preview
      tools: [
        { type: 'function', function: { name: 'f1', description: 'd1', parameters: { type: 'object' } } },
        { type: 'custom', name: 'apply_patch', description: 'patch', input_schema: { type: 'object' } },
        { type: 'custom', name: 'shell', description: 'shell tool', input_schema: { type: 'object' } },
        { type: 'web_search_preview' }
      ],
      tool_choice: { type: 'function', function: { name: 'f1' } }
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

    // ── 翻译断言 ──
    if (receivedModel !== 'real-responses-model') {
      fail(`model should be replaced with upstream model, got ${receivedModel}`);
    }
    if (receivedCustomField !== 'kept-as-is') {
      fail(`x_custom_field should pass through untouched, got ${receivedCustomField}`);
    }
    if (receivedInstructions !== 'be brief') {
      fail(`instructions should pass through untouched, got ${receivedInstructions}`);
    }

    // tools: 嵌套 function → 平铺
    const flatFn = (receivedTools || []).find(t => t.type === 'function' && t.name === 'f1');
    if (!flatFn || flatFn.function) {
      fail(`nested function tool should be flattened, got ${JSON.stringify(receivedTools)}`);
    }
    // apply_patch 保留为 custom
    const ap = (receivedTools || []).find(t => t.type === 'custom' && t.name === 'apply_patch');
    if (!ap) {
      fail(`apply_patch custom tool should be preserved, got ${JSON.stringify(receivedTools)}`);
    }
    // 非 apply_patch 的 custom (shell) → 转成 function
    const shellAsFn = (receivedTools || []).find(t => t.name === 'shell');
    if (!shellAsFn || shellAsFn.type !== 'function') {
      fail(`non-apply_patch custom tool should become function, got ${JSON.stringify(receivedTools)}`);
    }
    // web_search_preview → web_search
    const ws = (receivedTools || []).find(t => t.type === 'web_search');
    if (!ws) {
      fail(`web_search_preview should be normalized to web_search, got ${JSON.stringify(receivedTools)}`);
    }
    // tool_choice: 嵌套 → 降级 auto（DeepSeek thinking mode 限制）
    if (receivedToolChoice !== 'auto') {
      fail(`nested tool_choice should downgrade to auto, got ${JSON.stringify(receivedToolChoice)}`);
    }

    // ── 直通断言：客户端应收到与原样上游一致的事件流 ──
    if (!response.body.includes('response.created') ||
        !response.body.includes('response.output_text.delta') ||
        !response.body.includes('response.completed')) {
      fail(`SSE stream should be passed through, got: ${response.body}`);
    }

    console.log('router-responses-passthrough-check-pass');
  } catch (error) {
    fail(`${error.message}${stderr ? `\n${stderr}` : ''}`);
  } finally {
    child.kill();
    upstream.close();
  }
})();
