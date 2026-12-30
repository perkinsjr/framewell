# Framewell website

The landing page uses the Mac app’s screenshots and sample export. All page assets, including the [Inter font](public/assets/inter-license.txt), are served locally. The server uses Node.js 24 and its standard library.

From this directory, run `node --test server.test.mjs` to check the landing page, release links, and streaming responses. Run `node server.mjs` to serve it on port 8080, or set `PORT` to use another port. The health check is `GET /healthz`.

## Publishing a release

1. Build on a Mac with `Tools/package.sh` from the repository root. Mount the image and verify the application before distributing it.
2. Publish `Framewell.dmg` and `Framewell.dmg.sha256` as release assets for the matching Git tag, such as `v1.2.1`.
3. Update [release.json](release.json) with the version without the leading v, exact byte size, and SHA-256 of the published disk image. Set `notarized` to true only after successful Apple notarization and ticket validation.
4. Push the change to `main`. Unkey builds the [Dockerfile](Dockerfile) with `Site` as the build context and deploys the site. Verify that `/download` redirects to that release and the downloaded file matches the published checksum.

The Mac application runs without this site. The website has no database, API credentials or upload endpoints.

## Custom domain

The canonical page and link preview use [the live Unkey address](https://framewell-www-james-projects.unkey.app/) by default. After connecting a custom domain in Unkey, set the production runtime variable `SITE_ORIGIN` to its full HTTPS origin and redeploy. Update the website and demo links in the repository README and the GitHub homepage field at the same time.
