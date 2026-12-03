import { makeCatalogCache } from './catalog-cache.mjs';
import { makeCatalogServer } from './catalog-transport.mjs';

const cache = makeCatalogCache({ networkEnabled: process.env.ORBITAL_CATALOG_OFFLINE !== '1' });
const { server } = makeCatalogServer(cache);

export default server;
