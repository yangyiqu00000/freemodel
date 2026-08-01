#!/usr/bin/env node
// End-to-end test: Responses-to-Responses passthrough (non-streaming JSON).
const http = require('http');
const { spawn } = require('child_process');
const path = require('path');

function fail(message) {
  console.error(`router-passthrough-json-check-fail: ${message}`);
  process.exit(1);
}
function listen(server) {
  return new Promise((resolve) => {
    server.listen(0, '127.0.0.1', () => resolve(server.address().port));
  });
}
function requestJSON(options, body) {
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
  let receivedInstructions = null;
  let receivedTools = null;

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
      receivedInstructions = payload.instructions;
      receivedTools = payload.tools;
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({
        id: 'resp_upstream_1',
        object: 'response',
        status: 'completed',
        output: [{ type: 'message', role: 'assistant', content: [{ type: 'output_text', text: 'hello json', annotations: [] }] }],
        output_text: 'hello json',
        usage: { input_tokens: 2, output_tokens: 3, total_tokens: 5 }
      }));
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

    const response = await requestJSON({
      hostname: '127.0.0.1', port: proxyPort, path: '/v1/responses', method: 'POST',
      headers: { 'Content-Type': 'application/json' }
    }, JSON.stringify({
      model: 'codex-mini',
      input: 'hi',
      instructions: 'be brief',
      tools: [{ type: 'function', function: { name: 'f1', description: 'd1', parameters: { type: 'object' } } }]
    }));

    if (response.statusCode !== 200) {
      fail(`expected 200, got ${response.statusCode}: ${response.body}`);
    }
    if (upstreamHits !== 1) fail(`expected one upstream hit, got ${upstreamHits}`);
    if (receivedModel !== 'real-responses-model') fail(`model should be replaced, got ${receivedModel}`);
    if (receivedInstructions !== 'be brief') fail(`instructions should pass through, got ${receivedInstructions}`);
    const flat = receivedTools && receivedTools[0];
    if (!flat || flat.type !== 'function' || flat.name !== 'f1' || flat.function) {
      fail(`nested function tool should be flattened in non-stream too, got ${JSON.stringify(receivedTools)}`);
    }

    const json = JSON.parse(response.body);
    if (json.id !== 'resp_upstream_1' || json.status !== 'completed' || json.output_text !== 'hello json') {
      fail(`non-stream JSON should be returned verbatim, got ${response.body}`);
    }

    console.log('router-responses-passthrough-json-check-pass');
  } catch (error) {
    fail(`${error.message}${stderr ? `\n${stderr}` : ''}`);
  } finally {
    child.kill();
    upstream.close();
  }
})();
