import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createServer } from 'node:http';
import { gatewayServer } from '../src/http.mjs';
import { SessionManager } from '../src/session.mjs';

const token = 'a'.repeat(64);

function isolatedManager() {
  return new SessionManager(() => { throw new Error('No live account in HTTP tests'); },
    { read: () => ({ linked: false, connect: false, loggedOut: false }), write: () => {} });
}

async function host(context, { manager = isolatedManager(), ...options } = {}) {
  const server = gatewayServer(manager, { token, ...options });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  context.after(() => new Promise(resolve => { server.closeAllConnections(); server.close(resolve); }));
  const url = `http://127.0.0.1:${server.address().port}`;
  const call = (path, body, headers = {}) => fetch(url + path, {
    method: body === undefined ? 'GET' : 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json', ...headers },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  return { call, url, manager, server };
}

test('gateway HTTP request timeout is longer than the 15-second confirmation wait', async context => {
  const { server } = await host(context);
  assert.equal(server.requestTimeout, 30000);
  assert.equal(server.headersTimeout, 15000);
});

test('every route requires a token including health; browser-origin requests are rejected', async context => {
  const { call } = await host(context);
  for (const route of ['/health', '/session/status', '/session/link-material', '/unknown']) {
    assert.equal((await call(route, undefined, { Authorization: '' })).status, 401);
    assert.equal((await call(route, undefined, { Origin: 'https://attacker.invalid' })).status, 401);
  }
  for (const action of ['link', 'disconnect', 'logout', 'reconnect', 'replace']) {
    assert.equal((await call(`/session/${action}`, {}, { Authorization: '' })).status, 401);
  }
  assert.equal((await call('/messages/send', {}, { Authorization: '' })).status, 401);
});

test('health is independent of WhatsApp and responses cannot be cached', async context => {
  const { call } = await host(context);
  const health = await call('/health');
  assert.equal(health.status, 200);
  assert.equal(health.headers.get('cache-control'), 'no-store');
  assert.equal((await health.json()).healthy, true);
  assert.equal((await (await call('/session/status')).json()).state, 'NotLinked');
  assert.equal((await (await call('/session/link-material')).json()).value, null);
});

test('idempotency HTTP serializes a cached result and rejects changed media with 409', async context => {
  const { call, manager } = await host(context);
  manager.state = 'Connected';
  let providerCalls = 0;
  manager.driver = { send: async () => { providerCalls += 1; return 'wamid.http'; } };
  const png = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  const message = { customerMessageId: 501, recipient: '966000000000', text: 'fixture only',
    media: { mimeType: 'image/png', filename: 'fixture.png', base64: png.toString('base64') } };
  const [first, replay] = await Promise.all([call('/messages/send', message), call('/messages/send', message)]);
  assert.equal(first.status, 200);
  assert.equal(replay.status, 200);
  const sent = await first.json();
  assert.deepEqual(sent, { outcome: 'Sent', providerMessageId: 'wamid.http', retryable: false });
  assert.deepEqual(await replay.json(), sent);

  const changed = await call('/messages/send', { ...message,
    media: { ...message.media, base64: Buffer.concat([png, Buffer.from([1])]).toString('base64') } });
  assert.equal(changed.status, 409);
  assert.deepEqual(await changed.json(), { code: 'IDEMPOTENCY_CONFLICT', outcome: 'Failed', retryable: false });
  const lookup = await call('/session/provider-id/501');
  assert.deepEqual(await lookup.json(), { customerMessageId: 501, providerMessageId: 'wamid.http', ackLevel: null, status: null, occurredAtUtc: null });
  assert.equal(providerCalls, 1);
});

test('idempotency HTTP replays a URL-backed message without downloading the media again', async context => {
  let mediaDownloads = 0;
  const png = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  const mediaServer = createServer((request, response) => {
    mediaDownloads += 1;
    if (mediaDownloads > 1) { response.writeHead(404).end(); return; }
    response.writeHead(200, { 'Content-Type': 'image/png' }).end(png);
  });
  mediaServer.listen(0, '127.0.0.1');
  await once(mediaServer, 'listening');
  context.after(() => new Promise(resolve => { mediaServer.closeAllConnections(); mediaServer.close(resolve); }));
  const mediaOrigin = `http://127.0.0.1:${mediaServer.address().port}`;
  const { call, manager } = await host(context, { mediaOrigin });
  manager.state = 'Connected';
  let providerCalls = 0;
  manager.driver = { send: async ({ media }) => {
    providerCalls += 1;
    assert.equal(media.base64, png.toString('base64'));
    return 'wamid.url';
  } };
  const message = { customerMessageId: 502, recipient: '966000000000', text: 'fixture only', imageUrl: `${mediaOrigin}/image` };
  const first = await call('/messages/send', message);
  const replay = await call('/messages/send', message);
  assert.equal(first.status, 200);
  assert.equal(replay.status, 200);
  assert.deepEqual(await replay.json(), await first.json());
  const changed = await call('/messages/send', { ...message, imageUrl: `${mediaOrigin}/different-image` });
  assert.equal(changed.status, 409);
  assert.equal(mediaDownloads, 1);
  assert.equal(providerCalls, 1);
});

test('official customer recipients are accepted after local validation without test-recipient lock', async context => {
  const { call } = await host(context);
  const officialA = await call('/messages/send', { recipient: '967777123456', text: 'final body' });
  const officialB = await call('/messages/send', { recipient: '967775106545', text: 'final body' });

  assert.equal(officialA.status, 503);
  assert.equal((await officialA.json()).code, 'NOT_CONNECTED');
  assert.equal(officialB.status, 503);
  assert.equal((await officialB.json()).code, 'NOT_CONNECTED');
});

test('valid official customer numbers accept equivalent local and international formats; invalid or missing numbers fail safely', async context => {
  const { call } = await host(context);
  const localApproved = await call('/messages/send', { recipient: '775106545', text: 'final body' });
  const internationalApproved = await call('/messages/send', { recipient: '967775106545', text: 'final body' });
  const saudi = await call('/messages/send', { recipient: '966548987290', text: 'final body' });
  const uae = await call('/messages/send', { recipient: '971501234567', text: 'final body' });
  const localAmbiguous = await call('/messages/send', { recipient: '0551234567', text: 'final body' });
  const invalid = await call('/messages/send', { recipient: '967775106546x', text: 'final body' });
  const missing = await call('/messages/send', { recipient: '', text: 'final body' });
  const deleted = await call('/messages/send', { text: 'final body' });

  assert.equal(localApproved.status, 503);
  assert.equal((await localApproved.json()).code, 'NOT_CONNECTED');
  assert.equal(internationalApproved.status, 503);
  assert.equal((await internationalApproved.json()).code, 'NOT_CONNECTED');
  assert.equal(saudi.status, 503);
  assert.equal((await saudi.json()).code, 'NOT_CONNECTED');
  assert.equal(uae.status, 503);
  assert.equal((await uae.json()).code, 'NOT_CONNECTED');
  assert.equal(localAmbiguous.status, 400);
  assert.equal((await localAmbiguous.json()).code, 'INVALID_MESSAGE');
  assert.equal(invalid.status, 400);
  assert.equal((await invalid.json()).code, 'INVALID_MESSAGE');
  assert.equal(missing.status, 400);
  assert.equal((await missing.json()).code, 'INVALID_MESSAGE');
  assert.equal(deleted.status, 400);
  assert.equal((await deleted.json()).code, 'INVALID_MESSAGE');
});

test('invalid payloads, remote media and arbitrary administrative fields are rejected', async context => {
  const { call } = await host(context, { testRecipient: '967777123456' });
  for (const body of [null, [], {}, { recipient: 'group@g.us', text: 'x' }, { recipient: '967777123456', text: 'x', template: 'meta' }]) {
    assert.equal((await call('/messages/send', body)).status, 400);
  }
  assert.equal((await call('/session/replace', { currentNumber: 'fake' })).status, 400);
  const media = await call('/messages/send', { recipient: '967777123456', text: 'final', imageUrl: 'http://169.254.169.254/metadata' });
  assert.equal((await media.json()).code, 'MEDIA_REJECTED');
  assert.equal((await call('/messages/send', { recipient: '967777123456', text: 'x'.repeat(40000) })).status, 413);
});

test('valid media payloads route to sendMessage without connection drops', async context => {
  const manager = {
    status: () => ({ state: 'Connected', currentNumber: '967777123456', lastError: null, linked: true, operationalActivation: false }),
    linkMaterial: () => ({ kind: null, value: null, expiresAt: null }),
    command: async () => ({ state: 'Connected', currentNumber: '967777123456', lastError: null, linked: true, operationalActivation: false }),
    send: async ({ recipient, text, media }) => {
      assert.equal(recipient, '967777123456');
      assert.equal(text, 'final body');
      assert.ok(media);
      assert.equal(media.mimeType, 'image/png');
      assert.equal(media.filename, 'valid.png');
      return { outcome: 'Sent', providerMessageId: 'provider-42', retryable: false };
    },
  };
  const server = gatewayServer(manager, { token, testRecipient: '967777123456' });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  context.after(() => new Promise(resolve => { server.closeAllConnections(); server.close(resolve); }));
  const port = server.address().port;
  const response = await fetch(`http://127.0.0.1:${port}/messages/send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      recipient: '967777123456',
      text: 'final body',
      media: { mimeType: 'image/png', filename: 'valid.png', base64: Buffer.from([137,80,78,71,13,10,26,10,1,2,3,4]).toString('base64') },
    }),
  });
  assert.equal(response.status, 200);
  assert.equal((await response.json()).providerMessageId, 'provider-42');
});

test('oversized and malformed media produce 413/400 without abrupt socket close', async context => {
  const manager = {
    status: () => ({ state: 'Connected', currentNumber: '967777123456', lastError: null, linked: true, operationalActivation: false }),
    linkMaterial: () => ({ kind: null, value: null, expiresAt: null }),
    command: async () => ({ state: 'Connected', currentNumber: '967777123456', lastError: null, linked: true, operationalActivation: false }),
    send: async () => ({ outcome: 'Sent', providerMessageId: 'provider-42', retryable: false }),
  };
  const server = gatewayServer(manager, { token, testRecipient: '967777123456' });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  context.after(() => new Promise(resolve => { server.closeAllConnections(); server.close(resolve); }));
  const port = server.address().port;

  const oversized = await fetch(`http://127.0.0.1:${port}/messages/send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      recipient: '967777123456',
      text: 'final body',
      media: {
        mimeType: 'image/png',
        filename: 'over.png',
        base64: Buffer.alloc(5 * 1024 * 1024 + 1, 0x00).toString('base64'),
      },
    }),
  });
  assert.equal(oversized.status, 413);
  assert.equal((await oversized.json()).code, 'INVALID_MESSAGE');

  const invalid = await fetch(`http://127.0.0.1:${port}/messages/send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      recipient: '967777123456',
      text: 'final body',
      media: { mimeType: 'image/png', filename: 'broken.png', base64: 'not-base64!!!' },
    }),
  });
  assert.equal(invalid.status, 400);
  assert.equal((await invalid.json()).code, 'INVALID_MESSAGE');
});

test('pre-send internal failures return 500 and never masquerade as unconfirmed', async context => {
  const manager = {
    status: () => ({ state: 'Connected', currentNumber: '967777123456', lastError: null, linked: true, operationalActivation: false }),
    linkMaterial: () => ({ kind: null, value: null, expiresAt: null }),
    command: async () => ({ state: 'Connected', currentNumber: '967777123456', lastError: null, linked: true, operationalActivation: false }),
    send: async () => { throw new Error('internal send failure'); },
  };
  const server = gatewayServer(manager, { token, testRecipient: '967777123456' });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  context.after(() => new Promise(resolve => { server.closeAllConnections(); server.close(resolve); }));
  const port = server.address().port;
  const response = await fetch(`http://127.0.0.1:${port}/messages/send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ recipient: '967777123456', text: 'final body' }),
  });
  assert.equal(response.status, 500);
  assert.equal((await response.json()).code, 'GATEWAY_ERROR');
});