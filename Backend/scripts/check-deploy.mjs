import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { Server } from 'node:http';
import server from '../netlify/server/index.mjs';

assert.ok(server instanceof Server, 'The Netlify Server entry must export a Node HTTP server');
assert.ok(server.listenerCount('upgrade') > 0, 'The Netlify entry must listen for a WebSocket upgrade');
assert.ok(!server.listening, 'Netlify Server manages its own listening port');
const landingPage = await readFile(new URL('../public/index.html', import.meta.url), 'utf8');
assert.ok(landingPage.includes('/api/stream'), 'The published dashboard must point to the service stream');
console.log('Netlify deployment entry, WebSocket handler and public dashboard verified.');
