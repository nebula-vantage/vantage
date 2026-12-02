"use strict";

// The detection overlay over a game's video: player and ball boxes, the ball's fading trail and
// bounce calls, drawn live on a canvas over the recording, with its sound, from the run's
// /api/sessions/<id>/overlay data (vantage/live_overlay.py). Analysis used to burn the same
// drawing into annotated.mp4; `commands` reproduces vantage/visualize.py's Overlay.draw frame for
// frame, in video pixels, and the canvas scales it onto the picture.
//
// Sync: requestVideoFrameCallback gives the presentation time of the frame actually on screen,
// so the drawing changes with the picture while playing at any speed, paused, or after a seek.
// Browsers without it fall back to the playback clock, which is often a frame off while playing.
(() => {
  /**
   * The overlay document from /api/sessions/<id>/overlay (vantage/live_overlay.py's
   * overlay_data), in video pixels.
   * @typedef {[number, number, number]} Rgb
   * @typedef {{ time_s: number, call: string, center: number[], label: string, label_at: number[], label_width: number }} BounceCall
   * @typedef {object} OverlayData
   * @property {number} version
   * @property {number} width
   * @property {number} height
   * @property {number} fps
   * @property {number} frame_count
   * @property {{ colors: { player: Rgb, ball: Rgb, estimated: Rgb, in: Rgb, out: Rgb }, stroke: number, point_radius: number, bounce_radius: number, trail_length: number, trail_min_alpha: number, marker_duration_s: number }} style
   * @property {number[][]} players each frame's player boxes, flattened four numbers a box
   * @property {(number[] | null)[]} balls each frame's ball box, if any
   * @property {(number[] | null)[]} trail each frame's ball point: x, y, 1 if observed, segment
   * @property {BounceCall[]} bounces
   * @typedef {{ kind: "rect", role: string, box: number[], color: number[], width: number }
   *   | { kind: "circle", role: string, center: number[], radius: number, color: number[], fill: boolean, width: number }
   *   | { kind: "line", role: string, from: number[], to: number[], color: number[], width: number }
   *   | { kind: "text", role: string, at: number[], text: string, textWidth: number, color: number[], width?: number }} Command
   * @typedef {{ x: number, y: number, width: number, height: number }} Rect
   */

  // Python's round(), which takes halves to the even neighbour: the renderer's sizes and colours.
  /** @param {number} value */
  function pyRound(value) {
    const floor = Math.floor(value);
    const fraction = value - floor;
    if (fraction !== 0.5) return fraction < 0.5 ? floor : floor + 1;
    return floor % 2 === 0 ? floor : floor + 1;
  }

  // The analyzed frame on screen at `seconds`: frame i shows from i / fps. A hundredth of a frame
  // of slack absorbs microsecond rounding in the times browsers report. -1 outside the analysis.
  /** @param {OverlayData | null} data @param {number} seconds */
  function frameAt(data, seconds) {
    if (!data || !Number.isFinite(seconds) || seconds < 0) return -1;
    const index = Math.floor(seconds * data.fps + 0.01);
    return index < data.frame_count ? index : -1;
  }

  // The ball's trail at `index`, oldest first: the last trail_length positions of its current
  // stretch, consecutive frames of one trajectory segment, as Overlay.trail keeps them.
  /** @param {OverlayData} data @param {number} index @returns {number[][]} */
  function trailAt(data, index) {
    const current = data.trail[index];
    if (!current) return [];
    const points = [current];
    for (let i = index - 1; i >= 0 && points.length < data.style.trail_length; i--) {
      const point = data.trail[i];
      if (!point || point[3] !== current[3]) break;
      points.push(point);
    }
    return points.reverse();
  }

  // Bounce calls shown at frame `index`: each for marker_duration_s from its own frame.
  /** @param {OverlayData} data @param {number} index */
  function bouncesAt(data, index) {
    const time = index / data.fps;
    return data.bounces.filter(
      (call) => call.time_s <= time && time - call.time_s <= data.style.marker_duration_s,
    );
  }

  // A colour dimmed toward black, as the renderer fades the trail's older points.
  /** @param {number[]} color @param {number} alpha */
  function faded(color, alpha) {
    return color.map((channel) => pyRound(channel * alpha));
  }

  // Frame `index`'s drawing, in video pixels and in Overlay.draw's order: player boxes, the ball's
  // box, the trail (observed points filled and joined, estimated ones hollow), then bounce calls.
  /** @param {OverlayData} data @param {number} index */
  function commands(data, index) {
    /** @type {Command[]} */
    const out = [];
    if (index < 0 || index >= data.frame_count) return out;
    const { colors, stroke } = data.style;
    const players = data.players[index] || [];
    for (let i = 0; i + 3 < players.length; i += 4) {
      out.push({ kind: "rect", role: "player", box: players.slice(i, i + 4), color: colors.player, width: stroke });
    }
    const ball = data.balls[index];
    if (ball) out.push({ kind: "rect", role: "ball", box: ball, color: colors.ball, width: stroke });
    const points = trailAt(data, index);
    const minimum = data.style.trail_min_alpha;
    points.forEach((point, i) => {
      const observed = point[2] === 1;
      const alpha = minimum + ((1 - minimum) * (i + 1)) / Math.max(1, points.length);
      const color = faded(observed ? colors.ball : colors.estimated, alpha);
      const center = [point[0], point[1]];
      const radius = data.style.point_radius;
      out.push({ kind: "circle", role: "trail", center, radius, color, fill: observed, width: stroke });
      if (i && observed && points[i - 1][2] === 1) {
        const from = [points[i - 1][0], points[i - 1][1]];
        out.push({ kind: "line", role: "trail", from, to: center, color, width: stroke });
      }
    });
    for (const call of bouncesAt(data, index)) {
      const color = call.call === "IN" ? colors.in : colors.out;
      const radius = data.style.bounce_radius;
      out.push({ kind: "circle", role: "bounce", center: call.center, radius, color, fill: false, width: stroke });
      out.push({ kind: "text", role: "bounce", at: call.label_at, text: call.label, textWidth: call.label_width, color });
    }
    return out;
  }

  // Where a video of videoWidth x videoHeight shows inside a box of width x height with
  // object-fit: contain (a <video>'s default): centred, with bars on two sides.
  /** @param {number} width @param {number} height @param {number} videoWidth @param {number} videoHeight @returns {Rect | null} */
  function contentRect(width, height, videoWidth, videoHeight) {
    if (!(width > 0 && height > 0 && videoWidth > 0 && videoHeight > 0)) return null;
    const scale = Math.min(width / videoWidth, height / videoHeight);
    const w = videoWidth * scale;
    const h = videoHeight * scale;
    return { x: (width - w) / 2, y: (height - h) / 2, width: w, height: h };
  }

  // On a phone the video shows at a fifth of its size or less, where the renderer's 3 px lines
  // and text became hairlines and specks. Sizes keep these minimums, in CSS pixels; at desktop
  // sizes they're all larger already, so the drawing is the renderer's, scaled.
  const MINIMUM = { line: 1.25, point: 2, ring: 6, text: 10 };
  const FONT = '"IBM Plex Sans", -apple-system, BlinkMacSystemFont, sans-serif';

  // Draws one frame's commands onto a 2D context whose units are CSS pixels; `rect` is where the
  // picture sits (contentRect) and `data.width` its width in video pixels.
  /** @param {CanvasRenderingContext2D} ctx @param {OverlayData} data @param {Command[]} list @param {Rect} rect */
  function paint(ctx, data, list, rect) {
    const k = rect.width / data.width;
    const x = (/** @type {number} */ value) => rect.x + (value + 0.5) * k;
    const y = (/** @type {number} */ value) => rect.y + (value + 0.5) * k;
    const rgb = (/** @type {number[]} */ color) => `rgb(${color[0]}, ${color[1]}, ${color[2]})`;
    ctx.lineJoin = "miter";
    for (const item of list) {
      const color = rgb(item.color);
      ctx.lineWidth = Math.max(MINIMUM.line, (item.width || 1) * k);
      if (item.kind === "rect") {
        const [x1, y1, x2, y2] = item.box;
        ctx.strokeStyle = color;
        ctx.strokeRect(x(x1), y(y1), (x2 - x1) * k, (y2 - y1) * k);
      } else if (item.kind === "circle") {
        const floor = item.role === "bounce" ? MINIMUM.ring : MINIMUM.point;
        ctx.beginPath();
        ctx.arc(x(item.center[0]), y(item.center[1]), Math.max(floor, item.radius * k), 0, Math.PI * 2);
        if (item.fill) {
          ctx.fillStyle = color;
          ctx.fill();
        } else {
          ctx.strokeStyle = color;
          ctx.stroke();
        }
      } else if (item.kind === "line") {
        ctx.beginPath();
        ctx.lineCap = "round";
        ctx.moveTo(x(item.from[0]), y(item.from[1]));
        ctx.lineTo(x(item.to[0]), y(item.to[1]));
        ctx.strokeStyle = color;
        ctx.stroke();
        ctx.lineCap = "butt";
      } else if (item.kind === "text") {
        // Sized to take the room the renderer's Hershey font did, from its bottom-left origin.
        ctx.font = `600 100px ${FONT}`;
        const natural = ctx.measureText(item.text).width || 1;
        const size = Math.max(MINIMUM.text, (100 * item.textWidth * k) / natural);
        ctx.font = `600 ${size.toFixed(2)}px ${FONT}`;
        ctx.textBaseline = "alphabetic";
        ctx.fillStyle = color;
        ctx.fillText(item.text, x(item.at[0]), y(item.at[1]));
      }
    }
  }

  // --- On the page: the game video, its canvas and the full-screen button -------------------

  /**
   * @param {HTMLVideoElement} video @param {HTMLCanvasElement} canvas
   * @param {HTMLElement} stage @param {HTMLButtonElement} fullscreenButton
   */
  function attach(video, canvas, stage, fullscreenButton) {
    /** @type {{ url: string | null, data: OverlayData | null, generation: number, frameHandle: number, rafHandle: number, drawn: string, presented: number | null, presentedClock: number | null }} */
    const overlay = {
      url: null,
      data: null,
      generation: 0,
      frameHandle: 0,
      rafHandle: 0,
      drawn: "",
      // The frame on screen as its frame callback reported it, and the clock then.
      presented: null,
      presentedClock: null,
    };
    const followsFrames = typeof video.requestVideoFrameCallback === "function";

    function size() {
      const dpr = window.devicePixelRatio || 1;
      const width = canvas.clientWidth;
      const height = canvas.clientHeight;
      const pixels = [Math.round(width * dpr), Math.round(height * dpr)];
      if (canvas.width !== pixels[0] || canvas.height !== pixels[1]) {
        [canvas.width, canvas.height] = pixels;
        overlay.drawn = "";
      }
      return { width, height, dpr };
    }

    // A video whose shape isn't the analysis's isn't the analyzed recording: draw nothing on it.
    /** @param {OverlayData} data */
    function matches(data) {
      if (!video.videoWidth || !video.videoHeight) return false;
      return Math.abs(video.videoWidth / video.videoHeight - data.width / data.height) < 0.01;
    }

    /** @param {number} seconds */
    function draw(seconds) {
      const data = overlay.data;
      const { width, height, dpr } = size();
      const index = data && matches(data) ? frameAt(data, seconds) : -1;
      const key = `${index}:${width}x${height}@${dpr}`;
      if (key === overlay.drawn) return;
      overlay.drawn = key;
      // The analyzed frame drawn, for checking the sync against the picture (-1: none).
      canvas.dataset.frame = String(index);
      const ctx = canvas.getContext("2d");
      if (!ctx) return;
      ctx.setTransform(1, 0, 0, 1, 0, 0);
      ctx.clearRect(0, 0, canvas.width, canvas.height);
      if (index < 0 || !data) return;
      const rect = contentRect(width, height, video.videoWidth, video.videoHeight);
      if (!rect) return;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      paint(ctx, data, commands(data, index), rect);
    }

    /** @param {DOMHighResTimeStamp} _now @param {VideoFrameCallbackMetadata} metadata */
    function onFrame(_now, metadata) {
      overlay.frameHandle = 0;
      overlay.presented = metadata.mediaTime;
      overlay.presentedClock = video.currentTime;
      draw(metadata.mediaTime);
      follow();
    }

    function onAnimationFrame() {
      overlay.rafHandle = 0;
      draw(video.currentTime);
      follow();
    }

    // Draw each new frame as it reaches the screen, while there's an overlay to draw.
    function follow() {
      if (!overlay.data) return;
      if (followsFrames) {
        if (!overlay.frameHandle) overlay.frameHandle = video.requestVideoFrameCallback(onFrame);
      } else if (!overlay.rafHandle && !video.paused && !video.ended) {
        overlay.rafHandle = requestAnimationFrame(onAnimationFrame);
      }
    }

    function stop() {
      if (overlay.frameHandle) video.cancelVideoFrameCallback(overlay.frameHandle);
      if (overlay.rafHandle) cancelAnimationFrame(overlay.rafHandle);
      overlay.frameHandle = 0;
      overlay.rafHandle = 0;
    }

    // Draw now, for what changed without a new frame: the layout, the overlay's data, a pause.
    // While playing, the next frame's callback draws within a frame; the playback clock can be a
    // frame off what's on screen, so it's only used paused, when the last frame callback isn't
    // for the current time (a seek whose frame hasn't come yet), or where callbacks don't exist.
    function redraw() {
      if (!followsFrames) draw(video.currentTime);
      else if (video.paused || video.ended) {
        const frame = 0.5 / (overlay.data?.fps || 30);
        const { presented, presentedClock } = overlay;
        const current = presented !== null && presentedClock !== null && Math.abs(video.currentTime - presentedClock) < frame;
        draw(current ? presented : video.currentTime);
      }
      follow();
    }

    function clear() {
      overlay.generation += 1;
      overlay.url = null;
      overlay.data = null;
      stop();
      overlay.drawn = "";
      draw(0);
      canvas.hidden = true;
    }

    /** @param {string | null} url */
    async function show(url) {
      // This game's overlay, drawn or on its way: nothing to ask for again.
      if (url && url === overlay.url) return redraw();
      clear();
      if (!url) return;
      overlay.url = url;
      const generation = overlay.generation;
      try {
        const data = await globalThis.VantageAPI.request(url, undefined, { timeoutMs: 60_000 });
        if (generation !== overlay.generation) return;
        if (data?.version !== 1 || !(data.fps > 0) || !Array.isArray(data.players)) {
          throw new Error("An overlay this page can't draw.");
        }
        overlay.data = data;
        canvas.hidden = false;
        overlay.drawn = "";
        redraw();
      } catch {
        // The recording still plays, without boxes; nothing else on the page depends on them.
        // Forgetting the address lets showing this game again (reopening it) ask once more.
        if (generation === overlay.generation) overlay.url = null;
      }
    }

    // Seeking while paused presents one new frame, which the frame callback catches; these cover
    // the fallback and the moments a frame callback doesn't come: layout changes, a new source.
    for (const type of ["seeked", "loadeddata", "resize", "play", "pause", "ratechange"]) {
      video.addEventListener(type, redraw);
    }
    video.addEventListener("emptied", () => {
      overlay.presented = null;
      overlay.drawn = "";
      draw(-1);
    });
    if (typeof ResizeObserver === "function") new ResizeObserver(redraw).observe(canvas);
    window.addEventListener("resize", redraw);

    // Full screen shows the stage, so the overlay comes along: the video element alone would go
    // full screen without it. The iPhone, which only puts a video full screen, keeps its own.
    const element = (/** @type {Document} */ doc) => doc.fullscreenElement || doc.webkitFullscreenElement || null;
    const canFullscreen = Boolean(stage.requestFullscreen || stage.webkitRequestFullscreen);
    fullscreenButton.hidden = !canFullscreen;
    // With this button there, the browser's own (disabled by controlslist) is hidden.
    stage.classList.toggle("has-fullscreen", canFullscreen);
    // Either may be refused (a browser setting, a page in a frame): the video stays as it is.
    /** @param {Element | Document} target @param {(() => unknown) | undefined} method */
    function change(target, method) {
      try {
        if (method) Promise.resolve(method.call(target)).catch(() => {});
      } catch {
        // As above.
      }
    }
    const enter = () => change(stage, stage.requestFullscreen || stage.webkitRequestFullscreen);
    const leave = () => change(document, document.exitFullscreen || document.webkitExitFullscreen);
    const toggle = () => (element(document) === stage ? leave() : enter());
    function syncFullscreen() {
      // Where the browser's own full-screen button can't be hidden (Firefox, Safari on a Mac),
      // it puts the video element itself full screen, leaving the overlay behind. The stage asks
      // to take over, which a browser may refuse, the click having been used up by the video's
      // own request (Chrome does): then the video stays full screen alone, as before.
      if (canFullscreen && element(document) === video) enter();
      const active = element(document) === stage;
      fullscreenButton.setAttribute("aria-label", active ? "Exit full screen" : "Full screen");
      fullscreenButton.title = active ? "Exit full screen (Esc)" : "Full screen";
      stage.classList.toggle("is-fullscreen", active);
      overlay.drawn = "";
      redraw();
    }
    fullscreenButton.addEventListener("click", toggle);
    // A double-click on the picture toggles full screen, the stage's, as browsers do a bare
    // video's: caught on the way down, before the video's own handling (Firefox's) puts the video
    // alone full screen. The bottom band, where the video's controls are, is left to them.
    const CONTROLS_BAND = 56;
    stage.addEventListener(
      "dblclick",
      (event) => {
        if (!canFullscreen || event.target !== video) return;
        if (event.clientY > video.getBoundingClientRect().bottom - CONTROLS_BAND) return;
        event.preventDefault();
        event.stopPropagation();
        toggle();
      },
      true,
    );
    document.addEventListener("fullscreenchange", syncFullscreen);
    document.addEventListener("webkitfullscreenchange", syncFullscreen);

    // The button fades out with the browser's own controls: shown while paused, on pointer
    // movement and keyboard focus, hidden after a few still seconds of playback.
    let idleTimer = 0;
    function wake() {
      stage.classList.remove("is-idle");
      clearTimeout(idleTimer);
      idleTimer = setTimeout(() => {
        if (!video.paused) stage.classList.add("is-idle");
      }, 2500);
    }
    for (const type of ["pointermove", "pointerdown", "focusin"]) stage.addEventListener(type, wake);
    video.addEventListener("play", wake);
    video.addEventListener("pause", wake);

    return { show, clear, redraw };
  }

  const api = { pyRound, frameAt, trailAt, bouncesAt, faded, commands, contentRect, paint, attach };
  if (typeof document !== "undefined") {
    const parts = ["session-video", "video-overlay", "video-stage", "video-fullscreen"].map((id) =>
      document.getElementById(id),
    );
    const [video, canvas, stage, button] = parts;
    if (video && canvas && stage && button) {
      Object.assign(api, attach(
        /** @type {HTMLVideoElement} */ (video), /** @type {HTMLCanvasElement} */ (canvas), stage,
        /** @type {HTMLButtonElement} */ (button),
      ));
    }
  }
  globalThis.VantageOverlay = Object.freeze(api);
})();
