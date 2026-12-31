const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
const seen = (element, callback, options) =>
  new IntersectionObserver(entries => callback(entries.at(-1).isIntersecting), options).observe(element);

// Films play while they are on screen. The button, or a click on the film, pauses them.
for (const group of document.querySelectorAll("[data-film]")) {
  const videos = [...group.querySelectorAll("video")];
  const button = group.querySelector(".toggle");
  const noun = videos.length > 1 ? "videos" : "video";
  let wanted = !still, visible = false;
  const apply = () => {
    const play = wanted && visible;
    group.classList.toggle("paused", !wanted);
    button.setAttribute("aria-label", (wanted ? "Pause the " : "Play the ") + noun);
    for (const video of videos) play ? video.play().catch(() => {}) : video.pause();
  };
  const toggle = () => { wanted = !wanted; apply(); };
  button.addEventListener("click", toggle);
  for (const video of videos) video.addEventListener("click", toggle);
  // Start at the zoomed moment that the posters show.
  for (const video of videos) video.currentTime = 11 / 3;
  // Keep a pair in step so both sides show the same moment.
  const [lead, ...rest] = videos;
  lead.addEventListener("timeupdate", () => {
    for (const video of rest) if (Math.abs(video.currentTime - lead.currentTime) > .12) video.currentTime = lead.currentTime;
  });
  seen(group, value => { visible = value; apply(); }, {threshold: .2});
}

// Add the marks one at a time, using the finished picture for each.
const marks = document.getElementById("marks");
if (!still) {
  const finished = marks.querySelector("img");
  const layers = [1, 2, 3, 4].map(step => {
    const layer = finished.cloneNode();
    layer.alt = "";
    layer.loading = "eager";
    layer.className = "step" + step;
    return layer;
  });
  finished.src = "/assets/plain.webp";
  marks.append(...layers);
  seen(marks, value => value && marks.classList.add("shown"), {threshold: .45});
}

// Plain and finished screenshots.
const compare = document.getElementById("compare");
const mix = compare.querySelector("input");
const set = value => { compare.style.setProperty("--x", value + "%"); mix.value = value; };
let held = still, ran = false;
mix.addEventListener("input", () => { held = true; set(mix.value); });
compare.addEventListener("pointerdown", () => { held = true; });
set(still ? 50 : 92);
if (!still) seen(compare, value => {
  if (!value || held || ran) return;
  ran = true;
  let start;
  const step = time => {
    if (held) return;
    start ??= time;
    const progress = Math.min(1, (time - start) / 1800);
    set(92 - 54 * (1 - (1 - progress) ** 3));
    if (progress < 1) requestAnimationFrame(step);
  };
  requestAnimationFrame(step);
}, {threshold: .4});

// The same cursor route, once as recorded and once smoothed.
const track = document.querySelector(".cursor svg");
const route = t => [-20 + t * 1130, 430 - 250 * t + 105 * Math.sin(t * 8.2)];
const noise = (index, seed) => Math.sin(index * 12.9898 + seed) * 43758.5453 % 1;
const count = 90;
const smooth = Array.from({length: count + 1}, (_, i) => route(i / count));
const raw = smooth.map(([x, y], i) => [x + noise(i, 1) * 22, y + noise(i, 2) * 52]);
const line = (points, end) => "M" + points.slice(0, end + 1).map(p => p.map(v => v.toFixed(1)).join(" ")).join("L");
const draw = t => {
  const end = Math.round(t * count);
  track.querySelector(".raw").setAttribute("d", line(raw, end));
  track.querySelector(".smooth").setAttribute("d", line(smooth, end));
  track.querySelector("g").setAttribute("transform", `translate(${route(t)})`);
};
draw(1);
if (!still) {
  let running = false, start = 0;
  const frame = time => {
    if (!running) return;
    start ||= time;
    const t = (time - start) / 1000 % 5.5 / 4;
    draw(t > 1 ? 1 : t * t * (3 - 2 * t));
    requestAnimationFrame(frame);
  };
  seen(track, value => {
    if (value && !running) { running = true; start = 0; requestAnimationFrame(frame); }
    else if (!value) running = false;
  });
}

// Two sound levels: a voice and the Mac.
const wave = scale => {
  const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  svg.setAttribute("viewBox", "0 0 1200 100");
  svg.setAttribute("preserveAspectRatio", "none");
  svg.setAttribute("aria-hidden", "true");
  for (let i = 0; i < 150; i++) {
    const height = 4 + Math.abs(Math.sin(i * .31 * scale) * Math.sin(i * .07 + scale) * Math.cos(i * 1.3)) * (scale > 1 ? 70 : 96);
    const bar = document.createElementNS("http://www.w3.org/2000/svg", "rect");
    for (const [key, value] of Object.entries({x: i * 8 + 2, y: 50 - height / 2, width: 4, height, rx: 2})) bar.setAttribute(key, value);
    svg.append(bar);
  }
  return svg;
};
document.querySelector(".audio").append(wave(1), wave(2));
