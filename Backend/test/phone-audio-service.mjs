// Explicit hardware-test provider: no OpenAI calls, secrets, or stored audio.
import http from 'node:http';
import { WebSocketServer } from 'ws';
export const token = 'oracle-hardware-test-only-no-real-credentials';
const server = http.createServer(async (request, response) => {
  if (request.url === '/health' && request.headers.authorization === `Bearer ${token}`) {
    response.writeHead(200, { 'Content-Type': 'application/json' }); response.end('{"ready":true}');
  } else if (request.method === 'POST' && request.headers.authorization === `Bearer ${token}` && request.url.startsWith('/journal/')) {
    const chunks = [];
    for await (const bytes of request) chunks.push(bytes);
    let result;
    if (request.url === '/journal/transcribe') result = { segments: [{ id: 'phone-journal', start: 0.3, end: 1.1, text: 'I felt clearer after a short walk.' }] };
    else {
      const body = JSON.parse(Buffer.concat(chunks).toString());
      result = { bullets: [{ text: 'Felt clearer after a short walk.', segmentIDs: [body.segments[0].id] }] };
    }
    response.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }); response.end(JSON.stringify(result));
  } else { response.writeHead(403); response.end(); }
});
const sockets = new WebSocketServer({ server, path: '/live', maxPayload: 196608 });
sockets.on('connection', (socket, request) => {
  if (request.headers.authorization !== `Bearer ${token}`) return socket.close();
  let timer;
  let tick = 0;
  socket.on('message', bytes => {
    const event = JSON.parse(bytes.toString());
    if (event.type === 'oracle.start') {
      socket.send(JSON.stringify({ type: 'session.started', session: { id: 'hardware-check' } }));
      timer = setInterval(() => {
        if (socket.readyState !== 1) return;
        const data = Buffer.alloc(960 * 2);
        for (let i = 0; i < 960; i++) data.writeInt16LE(Math.round(Math.sin((tick * 960 + i) * 2 * Math.PI * 440 / 24000) * 1800), i * 2);
        socket.send(JSON.stringify({ type: 'session.output_audio.delta', delta: data.toString('base64') }));
        if (tick++ === 20) socket.send(JSON.stringify({ type: 'session.output_transcript.delta', event_id: 'hardware-transcript', delta: 'Local audio check.', start_ms: 0, end_ms: 1000 }));
      }, 40);
    } else if (event.type === 'session.close') { socket.send('{"type":"session.closed"}'); socket.close(); }
  });
  socket.on('close', () => clearInterval(timer));
});
server.listen({ port: 8788, host: '::', ipv6Only: false }, () => console.log('Isolated phone audio check ready on 8788.'));
