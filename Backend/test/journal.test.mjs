import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { once } from 'node:events';
import { citedBullets, timedSegments, validatedSegments, journalHandler } from '../journal.mjs';

test('transcript segments retain real times and reject untimed text', () => {
  assert.deepEqual(timedSegments({ segments: [{ start: 7.5, end: 11, text: 'A real thought.' }] }), [{ id: '0', start: 7.5, end: 11, text: 'A real thought.' }]);
  assert.throws(() => timedSegments({ text: 'No source time' }), /timestamps_missing/);
  assert.equal(timedSegments({ segments: [{ start: -1, end: 2, text: 'bad' }] }).length, 0);
});
test('summaries must cite actual supplied segments', () => {
  const segments = validatedSegments([{ id: 'a', text: 'I went for a walk.', start: 7.5, end: 10 }]);
  assert.deepEqual(citedBullets({ bullets: [{ text: 'Went for a walk.', segmentIDs: ['a'] }] }, segments)[0].segmentIDs, ['a']);
  assert.throws(() => citedBullets({ bullets: [{ text: 'Invented.', segmentIDs: ['missing'] }] }, segments), /invalid_citation/);
  assert.throws(() => validatedSegments([...segments, ...segments]), /invalid_segments/);
});
test('journal endpoints require device authentication and return only processed results', async () => {
  const handle = journalHandler({ configuration: () => ({}), authorize: h => h === 'Bearer fixture',
    transcribe: async bytes => ({ segments: [{ id: 'a', start: 1, end: 2, text: String(bytes) }] }),
    summarize: async body => ({ bullets: citedBullets(body.result, body.segments) }) });
  const server = http.createServer(async (request, response) => { if (!await handle(request, response)) { response.writeHead(404); response.end(); } });
  server.listen(0, '127.0.0.1'); await once(server, 'listening');
  try {
    const url = `http://127.0.0.1:${server.address().port}/journal/transcribe`;
    assert.equal((await fetch(url, { method: 'POST', body: 'speech' })).status, 404);
    const result = await fetch(url, { method: 'POST', headers: { Authorization: 'Bearer fixture' }, body: 'speech' });
    assert.equal(result.status, 200);
    assert.equal((await result.json()).segments[0].start, 1);
  } finally { server.close(); await once(server, 'close'); }
});
