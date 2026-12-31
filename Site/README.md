# Framewell website

The page shows what the app makes. Its pictures and films come from the app itself, except the small illustrations in the feature tiles, which are HTML and CSS in [index.html](public/index.html).

To refresh the pictures, run the debug app with `--inspect <directory> --site --active` on a Mac. It writes the video editor frames, the recording with and without zooms, and the marked up and dressed screenshots. Convert the pictures to WebP and the films to H.264 MP4 with the same names as in [assets](public/assets). The films have no sound. They play while they are on screen, and stay on their first frame when a visitor prefers reduced motion.

The server uses Node.js 24 and its standard library. All assets are served locally, including [Hanken Grotesk](public/assets/hanken-license.txt).

From this directory, run `node --test server.test.mjs` to check the landing page, release links, and streaming responses. Run `node server.mjs` to serve it on port 8080, or set `PORT` to use another port. The health check is `GET /healthz`.

## Layout checks

[The browser test](tests/layout.mjs) checks that nothing overflows or is stretched, that the films play, pause and respect reduced motion, and that the comparison slider works. It runs on Chromium and WebKit with desktop, tablet, and phone viewports. From this directory, run the following in the development environment.

```sh
npm install --no-save --no-package-lock playwright
npx playwright install chromium webkit
node tests/layout.mjs
```

The test starts its own temporary server. Set `BASE_URL` to check a deployment, `BROWSERS=chromium` to use one browser, or `CHROME_PATH` to use an installed Chrome binary. Playwright is only needed for this test.

## Publishing a release

1. From the repository root on a Mac, use `Tools/release.sh submit`. After notarization, use `Tools/release.sh finish <archive>`. This checks the app inside the ZIP with Gatekeeper and validates the stapled ticket.
2. Create a draft GitHub release for the matching Git tag, such as `v1.5.0`, and attach `Framewell.zip` and `Framewell.zip.sha256`. Then publish it as the latest release. Installed copies update from it automatically, so check the files before you publish.
3. Update [release.json](release.json) with the version without the leading v, exact byte size, and SHA-256 of the published ZIP. Set `notarized` to true only after successful Apple notarization and ticket validation.
4. Push the change to `main`. Unkey builds the [Dockerfile](Dockerfile) with `Site` as the build context and deploys the site. Verify that `/download` redirects to that release and the downloaded file matches the published checksum.

The Mac application runs without this site. The website has no database, API credentials or upload endpoints.

## Custom domain

The canonical page and link preview use [the live Unkey address](https://framewell-www-james-projects.unkey.app/) by default. After connecting a custom domain in Unkey, set the production runtime variable `SITE_ORIGIN` to its full HTTPS origin and redeploy. Update the website and demo links in the repository README and the GitHub homepage field at the same time.
