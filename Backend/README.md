# Orbital Lab catalog backend

The iPhone app is preconfigured for `https://orbital-lab-feed.netlify.app`. It subscribes to `wss://orbital-lab-feed.netlify.app/api/stream` automatically. The backend carries public orbital elements and uses site-wide Netlify Blobs to share its cache across instances. It needs no database credentials, user accounts, or CelesTrak API key.

## Deploy on Netlify

1. Sign in to Netlify and open Netlify Drop. Drag this entire `Backend` folder into the drop zone so Netlify builds the Node project. The server uses Node 24 and requires a Netlify team with access to Netlify Server Early Access on a credit-based plan. [Netlify Drop](https://app.netlify.com/drop), [Netlify Server availability](https://docs.netlify.com/build/server/#early-access)
2. Name the public Netlify project `orbital-lab-feed` in its general settings. This gives the iPhone app its preconfigured HTTPS and WebSocket address. The app operator can use a different host by updating `OrbitalLab/Networking/orbital-catalog-host.txt` before building. End users need no network configuration.
3. Open the root URL. Its service dashboard displays the WebSocket connection and the catalog record count. A static-only deploy should be rebuilt from the source folder while signed in or deployed with the Netlify CLI. [Netlify Server deployment](https://docs.netlify.com/build/server/get-started/#deploy), [Netlify Drop troubleshooting](https://docs.netlify.com/start/quickstarts/netlify-drop-quickstart/#troubleshooting-tips)
4. The deployed `/privacy` URL is the public privacy policy for App Store Connect. Use the actual production URL and supply working publisher support information through the App Store listing. [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/#privacy)

The default Netlify hostname still needs a production deployment. Until publication the app can obtain public CelesTrak data over HTTPS or use its bundled snapshot of 226 tracked objects.

## Run locally

Use Node 24 or later.

```sh
npm ci
npm test
npm start
```

The HTTP API listens on `127.0.0.1:8888`. An Xcode Debug scheme can set `ORBITAL_LAB_CATALOG_URL=http://127.0.0.1:8888` when testing on the simulator. Set `ORBITAL_CATALOG_OFFLINE=1` before starting the backend to exercise the shipped snapshot without upstream requests.

| Endpoint | Response |
| --- | --- |
| `GET /api/health` | Service health, catalog revision, freshness and count |
| `GET /api/catalog` | Versioned JSON catalog with conditional HTTP support |
| `WS /api/stream` | Protocol version, initial catalog, heartbeat and catalog changes |
| `GET /privacy` | Public Orbital Lab privacy policy |

The stream accepts JSON messages with the `type` values `subscribe`, `refresh`, and `ping`. Subscription and refresh messages can include a `revision` string to request `notModified` when appropriate. Catalog downloads from CelesTrak are coalesced and spaced by at least two hours. Archived groups remain available during partial outages. [CelesTrak usage policy](https://celestrak.org/usage-policy.php)
