const one = selector => document.querySelector(selector);
const all = selector => Array.from(document.querySelectorAll(selector));
const buttons = all(".tabs button");
const slides = all(".view");
const captions = all(".details article");
let current = 0;

function choose(index) {
  current = (index + buttons.length) % buttons.length;
  buttons.forEach((button, i) => {
    button.setAttribute("aria-pressed", String(current === i));
    slides[i].hidden = captions[i].hidden = i !== current;
  });
}
buttons.forEach((button, i) => {
  button.addEventListener("click", () => choose(i));
  button.addEventListener("keydown", e => {
    if (e.key !== "ArrowLeft" && e.key !== "ArrowRight") return;
    e.preventDefault();
    choose(i + (e.key === "ArrowRight" ? 1 : -1));
    buttons[current].focus({preventScroll:true});
  });
});
for (const button of all(".move, .expand")) button.hidden = false;
one(".prev").addEventListener("click", () => choose(current - 1));
one(".next").addEventListener("click", () => choose(current + 1));

let start;
let lastSwipe = -Infinity;
const screens = one(".screens");
screens.addEventListener("touchstart", event => {
  start = event.touches.length === 1 ? event.touches[0] : null;
}, {passive:true});
screens.addEventListener("touchend", event => {
  if (!start) return;
  const finger = event.changedTouches[0];
  const x = finger.clientX - start.clientX;
  const y = finger.clientY - start.clientY;
  if (Math.abs(x) > 44 && Math.abs(x) > Math.abs(y)*1.6) {
    choose(current + (x > 0 ? -1 : 1));
    lastSwipe = performance.now();
  }
  start = null;
}, {passive:true});

const demo = one("#demo");
const viewer = one("#viewer");
const video = one("video");
for (const dialog of [demo,viewer]) {
  dialog.querySelector(".close").addEventListener("click", () => dialog.close());
  dialog.addEventListener("click", event => {
    if (event.target === dialog) dialog.close();
  });
}
one("[data-play]").addEventListener("click", event => {
  if (!demo.showModal) return;
  event.preventDefault();
  demo.showModal();
  video.currentTime = 0;
  video.play().catch(() => { /* The native controls remain available. */ });
});
demo.addEventListener("close", () => video.pause());

function showImage(img) {
  const enlarged = img.cloneNode();
  enlarged.loading = "eager";
  enlarged.classList.toggle("small", Number(img.getAttribute("width")) < 1000);
  const contents = one("#viewer .contents");
  contents.replaceChildren(enlarged);
  viewer.showModal();
  contents.scrollTo(0,0);
}
one(".expand").addEventListener("click", () => showImage(slides[current].querySelector("img")));
for (const link of all("[data-full]")) {
  link.addEventListener("click", event => {
    if (event.metaKey || event.ctrlKey || !viewer.showModal) return;
    event.preventDefault();
    if (performance.now() - lastSwipe > 400) showImage(link.querySelector("img"));
  });
}

const keyList = one(".key-list-button");
keyList.addEventListener("click", () => {
  const expanded = keyList.getAttribute("aria-expanded") !== "true";
  for (const row of all(".extra-key")) row.hidden = !expanded;
  keyList.setAttribute("aria-expanded", String(expanded));
  keyList.querySelector("span").textContent = expanded ? "Show fewer shortcuts" : "See all nine shortcuts";
});
document.documentElement.classList.add("js");
