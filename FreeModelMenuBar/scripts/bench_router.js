#!/usr/bin/env node
// bench_router.js — router_sidecar 性能基准
//
// 对比「直连上游」与「经过 sidecar」的吞吐与延迟，量化 sidecar 引入的开销。
// 纯 Node.js 无外部依赖。
//
// 用法:
//   node bench_router.js                     # 默认: 并发 16, 共 2000 请求
//   node bench_router.js 32 4000             # 并发 32, 共 4000 请求
//   node bench_router.js 16 2000 8081        # 并发 16, 2000 请求, 指定基础端口
//
// 指标: RPS / avg / p50 / p95 / p99 / 错误率

const http = require('http');
const { spawn } = require('child_process');
const path = require('path');

const CONCURRENCY = parseInt(process.argv[2] || '16', 10);
const TOTAL = parseInt(process.argv[3] || '2000', 10);
const BASE_PORT = parseInt(process.argv[4] || '48010', 10);

// ---------------------------------------------------------------------------
// 辅助函数
// ---------------------------------------------------------------------------

function listen(server) {
  return new Promise((resolve) => {
    server.listen(0, '127.0.0.1', () => resolve(server.address().port));
  });
}

function doRequest(port, urlPath, bodyObj, agent) {
  const body = JSON.stringify(bodyObj);
  return new Promise((resolve, reject) => {
    const req = http.request(
      {
        hostname: '127.0.0.1',
        port,
        path: urlPath,
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'Content-Length': Buffer.byteLength(body),
          'Authorization': 'Bearer test-key'
        },
        agent
      },
      (res) => {
        // 流式响应: 必须完整读取才算请求结束
        res.on('data', () => {});
        res.on('end', () => resolve({ statusCode: res.statusCode }));
        res.on('error', reject);
      }
    );
    req.on('error', reject);
    req.write(body);
    req.end();
  });
}

async function bench({ name, port, urlPath, body, concurrency, total }) {
  const latencies = [];
  let errors = 0;
  let issued = 0;

  const agent = new http.Agent({
    keepAlive: true,
    maxSockets: concurrency,
    maxFreeSockets: concurrency
  });

  const t0 = process.hrtime.bigint();

  async function worker() {
    while (true) {
      const i = ++issued;
      if (i > total) break;
      const s = process.hrtime.bigint();
      try {
        const r = await doRequest(port, urlPath, body, agent);
        if (r.statusCode !== 200) errors++;
      } catch (e) {
        errors++;
      }
      latencies.push(Number(process.hrtime.bigint() - s) / 1e6);
    }
  }

  const workers = Array.from({ length: concurrency }, () => worker());
  await Promise.all(workers);

  const elapsed = Number(process.hrtime.bigint() - t0) / 1e9;
  agent.destroy();

  latencies.sort((a, b) => a - b);
  const pct = (p) =>
    latencies.length
      ? latencies[Math.min(latencies.length - 1, Math.floor(latencies.length * p))]
      : 0;

  const ok = latencies.length;
  return {
    name,
    total: ok,
    errors,
    rps: ok > 0 ? (ok / elapsed).toFixed(1) : '0.0',
    avg: ok > 0 ? (latencies.reduce((a, b) => a + b, 0) / ok).toFixed(2) : '0.00',
    p50: pct(0.5).toFixed(2),
    p95: pct(0.95).toFixed(2),
    p99: pct(0.99).toFixed(2),
    elapsed: elapsed.toFixed(3)
  };
}

function printRow(r) {
  const fmt = (s, n) => String(s).padEnd(n);
  console.log(
    `  ${fmt(r.name, 24)} rps ${fmt(r.rps, 9)}  avg ${fmt(r.avg + 'ms', 9)}` +
    `  p50 ${fmt(r.p50 + 'ms', 9)}  p95 ${fmt(r.p95 + 'ms', 9)}  p99 ${fmt(r.p99 + 'ms', 9)}` +
    `  err ${r.errors}  (${r.elapsed}s)`
  );
}

// ---------------------------------------------------------------------------
// mock 上游: 返回流式 chat completion
// ---------------------------------------------------------------------------

function createUpstream() {
  let hits = 0;
  const server = http.createServer((req, res) => {
    if (req.method !== 'POST' || req.url !== '/chat/completions') {
      res.writeHead(404);
      res.end('not found');
      return;
    }
    let body = '';
    req.on('data', (c) => (body += c));
    req.on('end', () => {
      hits++;
      res.writeHead(200, {
        'Content-Type': 'text/event-stream',
        'Cache-Control': 'no-cache',
        Connection: 'keep-alive'
      });
      res.write(`data: ${JSON.stringify({ choices: [{ delta: { content: 'hello world from upstream' } }], usage: null })}\n\n`);
      res.write(`data: ${JSON.stringify({ choices: [], usage: { prompt_tokens: 5, completion_tokens: 3, total_tokens: 8 } })}\n\n`);
      res.write('data: [DONE]\n\n');
      res.end();
    });
  });
  server.hits = () => hits;
  return server;
}

// ---------------------------------------------------------------------------
// 主流程
// ---------------------------------------------------------------------------

(async () => {
  console.log(`\n=== router_sidecar 性能基准 ===`);
  console.log(`并发 ${CONCURRENCY} | 共 ${TOTAL} 请求 | 每场景\n`);

  const upstream = createUpstream();
  const upstreamPort = await listen(upstream);

  // 占一个端口给 sidecar
  const probe = http.createServer();
  const sidecarPort = await listen(probe);
  probe.close();

  const sidecarPath = path.join(__dirname, '..', 'FreeModelMenuBar', 'router_sidecar.js');
  const child = spawn(process.execPath, [sidecarPath], {
    env: {
      ...process.env,
      PORT: String(sidecarPort),
      UPSTREAM_BASE_URL: `http://127.0.0.1:${upstreamPort}/chat/completions`,
      UPSTREAM_API_KEY: 'test-key',
      UPSTREAM_MODEL: 'fake-upstream',
      ROUTE_MODEL: 'codex-mini'
    },
    stdio: ['ignore', 'pipe', 'pipe']
  });

  let stderr = '';
  child.stderr.on('data', (c) => (stderr += c.toString()));

  try {
    await new Promise((resolve, reject) => {
      const to = setTimeout(() => reject(new Error('sidecar did not start')), 5000);
      child.stdout.on('data', (c) => {
        if (c.toString().includes('Server listening')) {
          clearTimeout(to);
          resolve();
        }
      });
    });

    // warmup
    const warmAgent = new http.Agent({ keepAlive: true, maxSockets: CONCURRENCY });
    await Promise.all(
      Array.from({ length: Math.min(CONCURRENCY, 32) }, () =>
        doRequest(sidecarPort, '/v1/responses', { model: 'codex-mini', input: 'warmup', stream: true }, warmAgent)
      )
    );
    warmAgent.destroy();
    upstream.hits(); // reset-ish (we just read)

    // 场景 1: 直连上游基线 (Chat Completions)
    console.log('▶ 直连上游基线 (/chat/completions, 流式)...');
    const direct = await bench({
      name: 'direct-upstream',
      port: upstreamPort,
      urlPath: '/chat/completions',
      body: { model: 'fake-upstream', messages: [{ role: 'user', content: 'hi' }], stream: true },
      concurrency: CONCURRENCY,
      total: TOTAL
    });
    printRow(direct);

    // 场景 2: 经过 sidecar (Responses API -> Chat 转换)
    console.log('▶ 经过 sidecar (/v1/responses -> /chat/completions, 转换+流式)...');
    const proxied = await bench({
      name: 'via-sidecar',
      port: sidecarPort,
      urlPath: '/v1/responses',
      body: { model: 'codex-mini', input: 'hello', stream: true },
      concurrency: CONCURRENCY,
      total: TOTAL
    });
    printRow(proxied);

    // 对比
    const dr = parseFloat(direct.rps);
    const pr = parseFloat(proxied.rps);
    const da = parseFloat(direct.avg);
    const pa = parseFloat(proxied.avg);
    const overhead = pa - da;
    const ratio = dr > 0 ? (pr / dr * 100).toFixed(1) : '-';

    console.log('\n--- 对比 ---');
    console.log(`  sidecar 吞吐为直连的 ${ratio}% (${pr} vs ${dr} rps)`);
    console.log(`  平均延迟额外开销: ${overhead >= 0 ? '+' : ''}${overhead.toFixed(2)}ms (${da} -> ${pa}ms)`);
    console.log(`  上游累计被命中: ${upstream.hits()} 次\n`);

    const failed = direct.errors + proxied.errors;
    if (failed > 0) {
      console.error(`bench-fail: ${failed} errors occurred`);
      process.exit(1);
    }
    console.log('bench-pass');
  } catch (e) {
    console.error(`bench-fail: ${e.message}${stderr ? '\n' + stderr : ''}`);
    process.exit(1);
  } finally {
    child.kill();
    upstream.close();
  }
})();
