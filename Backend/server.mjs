import http from 'node:http';
import { fileURLToPath } from 'node:url';
import OpenAI from 'openai';
import { LiveWS } from 'openai/resources/live/ws';
import { WebSocketServer, WebSocket } from 'ws';
import { readConfiguration, isAuthorized, makeSession, isAudioAppend } from './service.mjs';
import { journalHandler } from './journal.mjs';

const envFile = process.env.ORACLE_ENV_FILE || fileURLToPath(new URL('.env.local', import.meta.url));
const initial = readConfiguration(envFile);
const port = Number(initial.ORACLE_PORT || 8787);
if (!initial.ORACLE_DEVICE_TOKEN || initial.ORACLE_DEVICE_TOKEN.length < 32) {
  console.error('Run Backend/bootstrap.py before starting the voice service.');
  process.exit(1);
}
const token = initial.ORACLE_DEVICE_TOKEN;
const sockets = new WebSocketServer({ noServer: true, maxPayload: 196608, perMessageDeflate: false });
let activeCalls = 0;

const handleJournal = journalHandler({ configuration: () => readConfiguration(envFile), authorize: header => isAuthorized(header, token) });
const server = http.createServer(async (request, response) => {
  response.setHeader('Cache-Control', 'no-store');
  if (request.method === 'GET' && request.url === '/health' && isAuthorized(request.headers.authorization, token)) {
    response.writeHead(200, { 'Content-Type': 'application/json' });
    response.end(JSON.stringify({ ready: Boolean(readConfiguration(envFile).OPENAI_API_KEY), model: 'gpt-live-1.1' }));
    return;
  }
  if (await handleJournal(request, response)) return;
  response.writeHead(404); response.end();
});
server.on('upgrade', (request, socket, head) => {
  if (request.url !== '/live' || !isAuthorized(request.headers.authorization, token) || activeCalls >= 2) {
    socket.end('HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n'); return;
  }
  sockets.handleUpgrade(request, socket, head, client => sockets.emit('connection', client));
});
sockets.on('connection', client => {
  activeCalls++;
  let upstream;
  let started = false;
  let finished = false;
  let closing = false;
  const timers = new Set();
  const send = event => {
    if (client.readyState === WebSocket.OPEN) client.send(JSON.stringify(event));
  };
  const later = (callback, ms) => { const timer = setTimeout(callback, ms); timers.add(timer); return timer; };
  const stop = () => {
    if (finished) return;
    finished = true; activeCalls--;
    for (const timer of timers) clearTimeout(timer);
    try { upstream?.close(); } catch { /* Already closed. */ }
    if (client.readyState === WebSocket.OPEN) client.close();
  };
  const fail = (code, message) => { send({ type: 'oracle.error', code, message }); stop(); };
  const handshake = later(() => fail('timeout', 'The voice service did not connect in time.'), 25000);

  client.on('message', (data, binary) => {
    if (binary || finished) return fail('invalid_message', 'The voice connection sent an invalid message.');
    let event;
    try { event = JSON.parse(data.toString()); } catch { return fail('invalid_message', 'The voice connection sent an invalid message.'); }
    if (event.type === 'oracle.start' && !upstream) {
      const configuration = readConfiguration(envFile);
      if (!configuration.OPENAI_API_KEY) return fail('key_missing', 'Set up the OpenAI API key on your Mac first.');
      upstream = new LiveWS(new OpenAI({ apiKey: configuration.OPENAI_API_KEY, maxRetries: 0 }), { reconnect: false, maxQueueSize: 32 });
      upstream.socket.on('open', () => {
        if (finished || closing) return stop();
        upstream.send({ type: 'session.start', session: makeSession(event, configuration) });
      });
      upstream.on('event', response => {
        if (finished) return;
        if (response.type === 'session.started') { started = true; clearTimeout(handshake); }
        if (response.type === 'error') {
          const code = /^[a-z_]+$/.test(response.error?.code || '') ? response.error.code : 'provider_error';
          console.error('OpenAI voice error:', code);
          return fail('openai_error', response.error?.code === 'invalid_api_key'
            ? 'The OpenAI API key needs updating on your Mac.'
            : 'OpenAI could not complete this call. Check your project access and billing.');
        }
        // Audio and transcripts are relayed in memory and never logged or stored on the Mac.
        if (response.type.startsWith('session.')) send(response);
        if (response.type === 'session.closed') stop();
      });
      upstream.on('error', () => fail('connection_failed', 'Could not connect to OpenAI. Check your Mac’s internet connection and API access.'));
      upstream.socket.on('close', () => {
        if (!finished) { if (!closing) send({ type: 'oracle.error', code: 'connection_lost', message: 'The voice connection ended.' }); stop(); }
      });
      return;
    }
    if (event.type === 'session.close') {
      closing = true;
      if (started) { upstream.send({ type: 'session.close' }); later(stop, 4000); }
      else stop();
      return;
    }
    if (started && !closing && isAudioAppend(event)) {
      if (client.bufferedAmount > 1024 * 1024 || upstream.socket.platformSocket.bufferedAmount > 131072)
        return fail('connection_slow', 'The voice connection is too slow.');
      upstream.send({ type: 'session.input_audio.append', audio: event.audio });
      return;
    }
    fail('invalid_state', 'The voice connection is not ready for audio.');
  });
  client.on('close', stop);
  client.on('error', stop);
});
server.listen({ port, host: '::', ipv6Only: false }, () => console.log(`Oracle voice service listening on port ${server.address().port}.`));
for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => {
  for (const client of sockets.clients) client.close();
  sockets.close(); server.close(() => process.exit(0));
  setTimeout(() => process.exit(0), 2000).unref();
});
