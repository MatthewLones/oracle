import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdtempSync, writeFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import WebSocket from 'ws';

const credential = 'oracle-test-credential-that-is-not-a-real-secret';

test('HTTP and WebSocket require authorization and report missing API setup without calling OpenAI', async () => {
  const folder = mkdtempSync(join(tmpdir(), 'oracle-transport-'));
  const envFile = join(folder, '.env.local');
  writeFileSync(envFile, `ORACLE_DEVICE_TOKEN=${credential}\nORACLE_PORT=0\n`);
  const child = spawn(process.execPath, ['server.mjs'], {
    cwd: new URL('..', import.meta.url),
    env: { ...process.env, ORACLE_ENV_FILE: envFile, OPENAI_API_KEY: '', ORACLE_PORT: '0', ORACLE_DEVICE_TOKEN: credential },
    stdio: ['ignore', 'pipe', 'pipe']
  });
  try {
    const port = await new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error('Service did not start')), 5000);
      child.once('exit', () => { clearTimeout(timer); reject(new Error('Service exited')); });
      child.stdout.on('data', data => {
        const match = /listening on port (\d+)/.exec(data.toString());
        if (match) { clearTimeout(timer); resolve(Number(match[1])); }
      });
    });
    const url = `http://127.0.0.1:${port}`;
    assert.equal((await fetch(`${url}/health`)).status, 404);
    const response = await fetch(`${url}/health`, { headers: { Authorization: `Bearer ${credential}` } });
    assert.equal(response.status, 200);
    assert.equal((await response.json()).ready, false);
    const ipv6 = await fetch(`http://[::1]:${port}/health`, { headers: { Authorization: `Bearer ${credential}` } });
    assert.equal(ipv6.status, 200);
    const event = await new Promise((resolve, reject) => {
      const socket = new WebSocket(`ws://127.0.0.1:${port}/live`, { headers: { Authorization: `Bearer ${credential}` } });
      const timeout = setTimeout(() => { socket.terminate(); reject(new Error('Missing setup did not close the connection')); }, 5000);
      socket.on('open', () => socket.send(JSON.stringify({ type: 'oracle.start' })));
      socket.on('message', data => { clearTimeout(timeout); resolve(JSON.parse(data.toString())); socket.close(); });
      socket.on('error', reject);
    });
    assert.equal(event.type, 'oracle.error');
    assert.equal(event.code, 'key_missing');
  } finally {
    child.kill('SIGTERM');
    rmSync(folder, { recursive: true });
  }
});
