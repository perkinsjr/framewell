# Framewell website

The landing page lets visitors crop, annotate, and copy a local sample image. It never asks to capture the visitor’s display. If a browser blocks clipboard access, the Copy button downloads the selected area as a PNG.

The [24-second film](public/assets/demo.mp4) combines native Framewell windows, a zoom and cursor export from the app, and staged interactions on a botanical website. It has an original score and [English captions](public/assets/film.vtt). The video loads when a visitor presses play. When replacing the film, update the captions, chapter times, and the direct link to the recording chapter in [index.html](public/index.html).

The server uses Node.js 24 and its standard library. All assets are served locally, including [Inter](public/assets/inter-license.txt) and [Instrument Serif](public/assets/instrument-license.txt).

From this directory, run `node --test server.test.mjs` to check the landing page, release links, and streaming responses. Run `node server.mjs` to serve it on port 8080, or set `PORT` to use another port. The health check is `GET /healthz`.

## Layout checks

[The browser test](tests/layout.mjs) compares the position of controls and the page before and after each interaction. It runs on Chromium and WebKit with desktop, tablet, and phone viewports. From this directory, run the following in the development environment.

```sh
npm install --no-save --no-package-lock playwright
npx playwright install chromium webkit
node tests/layout.mjs
```

The test starts its own temporary server. Set `BASE_URL` to check a deployment, or `CHROME_PATH` to use an installed Chrome binary. Playwright is only needed for this test.

## Publishing a release

1. From the repository root on a Mac, use `Tools/release.sh submit`. After notarization, use `Tools/release.sh finish <archive>`. This checks the app inside the ZIP with Gatekeeper and validates the stapled ticket.
2. Publish `Framewell.zip` and `Framewell.zip.sha256` as release assets for the matching Git tag, such as `v1.3.0`.
3. Update [release.json](release.json) with the version without the leading v, exact byte size, and SHA-256 of the published ZIP. Set `notarized` to true only after successful Apple notarization and ticket validation.
4. Push the change to `main`. Unkey builds the [Dockerfile](Dockerfile) with `Site` as the build context and deploys the site. Verify that `/download` redirects to that release and the downloaded file matches the published checksum.

The Mac application runs without this site. The website has no database, API credentials or upload endpoints.

## Custom domain

The canonical page and link preview use [the live Unkey address](https://framewell-www-james-projects.unkey.app/) by default. After connecting a custom domain in Unkey, set the production runtime variable `SITE_ORIGIN` to its full HTTPS origin and redeploy. Update the website and demo links in the repository README and the GitHub homepage field at the same time.
