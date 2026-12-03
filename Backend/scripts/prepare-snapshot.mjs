import { readFile, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { catalogSnapshot, feeds, normalizeFeed, numberOfRecords } from '../netlify/server/catalog-shape.mjs';

const [inputDirectory, retrievedAt, swiftDestination] = process.argv.slice(2);
if (!inputDirectory || !retrievedAt || Number.isNaN(Date.parse(retrievedAt))) {
  throw new Error('Expected a directory of named source CSV files and their retrieval timestamp');
}
const groupFeeds = await Promise.all(feeds.map(async (feed) => {
  const csv = await readFile(join(inputDirectory, `${feed.key}.csv`), 'utf8');
  return normalizeFeed(feed, csv, new Date(retrievedAt), 'archived');
}));
const snapshot = catalogSnapshot(groupFeeds);
const encoded = `${JSON.stringify(snapshot)}\n`;
await writeFile(new URL('../netlify/server/catalog-snapshot.json', import.meta.url), encoded);
if (swiftDestination) await writeFile(swiftDestination, encoded);
console.log(`${numberOfRecords(snapshot)} distinct records across ${snapshot.feeds.length} feeds`);
