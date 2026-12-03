import { createHash } from 'node:crypto';

export const feeds = [
  { key: 'stations', category: 'station', parameter: 'GROUP', value: 'stations', limit: 30 },
  { key: 'hubble', category: 'satellite', parameter: 'CATNR', value: '20580', limit: 1 },
  { key: 'weather', category: 'satellite', parameter: 'GROUP', value: 'weather', limit: 90 },
  { key: 'gps', category: 'satellite', parameter: 'GROUP', value: 'gps-ops', limit: 40 },
  { key: 'debris', category: 'debris', parameter: 'GROUP', value: 'cosmos-2251-debris', limit: 100 }
];

export function csvRows(text) {
  const rows = [];
  let row = [];
  let field = '';
  let quoted = false;
  for (let index = 0; index < text.length; index += 1) {
    const character = text[index];
    if (character === '"') {
      if (quoted && text[index + 1] === '"') {
        field += '"';
        index += 1;
      } else {
        quoted = !quoted;
      }
    } else if (!quoted && character === ',') {
      row.push(field);
      field = '';
    } else if (!quoted && (character === '\r' || character === '\n')) {
      row.push(field);
      if (row.some(Boolean)) rows.push(row);
      row = [];
      field = '';
      if (character === '\r' && text[index + 1] === '\n') index += 1;
    } else {
      field += character;
    }
  }
  if (quoted) throw new Error('Unterminated CSV field');
  row.push(field);
  if (row.some(Boolean)) rows.push(row);
  return rows;
}

function epoch(value) {
  if (!value) return null;
  const date = new Date(/(?:[zZ]|[+-]\d{2}:\d{2})$/.test(value) ? value : `${value}Z`);
  return Number.isFinite(date.valueOf()) ? date.toISOString() : null;
}

function fieldNumber(value) {
  return value?.length ? Number(value) : NaN;
}

function validInclination(inclination) {
  return Number.isFinite(inclination) && inclination >= 0 && inclination <= 180;
}

function validEccentricity(eccentricity) {
  return Number.isFinite(eccentricity) && eccentricity >= 0 && eccentricity < 1;
}

function validRecord(record) {
  return record.name && record.epoch && Number.isSafeInteger(record.catalogNumber) && record.catalogNumber > 0
    && record.meanMotion > 0 && Number.isFinite(record.meanMotion)
    && validEccentricity(record.eccentricity) && validInclination(record.inclination)
    && [record.ascendingNode, record.periapsisArgument, record.meanAnomaly].every(Number.isFinite);
}

function rowRecord(row) {
  const record = {
    catalogNumber: fieldNumber(row.NORAD_CAT_ID),
    name: row.OBJECT_NAME?.trim(),
    internationalDesignator: row.OBJECT_ID?.trim() || null,
    epoch: epoch(row.EPOCH),
    meanMotion: fieldNumber(row.MEAN_MOTION),
    eccentricity: fieldNumber(row.ECCENTRICITY),
    inclination: fieldNumber(row.INCLINATION),
    ascendingNode: fieldNumber(row.RA_OF_ASC_NODE),
    periapsisArgument: fieldNumber(row.ARG_OF_PERICENTER),
    meanAnomaly: fieldNumber(row.MEAN_ANOMALY)
  };
  return validRecord(record) ? record : null;
}

function includeRecord(feed, record) {
  return feed.category !== 'debris' || record.name.includes(' DEB');
}

function sampleRecords(records, limit) {
  if (records.length <= limit) return records;
  if (limit === 1) return records.slice(0, 1);
  return Array.from({ length: limit }, (_, index) => records[Math.floor(index * (records.length - 1) / (limit - 1))]);
}

function rowFields(columns, values) {
  return Object.fromEntries(columns.map((header, index) => [header, values[index]?.trim()]));
}

export function normalizeFeed(feed, raw, fetchedAt, kind = 'fresh') {
  const [header, ...lines] = csvRows(raw);
  const columns = header?.map((value) => value.trim().replace(/^\uFEFF/, '')) ?? [];
  const records = new Map();
  for (const line of lines) {
    const record = rowRecord(rowFields(columns, line));
    if (record && includeRecord(feed, record) && !records.has(record.catalogNumber)) {
      records.set(record.catalogNumber, record);
    }
  }
  if (!records.size) throw new Error(`No usable orbital records in ${feed.key}`);
  return {
    key: feed.key,
    category: feed.category,
    provider: 'CelesTrak',
    fetchedAt: fetchedAt.toISOString(),
    kind,
    records: sampleRecords([...records.values()], feed.limit)
  };
}

function effectiveDate(groupFeeds) {
  return groupFeeds.map(({ fetchedAt }) => fetchedAt).sort().at(-1) ?? null;
}

export function catalogSnapshot(groupFeeds) {
  const content = JSON.stringify(groupFeeds);
  const revision = createHash('sha256').update(content).digest('hex').slice(0, 22);
  return { version: 1, revision, generatedAt: effectiveDate(groupFeeds), feeds: groupFeeds };
}

export function mergeFeeds(previous, updates) {
  const merged = new Map(previous.map((feed) => [feed.key, feed]));
  for (const feed of updates) merged.set(feed.key, feed);
  return feeds.map(({ key }) => merged.get(key)).filter(Boolean);
}

export function isCatalogSnapshot(value) {
  return value?.version === 1 && typeof value.revision === 'string' && Array.isArray(value.feeds) && value.feeds.length > 0;
}

export function numberOfRecords(snapshot) {
  const unique = new Set(snapshot.feeds.flatMap((feed) => feed.records.map((record) => record.catalogNumber)));
  return unique.size;
}

export function catalogFreshness(snapshot, now = Date.now()) {
  const fresh = snapshot.feeds.filter((feed) => feed.kind === 'fresh' && now - Date.parse(feed.fetchedAt) < 6 * 60 * 60 * 1000);
  if (!fresh.length) return 'archived';
  return fresh.length === snapshot.feeds.length ? 'fresh' : 'mixed';
}

export function feedURL(feed) {
  const url = new URL('https://celestrak.org/NORAD/elements/gp.php');
  url.searchParams.set(feed.parameter, feed.value);
  url.searchParams.set('FORMAT', 'csv');
  return url;
}
