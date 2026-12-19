// The island's sound, made in the browser (WebAudio, no files to download):
//  - the sea: a low wash with slow swells breaking on the walls, and the hiss of the foam;
//  - the wind: rising and falling with the same gusts that bend the trees;
//  - the windmills creaking as their sails turn, louder the nearer the view is to one;
//  - a distant bell now and then, over the water;
//  - thunder rolling in a few seconds after each lightning flash;
//  - on the bare page, the disasters' sounds: the game's own recordings (assets/sounds, made by
//    tools/sound/make_sounds.py), fetched from [sfxBase]. In a match the game plays them.
// Browsers only let a page make sound after a click or a key: start() is called from one.
import { gustCPU } from './anim.js';

function noiseBuffer(ctx, seconds, kind) {
  const n = Math.floor(ctx.sampleRate * seconds), buf = ctx.createBuffer(2, n, ctx.sampleRate);
  for (let ch = 0; ch < 2; ch++) {
    const d = buf.getChannelData(ch);
    let b0 = 0, b1 = 0, b2 = 0, last = 0;
    for (let i = 0; i < n; i++) {
      const w = Math.random() * 2 - 1;
      if (kind === 'brown') { last = (last + 0.02 * w) / 1.02; d[i] = last * 3.5; }
      else {                                                           // pink (Paul Kellet's)
        b0 = 0.99765 * b0 + w * 0.099046; b1 = 0.963 * b1 + w * 0.2965164; b2 = 0.57 * b2 + w * 1.0526913;
        d[i] = (b0 + b1 + b2 + w * 0.1848) * 0.11;
      }
    }
    // fade the loop's ends into each other so it never clicks
    const f = Math.floor(ctx.sampleRate * 0.05);
    for (let i = 0; i < f; i++) { const k = i / f; d[i] = d[i] * k + d[n - f + i] * (1 - k); }
  }
  return buf;
}

// a wooden creak: a stick-slip run of tiny knocks, sliding in pitch
function creakBuffer(ctx) {
  const L = 0.9, n = Math.floor(ctx.sampleRate * L), buf = ctx.createBuffer(1, n, ctx.sampleRate), d = buf.getChannelData(0);
  let t = 0, rate = 70 + Math.random() * 30;
  while (t < L * 0.85) {
    const i0 = Math.floor(t * ctx.sampleRate), env = Math.sin(Math.PI * t / (L * 0.85));
    for (let k = 0; k < 120 && i0 + k < n; k++) d[i0 + k] += env * Math.exp(-k / 18) * Math.sin(k * 0.9) * (0.6 + 0.4 * Math.random());
    rate *= 1.004 + Math.random() * 0.01;                              // it tightens as it goes
    t += 1 / rate * (0.85 + Math.random() * 0.3);
  }
  return buf;
}

export function makeSound() {
  let ctx = null, on = false, nodes = null;
  let nextBell = 0, nextCreak = 0, lastFlash = 0, now0 = 0, lastThunder = -99;

  function build() {
    ctx = new (window.AudioContext || window.webkitAudioContext)();
    const master = ctx.createGain(); master.gain.value = 0;
    const comp = ctx.createDynamicsCompressor();
    comp.threshold.value = -18; comp.ratio.value = 3;
    master.connect(comp).connect(ctx.destination);
    // a little space: a short feedback echo for the far-off sounds (bell, thunder)
    const far = ctx.createGain(), echo = ctx.createDelay(1.0), fb = ctx.createGain(), damp = ctx.createBiquadFilter();
    echo.delayTime.value = 0.23; fb.gain.value = 0.38; damp.type = 'lowpass'; damp.frequency.value = 1400;
    far.connect(master); far.connect(echo); echo.connect(damp).connect(fb).connect(echo); damp.connect(master);

    const loop = (buf) => { const s = ctx.createBufferSource(); s.buffer = buf; s.loop = true; s.start(); return s; };
    const brown = noiseBuffer(ctx, 6, 'brown'), pink = noiseBuffer(ctx, 5, 'pink');
    // the sea: low wash and foam hiss
    const wash = loop(brown), washF = ctx.createBiquadFilter(), washG = ctx.createGain();
    washF.type = 'lowpass'; washF.frequency.value = 420; washG.gain.value = 0;
    wash.connect(washF).connect(washG).connect(master);
    const foam = loop(pink), foamF = ctx.createBiquadFilter(), foamG = ctx.createGain();
    foamF.type = 'bandpass'; foamF.frequency.value = 2400; foamF.Q.value = 0.5; foamG.gain.value = 0;
    foam.connect(foamF).connect(foamG).connect(master);
    // the wind: a moving band of noise, and a thin whistle over it in the strong gusts
    const wind = loop(pink), windF = ctx.createBiquadFilter(), windG = ctx.createGain();
    windF.type = 'bandpass'; windF.frequency.value = 500; windF.Q.value = 0.9; windG.gain.value = 0;
    wind.connect(windF).connect(windG).connect(master);
    const whis = loop(pink), whisF = ctx.createBiquadFilter(), whisG = ctx.createGain();
    whisF.type = 'bandpass'; whisF.frequency.value = 1500; whisF.Q.value = 9; whisG.gain.value = 0;
    whis.connect(whisF).connect(whisG).connect(master);
    nodes = { master, far, washF, washG, foamG, windF, windG, whisF, whisG, brown, creak: creakBuffer(ctx) };
    now0 = ctx.currentTime;
    nextBell = now0 + 12 + Math.random() * 20;
    nextCreak = now0 + 2;
  }

  function bell(at) {
    const f0 = 196 * (Math.random() < 0.5 ? 1 : 0.89);
    const lp = ctx.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.value = 1600;
    const g = ctx.createGain(); g.gain.value = 0.05;
    lp.connect(g).connect(nodes.far);
    for (const [r, a, dec] of [[0.5, 0.5, 7], [1, 1, 5], [1.19, 0.6, 3.5], [1.5, 0.45, 3], [2, 0.5, 2.5], [2.51, 0.3, 1.8], [2.66, 0.25, 1.5], [3.01, 0.2, 1.2]]) {
      const o = ctx.createOscillator(), e = ctx.createGain();
      o.frequency.value = f0 * r;
      e.gain.setValueAtTime(0, at); e.gain.linearRampToValueAtTime(a, at + 0.008); e.gain.exponentialRampToValueAtTime(0.0001, at + dec);
      o.connect(e).connect(lp); o.start(at); o.stop(at + dec + 0.1);
    }
  }

  function creak(at, loud) {
    const s = ctx.createBufferSource(); s.buffer = nodes.creak; s.playbackRate.value = 0.8 + Math.random() * 0.5;
    const bp = ctx.createBiquadFilter(); bp.type = 'bandpass'; bp.frequency.value = 600 + Math.random() * 400; bp.Q.value = 2.5;
    const g = ctx.createGain(); g.gain.value = 0.5 * loud;
    s.connect(bp).connect(g).connect(nodes.master); s.start(at);
  }

  function thunder(at, size) {
    const s = ctx.createBufferSource(); s.buffer = nodes.brown; s.loop = true;
    const lp = ctx.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.value = 160 + 120 * size;
    const g = ctx.createGain(), dur = 4 + 3 * Math.random();
    g.gain.setValueAtTime(0, at);
    g.gain.linearRampToValueAtTime(0.9 * size, at + 0.25);
    // the roll: a few swells dying away
    for (let k = 1; k <= 4; k++) g.gain.linearRampToValueAtTime(size * (0.75 / k) * (0.6 + 0.6 * Math.random()), at + 0.25 + k * dur / 5);
    g.gain.linearRampToValueAtTime(0, at + dur);
    s.connect(lp).connect(g).connect(nodes.far);
    s.start(at, Math.random() * 4); s.stop(at + dur + 0.1);
  }

  const set = (p, v) => p.setTargetAtTime(v, ctx.currentTime, 0.25);
  const samples = new Map();
  function sample(url) {
    if (!samples.has(url)) {
      samples.set(url, fetch(url).then((r) => { if (!r.ok) throw new Error(r.status); return r.arrayBuffer(); })
        .then((b) => ctx.decodeAudioData(b)).catch((e) => { console.warn('sound', url, e.message); return null; }));
    }
    return samples.get(url);
  }

  return {
    get on() { return on; },
    // on and actually heard: a page told to start before any click is held silent by the browser
    get running() { return on && !!ctx && ctx.state === 'running'; },
    // from a click or key press
    start() {
      if (!ctx) build();
      ctx.resume();
      on = true;
      set(nodes.master.gain, 0.8);
    },
    stop() {
      on = false;
      if (ctx) set(nodes.master.gain, 0);
    },
    // the disasters' sounds: [{ name, at (seconds from now), volume }], files under [base]
    async cues(list, base) {
      if (!ctx || !on) return;
      const start = ctx.currentTime;
      const bufs = await Promise.all(list.map((c) => sample(base + c.name + '.wav')));
      for (const [i, c] of list.entries()) {
        const buf = bufs[i];
        if (!buf || !on) continue;
        const s = ctx.createBufferSource(), g = ctx.createGain();
        s.buffer = buf; g.gain.value = c.volume * 0.9;
        s.connect(g).connect(nodes.master);
        s.start(Math.max(ctx.currentTime, start + c.at));
      }
    },
    // fetch and decode [names] ahead, so their first play starts on time
    preload(names, base) { if (ctx) for (const n of names) sample(base + n + '.wav'); },
    // t: the scene's seconds; focus: where the view looks (world x, z); dist: how far the camera is;
    // flash: the sky's lightning; mills: world positions of the windmills
    update(t, { focus, dist = 10, flash = 0, mills = [] } = {}) {
      if (!ctx || !on) return;
      const now = ctx.currentTime;
      const g = gustCPU(focus.x, focus.z, t);
      // nearer the water (zoomed in) the sea is louder; the swells come every 7 s or so
      const near = Math.min(1, 6 / Math.max(2, dist));
      const swell = 0.5 + 0.5 * Math.sin(t * 0.85) * Math.sin(t * 0.37 + 1.3);
      set(nodes.washG.gain, (0.35 + 0.4 * swell) * (0.5 + 0.5 * near));
      set(nodes.washF.frequency, 300 + 400 * swell);
      set(nodes.foamG.gain, 0.05 + 0.12 * Math.pow(swell, 3) * near);
      set(nodes.windG.gain, 0.08 + 0.5 * g);
      set(nodes.windF.frequency, 350 + 700 * g);
      set(nodes.whisG.gain, 0.04 * Math.max(0, g - 0.35));
      set(nodes.whisF.frequency, 1200 + 900 * g);
      // the windmills: louder near one
      if (mills.length && now > nextCreak) {
        let d = Infinity;
        for (const m of mills) d = Math.min(d, Math.hypot(m.x - focus.x, m.z - focus.z));
        const loud = Math.max(0, 1 - d / 3) * Math.min(1, 8 / Math.max(3, dist));
        if (loud > 0.02) creak(now, loud);
        nextCreak = now + 1.6 + Math.random() * 3.5;
      }
      if (now > nextBell) { bell(now); nextBell = now + 40 + Math.random() * 50; }
      // a new strike: its thunder follows after the time the sound takes to come
      if (flash > 0.5 && lastFlash <= 0.5 && now - lastThunder > 4) {      // (one roll for the strike's flickers)
        thunder(now + 1.2 + Math.random() * 2.5, Math.min(1, 0.5 + flash * 0.4));
        lastThunder = now;
      }
      lastFlash = flash;
    },
  };
}
