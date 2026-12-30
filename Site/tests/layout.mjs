// Run separately from the dependency-free server tests. See Site/README.md.
import assert from "node:assert/strict";
import { once } from "node:events";
import { chromium, webkit } from "playwright";
import { pageServer } from "../server.mjs";

const server = process.env.BASE_URL ? null : pageServer().listen(0, "127.0.0.1");
if (server) await once(server, "listening");
const url = process.env.BASE_URL || "http://127.0.0.1:" + server.address().port;

// Browser CLS excludes recent input. Measure controls, scroll position and
// document geometry directly so a jump on the very same click fails the test.
async function bounds(page, controls = "") {
  return page.evaluate(extra => {
    const shell = ".mast, .hero, .actions, .tools, section, .panes, .tab-list, .tab-panels, .key-table, footer";
    const elements = document.querySelectorAll(extra ? shell + ", " + extra : shell);
    return [scrollX, scrollY, document.documentElement.scrollHeight, ...Array.from(elements, el => {
      const {x, y, width, height} = el.getBoundingClientRect();
      return [x, y, width, height];
    })];
  }, controls);
}

async function exercise(page, mobile) {
  await page.goto(url);
  await page.evaluate(() => document.fonts.ready);
  const activate = target => mobile ? target.tap() : target.click();
  const center = target => target.evaluate(el => el.scrollIntoView({block: "center", behavior: "instant"}));
  const stable = async (controls, action, label) => {
    const before = await bounds(page, controls);
    await action();
    await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
    assert.deepEqual(await bounds(page, controls), before, label);
  };

  if (mobile) {
    const menu = page.locator(".nav-toggle");
    await stable(".nav-toggle", () => activate(menu), "menu opened");
    await stable(".nav-toggle", () => page.keyboard.press("Escape"), "menu closed");
  }
  for (const tool of await page.locator("[data-tool]").all()) {
    await center(tool);
    await stable(".tools button, .selection", () => activate(tool), "markup tool");
  }
  for (const section of ["#features", "#recording", "#faq"]) {
    const group = page.locator(section);
    const tabs = group.getByRole("tab");
    assert.equal(await tabs.count(), section === "#faq" ? 5 : 3);
    await center(group.getByRole("tablist"));
    for (const tab of await tabs.all()) {
      const id = await tab.getAttribute("aria-controls");
      await stable("[role=tab]", () => activate(tab), id);
      assert.equal(await tab.getAttribute("aria-selected"), "true");
      assert.equal(await group.getByRole("tabpanel").getAttribute("id"), id);
      const picture = await tab.getAttribute("data-image");
      if (picture) assert(await page.locator("#" + picture).isVisible());
    }
    await tabs.last().focus();
    await stable("[role=tab]", () => page.keyboard.press("ArrowRight"), "keyboard wrap");
    assert.equal(await tabs.first().getAttribute("aria-selected"), "true");
  }

  const next = page.getByRole("button", {name: "Next shortcut"});
  await center(next);
  const names = await page.locator(".key-table dt").allTextContents();
  assert.equal(names.length, 9);
  for (let i = 1; i <= names.length; i++) {
    await stable(".key-picker button", () => activate(next), "shortcut " + i);
    assert.equal(await page.locator("#action").textContent(), names[i % names.length]);
  }

  for (const [opener, dialog] of [[".library .window", "#viewer"], [".hero .watch", "#demo"]]) {
    const open = page.locator(opener);
    await center(open);
    const closed = await bounds(page);
    await stable("", () => activate(open), dialog + " opened");
    const close = page.locator(dialog + " .close");
    assert(await close.isVisible());
    const fit = page.locator(".view-options button");
    if (dialog === "#viewer" && mobile) {
      for (let i = 0; i < 2; i++) {
        const image = await page.locator("#viewer .contents").boundingBox();
        for (const control of [fit, close]) {
          const box = await control.boundingBox();
          assert(box.y + box.height <= image.y, "viewer controls must clear the image");
        }
        await stable(".view-options button, #viewer .close", () => activate(fit), "viewer zoom");
      }
      const contents = page.locator("#viewer .contents");
      await contents.evaluate(el => el.scrollTo(100, 100));
      await activate(close);
      await activate(open);
      assert(await contents.evaluate(el => !el.scrollTop && !el.scrollLeft), "reset pan on reopen");
    }
    if (dialog === "#demo") {
      const video = await page.locator("video").boundingBox();
      const button = await close.boundingBox();
      assert(button.y + button.height <= video.y || button.x >= video.x + video.width,
        "close button must clear the movie");
      for (const chapter of await page.locator(".chapters button").all()) {
        await stable("#demo .close, video, .chapters button", () => activate(chapter), "movie chapter");
      }
    }
    await activate(close);
    assert.deepEqual(await bounds(page), closed, dialog + " closed");
  }

  for (const from of [".hero", ".closing"]) {
    await activate(page.locator(from + ' a[href="#install"]'));
    await page.locator("#install ol").waitFor();
    assert(await page.locator("#install h3").evaluate(el => {
      const r = el.getBoundingClientRect();
      return r.top > 0 && r.bottom < innerHeight;
    }), "install guide in view");
    await stable("[role=tab]", () => activate(page.locator('.answers [href="#files"]')), "linked answer");
  }
  assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
}

try {
  for (const engine of [chromium, webkit]) {
    const browser = await engine.launch(engine === chromium ? {
      executablePath: process.env.CHROME_PATH, ignoreDefaultArgs: ["--hide-scrollbars"]
    } : {});
    try {
      for (const [width, height] of [[1440, 900], [820, 768], [390, 844], [320, 640], [740, 360]]) {
        const mobile = width <= 800;
        const page = await browser.newPage({
          viewport: {width, height}, hasTouch: mobile, isMobile: mobile, reducedMotion: "reduce"
        });
        try {
          console.log(engine.name(), width, height);
          await exercise(page, mobile);
        } finally {
          await page.close();
        }
      }
    } finally {
      await browser.close();
    }
  }
} finally {
  server?.close();
}
