import { getStore } from '@netlify/blobs';
import archivedSnapshot from './catalog-snapshot.json' with { type: 'json' };
import { catalogSnapshot, feedURL, feeds, isCatalogSnapshot, mergeFeeds, normalizeFeed } from './catalog-shape.mjs';

export const refreshInterval = 2 * 60 * 60 * 1000;
const sharedReadInterval = 60 * 1000;
const requestTimeout = 8 * 1000;
const maximumFeedBytes = 512 * 1024;

export function netlifyCatalogStore() {
  if (!globalThis.netlifyBlobsContext && !process.env.NETLIFY_BLOBS_CONTEXT) return null;
  return getStore({ name: 'orbital-lab-catalog-v1', consistency: 'strong' });
}

async function fetchGroup(feed, fetcher, date) {
  const response = await fetcher(feedURL(feed), {
    signal: AbortSignal.timeout(requestTimeout),
    headers: { 'Accept': 'text/csv', 'User-Agent': 'OrbitalLabCatalog/1.0' }
  });
  if (!response.ok) throw new Error(`Source responded with ${response.status} for ${feed.key}`);
  if (Number(response.headers.get('content-length')) > maximumFeedBytes) throw new Error(`Source too large for ${feed.key}`);
  const text = await response.text();
  if (Buffer.byteLength(text) > maximumFeedBytes) throw new Error(`Source too large for ${feed.key}`);
  return normalizeFeed(feed, text, date);
}

async function fetchGroups(fetcher, date) {
  const settled = await Promise.allSettled(feeds.map((feed) => fetchGroup(feed, fetcher, date)));
  return settled.filter((item) => item.status === 'fulfilled').map(({ value }) => value);
}

async function getSharedSnapshot(store) {
  const snapshot = await store.get('snapshot', { type: 'json' });
  return isCatalogSnapshot(snapshot) ? snapshot : null;
}

async function acquireLease(store, time) {
  const lease = await store.getWithMetadata('refresh-lease', { type: 'json' });
  if (lease?.data?.time > time - refreshInterval) return false;
  const condition = lease?.etag ? { onlyIfMatch: lease.etag } : { onlyIfNew: true };
  const written = await store.setJSON('refresh-lease', { time }, condition);
  return written.modified;
}

function newerSnapshot(local, shared) {
  if (!shared || shared.generatedAt < local.generatedAt) return local;
  return shared;
}

export function makeCatalogCache({ seed = archivedSnapshot, fetcher = fetch, clock = Date.now, storeFactory = netlifyCatalogStore, networkEnabled = true } = {}) {
  let current = seed;
  let lastAttempt = -Infinity;
  let lastSharedRead = -Infinity;
  let lastLeaseCheck = -Infinity;
  let operation;
  const listeners = new Set();

  function get() {
    return current;
  }

  function subscribe(listener) {
    listeners.add(listener);
    return () => listeners.delete(listener);
  }

  function publish(snapshot) {
    if (snapshot.revision === current.revision) return current;
    current = snapshot;
    for (const listener of listeners) listener(current);
    return current;
  }

  async function syncWithStore(store, time) {
    if (!store || time - lastSharedRead < sharedReadInterval) return;
    lastSharedRead = time;
    publish(newerSnapshot(current, await getSharedSnapshot(store)));
  }

  async function update(time) {
    let store = null;
    try {
      store = storeFactory();
      await syncWithStore(store, time);
    } catch {
      return current;
    }
    if (!networkEnabled || time - lastAttempt < refreshInterval) return current;
    if (store) {
      if (time - lastLeaseCheck < sharedReadInterval) return current;
      lastLeaseCheck = time;
      try {
        if (!await acquireLease(store, time)) return current;
      } catch {
        return current;
      }
    }
    lastAttempt = time;
    const collected = await fetchGroups(fetcher, new Date(time));
    if (!collected.length) return current;
    const replacement = catalogSnapshot(mergeFeeds(current.feeds, collected));
    publish(replacement);
    if (store) {
      try {
        await store.setJSON('snapshot', replacement);
      } catch {
        return current;
      }
    }
    return current;
  }

  function refresh() {
    if (operation) return operation;
    operation = update(clock()).finally(() => { operation = undefined; });
    return operation;
  }

  return { get, subscribe, refresh };
}
