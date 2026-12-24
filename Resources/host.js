/* Joins the animation code from the web page (page/js, unchanged) to the Mac app.
 *
 * The rig draws on a canvas. There is no canvas here: `rec` takes the same calls and writes them down as numbers in a Float64Array,
 * which Canvas.swift replays with Core Graphics. World coordinates are points, y down, from the top left of all screens together.
 */
(function (g) {
  'use strict';
  // ---------------------------------------------------------------- the recorder. Codes: see Canvas.swift
  const CAPS = { butt: 0, round: 1, square: 2 }, JOINS = { miter: 0, round: 1, bevel: 2 };
  let buf = new Float64Array(1 << 15), n = 0, m = [1, 0, 0, 1, 0, 0], stack = [];
  let fill = '', stroke = '', width = 1, cap = 'butt', join = 'miter', alpha = 1;
  function put(...v) {
    if (n + v.length > buf.length) { const b = new Float64Array(buf.length * 2); b.set(buf); buf = b; }
    for (let i = 0; i < v.length; i++) buf[n++] = v[i];
  }
  const known = new Map();
  function colour(s) {
    let c = known.get(s); if (c) return c;
    if (s[0] === '#') { const h = s.length === 4 ? s.slice(1).replace(/./g, '$&$&') : s.slice(1); c = [0, 2, 4].map((i) => parseInt(h.slice(i, i + 2), 16) / 255).concat(1); }
    else { const v = (s.match(/[\d.]+(e-?\d+)?/g) || []).map(Number); c = [v[0] / 255, v[1] / 255, v[2] / 255, v.length > 3 ? v[3] : 1]; }
    if (c.some((v) => !isFinite(v))) throw new Error('colour not understood: ' + s);
    if (known.size > 400) known.clear();
    known.set(s, c); return c;
  }
  const times = (a, b, c, d, e, f) => { const q = m; m = [q[0] * a + q[2] * b, q[1] * a + q[3] * b, q[0] * c + q[2] * d, q[1] * c + q[3] * d, q[0] * e + q[2] * f + q[4], q[1] * e + q[3] * f + q[5]]; put(2, a, b, c, d, e, f); };
  const rec = {
    save() { stack.push([m, fill, stroke, width, cap, join, alpha]); put(0); },
    restore() { if (!stack.length) return; [m, fill, stroke, width, cap, join, alpha] = stack.pop(); put(1); },
    transform: times,
    translate(x, y) { times(1, 0, 0, 1, x, y); },
    scale(x, y) { times(x, 0, 0, y, 0, 0); },
    rotate(a) { const c = Math.cos(a), s = Math.sin(a); times(c, s, -s, c, 0, 0); },
    getTransform() { return { a: m[0], b: m[1], c: m[2], d: m[3], e: m[4], f: m[5] }; },
    beginPath() { put(3); }, closePath() { put(4); },
    moveTo(x, y) { put(5, x, y); }, lineTo(x, y) { put(6, x, y); },
    quadraticCurveTo(a, b, x, y) { put(7, a, b, x, y); }, bezierCurveTo(a, b, c, d, x, y) { put(8, a, b, c, d, x, y); },
    arc(x, y, r, a, b, back) { put(9, x, y, r, a, b, back ? 1 : 0); },
    fill() { put(10); }, stroke() { put(11); }, clip() { put(12); },
    get fillStyle() { return fill; }, set fillStyle(v) { fill = v; put(13, ...colour(v)); },
    get strokeStyle() { return stroke; }, set strokeStyle(v) { stroke = v; put(14, ...colour(v)); },
    get lineWidth() { return width; }, set lineWidth(v) { width = v; put(15, v); },
    get lineCap() { return cap; }, set lineCap(v) { cap = v; put(16, CAPS[v]); },
    get lineJoin() { return join; }, set lineJoin(v) { join = v; put(17, JOINS[v]); },
    get globalAlpha() { return alpha; }, set globalAlpha(v) { if (v >= 0 && v <= 1) { alpha = v; put(18, v); } },   // a canvas ignores anything else
  };
  function begin(density) { // a clean sheet; the density only tells the rig how fine to draw, Canvas.swift applies it
    n = 0; stack = []; m = [density, 0, 0, density, 0, 0]; fill = stroke = '#000000'; width = 1; cap = 'butt'; join = 'miter'; alpha = 1;
  }

  // ---------------------------------------------------------------- the cat
  const STATES = ['idle', 'walk', 'run', 'sit', 'lieDown', 'sleep', 'wake', 'pawLeft', 'pawRight', 'pawBoth', 'stretch', 'meow', 'roll', 'purr360', 'spinFall', 'loading'];
  const HERO = -Math.PI / 4;
  const out = new Float64Array(8);
  let cat = null, size = 1, view = null;
  const fit = () => size * (CatRig.ANIMALS[CatRig.animal].scale || 1);

  g.Host = {
    STATES, out, get buffer() { return buf; },
    animals: () => Object.entries(CatRig.COATS).map(([id, c]) => ({ id, label: c.label })),
    voice: () => ({ animal: CatRig.animal, kind: CatRig.ANIMALS[CatRig.animal].kind || CatRig.animal, coat: CatRig.coat }),
    start(o) {
      this.animal(o.animal); size = o.size;
      cat = CatController.create({ x: o.x, y: o.y, scale: fit(), reducedMotion: o.calm });
      cat.on('hit', (e) => Native.hit(e.side, e.x, e.y)); cat.on('meow', (e) => Native.meow(e.loud)); cat.on('state', (e) => Native.state(e.state, e.prev));
    },
    animal(id) { CatRig.coat = id; CatClips.animal = CatRig.animal; if (cat) cat.setScale(fit()); },
    size(v) { size = v; cat.setScale(fit()); },
    calm(on) { cat.setReducedMotion(on); },
    bounds(w, h) { cat.setBounds(w, h); },
    view(x0, y0, x1, y1) { view = [x0, y0, x1, y1]; },           // the screen the pointer is on: the speech bubble keeps inside it
    move(x, y, t) { cat.pointerMove(x, y, t); },
    press(side, x, y, t) { cat.press(side, x, y, t); },
    scroll(dx, dy, t) { cat.scroll(dx, dy, t); },
    meow(loud) { cat.meow(loud); },
    grab() { return !!cat.grab({ height: 2, dy: 0 }); }, drop() { cat.drop(); },
    trigger(name) { cat.trigger(name); },

    // One frame: moves the cat on and records the drawing. Returns how many numbers of `buffer` are in use.
    // out: left, top, width, height of the picture (points), state, distance from the paw to the pointer, scale.
    frame(dt, t, density) {
      const c = cat.update(dt, t), s = c.scale, down = (v) => Math.floor(v * density) / density;
      const x = down(c.x - 118 * s), y = down(c.y - 168 * s);     // the room the web page allows for a cat with all its effects
      out[0] = x; out[1] = y; out[2] = Math.ceil(236 * s) + 1; out[3] = Math.ceil(242 * s) + 1; out[4] = STATES.indexOf(c.state); out[5] = c.away; out[6] = s;
      begin(density);
      CatRig.draw(rec, c.pose, { x: c.x - x, y: c.y - y, scale: s, view: view && [view[0] - x, view[1] - y, view[2] - x, view[3] - y] });
      return n;
    },
    // One moment of a clip, for the menu and the app icon. x, y = its spot on the floor.
    still(id, clip, at, x, y, scale, density) {
      const mine = CatClips.animal; CatClips.animal = CatRig.COATS[id].animal || 'cat';
      const pose = CatClips.clips[clip].pose(at, HERO); CatClips.animal = mine; pose.root.yaw += HERO;
      begin(density); CatRig.draw(rec, pose, { x, y, scale, shadow: false, coat: id }); return n;
    },
    badge(id) { return CatRig.ANIMALS[CatRig.COATS[id].animal || 'cat'].badge || [25, 61, 0.66]; },   // where the face sits in a 44 point disc
  };
})(globalThis);
