// What a real match shows over the island that the scenery doesn't: where the player may click
// (rings on corners, dashes on sides, outlined tiles with their labels), Storm Wards over guarded
// buildings, a warning on the tiles the coming disaster will hit, the ruins the Reckoning leaves,
// and a burst of colour on the tiles a disaster strikes. Used by the embedded board (?embed=1).
//
// The marks are a reading layer, like the number plaques: they draw over the scenery (no depth
// test), so a tree or a roof never hides where you may play.
import * as THREE from 'three';

const WARD = 0x9FD8FF;                                         // the 2D board's ward colour (board.dart _ward)

// a hexagon's outline as a flat band on the ground, pointy-top like the tiles (corners at 30° + 60° i)
function hexBand(rOut, rIn) {
  const pts = (r) => Array.from({ length: 6 }, (_, i) => {
    const a = THREE.MathUtils.degToRad(30 + 60 * i);
    return new THREE.Vector2(r * Math.cos(a), r * Math.sin(a));
  });
  const shape = new THREE.Shape(pts(rOut));
  if (rIn) shape.holes.push(new THREE.Path(pts(rIn).reverse()));
  return new THREE.ShapeGeometry(shape).rotateX(-Math.PI / 2);
}

const overMat = (color, opacity = 1, additive = false) => new THREE.MeshBasicMaterial({
  color, transparent: true, opacity, depthTest: false, depthWrite: false, toneMapped: false,
  blending: additive ? THREE.AdditiveBlending : THREE.NormalBlending, side: THREE.DoubleSide });

// a label on a canvas: text, or the steal hand
function labelTexture(text, ring = '#f2d59a', ink = '#f7ead0') {
  const c = document.createElement('canvas');
  c.width = c.height = 128;
  const g = c.getContext('2d');
  g.fillStyle = 'rgba(16,20,28,0.88)';
  g.beginPath(); g.arc(64, 64, 54, 0, Math.PI * 2); g.fill();
  g.lineWidth = 6; g.strokeStyle = ring; g.stroke();
  g.fillStyle = ink;
  g.textAlign = 'center'; g.textBaseline = 'middle';
  g.font = text.length > 2 ? 'bold 46px Georgia, serif' : 'bold 60px Georgia, serif';
  g.fillText(text, 64, 68);
  const t = new THREE.CanvasTexture(c);
  t.colorSpace = THREE.SRGBColorSpace;
  return t;
}

// the Storm Ward's badge: a shield in a pale blue ring
function wardTexture() {
  const c = document.createElement('canvas');
  c.width = c.height = 128;
  const g = c.getContext('2d');
  g.fillStyle = 'rgba(16,24,32,0.9)';
  g.beginPath(); g.arc(64, 64, 52, 0, Math.PI * 2); g.fill();
  g.lineWidth = 7; g.strokeStyle = '#9fd8ff'; g.stroke();
  g.fillStyle = '#9fd8ff';
  g.beginPath();                                                // a heater shield
  g.moveTo(64, 30); g.lineTo(92, 40); g.lineTo(90, 66);
  g.quadraticCurveTo(86, 88, 64, 100); g.quadraticCurveTo(42, 88, 38, 66); g.lineTo(36, 40); g.closePath();
  g.fill();
  const t = new THREE.CanvasTexture(c);
  t.colorSpace = THREE.SRGBColorSpace;
  return t;
}

// A ruined Inn: broken walls, a fallen beam and rubble, in weathered stone. Built here rather than
// modelled, so it needs no new export; about the size of an Inn as the pieces draw it.
function ruinTemplate() {
  const g = new THREE.Group();
  const stone = new THREE.MeshStandardMaterial({ color: 0x9a9286, roughness: 0.95 });
  const dark = new THREE.MeshStandardMaterial({ color: 0x575049, roughness: 1 });
  const char = new THREE.MeshStandardMaterial({ color: 0x1d1814, roughness: 1 });
  const wall = (w, h, x, z, ry) => {
    const m = new THREE.Mesh(new THREE.BoxGeometry(w, h, 0.018), stone);
    m.position.set(x, h / 2, z); m.rotation.y = ry;
    g.add(m);
  };
  wall(0.12, 0.075, 0, -0.045, 0);                              // the back wall, the tallest piece left
  wall(0.07, 0.045, -0.058, 0.0, Math.PI / 2);                  // a side wall, half fallen
  wall(0.045, 0.028, 0.03, 0.05, 0.15);                         // a stump of the front
  const beam = new THREE.Mesh(new THREE.BoxGeometry(0.13, 0.012, 0.012), char);
  beam.position.set(0.01, 0.03, 0.0); beam.rotation.set(0.1, 0.5, 0.45);
  g.add(beam);
  const rock = new THREE.DodecahedronGeometry(0.014, 0);
  for (let i = 0; i < 9; i++) {                                // rubble round the walls
    const m = new THREE.Mesh(rock, i % 3 ? stone : dark);
    const a = i * 2.4, d = 0.03 + (i % 4) * 0.018;
    m.position.set(Math.cos(a) * d, 0.006, Math.sin(a) * d);
    m.rotation.set(i, i * 1.7, i * 0.3);
    m.scale.setScalar(0.7 + (i % 3) * 0.35);
    g.add(m);
  }
  g.traverse((o) => { if (o.isMesh) { o.castShadow = true; o.receiveShadow = true; } });
  // the scorched ground where it burned, so the ruin reads from the top view
  const scorch = new THREE.Mesh(new THREE.CircleGeometry(0.085, 28).rotateX(-Math.PI / 2),
    new THREE.MeshBasicMaterial({ color: 0x0b0806, transparent: true, opacity: 0.55, depthWrite: false }));
  scorch.position.y = 0.004;
  scorch.renderOrder = 1;
  g.add(scorch);
  return g;
}

export function makeOverlay(scene) {
  const group = new THREE.Group();
  group.name = 'overlay';
  scene.add(group);
  const targets = new THREE.Group(), wards = new THREE.Group(), warn = new THREE.Group(), ruins = new THREE.Group(), bursts = new THREE.Group();
  group.add(targets, wards, warn, ruins, bursts);

  const ringGeo = new THREE.RingGeometry(0.07, 0.1, 32).rotateX(-Math.PI / 2);
  const dotGeo = new THREE.CircleGeometry(0.035, 24).rotateX(-Math.PI / 2);
  const dashGeo = new THREE.PlaneGeometry(0.34, 0.045).rotateX(-Math.PI / 2);
  const bandGeo = hexBand(0.86, 0.78);
  const fillGeo = hexBand(0.86, 0);
  const warnGeo = hexBand(0.72, 0.66);                          // inside the targets' band, so both show
  const plane = new THREE.PlaneGeometry(1, 1);
  const labels = new Map();
  const labelTex = (s, colour) => { const k = s + (colour || ''); if (!labels.has(k)) labels.set(k, colour ? labelTexture(s, colour, colour) : labelTexture(s)); return labels.get(k); };
  const wardTex = wardTexture();
  const wardRing = new THREE.RingGeometry(0.12, 0.14, 40).rotateX(-Math.PI / 2);
  const ruinT = ruinTemplate();
  let billboards = [], pulsing = [], warnMats = [], burstList = [];
  const clear = (g) => { for (const o of [...g.children]) { g.remove(o); o.traverse((x) => { if (x.material && x.material.userData.own) x.material.dispose(); }); } };

  return {
    group,
    // corners: [{x, y, z}], sides: [{x, y, z, rot}], tiles: [{x, y, z, label}], in the colour of
    // the player who may click them
    setTargets({ corners = [], sides = [], tiles = [] }, colour) {
      clear(targets);
      billboards = billboards.filter((b) => b.group !== targets);
      pulsing = [];
      const ring = overMat(colour, 0.95), dot = overMat(0xffffff, 0.55), band = overMat(colour, 0.9), fill = overMat(colour, 0.06, true);
      for (const m of [ring, dot, band, fill]) m.userData.own = true;
      pulsing.push({ m: ring, base: 0.95, amp: 0.05 }, { m: band, base: 0.75, amp: 0.25 }, { m: fill, base: 0.06, amp: 0.04 });
      for (const c of corners) {
        const r = new THREE.Mesh(ringGeo, ring), d = new THREE.Mesh(dotGeo, dot);
        r.position.set(c.x, c.y, c.z); d.position.set(c.x, c.y, c.z);
        r.renderOrder = d.renderOrder = 6;
        targets.add(r, d);
      }
      for (const s of sides) {
        const m = new THREE.Mesh(dashGeo, ring);
        m.position.set(s.x, s.y, s.z); m.rotation.y = s.rot;
        m.renderOrder = 6;
        targets.add(m);
      }
      for (const t of tiles) {
        const b = new THREE.Mesh(bandGeo, band), f = new THREE.Mesh(fillGeo, fill);
        b.position.set(t.x, t.y, t.z); f.position.set(t.x, t.y - 0.001, t.z);
        b.renderOrder = 5; f.renderOrder = 4;
        targets.add(f, b);
        if (t.label) {
          const s = new THREE.Mesh(plane, new THREE.MeshBasicMaterial({ map: labelTex(t.label), transparent: true, depthTest: false, depthWrite: false, toneMapped: false }));
          s.material.userData.own = true;
          s.renderOrder = 13;
          s.userData.at = new THREE.Vector3(t.x - 0.32, t.y + 0.2, t.z - 0.12);
          s.userData.size = 0.36;
          targets.add(s);
          billboards.push({ group: targets, obj: s });
        }
      }
    },
    // [{x, y, z}]: each guarded building's ground point
    setWards(list) {
      clear(wards);
      billboards = billboards.filter((b) => b.group !== wards);
      const ringMat = overMat(WARD, 0.7, true);
      for (const w of list) {
        const r = new THREE.Mesh(wardRing, ringMat);
        r.position.set(w.x, w.y + 0.02, w.z);
        r.renderOrder = 5;
        const s = new THREE.Mesh(plane, new THREE.MeshBasicMaterial({ map: wardTex, transparent: true, depthTest: false, depthWrite: false, toneMapped: false }));
        s.renderOrder = 13;
        s.userData.at = new THREE.Vector3(w.x + 0.1, w.y + 0.3, w.z);
        s.userData.size = 0.2;
        wards.add(r, s);
        billboards.push({ group: wards, obj: s });
      }
    },
    // the tiles the coming disaster will hit ([{x, y, z, turned}]), in its colour; [] when none is coming
    setWarning(list, colour) {
      clear(warn);
      billboards = billboards.filter((b) => b.group !== warn);
      warnMats = [];
      if (!list.length) return;
      const band = overMat(colour, 0.9, true), fill = overMat(colour, 0.14, true);
      band.userData.own = fill.userData.own = true;
      warnMats = [band, fill];
      const css = '#' + new THREE.Color(colour).getHexString();
      const badge = new THREE.MeshBasicMaterial({ map: labelTex('!', css), transparent: true, depthTest: false, depthWrite: false, toneMapped: false });
      // a tile a Tide Turner will make Rich: a gold ×2 instead of the warning mark
      const turned = new THREE.MeshBasicMaterial({ map: labelTex('\u00d72', '#ffd36a'), transparent: true, depthTest: false, depthWrite: false, toneMapped: false });
      badge.userData.own = turned.userData.own = true;
      for (const t of list) {
        const b = new THREE.Mesh(warnGeo, band), f = new THREE.Mesh(fillGeo, fill), s = new THREE.Mesh(plane, t.turned ? turned : badge);
        b.position.set(t.x, t.y + 0.002, t.z); f.position.set(t.x, t.y, t.z);
        b.renderOrder = 4; f.renderOrder = 3; s.renderOrder = 13;
        s.userData.at = new THREE.Vector3(t.x + 0.34, t.y + 0.2, t.z - 0.12);
        s.userData.size = 0.2;
        warn.add(f, b, s);
        billboards.push({ group: warn, obj: s });
      }
    },
    // [{x, y, z, rot}]: corners where the Reckoning brought an Inn down (not clickable: anyone may build there again)
    setRuins(list) {
      clear(ruins);
      for (const r of list) {
        const o = ruinT.clone(true);
        o.position.set(r.x, r.y, r.z);
        o.rotation.y = r.rot || 0;
        o.scale.setScalar(2.4);
        ruins.add(o);
      }
    },
    // a disaster striking: a burst of its colour over each tile ([{x, y, z}]), fading out
    strike(list, colour, now) {
      for (const t of list) {
        const m = overMat(colour, 0, true);
        m.userData.own = true;
        const f = new THREE.Mesh(fillGeo, m);
        f.position.set(t.x, t.y + 0.003, t.z);
        f.renderOrder = 7;
        bursts.add(f);
        burstList.push({ obj: f, start: now });
      }
    },
    update(t, camera) {
      const pulse = 0.5 + 0.5 * Math.sin(t * 3.2);
      for (const p of pulsing) p.m.opacity = p.base + p.amp * (pulse - 0.5) * 2;
      if (warnMats.length) {
        warnMats[0].opacity = 0.45 + 0.45 * (0.5 + 0.5 * Math.sin(t * 2.2));
        warnMats[1].opacity = 0.06 + 0.1 * (0.5 + 0.5 * Math.sin(t * 2.2));
      }
      for (const { obj } of billboards) {
        obj.position.copy(obj.userData.at);
        obj.quaternion.copy(camera.quaternion);
        obj.scale.setScalar(obj.userData.size);
      }
      burstList = burstList.filter((b) => {
        const age = t - b.start, life = 1.6;
        if (age > life) { bursts.remove(b.obj); b.obj.material.dispose(); return false; }
        b.obj.material.opacity = 0.75 * Math.sin(Math.PI * Math.min(1, age / life)) ** 0.6 * (1 - age / life);
        return true;
      });
    },
  };
}

