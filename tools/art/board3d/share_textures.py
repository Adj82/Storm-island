"""Takes the pictures out of the web copies of the board's models, into one shared folder.

The tiles use many of the same textures (the ground, the walls, the props): embedded, each model
carried its own copy, so the first visit downloaded the same pictures up to six times (28 MB of
textures, 11 MB of them different). Here each picture is written once to web/tex/, named by its
content, and every model points at it there; the viewer also keeps one copy of each on the
graphics chip (viewer.html, shareTextures). Geometry, names and everything else are untouched:
the binary chunk keeps every other buffer view byte for byte.

    python tools/art/board3d/share_textures.py [tools/art/out/board3d/web]

compress.sh runs it after making the web copies. Run again, it leaves shared models as they are
and removes pictures no model uses any more.
"""

import hashlib
import json
import os
import struct
import sys

EXT = {'image/webp': 'webp', 'image/png': 'png', 'image/jpeg': 'jpg', 'image/ktx2': 'ktx2'}
# extensions whose data may point at buffer views: the rewrite below would not know to renumber them
UNSAFE = {'EXT_meshopt_compression', 'KHR_draco_mesh_compression', 'EXT_mesh_gpu_instancing'}


def read_glb(path):
    b = open(path, 'rb').read()
    magic, version, total = struct.unpack_from('<4sII', b, 0)
    assert magic == b'glTF' and version == 2 and total == len(b), path
    n, kind = struct.unpack_from('<I4s', b, 12)
    assert kind == b'JSON', path
    doc = json.loads(b[20:20 + n])
    at = 20 + n
    bin_ = b''
    if at < len(b):
        m, kind = struct.unpack_from('<I4s', b, at)
        assert kind == b'BIN\x00', path
        bin_ = b[at + 8:at + 8 + m]
    return doc, bin_


def write_glb(path, doc, bin_):
    j = json.dumps(doc, separators=(',', ':')).encode()
    j += b' ' * (-len(j) % 4)
    bin_ += b'\0' * (-len(bin_) % 4)
    total = 12 + 8 + len(j) + (8 + len(bin_) if bin_ else 0)
    with open(path, 'wb') as f:
        f.write(struct.pack('<4sII', b'glTF', 2, total))
        f.write(struct.pack('<I4s', len(j), b'JSON') + j)
        if bin_:
            f.write(struct.pack('<I4s', len(bin_), b'BIN\x00') + bin_)


def share(path, tex_dir):
    """Moves [path]'s embedded pictures to [tex_dir]; returns the shared files it uses."""
    doc, bin_ = read_glb(path)
    unsafe = UNSAFE & set(doc.get('extensionsUsed', []))
    if unsafe:
        raise SystemExit(f'{path}: uses {sorted(unsafe)}, which this script cannot renumber')
    views = doc.get('bufferViews', [])
    used, moved = set(), set()
    for im in doc.get('images', []):
        if 'bufferView' in im:
            v = views[im['bufferView']]
            data = bin_[v.get('byteOffset', 0):v.get('byteOffset', 0) + v['byteLength']]
            name = f"{hashlib.sha1(data).hexdigest()[:16]}.{EXT[im['mimeType']]}"
            out = os.path.join(tex_dir, name)
            if not os.path.exists(out):
                with open(out, 'wb') as f:
                    f.write(data)
            moved.add(im.pop('bufferView'))
            im['uri'] = f'tex/{name}'
        if im.get('uri', '').startswith('tex/'):
            used.add(im['uri'][4:])
    if not moved:
        return used
    # the binary chunk without the pictures' views, the rest renumbered in order
    renumber, kept, out = {}, [], bytearray()
    for i, v in enumerate(views):
        if i in moved:
            continue
        assert v.get('buffer', 0) == 0, f'{path}: more than one buffer'
        out += b'\0' * (-len(out) % 4)
        start = v.get('byteOffset', 0)
        chunk = bin_[start:start + v['byteLength']]
        v = dict(v, byteOffset=len(out))
        out += chunk
        renumber[i] = len(kept)
        kept.append(v)
    doc['bufferViews'] = kept
    for a in doc.get('accessors', []):
        if 'bufferView' in a:
            a['bufferView'] = renumber[a['bufferView']]
        for part in ('indices', 'values'):
            s = a.get('sparse', {}).get(part)
            if s:
                s['bufferView'] = renumber[s['bufferView']]
    for im in doc.get('images', []):
        if 'bufferView' in im:
            im['bufferView'] = renumber[im['bufferView']]
    doc['buffers'][0]['byteLength'] = len(out)
    write_glb(path, doc, bytes(out))
    return used


def main():
    web = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), '..', 'out', 'board3d', 'web')
    tex = os.path.join(web, 'tex')
    os.makedirs(tex, exist_ok=True)
    used = set()
    for name in sorted(os.listdir(web)):
        if name.endswith('.glb'):
            before = os.path.getsize(os.path.join(web, name))
            used |= share(os.path.join(web, name), tex)
            after = os.path.getsize(os.path.join(web, name))
            if after != before:
                print(f'{name}: {before / 1e6:.1f} MB -> {after / 1e6:.1f} MB')
    for name in os.listdir(tex):
        if name not in used:
            os.remove(os.path.join(tex, name))
    size = sum(os.path.getsize(os.path.join(tex, n)) for n in os.listdir(tex))
    print(f'tex/: {len(used)} pictures, {size / 1e6:.1f} MB')


if __name__ == '__main__':
    main()
