#!/usr/bin/env node
// End-to-end failure tests for the Responses-to-Responses passthrough adapter:
// 1) upstream 中途断开 → 客户端必须收到 response.failed 且流及时终结
// 2) upstream 闲置不发数据 → 客户端必须在配置超时内收到 response.failed
const http = require('http');
const { spawn } = require('child_process');
const path = require('path');

function fail(message) {
  console.error(`router-passthrough-failures-check-fail: ${message}`);
  process.exit(1);
}

function listen(server) {
  return new Promise((resolve) => {
    server.listen(0, '127.0.0.1', () => resolve(server.address().port));
  });
}

function requestStream(port, body) {
  return new Promise((resolve, reject) => {
    const req = http.request({
      hostname: '127.0.0.1', port, path: '/v1/responses', method: 'POST',
      headers: { 'Content-Type': 'application/json' }
    }, (res) => {
      let data = '';
      res.on('data', (c) => { data += c; });
      res.on('end', () => resolve({ statusCode: res.statusCode, body: data }));
    });
    req.on('error', reject);
    req.write(JSON.stringify(body));
    req.end();
  });
}

function startUpstream(behavior) {
  return new Promise((resolve) => {
    const server = http.createServer((req, res) => {
      req.resume();
      req.on('end', () => {
        res.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache' });
        if (behavior === 'stall') {
          // 只发响应头，之后不再发任何数据，模拟上游卡死
          res.flushHeaders();
          return;
        }
        if (behavior === 'midstream-error') {
          res.write(`event: response.created\ndata: ${JSON.stringify({ type: 'response.created' })}\n\n`);
          res.write(`event: response.output_text.delta\ndata: ${JSON.stringify({ type: 'response.output_text.delta', delta: 'partial' })}\n\n`);
          // 模拟上游中途断开
          setTimeout(() => { res.destroy(new Error('boom')); }, 50);
        }
      });
    });
    listen(server).then((port) => resolve({ server, port }));
  });
}

function startSidecar(upstreamPort, extraEnv = {}) {
  return new Promise((resolve, reject) => {
    const proxy = http.createServer();
    listen(proxy).then((proxyPort) => {
      proxy.close();
      const sidecarPath = path.join(__dirname, '..', 'FreeModelMenuBar', 'router_sidecar.js');
      const child = spawn(process.execPath, [sidecarPath], {
        env: {
          ...process.env,
          PORT: String(proxyPort),
          UPSTREAM_BASE_URL: `http://127.0.0.1:${upstreamPort}/responses`,
          UPSTREAM_API_KEY: 'test-key',
          UPSTREAM_MODEL: 'upstream-model',
          ROUTE_MODEL: 'codex-mini',
          ...extraEnv
        },
        stdio: ['ignore', 'pipe', 'pipe']
      });
      const timeout = setTimeout(() => reject(new Error('sidecar did not start')), 3000);
      child.stdout.on('data', (chunk) => {
        if (chunk.toString().includes('Server listening')) {
          clearTimeout(timeout);
          resolve({ child, proxyPort });
        }
      });
    });
  });
}

function cleanup(child, server) {
  try { child.kill('SIGTERM'); } catch (_) {}
  try { server.close(); } catch (_) {}
}

(async () => {
  // ── Case 1: 中途断开 ──
  {
    const up = await startUpstream('midstream-error');
    const sx = await startSidecar(up.port);
    const t0 = Date.now();
    const res = await requestStream(sx.proxyPort, { model: 'codex-mini', input: 'hi', stream: true });
    const elapsed = Date.now() - t0;
    console.log(`Case1 mid-stream error: status=${res.statusCode} elapsed=${elapsed}ms`);
    console.log('  has response.failed:', res.body.includes('response.failed'));
    if (!res.body.includes('response.failed')) fail('mid-stream error: client did not receive response.failed');
    if (elapsed > 5000) fail('mid-stream error: stream did not terminate promptly');
    cleanup(sx.child, up.server);
  }

  // ── Case 2: 闲置超时 ──
  {
    const up = await startUpstream('stall');
    const sx = await startSidecar(up.port, { PROXY_STREAM_TIMEOUT_MS: '800' });
    const t0 = Date.now();
    const res = await requestStream(sx.proxyPort, { model: 'codex-mini', input: 'hi', stream: true });
    const elapsed = Date.now() - t0;
    console.log(`Case2 stall timeout: status=${res.statusCode} elapsed=${elapsed}ms`);
    console.log('  has response.failed:', res.body.includes('response.failed'));
    if (!res.body.includes('response.failed')) fail('inactivity timeout: client did not receive response.failed');
    if (elapsed < 400 || elapsed > 5000) fail(`inactivity timeout: unexpected elapsed ${elapsed}ms`);
    cleanup(sx.child, up.server);
  }

  console.log('\nRESULT: PASSTHROUGH FAILURE TESTS PASSED');
  process.exit(0);
})().catch((err) => {
  console.error(err);
  process.exit(1);
});
