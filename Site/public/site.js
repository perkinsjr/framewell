"use strict";
const $ = (selector, root = document) => root.querySelector(selector);
const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
const clamp = (n, a, b) => Math.max(a, Math.min(b, n));

// The sample is a bundled image. The page never requests a display stream.
function setupStudio() {
  const photo = $(".flower");
  const space = $(".workspace");
  const frame = $(".selection");
  frame.tabIndex = 0;
  const canvas = $("canvas", frame);
  const ctx = canvas.getContext("2d");
  const size = $(".size", frame);
  const undo = $(".undo", space);
  const copy = $(".copy", space);
  const tools = $$("[data-tool]", space);
  const note = $(".message", space);
  const bounds = { left: 503, top: 77, right: 1460, bottom: 726 };
  let box = { x: 614, y: 112, w: 800, h: 564 };
  let mode = "move";
  let drawing = [];
  let operation;
  let notice;
  const history = [];

  function say(message) {
    clearTimeout(notice);
    note.textContent = message;
    notice = setTimeout(() => { note.textContent = ""; }, 2600);
  }
  function choose(tool) {
    mode = tool;
    for (const button of tools) button.setAttribute("aria-pressed", String(button.dataset.tool === mode));
    frame.style.cursor = mode === "move" ? "move" : "crosshair";
    space.classList.add("active");
    if (mode === "move") say("Drag the frame or resize a corner");
    else say("Drag inside the frame to draw");
  }
  function draw({ type, points }) {
    const [start] = points;
    const end = points.at(-1);
    const dx = end.x - start.x, dy = end.y - start.y;
    const thickness = clamp(box.w / 93, 4, 10);
    ctx.lineWidth = thickness;
    ctx.lineCap = ctx.lineJoin = "round";
    ctx.strokeStyle = ctx.fillStyle = "white";
    ctx.shadowColor = "#24152066";
    ctx.shadowBlur = thickness * 0.75;
    ctx.shadowOffsetY = 1;
    ctx.beginPath();
    ctx.moveTo(start.x, start.y);
    if (type === "circle") {
      ctx.beginPath();
      ctx.ellipse(start.x + dx/2, start.y + dy/2, Math.abs(dx/2), Math.abs(dy/2), 0, 0, 2 * Math.PI);
    } else if (type === "arrow") {
      const angle = Math.atan2(dy, dx);
      const head = Math.min(Math.hypot(dx, dy) * 0.45, thickness * 4.6);
      ctx.lineTo(end.x, end.y);
      for (const offset of [-0.56, 0.56]) {
        ctx.moveTo(end.x, end.y);
        ctx.lineTo(end.x - head * Math.cos(angle + offset), end.y - head * Math.sin(angle + offset));
      }
    } else {
      for (let i = 1; i < points.length; i++) {
        const a = points[i - 1], b = points[i];
        ctx.quadraticCurveTo(a.x, a.y, (a.x + b.x)/2, (a.y + b.y)/2);
      }
      ctx.lineTo(end.x, end.y);
    }
    ctx.stroke();
  }
  // Coordinates stay in source pixels, even when the page changes size.
  function render() {
    frame.style.translate = (box.x / box.w * 100) + "% " + (box.y / box.h * 100) + "%";
    if (canvas.width !== box.w || canvas.height !== box.h) {
      frame.style.width = box.w / 1536 * 100 + "%";
      frame.style.height = box.h / 1024 * 100 + "%";
      size.textContent = box.w + " × " + box.h;
      canvas.width = box.w;
      canvas.height = box.h;
    }
    undo.disabled = !history.length;
    if (operation?.dir && !drawing.length) return;
    ctx.clearRect(0, 0, box.w, box.h);
    ctx.save();
    ctx.translate(-box.x, -box.y);
    drawing.forEach(draw);
    if (operation?.mark) draw(operation.mark);
    ctx.restore();
  }
  function remember(before) {
    if (before.box === box && before.drawing === drawing) return;
    history.push(before);
    if (history.length > 50) history.shift();
  }
  function reshape(base, dir, dx, dy) {
    let { x, y, w, h } = base;
    if (dir === "move") {
      x = clamp(x + dx, bounds.left, bounds.right - w);
      y = clamp(y + dy, bounds.top, bounds.bottom - h);
    } else {
      if (dir.includes("w")) {
        x = clamp(base.x + dx, bounds.left, base.x + w - 250);
        w = base.x + base.w - x;
      }
      if (dir.includes("n")) {
        y = clamp(base.y + dy, bounds.top, base.y + h - 200);
        h = base.y + base.h - y;
      }
      if (dir.includes("e")) w = clamp(w + dx, 250, bounds.right - x);
      if (dir.includes("s")) h = clamp(h + dy, 200, bounds.bottom - y);
    }
    return x === base.x && y === base.y && w === base.w && h === base.h ? base : { x, y, w, h };
  }
  function point(event) {
    const rect = space.getBoundingClientRect();
    return {
      x: Math.round((event.clientX - rect.left) / rect.width * 1536),
      y: Math.round((event.clientY - rect.top) / rect.height * 1024)
    };
  }
  frame.addEventListener("pointerdown", e => {
    if (operation || e.button !== 0 || !e.isPrimary) return;
    frame.setPointerCapture(e.pointerId);
    space.classList.add("active");
    note.textContent = "";
    const from = point(e);
    const dir = e.target.dataset.dir || (mode === "move" ? "move" : null);
    operation = { from, dir, id: e.pointerId, before: {box, drawing} };
    if (!dir) operation.mark = {type: mode, points: [from]};
  });
  frame.addEventListener("pointermove", e => {
    if (operation?.id !== e.pointerId) return;
    const at = point(e);
    const {mark, from, before, dir} = operation;
    if (mark) {
      at.x = clamp(at.x, box.x, box.x + box.w);
      at.y = clamp(at.y, box.y, box.y + box.h);
      if (mark.type === "pen") mark.points.push(at);
      else mark.points[1] = at;
    } else {
      box = reshape(before.box, dir, at.x - from.x, at.y - from.y);
    }
    render();
  });
  function finish(cancelled) {
    if (!operation) return;
    const {before, mark} = operation;
    operation = null;
    if (cancelled) box = before.box;
    else {
      if (mark?.points.length > 1) drawing = [...drawing, mark];
      remember(before);
    }
    render();
  }
  frame.addEventListener("pointerup", e => { if (e.pointerId === operation?.id) finish(false); });
  frame.addEventListener("lostpointercapture", e => { if (e.pointerId === operation?.id) finish(true); });
  tools.forEach(button => button.addEventListener("click", () => {
    choose(button.dataset.tool);
    frame.focus({preventScroll:true});
  }));
  undo.addEventListener("click", () => {
    finish(true);
    if (history.length) ({box, drawing} = history.pop());
    render();
    note.textContent = "";
  });
  space.addEventListener("keydown", event => {
    const key = event.key.toLowerCase();
    if (key === "escape") {
      finish(true);
      if (mode !== "move") choose("move");
      note.textContent = "";
      return;
    }
    if ((event.metaKey || event.ctrlKey) && key === "z") {
      event.preventDefault();
      undo.click();
      return;
    }
    if (event.target !== frame || operation || event.metaKey || event.ctrlKey || event.altKey) return;
    const direction = {ArrowLeft:[-1,0], ArrowUp:[0,-1], ArrowRight:[1,0], ArrowDown:[0,1]}[event.key];
    if (direction) {
      event.preventDefault();
      space.classList.add("active");
      const before = {box, drawing};
      box = reshape(box, event.shiftKey ? "se" : "move", direction[0]*8, direction[1]*8);
      remember(before);
      render();
      say(box.w + " × " + box.h + " at " + box.x + ", " + box.y);
    } else if (event.key === "Enter" && mode !== "move") {
      const before = {box, drawing};
      const points = (mode === "pen" ? [[.17,.66],[.3,.42],[.37,.67],[.6,.36],[.74,.4]] : [[.18,.23],[.7,.7]])
        .map(([x,y]) => ({x:box.x+x*box.w, y:box.y+y*box.h}));
      drawing = [...drawing, {type:mode, points}];
      remember(before);
      render();
      say("Mark added");
    }
  });
  copy.addEventListener("click", async () => {
    if (!photo.naturalWidth) return say("Wait for the photo to load");
    const image = document.createElement("canvas");
    image.width = box.w;
    image.height = box.h;
    const c = image.getContext("2d");
    c.drawImage(photo, -box.x, -box.y);
    c.drawImage(canvas, 0, 0);
    const png = new Promise(resolve => image.toBlob(resolve, "image/png"));
    try {
      await navigator.clipboard.write([new ClipboardItem({"image/png": png})]);
      say("Copied to clipboard");
      $("use", copy).setAttribute("href","#tick");
      setTimeout(() => $("use", copy).setAttribute("href","#copy"), 1800);
    } catch {
      const blob = await png;
      if (!blob) return say("Couldn’t create this PNG");
      const link = document.createElement("a");
      link.href = URL.createObjectURL(blob);
      link.download = "Framewell.png";
      link.click();
      say("Copy unavailable. Downloading PNG.");
      setTimeout(() => URL.revokeObjectURL(link.href), 30000);
    }
  });
  render();
  space.classList.add("ready");
}

function setupNavigation() {
  const menu = $("#main-nav");
  const button = $(".nav-toggle");
  function toggle(open) {
    button.setAttribute("aria-expanded", String(open));
    menu.classList.toggle("open", open);
  }
  button.hidden = false;
  button.addEventListener("click", () => toggle(!menu.classList.contains("open")));
  document.addEventListener("keydown", event => {
    if (event.key === "Escape" && menu.classList.contains("open")) {
      toggle(false);
      button.focus();
    }
  });
  document.addEventListener("click", event => {
    if (!button.contains(event.target)) toggle(false);
  });
  document.addEventListener("focusin", event => {
    if (!event.target.closest(".mast")) toggle(false);
  });
}

function setupShortcuts() {
  const picker = $(".key-picker");
  const names = $$(".key-table dt").map(dt => dt.textContent);
  const number = $("#number");
  const [previous, next] = $$("button", picker);
  let index = 0;
  function advance(delta) {
    index = (index + names.length + delta) % names.length;
    number.textContent = index + 1;
    $("#chord").textContent = "Control Option " + (index + 1) + ", ";
    $("#action").textContent = names[index];
    if (!matchMedia("(prefers-reduced-motion: reduce)").matches) {
      number.animate([{transform:"none"}, {transform:"translateY(4px)"}, {transform:"none"}],
        {duration:215, easing:"ease-in-out"});
    }
  }
  previous.addEventListener("click", () => advance(-1));
  next.addEventListener("click", () => advance(1));
}

// Keep the whole group in place while switching tabs, even near the page end.
function setupTabs(group) {
  const list = $(".tab-list", group);
  const tabs = $$("a", list);
  const gallery = group.closest("[data-gallery]");
  list.setAttribute("role", "tablist");
  list.setAttribute("aria-label", list.dataset.label);

  function linkedTab() {
    return tabs.find(tab => tab.hash === location.hash);
  }

  function select(active) {
    for (const tab of tabs) {
      const selected = tab === active;
      tab.tabIndex = selected ? 0 : -1;
      tab.setAttribute("aria-selected", String(selected));
      $(tab.hash, group).classList.toggle("current", selected);
      if (gallery) $("#" + tab.dataset.image, gallery).classList.toggle("current", selected);
    }
    if (gallery && window.HTMLDialogElement?.prototype.showModal) {
      const image = active.dataset.image;
      $(".enlarge", gallery).hidden = image === "quick" || image === "choose-source";
    }
  }

  function activate(tab) {
    select(tab);
    // Keep deep links accurate without a fragment navigation on each click.
    if (location.hash !== tab.hash && linkedTab()) history.replaceState(history.state, "", tab.hash);
  }

  tabs.forEach((tab, i) => {
    const panel = $(tab.hash, group);
    tab.id = panel.id + "-tab";
    tab.setAttribute("role", "tab");
    tab.setAttribute("aria-controls", panel.id);
    panel.setAttribute("role", "tabpanel");
    panel.setAttribute("aria-labelledby", tab.id);
    panel.tabIndex = 0;
    // External links such as "Install guide" still need the native scroll
    // and focus behavior. Reveal the answer before navigation starts.
    for (const link of $$('a[href="' + tab.hash + '"]')) {
      link.addEventListener("click", event => {
        if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
        if (link !== tab) return select(tab);
        event.preventDefault();
        activate(tab);
      });
    }
    tab.addEventListener("keydown", e => {
      if (e.metaKey || e.ctrlKey || e.altKey) return;
      const positions = {ArrowLeft: i - 1, ArrowRight: i + 1, Home: 0, End: tabs.length - 1, " ": i};
      if (!Object.hasOwn(positions, e.key)) return;
      e.preventDefault();
      const target = tabs[(positions[e.key] + tabs.length) % tabs.length];
      target.focus({preventScroll: true});
      activate(target);
    });
  });

  select(linkedTab() || tabs.find(tab => $(tab.hash, group).classList.contains("current")));
  window.addEventListener("hashchange", () => {
    const target = linkedTab();
    if (target) select(target);
  });
}

function setupDialogs() {
  if (!window.HTMLDialogElement?.prototype.showModal) return;
  for (const dialog of $$("dialog")) {
    $(".close", dialog).addEventListener("click", () => dialog.close());
    dialog.addEventListener("click", event => {
      if (event.target === dialog) dialog.close();
    });
  }
  function follow(link, action) {
    link.setAttribute("aria-haspopup", "dialog");
    link.addEventListener("click", event => {
      if (event.ctrlKey || event.metaKey || event.altKey || event.shiftKey) return;
      event.preventDefault();
      action();
    });
  }

  const viewer = $("#viewer");
  const contents = $(".contents", viewer);
  const zoom = $(".view-options button", viewer);
  function fitToScreen(fit) {
    viewer.classList.toggle("fit", fit);
    zoom.textContent = fit ? "Zoom in" : "Fit to screen";
    contents.scrollTo(0, 0);
  }
  zoom.addEventListener("click", () => fitToScreen(!viewer.classList.contains("fit")));
  function enlarge(original) {
    const preview = original.cloneNode();
    preview.loading = "eager";
    preview.classList.toggle("small", Number(preview.getAttribute("width")) <= 1040);
    contents.replaceChildren(preview);
    viewer.showModal();
    // A hidden scroll container ignores scrollTo. Reset before the first paint.
    fitToScreen(false);
  }
  for (const link of $$("[data-full]")) follow(link, () => enlarge($("img", link)));
  for (const button of $$(".enlarge")) {
    button.hidden = false;
    button.addEventListener("click", () => {
      const panes = button.closest(".panes");
      enlarge($(".pane.current img, .library-visual > .window img", panes));
    });
  }

  const demo = $("#demo");
  const video = $("video", demo);
  const chapters = $$(".chapters button", demo);
  function updateChapter() {
    const active = chapters.findLast(button => video.currentTime + 0.01 >= Number(button.dataset.time));
    for (const button of chapters) button.setAttribute("aria-pressed", String(button === active));
  }
  function play(time) {
    if (!video.hasAttribute("src")) video.src = video.dataset.src;
    video.currentTime = time;
    updateChapter();
    // The native controls remain available if the browser requires a second tap.
    video.play().catch(() => {});
  }
  for (const link of $$("[data-play]")) {
    follow(link, () => {
      demo.showModal();
      play(Number(link.dataset.play));
    });
  }
  for (const button of chapters) {
    button.addEventListener("click", () => play(Number(button.dataset.time)));
  }
  video.addEventListener("timeupdate", updateChapter);
  video.addEventListener("seeking", updateChapter);
  demo.addEventListener("close", () => video.pause());
}

setupStudio();
setupNavigation();
setupShortcuts();
setupDialogs();
$$("[data-tabs]").forEach(setupTabs);
document.documentElement.classList.add("js");
