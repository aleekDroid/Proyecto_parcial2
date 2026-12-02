import http from 'node:http';
import { spawn } from 'node:child_process';
import { once } from 'node:events';

test('exporta logs, métricas y trazas con autenticación OTLP completa', async () => {
  const exports = [];
  const collector = http.createServer((req, res) => {
    let body = '';
    req.setEncoding('utf8');
    req.on('data', chunk => { body += chunk; });
    req.on('end', () => {
      exports.push({ path: req.url, headers: req.headers, body });
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end('{}');
    });
  });
  collector.listen(0, '127.0.0.1');
  await once(collector, 'listening');

  const script = `
    import { app } from './src/backend/server.js';
    const server = app.listen(0, '127.0.0.1', () => {
      console.log('TEST_PORT=' + server.address().port);
    });
    process.on('message', () => process.emit('SIGTERM'));
  `;
  const child = spawn(process.execPath, ['--import', './src/backend/tracing.js', '--input-type=module', '-e', script], {
    cwd: process.cwd(),
    env: {
      ...process.env,
      NODE_ENV: 'test',
      OTEL_EXPORTER_OTLP_ENDPOINT: `http://127.0.0.1:${collector.address().port}/api/default`,
      OTEL_EXPORTER_OTLP_HEADERS: 'Authorization=Basic dGVzdDo=',
      OPENOBSERVE_AUTH_TOKEN: '',
      OTEL_LOG_STREAM_NAME: 'app_logs'
    },
    stdio: ['ignore', 'pipe', 'pipe', 'ipc']
  });
  let output = '';
  child.stdout.on('data', chunk => { output += chunk; });
  child.stderr.on('data', chunk => { output += chunk; });
  const exit = once(child, 'exit');

  try {
    const deadline = Date.now() + 10000;
    while (!output.includes('TEST_PORT=') && Date.now() < deadline && child.exitCode === null) {
      await new Promise(resolve => setTimeout(resolve, 50));
    }
    const port = output.match(/TEST_PORT=(\d+)/)?.[1];
    if (!port) throw new Error(`El servidor de prueba no inició: ${output}`);
    const response = await fetch(`http://127.0.0.1:${port}/health`);
    expect(response.status).toBe(200);
    const denied = await fetch(`http://127.0.0.1:${port}/api/users?private=ignored`);
    expect(denied.status).toBe(401);
    await new Promise(resolve => setTimeout(resolve, 5500));
    child.send('shutdown');
    const [exitCode] = await exit;
    expect(exitCode).toBe(0);

    for (const signal of ['logs', 'metrics', 'traces']) {
      const request = exports.find(item => item.path === `/api/default/v1/${signal}`);
      expect(request).toBeDefined();
      expect(request.headers.authorization).toBe('Basic dGVzdDo=');
      if (signal === 'logs') {
        expect(request.headers['stream-name']).toBe('app_logs');
        expect(request.body).toContain('Petición HTTP exitosa');
        expect(request.body).toContain('/api/users');
        expect(request.body).not.toContain('private=ignored');
      }
      if (signal === 'metrics') expect(request.body).toContain('http_requests_total');
    }
  } finally {
    if (child.exitCode === null) child.kill('SIGKILL');
    await new Promise(resolve => collector.close(resolve));
  }
}, 20000);
