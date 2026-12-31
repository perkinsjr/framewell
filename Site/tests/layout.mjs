// Run separately from the dependency-free server tests. See Site/README.md.
import assert from "node:assert/strict";
import { once } from "node:events";
import { chromium, webkit } from "playwright";
import { pageServer } from "../server.mjs";

const server = process.env.BASE_URL ? null : pageServer().listen(0, "127.0.0.1");
if (server) await once(server, "listening");
const url = process.env.BASE_URL || "http://127.0.0.1:" + server.address().port;
const engines = {chromium, webkit};
const names = process.env.BROWSERS?.split(",") || Object.keys(engines);

async function visit(browser, width, height, reducedMotion) {
  const mobile = width <= 800;
  const page = await browser.newPage({viewport: {width, height}, hasTouch: mobile, isMobile: mobile, reducedMotion});
  const problems = [];
  page.on("console", message => ["error", "warning"].includes(message.type()) && problems.push(message.text()));
  page.on("pageerror", error => problems.push(error.message));
  await page.goto(url);
  await page.evaluate(() => document.fonts.ready);
  return {page, problems};
}

async function layout(page) {
  for (const image of await page.locator("img").all()) {
    if (await image.isVisible()) await image.scrollIntoViewIfNeeded();
  }
  await page.waitForFunction(() => Array.from(document.images).every(image => image.complete && image.naturalWidth));
  const result = await page.evaluate(() => ({
    overflow: document.documentElement.scrollWidth - innerWidth,
    outside: Array.from(document.querySelectorAll("h1, h2, h3, .sub, .btn, header a, footer a, figcaption"), el => {
      const {left, right} = el.getBoundingClientRect();
      return left < 0 || right > innerWidth ? el.textContent.trim() : null;
    }).filter(Boolean),
    stretched: Array.from(document.querySelectorAll("img[width], video[width]"), el => {
      const {width, height} = el.getBoundingClientRect();
      const wanted = el.getAttribute("width") / el.getAttribute("height");
      return Math.abs(width / height / wanted - 1) > .02 ? el.getAttribute("src") : null;
    }).filter(Boolean),
  }));
  assert(result.overflow <= 0, "page scrolls sideways by " + result.overflow);
  assert.deepEqual(result.outside, []);
  assert.deepEqual(result.stretched, []);
}

async function slider(page) {
  const input = page.getByRole("slider");
  await input.focus();
  await page.keyboard.press("Home");
  const left = () => page.locator(".bar").evaluate(el => el.getBoundingClientRect().left - el.parentElement.getBoundingClientRect().left);
  assert(await left() < 2);
  await page.keyboard.press("End");
  const box = await page.locator("#compare").boundingBox();
  assert(await left() > box.width - 4);
}

const playing = group => group.locator("video").evaluateAll(videos => videos.every(video => !video.paused));
const wait = (page, test, label) => (async () => {
  for (let i = 0; i < 50; i++) { if (await test()) return; await page.waitForTimeout(100); }
  assert.fail(label);
})();

try {
  await Promise.all(names.map(async name => {
    const browser = await engines[name].launch(name === "chromium" ? {
      executablePath: process.env.CHROME_PATH, ignoreDefaultArgs: ["--hide-scrollbars"]
    } : {});
    try {
      for (const [width, height] of [[1440, 900], [820, 768], [390, 844], [320, 640], [740, 360]]) {
        console.log(name, width, height);
        const {page, problems} = await visit(browser, width, height, "reduce");
        await layout(page);
        await slider(page);
        assert.equal(await page.locator("video").evaluateAll(videos => videos.some(video => !video.paused)), false,
          "films must wait when reduced motion is on");
        assert.deepEqual(problems, []);
        await page.close();
      }

      const {page, problems} = await visit(browser, 1440, 900, "no-preference");
      for (const group of await page.locator("[data-film]").all()) {
        await group.scrollIntoViewIfNeeded();
        await group.evaluate(el => el.scrollIntoView({block: "center"}));
        await wait(page, () => playing(group), "film plays in view");
        await group.getByRole("button").click();
        await wait(page, async () => !await playing(group), "film pauses");
        assert.match(await group.getByRole("button").getAttribute("aria-label"), /^Play/);
        await group.getByRole("button").click();
        await wait(page, () => playing(group), "film resumes");
      }
      await page.locator("#marks").evaluate(el => el.scrollIntoView({block: "center"}));
      await wait(page, () => page.locator("#marks .step4").evaluate(el => getComputedStyle(el).opacity === "1"), "marks appear");
      assert.equal(await playing(page.locator("[data-film]").first()), false, "films stop out of view");
      await layout(page);
      assert.deepEqual(problems, []);
    } finally {
      await browser.close();
    }
  }));
} finally {
  server?.close();
}
