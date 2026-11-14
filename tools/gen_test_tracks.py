#!/usr/bin/env python3
"""Writes test tracks into tracks/: every element id (all_items_N.trk) and every
terrain id (terrain_all.trk), each in its own 3x3 cell so shapes can be checked
one by one. Grids: items are stored north to south, terrain south to north;
multi-tile elements are anchored on their south-west tile."""
import os
import re

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
src = open(os.path.join(root, 'game/sim/track_objects.gd')).read().split('const TERRAIN')[0]
table = re.findall(r'\["([^"]*)", (-?\d+), (\d+), (-?\d+), (\d+), (\d+)(?:, "[^"]*")?\]', src)
SIZE = 30
PITCH = 3


def blank():
    return bytearray(SIZE * SIZE), bytearray(SIZE * SIZE)


def put_item(items, c, n, ident, span):
    items[(SIZE - 1 - n) * SIZE + c] = ident
    if span & 1:
        items[(SIZE - 1 - (n + 1)) * SIZE + c] = 0xFE
    if span & 2:
        items[(SIZE - 1 - n) * SIZE + c + 1] = 0xFF
    if span == 3:
        items[(SIZE - 1 - (n + 1)) * SIZE + c + 1] = 0xFD


def write(name, items, terrain, sky=1):
    os.makedirs(os.path.join(root, 'tracks'), exist_ok=True)
    data = bytes(items) + bytes([sky]) + bytes(terrain) + bytes([0])
    assert len(data) == 1802
    open(os.path.join(root, 'tracks', name), 'wb').write(data)


def cells():
    # reading order: top row (north) first, left to right
    for n in range(25, 0, -PITCH):
        for c in range(1, 26, PITCH):
            yield c, n


ids = [i for i, r in enumerate(table) if i and r[0] and not r[0].startswith('?')]
per = 81
for k in range(0, len(ids), per):
    items, terrain = blank()
    for (c, n), ident in zip(cells(), ids[k:k + per]):
        put_item(items, c, n, ident, int(table[ident][4]))
    write('all_items_%d.trk' % (k // per + 1), items, terrain)

items, terrain = blank()
for (c, n), t in zip(cells(), range(1, 19)):
    terrain[n * SIZE + c] = t
write('terrain_all.trk', items, terrain)
# A straight road running north from the start line, changing surface every few
# tiles: normal, dirt, ice, normal, dirt, normal. Open grass either side.
ROAD, DIRT, ICE, FINISH = 4, 0x0E, 0x18, 0xB3  # 0xB3: start line facing north
items, terrain = blank()
put_item(items, 15, 1, FINISH, 0)
plan = [ROAD] * 4 + [DIRT] * 4 + [ICE] * 4 + [ROAD] * 3 + [DIRT] * 3 + [ICE] * 3 + [ROAD] * 6
for n, ident in enumerate(plan, start=2):
    put_item(items, 15, n, ident, 0)
write('surfaces.trk', items, terrain)

print('wrote', len(ids), 'elements in', (len(ids) + per - 1) // per, 'tracks plus terrain_all.trk and surfaces.trk')

# Jump and bridge course north from the start line (surfaces.trk's direction):
# road, ramp, gap, landing road, then a bridge deck run (elevated road).
def course(name, ramp_id, elev_id=None):
    items, terrain = blank()
    put_item(items, 15, 1, FINISH, 0)
    for n in range(2, 6):
        put_item(items, 15, n, ROAD, 0)
    put_item(items, 15, 6, ramp_id, 0)
    for n in range(9, 14):
        put_item(items, 15, n, ROAD, 0)
    write(name, items, terrain)

course('ramp_s.trk', 0x27)

# Bridge: ramp up, three elevated road tiles, ramp down, road.
items, terrain = blank()
put_item(items, 15, 1, FINISH, 0)
for n in range(2, 6):
    put_item(items, 15, n, ROAD, 0)
put_item(items, 15, 6, 0x27, 0)
for n in range(7, 10):
    put_item(items, 15, n, 0x22, 0)
put_item(items, 15, 10, 0x26, 0)
for n in range(11, 15):
    put_item(items, 15, n, ROAD, 0)
write('bridge.trk', items, terrain)

# Corkscrew (vcor 0x55, two tiles north) on a plain road, placed near the free camera's start
# (column 15, just south of the grid): start line, 3 road, vcor, 2 road.
items, terrain = blank()
put_item(items, 15, 22, FINISH, 0)
for n in range(23, 26):
    put_item(items, 15, n, ROAD, 0)
put_item(items, 15, 26, 0x55, 1)
for n in range(28, 30):
    put_item(items, 15, n, ROAD, 0)
write('corkscrew.trk', items, terrain)
