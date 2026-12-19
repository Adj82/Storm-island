// The harbours' reading marks: over each pier a medallion with its trade (a 2:1 harbour's resource
// and "2:1", or "3:1" for any goods), and from it a line of the trade's colour to each of the two
// corners whose buildings may use it, ringed. As on the 2D board (board.dart _harbourBadge,
// _harbourReach), so you can tell at a glance which spots reach which harbour.
//
// Like the plaques and the overlay, a reading layer: drawn over the scenery (no depth test).
// ?docks=0 hides them; ?icons=<folder>/ is where the resource pictures are (the embedded board
// uses the app's own, assets/isles/icons; the standalone page its copies in out/board3d/web/icons/).
import * as THREE from 'three';

const ICONS = new URLSearchParams(location.search).get('icons') || '../out/board3d/web/icons/';
// the trade's colour: the 2D board's resource colours (look.dart Look.resource), bronze for any goods
export const DOCK_COLOURS = { wheat: 0xffd54f, wood: 0x66bb6a, stone: 0xb0bec5, fish: 0x4fc3f7, clay: 0xff8a65, any: 0xe2c48a };
const BADGE = 0.3;                       // the medallion's size, in world units
const LINE = 0.022, EDGE = 0.042;        // the reach line's width, and its dark border's

// the medallion: a dark disc in a bronze ring (the trade's colour for 2:1), its picture and ratio
function badgeTexture(kind) {
  const c = document.createElement('canvas');
  c.width = c.height = 192;
  const g = c.getContext('2d');
  const colour = '#' + DOCK_COLOURS[kind].toString(16).padStart(6, '0');
  const draw = (img) => {
    g.clearRect(0, 0, 192, 192);
    g.fillStyle = 'rgba(0,0,0,0.45)';
    g.beginPath(); g.arc(96, 100, 86, 0, Math.PI * 2); g.fill();
    const fill = g.createRadialGradient(96, 80, 10, 96, 96, 84);
    fill.addColorStop(0, '#2a241d'); fill.addColorStop(1, '#14110d');
    g.fillStyle = fill;
    g.beginPath(); g.arc(96, 96, 80, 0, Math.PI * 2); g.fill();
    g.lineWidth = 9; g.strokeStyle = '#9c7a45'; g.stroke();
    g.lineWidth = 4; g.strokeStyle = colour;
    g.beginPath(); g.arc(96, 96, 72, 0, Math.PI * 2); g.stroke();
    g.textAlign = 'center'; g.textBaseline = 'middle';
    if (kind === 'any') {
      g.fillStyle = '#ede3cb';
      g.font = 'bold 62px Georgia, serif';
      g.fillText('3:1', 96, 100);
    } else {
      // the picture lifted to daylight (the icons are rendered for the 2D board, which lifts them too)
      g.filter = 'brightness(1.9) saturate(1.25)';
      if (img) g.drawImage(img, 41, 12, 110, 110);
      else { g.fillStyle = colour; g.beginPath(); g.arc(96, 66, 32, 0, Math.PI * 2); g.fill(); }
      g.filter = 'none';
      g.fillStyle = '#ede3cb';
      g.font = 'bold 50px Georgia, serif';
      g.fillText('2:1', 96, 146);
    }
  };
  draw(null);
  const t = new THREE.CanvasTexture(c);
  t.colorSpace = THREE.SRGBColorSpace;
  t.anisotropy = 4;
  if (kind !== 'any') {
    const img = new Image();
    img.onload = () => { draw(img); t.needsUpdate = true; };
    img.src = `${ICONS}res_${kind}.webp`;
  }
  return t;
}

const mat = (color, opacity) => new THREE.MeshBasicMaterial({ color, transparent: true, opacity, depthTest: false,
  depthWrite: false, toneMapped: false, side: THREE.DoubleSide });

export function makeDocks(parent) {
  const group = new THREE.Group();
  group.name = 'docks';
  group.visible = new URLSearchParams(location.search).get('docks') !== '0';
  parent.add(group);
  const plane = new THREE.PlaneGeometry(1, 1);
  const ringGeo = new THREE.RingGeometry(0.052, 0.074, 32).rotateX(-Math.PI / 2);
  const ringEdge = new THREE.RingGeometry(0.044, 0.082, 32).rotateX(-Math.PI / 2);
  const textures = new Map(), mats = new Map();
  const tex = (kind) => { if (!textures.has(kind)) textures.set(kind, badgeTexture(kind)); return textures.get(kind); };
  const colourMat = (kind) => { if (!mats.has(kind)) mats.set(kind, mat(DOCK_COLOURS[kind], 0.95)); return mats.get(kind); };
  const dark = mat(0x0a0806, 0.6);
  let items = [];
  const view = new THREE.Vector3(), along = new THREE.Vector3(), side = new THREE.Vector3();

  // a flat strip from a to b, turned to face the camera (rebuilt each frame: 4 corners)
  function strip(m) {
    const geo = new THREE.BufferGeometry();
    geo.setAttribute('position', new THREE.BufferAttribute(new Float32Array(12), 3));
    geo.setIndex([0, 1, 2, 2, 1, 3]);
    const mesh = new THREE.Mesh(geo, m);
    mesh.frustumCulled = false;
    group.add(mesh);
    return mesh;
  }
  function setStrip(mesh, a, b, width, camera) {
    along.subVectors(b, a);
    view.subVectors(camera.position, a);
    side.crossVectors(along, view).normalize().multiplyScalar(width / 2);
    const p = mesh.geometry.attributes.position;
    p.setXYZ(0, a.x - side.x, a.y - side.y, a.z - side.z);
    p.setXYZ(1, a.x + side.x, a.y + side.y, a.z + side.z);
    p.setXYZ(2, b.x - side.x, b.y - side.y, b.z - side.z);
    p.setXYZ(3, b.x + side.x, b.y + side.y, b.z + side.z);
    p.needsUpdate = true;
  }

  return {
    group,
    // [{ kind, at: {x, y, z} (over the pier), corners: [{x, y, z}, {x, y, z}] }]
    layout(list) {
      for (const it of items) for (const s of it.strips) s.geometry.dispose();
      group.clear();
      items = list.map(({ kind, at, corners }) => {
        const it = { at: new THREE.Vector3(at.x, at.y, at.z), corners: corners.map((c) => new THREE.Vector3(c.x, c.y, c.z)), strips: [] };
        for (const c of it.corners) {
          // the line: a dark border, then the colour (drawn under the medallion)
          const e = strip(dark), l = strip(colourMat(kind));
          e.renderOrder = 8; l.renderOrder = 9;
          it.strips.push(e, l);
          const re = new THREE.Mesh(ringEdge, dark), r = new THREE.Mesh(ringGeo, colourMat(kind));
          re.position.copy(c); r.position.copy(c);
          re.renderOrder = 8; r.renderOrder = 9;
          group.add(re, r);
        }
        it.badge = new THREE.Mesh(plane, new THREE.MeshBasicMaterial({ map: tex(kind), transparent: true, depthTest: false,
          depthWrite: false, toneMapped: false }));
        it.badge.renderOrder = 10;
        group.add(it.badge);
        return it;
      });
    },
    // scale: grow when the camera pulls back (as the plaques do)
    update(camera, scale = 1) {
      if (!group.visible) return;
      for (const it of items) {
        it.badge.position.copy(it.at);
        it.badge.quaternion.copy(camera.quaternion);
        it.badge.scale.setScalar(BADGE * scale);
        it.corners.forEach((c, i) => {
          setStrip(it.strips[i * 2], c, it.at, EDGE * scale, camera);
          setStrip(it.strips[i * 2 + 1], c, it.at, LINE * scale, camera);
        });
      }
    },
  };
}
