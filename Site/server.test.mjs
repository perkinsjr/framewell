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

test("the homepage, guide and redirect all describe the same release", async () => {
  const home = await get("/?ref=readme");
  assert.equal(home.status, 200);
  assert.match(home.headers.get("content-type"), /text\/html/);
  const html = await home.text();
  assert(!html.includes("{{"));
  assert.equal(html.split('href="' + file + '"').length - 1, 2);
  assert(html.includes((release.size / 1_000_000).toFixed(1) + " MB"));
  assert(html.includes("Version " + release.version));
  assert.equal(html.match(/href="#install">Install guide<\/a>/g)?.length, 2);
  const guide = html.match(/<div id="install">([\s\S]*?)<\/div>/)[1];
  assert.match(guide, /Framewell\.zip[\s\S]*Applications[\s\S]*menu bar/);
  assert.doesNotMatch(html, /\b(?:signed|signing|notariz\w*|checksum|shasum|sha-?256|[a-f0-9]{64})\b|Developer ID|Open Anyway/i);
  assert.doesNotMatch(html, /\.dmg|eject the disk image/i);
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
  const paths = new Set(Array.from(html.matchAll(/(?:src|href)="(\/[^"]+)"/g), m => m[1]));
  const css = await (await get("/site.css")).text();
  for (const [, path] of css.matchAll(/url\("(\/[^"]+)"\)/g)) paths.add(path);
  paths.add("/assets/social.png");
  assert(paths.size > 8);
  for (const path of paths) {
    const response = await get(path, { method: "HEAD" });
    assert.equal(response.status, 200, path);
    assert(Number(response.headers.get("content-length")) > 0, path);
    assert.equal((await response.arrayBuffer()).byteLength, 0);
  }
});

test("the demo is opt-in, with direct playback links and English captions", async () => {
  const html = await (await get("/")).text();
  const video = html.match(/<video\b[\s\S]*?<\/video>/)[0];
  assert.match(video, /controls playsinline preload="none"/);
  assert.doesNotMatch(video, /autoplay|<source|<video[^>]*\ssrc=/);
  const path = video.match(/data-src="([^"]+)"/)[1];
  const film = await get(path, { method: "HEAD" });
  assert.equal(film.headers.get("content-type"), "video/mp4");
  assert.equal(film.headers.get("accept-ranges"), "bytes");
  const starts = Array.from(html.matchAll(/data-time="([\d.]+)"/g), m => Number(m[1]));
  assert.equal(starts[0], 0);
  assert(starts.length > 1 && starts.every((t, i) => i === 0 || t > starts[i-1]));
  const direct = Array.from(html.matchAll(/<a [^>]*data-play(?:="([\d.]+)")? href="([^"]+)"/g));
  assert.equal(direct.length, 2);
  for (const [, seconds, href] of direct) {
    const [file, time] = href.split("#t=");
    assert.equal(file, path.split("?")[0]);
    assert.equal(time, seconds);
    assert(starts.includes(Number(seconds || 0)));
  }
  const track = video.match(/<track kind="captions" src="([^"]+)" srclang="en"/)[1];
  const captions = await get(track);
  assert.match(captions.headers.get("content-type"), /^text\/vtt/);
  const vtt = await captions.text();
  assert.match(vtt, /^WEBVTT/);
  const ends = Array.from(vtt.matchAll(/--> 00:00:(\d\d\.\d{3})/g), m => Number(m[1]));
  assert(ends.length >= starts.length);
  assert(ends.at(-1) > starts.at(-1));
});

test("the interactive sample stays local and its galleries have matching targets", async () => {
  const home = await get("/");
  assert.match(home.headers.get("permissions-policy"), /display-capture=\(\)/);
  assert.match(home.headers.get("content-security-policy"), /default-src 'self'/);
  const html = await home.text();
  const ids = Array.from(html.matchAll(/\sid="([^"]+)"/g), m => m[1]);
  assert.equal(new Set(ids).size, ids.length);
  for (const [, target] of html.matchAll(/(?:data-image="|href="#|aria-controls=")([^"]+)"/g)) {
    assert(ids.includes(target), target);
  }
  const groups = Array.from(html.matchAll(/<div class="tab-list"[^>]*>([\s\S]*?)<\/div>\s*<div class="tab-panels">([\s\S]*?)<\/div>\s*<\/div>/g));
  assert.equal(groups.length, 3);
  for (const [, tabs, panels] of groups) {
    const targets = Array.from(tabs.matchAll(/<a href="#([^"]+)"/g), m => m[1]);
    assert.deepEqual(targets, Array.from(panels.matchAll(/<div id="([^"]+)"/g), m => m[1]));
    assert.equal(panels.match(/class="current"/g)?.length, 1);
  }
  assert.equal(html.match(/<dt>/g)?.length, 9);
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
  const movie = readFileSync(new URL("./public/assets/demo.mp4", import.meta.url));
  const length = movie.length;
  const range = value => get("/assets/demo.mp4", {headers: {Range: "bytes=" + value}});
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
