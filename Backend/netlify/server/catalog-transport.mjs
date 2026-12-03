import { createServer } from 'node:http';
import { WebSocket, WebSocketServer } from 'ws';
import { refreshInterval } from './catalog-cache.mjs';
import { catalogFreshness, numberOfRecords } from './catalog-shape.mjs';
import { sendPrivacy } from './privacy.mjs';

const streamPath = '/api/stream';
const catalogPath = '/api/catalog';
const healthPath = '/api/health';
const heartbeatInterval = 25_000;
const maximumClientBytes = 4096;
const minimumRequestInterval = 300;
const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, HEAD, OPTIONS',
  'Access-Control-Allow-Headers': 'If-None-Match',
  'Access-Control-Expose-Headers': 'ETag'
};

function pathOf(request) {
  return new URL(request.url, 'http://localhost').pathname;
}

function encodedJSON(body) {
  return Buffer.from(JSON.stringify(body), 'utf8');
}

function sendJSON(request, response, status, body, headers = {}) {
  const bytes = encodedJSON(body);
  response.writeHead(status, {
    ...cors,
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': bytes.length,
    'X-Content-Type-Options': 'nosniff',
    ...headers
  });
  response.end(request.method === 'HEAD' ? undefined : bytes);
}

function sendEmpty(response, status, headers = {}) {
  response.writeHead(status, { ...cors, ...headers });
  response.end();
}

function tagOf(snapshot) {
  return `"${snapshot.revision}"`;
}

function matchesETag(value, etag) {
  return value?.split(',').some((entry) => ['*', etag].includes(entry.trim().replace(/^W\//, ''))) ?? false;
}

function catalogHeaders(snapshot) {
  return {
    'Cache-Control': 'public, max-age=60, stale-if-error=3600',
    'Netlify-CDN-Cache-Control': 'public, s-maxage=300, stale-while-revalidate=60',
    'ETag': tagOf(snapshot)
  };
}

function catalogInfo(snapshot) {
  return {
    service: 'Orbital Lab Catalog',
    version: 1,
    status: 'ok',
    source: 'CelesTrak',
    revision: snapshot.revision,
    generatedAt: snapshot.generatedAt,
    freshness: catalogFreshness(snapshot),
    objects: numberOfRecords(snapshot),
    stream: streamPath
  };
}

async function sendCatalog(request, response, cache) {
  const snapshot = await cache.refresh();
  const headers = catalogHeaders(snapshot);
  if (matchesETag(request.headers['if-none-match'], headers.ETag)) {
    return sendEmpty(response, 304, headers);
  }
  sendJSON(request, response, 200, snapshot, headers);
}

function acceptedMethod(request) {
  return request.method === 'GET' || request.method === 'HEAD';
}

async function handleRequest(request, response, cache) {
  if (request.method === 'OPTIONS') return sendEmpty(response, 204);
  if (!acceptedMethod(request)) {
    return sendJSON(request, response, 405, { error: 'Unsupported HTTP method' }, { Allow: 'GET, HEAD, OPTIONS' });
  }
  switch (pathOf(request)) {
    case catalogPath:
      return sendCatalog(request, response, cache);
    case healthPath:
      return sendJSON(request, response, 200, catalogInfo(cache.get()), { 'Cache-Control': 'no-store' });
    case streamPath:
      return sendJSON(request, response, 426, { error: 'Use a WebSocket connection for this endpoint' }, { Upgrade: 'websocket' });
    case '/privacy':
    case '/privacy/':
      return sendPrivacy(request, response);
    default:
      return sendJSON(request, response, 404, { error: 'Endpoint not found' });
  }
}

function frame(socket, message) {
  if (socket.readyState === WebSocket.OPEN && socket.bufferedAmount < 1024 * 1024) {
    socket.send(JSON.stringify(message));
  }
}

function readyMessage() {
  return { type: 'ready', protocolVersion: 1, refreshIntervalSeconds: refreshInterval / 1000 };
}

function heartbeatMessage() {
  return { type: 'heartbeat', serverTime: new Date().toISOString() };
}

function sendSnapshot(socket, snapshot, revision) {
  if (snapshot.revision === revision) {
    frame(socket, { type: 'notModified', revision: snapshot.revision });
  } else {
    frame(socket, { type: 'catalog', catalog: snapshot });
  }
}

function sendProtocolError(socket, code, message) {
  frame(socket, { type: 'error', code, message });
}

function parseMessage(data) {
  const message = JSON.parse(data.toString('utf8'));
  if (typeof message?.type !== 'string') throw new Error('Missing message type');
  return message;
}

async function processMessage(socket, message, cache) {
  switch (message.type) {
    case 'subscribe':
      return sendSnapshot(socket, cache.get(), message.revision);
    case 'refresh':
      return sendSnapshot(socket, await cache.refresh(), message.revision);
    case 'ping':
      return frame(socket, heartbeatMessage());
    default:
      return sendProtocolError(socket, 'unsupported_message', 'Use subscribe, refresh or ping');
  }
}

function configureSocket(socket, request, cache) {
  let lastReceived = 0;
  const revision = new URL(request.url, 'http://localhost').searchParams.get('revision');
  frame(socket, readyMessage());
  sendSnapshot(socket, cache.get(), revision);
  socket.on('error', () => socket.terminate());
  socket.on('message', async (data, binary) => {
    if (Date.now() - lastReceived < minimumRequestInterval) return;
    lastReceived = Date.now();
    if (binary) return sendProtocolError(socket, 'binary_message', 'Use a UTF-8 JSON message');
    try {
      await processMessage(socket, parseMessage(data), cache);
    } catch {
      sendProtocolError(socket, 'invalid_message', 'Send a valid JSON message');
    }
  });
  void cache.refresh();
}

function configureUpgrades(server, connections) {
  server.on('upgrade', (request, socket, head) => {
    if (pathOf(request) !== streamPath) {
      socket.end('HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n');
      return;
    }
    connections.handleUpgrade(request, socket, head, (connection) => connections.emit('connection', connection, request));
  });
}

function broadcast(connections, message) {
  for (const socket of connections.clients) frame(socket, message);
}

function heartbeat(connections, cache) {
  if (!connections.clients.size) return;
  broadcast(connections, heartbeatMessage());
  void cache.refresh();
}

export function makeCatalogServer(cache) {
  const server = createServer((request, response) => {
    handleRequest(request, response, cache).catch(() => {
      if (!response.headersSent) sendJSON(request, response, 500, { error: 'Catalog temporarily unavailable' });
      else response.destroy();
    });
  });
  const connections = new WebSocketServer({ noServer: true, maxPayload: maximumClientBytes });
  configureUpgrades(server, connections);
  connections.on('connection', (socket, request) => configureSocket(socket, request, cache));
  const unsubscribe = cache.subscribe((catalog) => broadcast(connections, { type: 'catalog', catalog }));
  const interval = setInterval(() => heartbeat(connections, cache), heartbeatInterval).unref();
  server.once('close', () => {
    clearInterval(interval);
    unsubscribe();
    connections.close();
  });
  return { server, connections };
}
