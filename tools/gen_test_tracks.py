#!/usr/bin/env python3
"""Writes test tracks into tracks/: every element id (all_items_N.trk) and every
terrain id (terrain_all.trk), each in its own 3x3 cell so shapes can be checked
one by one; then surfaces.trk, ramp_s.trk, bridge.trk and corkscrew.trk (below).
Grids: items are stored north to south, terrain south to north; multi-tile
elements are anchored on their south-west tile."""
import os
import sys

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_cells import PER_FILE, PITCH, SIZE, cells  # noqa: E402
from trk_file import ROAD_NS, START_NS_BACK, fillers, pack  # noqa: E402
from track_table import TABLE as table, TERRAIN_IDS, element_ids  # noqa: E402


def blank():
    return bytearray(SIZE * SIZE), bytearray(SIZE * SIZE)


def put_item(items, c, n, ident, span):
    items[(SIZE - 1 - n) * SIZE + c] = ident
    for fc, fn, fill in fillers(c, n, span):
        items[(SIZE - 1 - fn) * SIZE + fc] = fill


def write(name, items, terrain, sky=1):
    os.makedirs(os.path.join(root, 'tracks'), exist_ok=True)
    open(os.path.join(root, 'tracks', name), 'wb').write(pack(items, terrain, sky))


ids = element_ids()
for k in range(0, len(ids), PER_FILE):
    items, terrain = blank()
    for (c, n), ident in zip(cells(), ids[k:k + PER_FILE]):
        put_item(items, c, n, ident, int(table[ident][4]))
    write('all_items_%d.trk' % (k // PER_FILE + 1), items, terrain)

items, terrain = blank()
for (c, n), t in zip(cells(), TERRAIN_IDS):
    terrain[n * SIZE + c] = t
write('terrain_all.trk', items, terrain)
# A straight road north from the start line, its surface changing every few
# tiles: road, dirt, ice, twice over, then road.
DIRT, ICE = 0x0E, 0x18
items, terrain = blank()
put_item(items, 15, 1, START_NS_BACK, 0)
plan = [ROAD_NS] * 4 + [DIRT] * 4 + [ICE] * 4 + [ROAD_NS] * 3 + [DIRT] * 3 + [ICE] * 3 + [ROAD_NS] * 6
for n, ident in enumerate(plan, start=2):
    put_item(items, 15, n, ident, 0)
write('surfaces.trk', items, terrain)

# Jump course north from the start line: road, ramp, gap, landing road.
items, terrain = blank()
put_item(items, 15, 1, START_NS_BACK, 0)
for n in range(2, 6):
    put_item(items, 15, n, ROAD_NS, 0)
put_item(items, 15, 6, 0x27, 0)
for n in range(9, 14):
    put_item(items, 15, n, ROAD_NS, 0)
write('ramp_s.trk', items, terrain)

# Bridge: ramp up, three elevated road tiles, ramp down, road.
items, terrain = blank()
put_item(items, 15, 1, START_NS_BACK, 0)
for n in range(2, 6):
    put_item(items, 15, n, ROAD_NS, 0)
put_item(items, 15, 6, 0x27, 0)
for n in range(7, 10):
    put_item(items, 15, n, 0x22, 0)
put_item(items, 15, 10, 0x26, 0)
for n in range(11, 15):
    put_item(items, 15, n, ROAD_NS, 0)
write('bridge.trk', items, terrain)

# Corkscrew (vcor 0x55, two tiles long) near the free camera's start (column
# 15, north end): start line, 3 road, vcor, 2 road.
items, terrain = blank()
put_item(items, 15, 22, START_NS_BACK, 0)
for n in range(23, 26):
    put_item(items, 15, n, ROAD_NS, 0)
put_item(items, 15, 26, 0x55, 1)
for n in range(28, 30):
    put_item(items, 15, n, ROAD_NS, 0)
write('corkscrew.trk', items, terrain)

print('wrote', len(ids), 'elements in', (len(ids) + PER_FILE - 1) // PER_FILE, 'tracks plus terrain_all, surfaces, ramp_s, bridge and corkscrew')
