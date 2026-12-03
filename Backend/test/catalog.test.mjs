import assert from 'node:assert/strict';
import { once } from 'node:events';
import test from 'node:test';
import { WebSocket } from 'ws';
import archived from '../netlify/server/catalog-snapshot.json' with { type: 'json' };
import { makeCatalogCache, refreshInterval } from '../netlify/server/catalog-cache.mjs';
import { catalogFreshness, csvRows, feeds, normalizeFeed, numberOfRecords } from '../netlify/server/catalog-shape.mjs';
import { makeCatalogServer } from '../netlify/server/catalog-transport.mjs';

const columns = 'OBJECT_NAME,OBJECT_ID,EPOCH,MEAN_MOTION,ECCENTRICITY,INCLINATION,RA_OF_ASC_NODE,ARG_OF_PERICENTER,MEAN_ANOMALY,NORAD_CAT_ID';
const exampleRecord = '"SCOUT, ""ALPHA"" DEB",2026-001A,2026-11-30T01:00:00.123456,15.5,0.01,51.6,26,50,1,100049';
const exampleCSV = `${columns}\r\n${exampleRecord}\r\n`;
const time = Date.parse('2026-11-30T10:00:00.000Z');

function memoryStore() {
  const values = new Map();
  let revision = 0;
  return {
    async get(key) { return values.get(key)?.data ?? null; },
    async getWithMetadata(key) { return values.get(key) ?? null; },
    async setJSON(key, data, options = {}) {
      const previous = values.get(key);
      if (options.onlyIfNew && previous) return { modified: false };
      if (options.onlyIfMatch && previous?.etag !== options.onlyIfMatch) return { modified: false };
      values.set(key, { data, etag: String(++revision) });
      return { modified: true };
    }
  };
}

function capture(socket) {
  const frames = [];
  socket.on('message', (bytes) => frames.push(JSON.parse(bytes.toString())));
  return frames;
}

async function frameOf(frames, type) {
  for (let index = 0; index < 100; index += 1) {
    const frame = frames.find((item) => item.type === type);
    if (frame) return frame;
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
  assert.fail(`Did not receive ${type}`);
}

test('bundled catalog has multiple actual source groups', () => {
  assert.equal(archived.feeds.length, 5);
  assert.equal(numberOfRecords(archived), 226);
  assert.equal(catalogFreshness(archived, time), 'archived');
  assert.ok(archived.feeds.some((feed) => feed.records.some((record) => record.catalogNumber === 25544)));
  assert.ok(archived.feeds.some((feed) => feed.category === 'debris' && feed.records.length > 25));
});

test('CSV normalization supports quoted names and six-digit NORAD identifiers', () => {
  assert.throws(() => csvRows('broken,"name'));
  const normalized = normalizeFeed(feeds[0], exampleCSV, new Date(time));
  assert.equal(normalized.records[0].name, 'SCOUT, "ALPHA" DEB');
  assert.equal(normalized.records[0].catalogNumber, 100049);
  assert.equal(normalized.records[0].epoch, '2026-11-30T01:00:00.123Z');
});

test('refresh coalesces parallel requests and preserves groups with unavailable sources', async () => {
  let now = time;
  let requests = 0;
  const cache = makeCatalogCache({
    clock: () => now,
    storeFactory: () => null,
    fetcher: async (url) => {
      requests += 1;
      return url.searchParams.get('GROUP') === 'stations' ? new Response(exampleCSV) : new Response('', { status: 503 });
    }
  });
  const results = await Promise.all([cache.refresh(), cache.refresh(), cache.refresh()]);
  assert.equal(requests, feeds.length);
  assert.strictEqual(results[0], results[1]);
  assert.equal(results[0].feeds.length, archived.feeds.length);
  assert.equal(catalogFreshness(results[0], now), 'mixed');
  now += refreshInterval - 1;
  await cache.refresh();
  assert.equal(requests, feeds.length);
  now += 2;
  await cache.refresh();
  assert.equal(requests, feeds.length * 2);
});

test('shared cache admits one upstream fetch operation across server instances', async () => {
  let requests = 0;
  const store = memoryStore();
  const options = {
    clock: () => time,
    storeFactory: () => store,
    fetcher: async () => {
      requests += 1;
      return new Response(exampleCSV);
    }
  };
  const primary = makeCatalogCache(options);
  const starting = makeCatalogCache(options);
  const results = await Promise.all([primary.refresh(), starting.refresh()]);
  assert.equal(requests, feeds.length);
  assert.ok(results.some((snapshot) => catalogFreshness(snapshot, time) === 'fresh'));
  const another = await makeCatalogCache(options).refresh();
  assert.equal(catalogFreshness(another, time), 'fresh');
  assert.equal(requests, feeds.length);
});

test('an instance that loses the refresh lease can claim it upon expiry', async () => {
  let now = time;
  let requests = 0;
  const store = memoryStore();
  const options = {
    clock: () => now,
    storeFactory: () => store,
    fetcher: async () => {
      requests += 1;
      return new Response(exampleCSV);
    }
  };
  await makeCatalogCache(options).refresh();
  now += refreshInterval / 2;
  const next = makeCatalogCache(options);
  await next.refresh();
  assert.equal(requests, feeds.length);
  now = time + refreshInterval + 1;
  await next.refresh();
  assert.equal(requests, feeds.length * 2);
});

test('HTTP and WebSocket expose the same versioned catalog', { timeout: 6000 }, async () => {
  const { server, connections } = makeCatalogServer(makeCatalogCache({ networkEnabled: false }));
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const root = `http://127.0.0.1:${server.address().port}`;
  const socketURL = `ws://127.0.0.1:${server.address().port}/api/stream`;
  try {
    const health = await fetch(`${root}/api/health`);
    assert.equal(health.status, 200);
    assert.equal((await health.json()).objects, 226);
    const catalog = await fetch(`${root}/api/catalog`);
    assert.equal(catalog.status, 200);
    const snapshot = await catalog.json();
    assert.equal(snapshot.revision, archived.revision);
    const cached = await fetch(`${root}/api/catalog`, { headers: { 'If-None-Match': catalog.headers.get('etag') } });
    assert.equal(cached.status, 304);
    const upgradeRequired = await fetch(`${root}/api/stream`);
    assert.equal(upgradeRequired.status, 426);
    const privacy = await fetch(`${root}/privacy`);
    assert.equal(privacy.status, 200);
    assert.match(privacy.headers.get('content-type'), /^text\/html/);
    assert.match(await privacy.text(), /<h1>Orbital Lab Privacy Policy<\/h1>/);
    const privacyHead = await fetch(`${root}/privacy/`, { method: 'HEAD' });
    assert.equal(privacyHead.status, 200);
    assert.equal(await privacyHead.text(), '');
    const socket = new WebSocket(socketURL);
    const frames = capture(socket);
    await once(socket, 'open');
    assert.equal((await frameOf(frames, 'ready')).protocolVersion, 1);
    assert.equal((await frameOf(frames, 'catalog')).catalog.revision, snapshot.revision);
    socket.send(JSON.stringify({ type: 'refresh', revision: snapshot.revision }));
    assert.equal((await frameOf(frames, 'notModified')).revision, snapshot.revision);
    socket.close();
    await once(socket, 'close');
  } finally {
    for (const connection of connections.clients) connection.terminate();
    server.close();
    await once(server, 'close');
  }
});
