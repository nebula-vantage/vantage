const directions = [
  { id: 'camera', name: 'Camera', number: '01', tag: 'RECOMMENDED', tone: 'THE FAMILIAR ONE',
    description: 'Start with the Apple Camera pattern: a steady viewfinder, a red shutter and just the controls you need. Court marking opens as a separate, video-first editor.',
    notes: [['01 / VIEWFINDER', 'Tracking lives on top of the image. Switching it off never resizes the preview.'], ['02 / ROTATION', 'The shutter moves to a thumb rail in landscape. The whole recorded frame stays visible.'], ['03 / EDITOR', 'Scrub to a clear frame, then place four corner pins directly on the video.']] },
  { id: 'monitor', name: 'Match Monitor', number: '02', tag: 'TRIPOD MODE', tone: 'THE AT-A-GLANCE ONE',
    description: 'Give a dedicated operator a separate status panel for tracking and capture. In the editor, show keyframes so it’s clear where the camera angle changed.',
    notes: [['01 / VIEWFINDER', 'A reserved status panel sits outside the image, so tracking can be checked from a distance.'], ['02 / ROTATION', 'Portrait stacks the monitor. Landscape moves it beside the image without taking over the viewfinder.'], ['03 / EDITOR', 'Save another set of corners when the camera moves. On the timeline, diamonds mark the saved frames.']] },
  { id: 'clean', name: 'Clean Take', number: '03', tag: 'LOW DISTRACTION', tone: 'THE SET-AND-FORGET ONE',
    description: 'Keep tracking graphics out of the finder altogether. After recording, a light editing workspace puts finding a clear frame and marking it ahead of live feedback.',
    notes: [['01 / VIEWFINDER', 'Even with live tracking on, the picture stays clean. The tracking switch is outside the frame.'], ['02 / ROTATION', 'The camera stays dark in both orientations. The light editor makes it clear you’re reviewing, not recording.'], ['03 / EDITOR', 'Start on the timeline. Pick a frame where all four corners are visible, then tap to mark them.']] },
];
const iconPaths = {
  grid: '<rect x="3" y="3" width="18" height="18" rx="3"/><path d="M9 3v18m6-18v18M3 9h18M3 15h18"/>',
  crop: '<path d="M8 4H4v4m12-4h4v4M4 16v4h4m12-4v4h-4"/><circle cx="12" cy="12" r="2"/>',
  back: '<path d="m14 6-6 6 6 6"/>',
  check: '<path d="m5 12 4 4L19 6"/>',
  minus: '<path d="M6 12h12"/>',
  plus: '<path d="M6 12h12m-6-6v12"/>',
  hand: '<path d="M8 12V6a1.5 1.5 0 0 1 3 0v4-6a1.5 1.5 0 0 1 3 0v6-4a1.5 1.5 0 0 1 3 0v5-2a1.5 1.5 0 0 1 3 0v5a7 7 0 0 1-7 7h-1a5 5 0 0 1-4-2l-4-6a1.6 1.6 0 0 1 2.5-2Z"/>',
};
const icon = (name) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${iconPaths[name]}</svg>`;
const image = () => '<img class="court-image" src="court.svg" alt="" draggable="false">';
const capture = (d, wide) => `<div class="screen capture ${d.id} ${wide ? 'wide' : 'upright'}" aria-label="${wide ? 'Landscape' : 'Portrait'} recording mockup">
  <div class="camera-head"><span class="camera-name">${d.id === 'monitor' ? 'MATCH CAM' : 'VIDEO'}</span><span class="timer" aria-label="Recording time">00:00:00</span><button class="format" type="button" aria-label="Toggle composition grid" aria-pressed="false">${icon('grid')}</button></div>
  <div class="finder">
    <div class="finder-image">${image()}
      <svg class="detection" viewBox="0 0 1080 608" aria-hidden="true"><g fill="none" stroke="#a5f9db" stroke-width="2.8"><rect x="393" y="310" width="119" height="114" rx="9"/><rect x="584" y="180" width="73" height="75" rx="7"/><circle cx="561" cy="324" r="12"/></g><path d="m519 330 19-12 23 6" fill="none" stroke="#e8fda7" stroke-width="2.7" stroke-linecap="round"/><g fill="#a5f9db"><path d="M393 302h41v8h-41zM584 172h39v8h-39z"/></g></svg>
      <div class="grid" hidden></div>
    </div>
  </div>
  <div class="controls-rail">
    ${d.id === 'monitor' ? '<div class="signal-card"><span class="signal-label"><i></i> TRACKING ACTIVE</span><b class="track-metrics">2 players <span>·</span> Ball visible</b></div>' : ''}
    <button type="button" class="tracking" aria-pressed="true" aria-label="Live tracking">${icon('crop')}<span>Tracking <b>on</b></span></button>
    <button type="button" class="shutter" aria-pressed="${wide}" aria-label="${wide ? 'Stop recording' : 'Record'}"><span></span></button>
    <span class="rail-caption">${wide ? 'Stop' : 'Record'}</span>
    <span class="capture-spec">1080P <i></i> 60 FPS</span>
  </div>
  <div class="home-indicator" aria-hidden="true"></div>
</div>`;
const editor = (d, wide) => `<div class="screen editor ${d.id} ${wide ? 'wide' : 'upright'}" aria-label="${wide ? 'Landscape' : 'Portrait'} court marking mockup">
  <div class="editor-head"><span class="section-num">${icon('crop')}</span><b>Mark court</b><span class="source-tag">${d.id === 'clean' ? 'REVIEW' : 'PAUSED'}</span></div>
  <div class="mark-stage"><div class="canvas" tabindex="0" aria-label="Video frame. Use arrow keys to move the cursor and Enter to place a corner. Click or drag to edit with a pointer.">
    <div class="artwork">${image()}<svg class="pins" preserveAspectRatio="none" viewBox="0 0 1080 608" aria-hidden="true"></svg></div>
    <svg class="loupe" viewBox="0 0 80 80" aria-hidden="true"><image href="court.svg" width="1080" height="608"/><path d="M33 40h14m-7-7v14" stroke="#ffaf77" stroke-width="1.75"/></svg>
  </div></div>
  <div class="mark-guide"><span class="guide-kicker"><span class="guide-title">${d.id === 'clean' ? '02 / MARK THE LINES' : 'PLACE CORNERS'}</span><b class="count"></b></span>
    <strong class="step" aria-live="polite"></strong><span class="step-help"></span>
    <div class="steps" aria-label="Corner order">${[1, 2, 3, 4].map((n) => `<span>${n}</span>`).join('')}</div>
    <div class="zoom-tools"><button type="button" class="zoom-out" aria-label="Zoom out">${icon('minus')}</button><button type="button" class="zoom-reset" aria-label="Reset zoom">1×</button><button type="button" class="zoom-in" aria-label="Zoom in">${icon('plus')}</button><button type="button" class="pan" aria-label="Pan video" aria-pressed="false">${icon('hand')}</button></div>
  </div>
  <div class="timeline"><div class="timeline-label"><strong>${d.id === 'clean' ? '01 / FIND A CLEAR FRAME' : d.id === 'monitor' ? 'FRAMES / KEYFRAMES' : 'CHOOSE FRAME'}</strong><output></output></div>
    <div class="filmstrip">${[0, 1, 2, 3, 4].map((n) => `<span style="--tile:${n}">${image()}</span>`).join('')}<div class="anchors"></div><div class="playhead"></div><input type="range" aria-label="Scrub video" min="0" max="60" value="${wide ? 42 : 18}"></div>
    <div class="timeline-foot"><span>0:00</span><span>1:00</span></div>
  </div>
  <div class="mark-actions"><button class="undo" type="button">Undo</button><button class="save" type="button">${d.id === 'monitor' ? 'Save keyframe' : 'Save corners'}</button></div>
  <div class="home-indicator" aria-hidden="true"></div>
</div>`;
const label = (code, title, subtitle) => `<div class="screen-label"><span>${code}</span><b>${title}</b><small>${subtitle}</small></div>`;
const board = (d) => `<article class="board" id="${d.id}">
  <div class="board-mast"><span>VANTAGE / CAPTURE STUDIES</span><span>${d.tone} <b>${d.number} / 03</b></span></div>
  <header class="board-head"><div><div class="board-tag">${d.tag}</div><h2>${d.name}</h2></div><p>${d.description}</p></header>
  <div class="mockups"><div class="portraits">
    <div class="mockup">${label('P1', 'Live recording', 'Portrait')}${capture(d, false)}</div>
    <div class="mockup">${label('P2', 'Mark court', 'Portrait')}${editor(d, false)}</div>
  </div><div class="landscapes">
    <div class="mockup">${label('L1', 'Live recording', 'Landscape')}${capture(d, true)}</div>
    <div class="mockup">${label('L2', 'Mark court', 'Landscape')}${editor(d, true)}</div>
  </div></div>
  <div class="board-notes">${d.notes.map(([heading, note]) => `<div><h3>${heading}</h3><p>${note}</p></div>`).join('')}</div>
  <div class="board-foot"><span>VANTAGE DESIGN / iPHONE</span><span>ILLUSTRATED FOOTAGE · DESIGN PROTOTYPE</span></div>
</article>`;
document.querySelector('#boards').innerHTML = directions.map(board).join('');
if (directions.some((d) => `#${d.id}` === location.hash)) {
  window.addEventListener('load', () => document.getElementById(location.hash.slice(1))?.scrollIntoView(), { once: true });
}

const pad = (n) => String(n).padStart(2, '0');
const clock = (s) => `${Math.floor(s / 60)}:${pad(s % 60)}`;
const clamp = (value, min, max) => Math.max(min, Math.min(max, value));
const $ = (screen, name) => screen.querySelector(name);
for (const screen of document.querySelectorAll('.capture')) {
  const toggle = $(screen, '.tracking'), shutter = $(screen, '.shutter'), timer = $(screen, '.timer');
  let recording = screen.classList.contains('wide'), seconds = recording ? 24 : 0, start = null;
  function showRecording() {
    screen.classList.toggle('recording', recording);
    shutter.setAttribute('aria-pressed', recording);
    shutter.setAttribute('aria-label', recording ? 'Stop recording' : 'Record');
    $(screen, '.rail-caption').textContent = recording ? 'Stop' : seconds ? 'Record again' : 'Record';
    timer.textContent = `00:${pad(Math.floor(seconds / 60))}:${pad(seconds % 60)}`;
  }
  showRecording();
  toggle.onclick = () => {
    const on = toggle.getAttribute('aria-pressed') === 'false';
    toggle.setAttribute('aria-pressed', on);
    $(toggle, 'b').textContent = on ? 'on' : 'off';
    screen.classList.toggle('tracking-off', !on);
    const signal = $(screen, '.signal-card');
    if (signal) {
      $(signal, '.signal-label').innerHTML = `<i></i> TRACKING ${on ? 'ACTIVE' : 'OFF'}`;
      $(signal, '.track-metrics').innerHTML = on ? '2 players <span>·</span> Ball visible' : 'No live detections';
    }
  };
  $(screen, '.format').onclick = (e) => {
    const grid = $(screen, '.grid');
    grid.hidden = !grid.hidden;
    e.currentTarget.setAttribute('aria-pressed', !grid.hidden);
  };
  shutter.onclick = () => {
    if (recording && start !== null) seconds = Math.floor((Date.now() - start) / 1000);
    recording = !recording;
    if (recording) { start = Date.now(); seconds = 0; }
    showRecording();
  };
  setInterval(() => {
    if (!recording || start === null) return;
    seconds = Math.floor((Date.now() - start) / 1000);
    showRecording();
  }, 250);
}

const W = 1080, H = 608;
const corners = [[233, 484], [865, 464], [708, 189], [425, 194]];
const names = ['Near left', 'Near right', 'Far right', 'Far left'];
// Shift the illustration inside a fixed-size output frame, simulating camera movement.
function frameLook(time) {
  const phase = Math.floor(time / 12);
  return { scale: 1.23, x: [0, -68, 61, 108, -122, -35][phase], y: [0, 9, -16, -30, 28, 2][phase] };
}
function cross(a, b, c) { return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]); }
function valid(points) {
  if (points.length !== 4) return false;
  const turns = points.map((p, i) => cross(p, points[(i + 1) % 4], points[(i + 2) % 4]));
  return turns.every((n) => n > 300) || turns.every((n) => n < -300);
}
for (const screen of document.querySelectorAll('.editor')) {
  const timeline = $(screen, 'input'), canvas = $(screen, '.canvas'), artwork = $(screen, '.artwork');
  const pins = $(screen, '.pins'), loupe = $(screen, '.loupe'), pic = $(artwork, 'img');
  const save = $(screen, '.save'), undo = $(screen, '.undo'), pan = $(screen, '.pan');
  const saved = new Map(), drafts = new Map(), history = new Map();
  let time = +timeline.value, zoom = 1, offset = [0, 0], drag = null, panning = false, aim = null;
  function example(t) {
    const { scale, x, y } = frameLook(t);
    return corners.map(([px, py]) => [(px - W / 2) * scale + W / 2 + x, (py - H / 2) * scale + H / 2 + y]);
  }
  const copy = (list) => list.map((p) => [...p]);
  let points = example(time).slice(0, screen.classList.contains('wide') ? 3 : 2);
  history.set(time, points.map((_, i) => copy(points.slice(0, i))));
  if (screen.matches('.monitor.wide')) saved.set(18, example(18));
  function remember() {
    if (!history.has(time)) history.set(time, []);
    history.get(time).push(copy(points));
  }
  function render() {
    const look = frameLook(time), stored = saved.get(time);
    const isSaved = stored && JSON.stringify(stored) === JSON.stringify(points);
    const invalid = points.length === 4 && !valid(points);
    const next = points.length;
    pic.style.transform = `translate(${look.x / W * 100}%,${look.y / H * 100}%) scale(${look.scale})`;
    artwork.style.transform = `translate(${offset[0]}%,${offset[1]}%) scale(${zoom})`;
    $(screen, '.count').textContent = `${next}/4`;
    $(screen, '.step').textContent = invalid ? 'Check the outline' : next < 4 ? `${next + 1}. ${names[next]} corner` : isSaved ? 'Frame saved' : 'Review the outline';
    $(screen, '.step-help').textContent = invalid ? 'Drag the pins so the outer lines don’t cross.' : next === 0 ? 'Tap the outer line nearest you.' : next < 4 ? 'Tap the outer line intersection.' : isSaved ? 'Scrub to mark another camera angle.' : 'Drag any pin to adjust it.';
    [...screen.querySelectorAll('.steps span')].forEach((el, i) => { el.dataset.state = i < next ? 'done' : i === next ? 'current' : ''; });
    $(screen, 'output').textContent = clock(time);
    $(screen, '.playhead').style.left = `${100 * time / 60}%`;
    timeline.setAttribute('aria-valuetext', `${time} seconds`);
    save.disabled = !valid(points) || isSaved;
    save.textContent = isSaved ? 'Saved' : screen.classList.contains('monitor') ? 'Save keyframe' : 'Save corners';
    undo.disabled = !history.get(time)?.length;
    $(screen, '.zoom-reset').textContent = `${zoom.toFixed(zoom % 1 ? 1 : 0)}×`;
    $(screen, '.zoom-out').disabled = zoom === 1;
    $(screen, '.zoom-in').disabled = zoom === 3;
    pan.disabled = zoom === 1;
    canvas.classList.toggle('panning', panning);
    pan.setAttribute('aria-pressed', panning);
    pins.classList.toggle('invalid', invalid);
    pins.innerHTML = (next > 1 ? `<${next === 4 ? 'polygon' : 'polyline'} points="${points.map((p) => p.join(',')).join(' ')}"/>` : '') +
      points.map(([x,y], i) => `<g transform="translate(${x} ${y}) scale(${1 / zoom})" class="${i === drag?.index ? 'selected' : ''}"><circle r="24"/><text y="1">${i + 1}</text></g>`).join('') +
      (aim ? `<circle class="aim" cx="${aim[0]}" cy="${aim[1]}" r="${14 / zoom}"/>` : '');
    $(screen, '.anchors').innerHTML = [...saved.keys()].map((s) => `<i style="left:${100 * s / 60}%"></i>`).join('');
  }
  function setZoom(value) {
    zoom = value;
    const limit = (zoom - 1) * 50;
    offset = offset.map((v) => clamp(v, -limit, limit));
    if (zoom === 1) panning = false;
    render();
  }
  $(screen, '.zoom-in').onclick = () => setZoom(clamp(zoom + 0.5, 1, 3));
  $(screen, '.zoom-out').onclick = () => setZoom(clamp(zoom - 0.5, 1, 3));
  $(screen, '.zoom-reset').onclick = () => setZoom(1);
  pan.onclick = () => { panning = !panning; render(); };
  timeline.oninput = () => {
    drafts.set(time, copy(points));
    time = +timeline.value;
    points = copy(drafts.get(time) || saved.get(time) || []);
    aim = null;
    setZoom(1);
  };
  undo.onclick = () => { points = history.get(time).pop(); render(); };
  save.onclick = () => {
    if (!valid(points)) return;
    saved.set(time, copy(points));
    render();
  };
  function locate(e) {
    const r = artwork.getBoundingClientRect();
    return [clamp((e.clientX - r.left) / r.width * W, 0, W), clamp((e.clientY - r.top) / r.height * H, 0, H)];
  }
  function place(e) {
    const point = locate(e);
    points[drag.index] = point;
    const look = frameLook(time);
    const x = (point[0] - W / 2 - look.x) / look.scale + W / 2;
    const y = (point[1] - H / 2 - look.y) / look.scale + H / 2;
    $(loupe, 'image').setAttribute('transform', `translate(${40 - x * .9} ${40 - y * .9}) scale(.9)`);
    const r = canvas.getBoundingClientRect();
    loupe.style.left = e.clientX - r.left < r.width / 2 ? 'auto' : '7px';
    loupe.style.right = e.clientX - r.left < r.width / 2 ? '7px' : 'auto';
    loupe.classList.add('visible');
    render();
  }
  canvas.onpointerdown = (e) => {
    if (drag || e.button !== 0) return;
    aim = null;
    if (panning) {
      drag = { id: e.pointerId, origin: [e.clientX, e.clientY], offset: [...offset] };
    } else {
      const [x, y] = locate(e);
      const r = artwork.getBoundingClientRect();
      let index = points.findIndex(([px, py]) => Math.hypot((px - x) / W * r.width, (py - y) / H * r.height) < 13);
      if (index < 0 && points.length < 4) index = points.length;
      if (index < 0) return;
      remember();
      drag = { id: e.pointerId, index };
      place(e);
    }
    canvas.setPointerCapture(e.pointerId);
  };
  canvas.onpointermove = (e) => {
    if (!drag || drag.id !== e.pointerId) return;
    if (drag.index !== undefined) return place(e);
    const r = canvas.getBoundingClientRect();
    const limit = (zoom - 1) * 50;
    offset = [e.clientX, e.clientY].map((v, axis) => clamp(drag.offset[axis] + 100 * (v - drag.origin[axis]) / [r.width, r.height][axis], -limit, limit));
    render();
  };
  canvas.onlostpointercapture = () => { drag = null; loupe.classList.remove('visible'); render(); };
  canvas.onkeydown = (e) => {
    if (!['ArrowLeft','ArrowRight','ArrowUp','ArrowDown','Enter'].includes(e.key)) return;
    e.preventDefault();
    aim ??= [W / 2, H / 2];
    const step = e.shiftKey ? 2 : 18;
    const delta = { ArrowLeft: [-step,0], ArrowRight: [step,0], ArrowUp: [0,-step], ArrowDown: [0,step] }[e.key];
    if (delta) aim = aim.map((v,i) => clamp(v + delta[i], 0, [W,H][i]));
    else if (points.length < 4) { remember(); points.push([...aim]); }
    render();
  };
  canvas.onblur = () => { aim = null; render(); };
  render();
}
