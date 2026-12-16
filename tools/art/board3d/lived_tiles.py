"""Where each tile's everyday-life props stand (lived.py builds them). Each tile reserves these
spots at the start of its build, so its trees, grass and pebbles keep off them, and adds the
props at the end. Coordinates are the tile's own (Blender x, y; the hex has circumradius 1)."""
import math

import common as C
import lived as L

# (x, y, radius) kept clear of the scatter, per tile
SPOTS = {
    'forest': [(-0.075, 0.085, 0.09), (-0.15, -0.05, 0.075)],
    'fields': [(-0.20, 0.42, 0.05), (-0.46, 0.50, 0.05)],
    'fishing': [(0.115, 0.64, 0.09)],
    'clay': [(0.0, -0.58, 0.07), (-0.05, 0.16, 0.05)],
    'quarry': [(-0.05, -0.645, 0.1), (-0.08, -0.30, 0.04)],
    'desert': [(0.27, -0.06, 0.07), (-0.32, -0.58, 0.03), (-0.60, -0.05, 0.03)],
}


def reserve(kind):
    C.reserve(SPOTS.get(kind, []))


def add(kind, m, coll, h, seed=0):
    rng = C.rng_for(seed + 101)
    m = L.mats(m)
    if kind == 'forest':
        L.washing_line(m, coll, (-0.15, 0.10), (0.0, 0.07), h, rng)
        L.veg_plot(m, coll, (-0.15, -0.05), 0.35, h, size=(0.1, 0.08), rows=4, rng=rng)
    elif kind == 'fields':
        L.well(m, coll, (-0.20, 0.42), math.radians(20), h)
        L.beehives(m, coll, (-0.46, 0.50), math.radians(-25), h)
    elif kind == 'fishing':
        L.fish_rack(m, coll, (0.04, 0.66), (0.19, 0.62), h, rng)
    elif kind == 'clay':
        L.drying_pots(m, coll, (0.0, -0.58), math.radians(10), h, rng)
        L.trough(m, coll, (-0.05, 0.16), math.radians(-30), h)
    elif kind == 'quarry':
        L.washing_line(m, coll, (-0.14, -0.62), (0.04, -0.67), h, rng,
                       colours=[(0.7, 0.68, 0.6), (0.45, 0.38, 0.3), (0.38, 0.42, 0.5), (0.76, 0.74, 0.66)])
        L.bench(m, coll, (-0.08, -0.30), math.radians(15), h)
    elif kind == 'desert':
        L.camp(m, coll, (0.27, -0.06), 0.4, h, rng)
        L.cairn(m, coll, (-0.32, -0.58), 0.0, h, rng)
        L.banner(m, coll, (-0.60, -0.05), math.radians(80), h(-0.60, -0.05), rng)
