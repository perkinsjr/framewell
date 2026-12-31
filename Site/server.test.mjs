import assert from "node:assert/strict";
import { once } from "node:events";
import { readFileSync } from "node:fs";
import { after, test } from "node:test";
import release from "./release.json" with { type: "json" };
import { pageServer } from "./server.mjs";

const server = pageServer().listen(0, "127.0.0.1");
await once(server, "listening");
after(() => new Promise(resolve => server.close(resolve)));
const get = (path, options) => fetch("http://127.0.0.1:" + server.address().port + path, {
  redirect: "manual", ...options
});
const file = "https://github.com/perkinsjr/framewell/releases/download/v" + release.version + "/Framewell.zip";

test("every download button and the redirect point to the same release", async () => {
  const home = await get("/?ref=readme");
  assert.equal(home.status, 200);
  assert.match(home.headers.get("content-type"), /text\/html/);
  const html = await home.text();
  assert(!html.includes("{{"));
  assert.equal(html.split('href="' + file + '"').length - 1, 3);
  const link = await get("/download");
  assert.equal(link.status, 302);
  assert.equal(link.headers.get("location"), file);
  assert.equal(link.headers.get("cache-control"), "no-store");
});

test("all local page assets and the social image are served", async () => {
  const html = await (await get("/")).text();
  const canonical = new URL(html.match(/rel="canonical" href="([^"]+)"/)[1]);
  assert.equal(canonical.pathname, "/");
  assert(html.includes('property="og:url" content="' + canonical.href + '"'));
  assert(html.includes('property="og:image" content="' + canonical.origin + '/assets/social.png"'));
  const paths = new Set(Array.from(html.matchAll(/(?:src|href|poster)="(\/[^"]+)"/g), m => m[1]));
  const css = await (await get("/site.css")).text();
  for (const [, path] of css.matchAll(/url\("(\/[^"]+)"\)/g)) paths.add(path);
  const js = await (await get("/site.js")).text();
  for (const [, path] of js.matchAll(/"(\/assets\/[^"]+)"/g)) paths.add(path);
  paths.add("/assets/social.png");
  assert(paths.size > 8);
  for (const path of paths) {
    const response = await get(path, { method: "HEAD" });
    assert.equal(response.status, 200, path);
    assert(Number(response.headers.get("content-length")) > 0, path);
    assert.equal((await response.arrayBuffer()).byteLength, 0);
  }
});

test("films are silent, have a poster and a description, and can be paused", async () => {
  const html = await (await get("/")).text();
  const films = html.match(/<video\b[^>]*>/g);
  assert.equal(films.length, 3);
  for (const film of films) {
    assert.match(film, /\bmuted loop playsinline\b/);
    assert.match(film, /\bposter="[^"]+"/);
    assert.match(film, /\baria-label="[^"]+"/);
    // site.js starts them, so people who prefer reduced motion get the poster.
    assert.doesNotMatch(film, /autoplay/);
    const response = await get(film.match(/\bsrc="([^"]+)"/)[1], { method: "HEAD" });
    assert.equal(response.headers.get("content-type"), "video/mp4");
    assert.equal(response.headers.get("accept-ranges"), "bytes");
  }
  assert.equal(html.match(/data-film/g).length, html.match(/class="toggle"/g).length);
});

test("the page works under its content security policy", async () => {
  const home = await get("/");
  assert.match(home.headers.get("permissions-policy"), /display-capture=\(\)/);
  assert.match(home.headers.get("content-security-policy"), /default-src 'self'/);
  const html = await home.text();
  assert.doesNotMatch(html, /<style|\sstyle=|<script(?![^>]*\ssrc=)|\son\w+=/);
  const ids = Array.from(html.matchAll(/\sid="([^"]+)"/g), m => m[1]);
  assert.equal(new Set(ids).size, ids.length);
});

test("conditional requests reuse the same document across encodings", async () => {
  const home = await get("/", { headers: { "Accept-Encoding": "br" } });
  assert.equal(home.headers.get("content-encoding"), "br");
  assert.match(await home.text(), /Framewell/);
  const tag = home.headers.get("etag");
  assert(tag);
  const cached = await get("/", { headers: { "If-None-Match": tag } });
  assert.equal(cached.status, 304);
  assert.equal(await cached.text(), "");
});

test("the player can read the first bytes, end and suffix of the movie", async () => {
  const movie = readFileSync(new URL("./public/assets/editor.mp4", import.meta.url));
  const length = movie.length;
  const range = value => get("/assets/editor.mp4", {headers: {Range: "bytes=" + value}});
  for (const [value, start, end] of [
    ["0-1", 0, 1], ["-17", length - 17, length - 1],
    [length - 5 + "-", length - 5, length - 1],
    [length - 7 + "-" + length, length - 7, length - 1],
  ]) {
    const response = await range(value);
    assert.equal(response.status, 206);
    assert.equal(response.headers.get("content-range"), "bytes " + start + "-" + end + "/" + length);
    assert.deepEqual(Buffer.from(await response.arrayBuffer()), movie.subarray(start, end + 1));
  }
  for (const invalid of [length + "-", "10-1", "-0"]) {
    const response = await range(invalid);
    assert.equal(response.status, 416);
    assert.equal(response.headers.get("content-range"), "bytes */" + length);
  }
});

test("health checks work and only public, read-only files are exposed", async () => {
  assert.equal(await (await get("/healthz")).text(), "ok\n");
  assert.equal((await get("/index.html")).headers.get("location"), "/");
  assert.equal((await get("/", { method: "POST" })).status, 405);
  for (const path of ["/server.mjs", "/release.json", "/assets/%2e%2e%2fserver.mjs", "/missing"]) {
    assert.equal((await get(path)).status, 404);
  }
});
