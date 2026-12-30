import { createServer } from "node:http";
import { readFileSync, readdirSync } from "node:fs";
import { extname } from "node:path";
import { createHash } from "node:crypto";
import { brotliCompressSync, gzipSync } from "node:zlib";
import release from "./release.json" with { type: "json" };

const port = Number(process.env.PORT || 8080);
const origin = new URL(process.env.SITE_ORIGIN || "https://framewell-www-james-projects.unkey.app").origin;
const github = "https://github.com/perkinsjr/framewell";
const releaseURL = github + "/releases/tag/v" + release.version;
const download = github + "/releases/download/v" + release.version + "/Framewell.zip";
const apple = "https://support.apple.com/en-us/102445";
const fields = {
  github, releaseURL, download, apple,
  origin,
  socialImage: origin + "/assets/social.png",
  version: release.version,
  size: (release.size / 1_000_000).toFixed(1) + " MB",
  checksum: release.checksum,
  installLink: release.notarized ? "Apple silicon & Intel · Install guide" : "Not notarized · First launch guide",
  signing: release.notarized ? "Notarized by Apple" : "Not notarized",
  installNote: release.notarized
    ? "Framewell is signed with Developer ID and notarized by Apple. The same download works on Apple silicon and Intel Macs."
    : 'This build is ad hoc signed and has not been notarized by Apple. macOS may block the first launch. Verify the checksum and only proceed if you trust the source. After trying to open Framewell, follow <a href="' + apple + '">Apple’s instructions for Open Anyway</a> in System Settings → Privacy &amp; Security. Managed Macs may prevent this.',
};
const mime = {
  ".html": "text/html; charset=utf-8", ".txt": "text/plain; charset=utf-8",
  ".css": "text/css; charset=utf-8", ".js": "text/javascript; charset=utf-8",
  ".woff2": "font/woff2", ".svg": "image/svg+xml", ".png": "image/png",
  ".webp": "image/webp", ".vtt": "text/vtt; charset=utf-8", ".mp4": "video/mp4",
};

// Everything served here is a public build asset. Request paths never reach the filesystem.
const assets = new Map();
const root = new URL("./public/", import.meta.url);
for (const filename of readdirSync(root, {recursive: true})) {
  const type = mime[extname(filename)];
  if (!type) continue;
  let body = readFileSync(new URL(filename, root));
  if (filename === "index.html") {
    body = Buffer.from(body.toString("utf8").replace(/\{\{(\w+)\}\}/g, (_, key) => {
      if (!(key in fields)) throw new Error("Unknown page field " + key);
      return fields[key];
    }));
  }
  const tag = 'W/"' + createHash("sha256").update(body).digest("hex").slice(0,24) + '"';
  const encodings = { identity: body };
  if (type.startsWith("text/") || type === "image/svg+xml") {
    encodings.br = brotliCompressSync(body);
    encodings.gzip = gzipSync(body);
  }
  assets.set(filename === "index.html" ? "/" : "/" + filename, { tag, type, encodings });
}

export function pageServer() {
  return createServer((req, res) => {
    const file = req.url.split("?")[0];
    res.setHeader("X-Content-Type-Options", "nosniff");
    res.setHeader("Referrer-Policy", "no-referrer");
    res.setHeader("Content-Security-Policy", "default-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'");
    res.setHeader("Permissions-Policy", "camera=(), microphone=(), geolocation=(), display-capture=()");
    if (!["GET","HEAD"].includes(req.method)) return res.writeHead(405, {Allow:"GET, HEAD"}).end();
    if (file === "/healthz") return res.writeHead(200, {"Content-Type":"text/plain"}).end("ok\n");
    if (file === "/download") return res.writeHead(302, {Location:download,"Cache-Control":"no-store"}).end();
    if (file === "/index.html") return res.writeHead(301, {Location:"/"}).end();
    const asset = assets.get(file);
    if (!asset) return res.writeHead(404,{"Content-Type":"text/plain; charset=utf-8"}).end("Page not found.\n");

    res.setHeader("Content-Type",asset.type);
    res.setHeader("ETag",asset.tag);
    res.setHeader("Cache-Control",file.startsWith("/assets/") ? "public, max-age=3600" : "no-cache");
    res.setHeader("Vary","Accept-Encoding");
    if (req.headers["if-none-match"] === asset.tag) return res.writeHead(304).end();
    const accepted = (req.headers["accept-encoding"] || "").split(",").map(t => t.trim());
    const encoding = ["br","gzip"].find(t => accepted.includes(t) && asset.encodings[t]) || "identity";
    const data = asset.encodings[encoding];
    if (encoding !== "identity") res.setHeader("Content-Encoding", encoding);
    if (asset.type === "video/mp4") {
      // Safari requests the beginning and end separately before it starts playback.
      res.setHeader("Accept-Ranges","bytes");
      const range = /^bytes=(\d*)-(\d*)$/.exec(req.headers.range || "");
      if (range && (range[1] || range[2])) {
        const last = data.length - 1;
        const start = range[1] ? Number(range[1]) : Math.max(0,data.length-Number(range[2]));
        const end = range[1] && range[2] ? Math.min(last,Number(range[2])) : last;
        if (end < start) return res.writeHead(416,{"Content-Range":"bytes */"+data.length}).end();
        return res.writeHead(206,{"Content-Length":end-start+1,"Content-Range":"bytes "+start+"-"+end+"/"+data.length})
          .end(req.method === "HEAD" ? undefined : data.subarray(start,end+1));
      }
    }
    res.setHeader("Content-Length", data.length);
    res.end(req.method === "HEAD" ? undefined : data);
  });
}
if (import.meta.main) {
  const server = pageServer().listen(port, "0.0.0.0", () => console.log("Framewell listening on port " + port));
  for (const signal of ["SIGTERM", "SIGINT"]) process.once(signal, () => {
    server.close();
    setTimeout(() => server.closeAllConnections(), 8000).unref();
  });
}
