const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { join } = require("node:path");
const { test } = require("node:test");
const { runInNewContext } = require("node:vm");

// The drawing logic of the live video overlay, without a page: overlay.js attaches to the game
// video only when a document has it. test_live_overlay.py checks the same commands against what
// visualize.py's renderer drew into annotated.mp4.
const source = readFileSync(join(__dirname, "../../vantage/web/overlay.js"), "utf8");
const context = {};
runInNewContext(source, context);
const overlay = context.VantageOverlay;
// Arrays and objects made inside the test's context have its own prototypes: compare plain copies.
const plain = (value) => JSON.parse(JSON.stringify(value));

const style = {
  colors: {
    player: [80, 210, 70],
    ball: [255, 240, 0],
    estimated: [255, 165, 0],
    in: [80, 220, 80],
    out: [255, 70, 70],
  },
  stroke: 3,
  point_radius: 6,
  bounce_radius: 14,
  trail_length: 4,
  trail_min_alpha: 0.15,
  marker_duration_s: 1,
};

function data(overrides = {}) {
  return {
    version: 1,
    width: 1920,
    height: 1080,
    fps: 30,
    frame_count: 8,
    style,
    players: [[10, 20, 110, 220, 300, 40, 380, 260], [], [], [], [], [], [], []],
    balls: [null, [900, 500, 910, 510], null, null, null, null, null, null],
    // x, y, observed (1) or estimated (0), trajectory segment.
    trail: [
      null,
      [905, 505, 1, 0],
      [915, 500, 1, 0],
      [925, 497, 0, 0],
      [935, 495, 1, 0],
      [945, 494, 1, 0],
      [100, 100, 1, 1],
      null,
    ],
    bounces: [
      { time_s: 0.1, call: "IN", center: [905, 505], label: "IN (est.)", label_at: [905, 487], label_width: 110 },
      { time_s: 0.2, call: "OUT", center: [915, 500], label: "OUT (est.) ?", label_at: [915, 482], label_width: 156 },
    ],
    ...overrides,
  };
}

test("rounds halves to even, as Python does", () => {
  // Python: round(0.5) == 0, round(1.5) == 2, round(2.5) == 2, round(13.5) == 14, round(-1.5) == -2.
  assert.deepEqual([0.5, 1.5, 2.5, 2.4999, 2.5001, 13.5, -1.5, 3].map(overlay.pyRound), [0, 2, 2, 2, 3, 14, -2, 3]);
});

test("the frame on screen is the analyzed frame of that time, never past the analysis", () => {
  const game = data({ fps: 30000 / 1001, frame_count: 900 });
  // requestVideoFrameCallback reports each frame's start, rounded to microseconds.
  for (const frame of [0, 1, 29, 30, 449, 899]) {
    const start = Math.round((frame * 1001 / 30000) * 1e6) / 1e6;
    assert.equal(overlay.frameAt(game, start), frame);
    assert.equal(overlay.frameAt(game, start + 0.02), frame);
  }
  assert.equal(overlay.frameAt(game, 900 * 1001 / 30000), -1);
  assert.equal(overlay.frameAt(game, -0.001), -1);
  assert.equal(overlay.frameAt(game, Number.NaN), -1);
  assert.equal(overlay.frameAt(null, 1), -1);
});

test("the trail is the current stretch of one segment, oldest first, at most trail_length long", () => {
  const game = data();
  const xs = (index) => plain(overlay.trailAt(game, index).map((p) => p[0]));
  assert.deepEqual(xs(0), []);
  assert.deepEqual(xs(2), [905, 915]);
  // Four points at most: 905 drops off the start.
  assert.deepEqual(xs(5), [915, 925, 935, 945]);
  // A new segment starts a new trail; a frame without a position ends it.
  assert.deepEqual(xs(6), [100]);
  assert.deepEqual(xs(7), []);
});

test("bounce calls show from their own frame for marker_duration_s", () => {
  const game = data({ frame_count: 60, players: [], balls: [], trail: [] });
  const calls = (index) => plain(overlay.bouncesAt(game, index).map((call) => call.call));
  assert.deepEqual(calls(2), []);
  assert.deepEqual(calls(3), ["IN"]);
  assert.deepEqual(calls(6), ["IN", "OUT"]);
  assert.deepEqual(calls(33), ["IN", "OUT"]); // 1.1 s: 1.0 s after the first
  assert.deepEqual(calls(34), ["OUT"]);
  assert.deepEqual(calls(37), []);
});

test("a frame draws players, the ball's box, its fading trail and bounce calls, in that order", () => {
  const game = data();
  const kinds = (index) => plain(overlay.commands(game, index).map((c) => `${c.role}:${c.kind}`));
  assert.deepEqual(kinds(0), ["player:rect", "player:rect"]);
  assert.deepEqual(kinds(1), ["ball:rect", "trail:circle"]);
  assert.deepEqual(kinds(4), [
    "trail:circle", "trail:circle", "trail:line", "trail:circle", "trail:circle",
    "bounce:circle", "bounce:text",
  ]);
  const [first, second, , third] = plain(overlay.commands(game, 4));
  const faded = (color, alpha) => plain(overlay.faded(color, alpha));
  // Older points are dimmer: alpha 0.15 + 0.85 * (i + 1) / 4 of the ball's colour.
  assert.deepEqual(first.color, faded(style.colors.ball, 0.15 + 0.85 / 4));
  assert.equal(first.fill, true);
  assert.deepEqual(second.color, faded(style.colors.ball, 0.15 + (0.85 * 2) / 4));
  // An interpolated or coasted position is a hollow orange ring, not joined to its neighbours.
  assert.equal(third.fill, false);
  assert.deepEqual(third.color, faded(style.colors.estimated, 0.15 + (0.85 * 3) / 4));
  const texts = plain(overlay.commands(game, 6)).filter((c) => c.kind === "text");
  assert.deepEqual(texts.map((c) => [c.text, c.color]), [
    ["IN (est.)", style.colors.in],
    ["OUT (est.) ?", style.colors.out],
  ]);
  assert.deepEqual(plain(overlay.commands(game, 8)), []);
  assert.deepEqual(plain(overlay.commands(game, -1)), []);
});

test("the picture sits inside its box as object-fit: contain puts it", () => {
  // A 16:9 video in a phone's 358 x 260 box: bars above and below.
  assert.deepEqual(plain(overlay.contentRect(358, 260, 1920, 1080)), {
    x: 0, y: (260 - 358 * 9 / 16) / 2, width: 358, height: 358 * 9 / 16,
  });
  // Sideways on a phone, taller than wide: bars left and right.
  const pillar = overlay.contentRect(800, 386, 1920, 1080);
  assert.equal(pillar.height, 386);
  assert.ok(Math.abs(pillar.width - 386 * 16 / 9) < 1e-9);
  assert.ok(Math.abs(pillar.x - (800 - pillar.width) / 2) < 1e-9);
  assert.equal(pillar.y, 0);
  assert.equal(overlay.contentRect(0, 100, 1920, 1080), null);
  assert.equal(overlay.contentRect(100, 100, 0, 0), null);
});

test("painting scales video pixels onto the picture, with minimum sizes on small screens", () => {
  const calls = [];
  const ctx = new Proxy({}, {
    get(target, name) {
      if (name in target) return target[name];
      if (name === "measureText") return (text) => ({ width: text.length * 50 });
      return (...args) => calls.push([name, ...args, { lineWidth: target.lineWidth, font: target.font }]);
    },
    set(target, name, value) {
      target[name] = value;
      return true;
    },
  });
  const game = data();
  // Desktop: a 1920 px video shown 960 px wide, so everything at half size.
  overlay.paint(ctx, game, overlay.commands(game, 0), { x: 0, y: 10, width: 960, height: 540 });
  const [, x, y, w, h, { lineWidth }] = calls.find((call) => call[0] === "strokeRect");
  assert.deepEqual([x, y, w, h, lineWidth], [5.25, 20.25, 50, 100, 1.5]);
  // Phone: 384 px wide, a fifth: lines stay 1.25 px rather than 0.6 px.
  calls.length = 0;
  overlay.paint(ctx, game, overlay.commands(game, 4), { x: 0, y: 0, width: 384, height: 216 });
  const strokes = calls.filter((call) => call[0] === "stroke");
  assert.ok(strokes.every((call) => call.at(-1).lineWidth === 1.25));
  const text = calls.find((call) => call[0] === "fillText");
  // 110 px of Hershey text is 22 px at this scale: the 10 px font minimum.
  assert.match(text.at(-1).font, /^600 10\.00px /);
});

// The controller on a page, with stand-ins for the video, canvas, stage and button it attaches to.
function page({ request }) {
  const listeners = { video: {}, stage: {}, button: {}, document: {} };
  const on = (bag) => (type, handler) => {
    (bag[type] ||= []).push(handler);
  };
  const video = {
    videoWidth: 1920,
    videoHeight: 1080,
    currentTime: 0,
    paused: true,
    ended: false,
    frameRequests: 0,
    requestVideoFrameCallback() {
      this.frameRequests += 1;
      return this.frameRequests;
    },
    cancelVideoFrameCallback() {},
    addEventListener: on(listeners.video),
    getBoundingClientRect: () => ({ top: 0, bottom: 540, left: 0, right: 960 }),
  };
  const ctx = new Proxy({}, {
    get: (target, name) => (name in target ? target[name] : name === "measureText" ? () => ({ width: 100 }) : () => {}),
    set: (target, name, value) => {
      target[name] = value;
      return true;
    },
  });
  const canvas = { clientWidth: 960, clientHeight: 540, width: 0, height: 0, hidden: true, dataset: {}, getContext: () => ctx };
  const stage = {
    requests: 0,
    requestFullscreen() {
      this.requests += 1;
      return Promise.resolve();
    },
    classList: { toggle() {}, add() {}, remove() {} },
    addEventListener: on(listeners.stage),
  };
  const button = { hidden: true, title: "", setAttribute() {}, addEventListener: on(listeners.button) };
  const document = {
    fullscreenElement: null,
    exits: 0,
    exitFullscreen() {
      this.exits += 1;
      return Promise.resolve();
    },
    addEventListener: on(listeners.document),
    getElementById: () => null, // nothing to attach to by itself
  };
  const context = {
    document,
    window: { devicePixelRatio: 1, addEventListener() {} },
    VantageAPI: { request },
    setTimeout,
    clearTimeout,
  };
  runInNewContext(source, context);
  const controller = context.VantageOverlay.attach(video, canvas, stage, button);
  const fire = (who, type, event = {}) => (listeners[who][type] || []).forEach((handler) => handler(event));
  return { controller, video, canvas, stage, document, button, fire };
}

test("a failed overlay load is asked for again, and no frame is followed without an overlay", async () => {
  let calls = 0;
  const responses = [
    () => Promise.reject(new Error("offline")),
    () => Promise.resolve({ ...data(), version: 99 }), // a newer server's: not drawable here
    () => Promise.resolve(data()),
  ];
  const site = page({ request: () => responses[calls++]() });
  const url = "/api/sessions/0123456789abcdef0123/overlay";
  await site.controller.show(url);
  assert.equal(calls, 1);
  assert.equal(site.video.frameRequests, 0);
  assert.equal(site.canvas.hidden, true);
  // Reopening the game asks again, until an overlay that can be drawn arrives.
  await site.controller.show(url);
  assert.equal(calls, 2);
  assert.equal(site.video.frameRequests, 0);
  await site.controller.show(url);
  assert.equal(calls, 3);
  assert.equal(site.canvas.hidden, false);
  assert.equal(site.video.frameRequests, 1);
  // Loaded: showing it again draws it without asking.
  await site.controller.show(url);
  assert.equal(calls, 3);
  // Another video (a local file) clears it.
  await site.controller.show(null);
  assert.equal(site.canvas.hidden, true);
});

test("the video going full screen by itself hands full screen to the stage, overlay included", () => {
  const site = page({ request: () => new Promise(() => {}) });
  assert.equal(site.button.hidden, false);
  site.document.fullscreenElement = site.video; // Firefox's own button, or Safari's on a Mac
  site.fire("document", "fullscreenchange");
  assert.equal(site.stage.requests, 1);
  site.document.fullscreenElement = site.stage;
  site.fire("document", "fullscreenchange");
  assert.equal(site.stage.requests, 1);
});

test("a double-click on the picture toggles the stage's full screen, not one on the controls", () => {
  const site = page({ request: () => new Promise(() => {}) });
  let prevented = 0;
  const click = (clientY, target = site.video) => ({
    target,
    clientY,
    preventDefault: () => prevented++,
    stopPropagation() {},
  });
  site.fire("stage", "dblclick", click(300));
  assert.equal(site.stage.requests, 1);
  assert.equal(prevented, 1);
  site.fire("stage", "dblclick", click(520)); // within the controls' band at the bottom
  site.fire("stage", "dblclick", click(300, site.stage)); // not the video itself
  assert.equal(site.stage.requests, 1);
  site.document.fullscreenElement = site.stage;
  site.fire("stage", "dblclick", click(300));
  assert.equal(site.document.exits, 1);
});
