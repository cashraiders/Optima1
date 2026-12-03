const privacyDocument = Buffer.from(`<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Orbital Lab Privacy Policy</title>
  <style>
    :root { color-scheme: dark; font-family: system-ui, sans-serif; color: #edf5fe; background: #12171e; }
    body { margin: 0; }
    main { box-sizing: border-box; max-width: 46rem; margin: auto; padding: clamp(1.5rem, 6vw, 4rem); }
    a { color: #94d6fe; text-underline-offset: .2em; }
    h1 { font-size: clamp(1.9rem, 5vw, 2.75rem); }
    h2 { margin-top: 1.8rem; font-size: 1.2rem; }
    p { color: #b0bfd0; line-height: 1.65; }
  </style>
</head>
<body>
  <main>
    <nav aria-label="Orbital Lab"><a href="/">Orbital Lab Catalog</a></nav>
    <h1>Orbital Lab Privacy Policy</h1>
    <p>Orbital Lab uses public orbital elements to visualize orbits and run simulations. There is no Orbital Lab account, advertising, or third-party analytics in the app.</p>
    <h2>Information stored on your iPhone</h2>
    <p>Your virtual spacecraft, imported orbital elements, saved scenarios, favorites, display settings, and manually entered observer coordinates are stored by the app on your device. The app does not request access to your device location. Your workspace and observer coordinates are not sent to the catalog service or CelesTrak when you browse, update, or look up orbital elements.</p>
    <h2>Catalog connections</h2>
    <p>The app connects to the Orbital Lab catalog service and CelesTrak to retrieve public orbital elements. A lookup sends the public NORAD number you enter to CelesTrak. These connections involve standard network information such as your IP address, the resource requested, and request timing. The Orbital Lab server stores public orbital elements for reuse. Its application code does not store individual requests or create visitor profiles.</p>
    <p>Netlify hosts the catalog service and may process technical request data to deliver and operate it. CelesTrak operates its public orbital feed independently. See the <a href="https://www.netlify.com/privacy/">Netlify Privacy Statement</a> and the <a href="https://celestrak.org/usage-policy.php">CelesTrak Usage Policy</a> for information on those services.</p>
    <h2>Sharing and rating</h2>
    <p>If you share a report or scenario, iOS lets you choose the destination and what to send. If you rate the app, Apple presents its own rating interface and handles your submission.</p>
    <h2>Retention and deletion</h2>
    <p>You can remove individual workspace items in the app. Deleting the app clears its local app data from the device. The catalog service retains shared public orbital data to supply updates and offline snapshots. Hosting provider retention for technical data is described in the Netlify Privacy Statement. For privacy questions, use the publisher’s App Support information on the Orbital Lab App Store listing when available.</p>
  </main>
</body>
</html>`, 'utf8');

export function sendPrivacy(request, response) {
  response.writeHead(200, {
    'Content-Type': 'text/html; charset=utf-8',
    'Content-Length': privacyDocument.length,
    'Cache-Control': 'public, max-age=3600',
    'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; form-action 'none'; frame-ancestors 'none'",
    'X-Content-Type-Options': 'nosniff',
    'Referrer-Policy': 'no-referrer'
  });
  response.end(request.method === 'HEAD' ? undefined : privacyDocument);
}
