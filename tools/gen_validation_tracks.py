#!/usr/bin/env python3
"""Writes the validation tracks into tracks/validation/.

Together they place every element the editor can place; each runs clockwise, so
every rotation appears. Copy them into the original game's folder to compare.
  V01ROAD  desert    road: straights, 4 tight and 4 wide corners
  V02DIRT  tropical  the same in dirt
  V03ICE   alpine    the same in ice
  V04RAMPS city      ramps, solid ramps and bridges, up and down, both axes
  V05ELEV  country   elevated straights and corners, elevated spans over road
  V06SPIRL tropical  large spirals, left and right, up and down
  V07BANK  tropical  banked straights and corners, every way on and off
  V08PIPE  tropical  pipes, pipe entrances, half pipes
  V09HIWAY tropical  highway and its entrances (animated lights)
  V10SPEC  tropical  tunnels, loops, corkscrews, slalom, chicanes
  V11JUNC  tropical  T junctions, all three surfaces
  V12FORK  tropical  crossroads (all surfaces) and forks
  V13HILL  tropical  plus-shaped hill: every slope and corner; road over it
  V14HILL2 tropical  ramps off the hill heading north and west, onto elevated road
  V15HILL3 tropical  ramps off the hill heading south and east
  V16HILL4 tropical  dirt road over the hill
  V17HILL5 tropical  ice road over the hill
  V18LAKE  tropical  lake and the four coast pieces
  V19SCENE tropical  every building, tree and plant in all rotations

Every track is a closed circuit from a start line, laid out with the connection
data the original's track_setup uses (TRKOBJINFO in dseg.asm), so it can be
loaded by the original game. `game/tools/check_tracks.gd` runs the original's
track_setup on each file; run it after changing this script.

Coordinates are (col, s): col east, s south, s = 0 at the north edge. The item
file holds row 29 - s, the terrain file holds row s.
"""
import itertools
import os
import re
import struct

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIZE = 30

src = open(os.path.join(ROOT, 'game/sim/track_objects.gd')).read().split('const TERRAIN')[0]
TABLE = re.findall(r'\["([^"]*)", (-?\d+), (\d+), (-?\d+), (\d+), (\d+)(?:, "[^"]*")?\]', src)
assert len(TABLE) == 215


def read_dseg():
    """The data segment as bytes, with the offset of every label."""
    path = os.path.join(ROOT, 'reference/restunts/src/restunts/asmorig/dseg.asm')
    mem = bytearray()
    labels = {}
    for line in open(path, errors='replace'):
        line = line.split(';')[0]
        m = re.match(r'(\w+)\s+(db|dw|dd)\b', line)
        if m:
            labels[m.group(1)] = len(mem)
        m = re.search(r'\b(db|dw|dd)\s+(.*)$', line)
        if not m:
            continue
        unit = {'db': 1, 'dw': 2, 'dd': 4}[m.group(1)]
        body = m.group(2).strip()
        dup = re.match(r'(\S+)\s+dup\s*\((.*)\)', body)
        if dup:
            mem += _value(dup.group(2), unit) * _number(dup.group(1))
            continue
        for part in re.findall(r"'[^']*'|\"[^\"]*\"|[^,]+", body):
            part = part.strip()
            if part and part[0] in "'\"":
                mem += part[1:-1].encode('latin1')
            elif part:
                mem += _value(part, unit)
    return mem, labels


def _number(text):
    text = text.strip()
    return int(text[:-1], 16) if text.lower().endswith('h') else int(text)


def _value(text, unit):
    try:
        value = _number(text)
    except ValueError:
        value = 0
    return (value & ((1 << (8 * unit)) - 1)).to_bytes(unit, 'little')


MEM, LABELS = read_dseg()
LIST = LABELS['trkObjectList']


def blocks_of(ident):
    """[(entry port, exit port, entry type, exit type)] of a track element."""
    pointer = struct.unpack_from('<H', MEM, LIST + ident * 14)[0]
    if not pointer:
        return []
    return [tuple(MEM[pointer + k * 14 + 1:pointer + k * 14 + 5]) for k in range(max(MEM[pointer], 1))]


# Connection points: tile offset from the anchor, and the edge of that tile.
PORT = {1: (0, 0, 'N'), 2: (0, 0, 'S'), 3: (0, 0, 'E'), 4: (0, 0, 'W'), 5: (1, 0, 'N'), 6: (0, 1, 'W'),
        7: (0, 1, 'E'), 8: (1, 0, 'E'), 9: (1, 1, 'E'), 10: (1, 0, 'S'), 11: (0, 1, 'S'), 12: (1, 1, 'S')}
STEP = {'N': (0, -1), 'E': (1, 0), 'S': (0, 1), 'W': (-1, 0)}
OPPOSITE = {'N': 'S', 'S': 'N', 'E': 'W', 'W': 'E'}
RIGHT = {'N': 'E', 'E': 'S', 'S': 'W', 'W': 'N'}
LEFT = {v: k for k, v in RIGHT.items()}

# subst_hillroad_track: what an element becomes on a slope tile.
SUBST = {7: {4: 0xB6, 0x0E: 0xBA, 0x18: 0xBE, 0x27: 0xC2, 0x3B: 0xC2, 0x62: 0xC2},
         8: {5: 0xB7, 0x0F: 0xBB, 0x19: 0xBF, 0x24: 0xC3, 0x38: 0xC3, 0x5F: 0xC3},
         9: {4: 0xB8, 0x0E: 0xBC, 0x18: 0xC0, 0x26: 0xC4, 0x3A: 0xC4, 0x61: 0xC4},
         10: {5: 0xB9, 0x0F: 0xBD, 0x19: 0xC1, 0x25: 0xC5, 0x39: 0xC5, 0x60: 0xC5}}


class Blocked(Exception):
    pass


class Route:
    """A turtle laying elements; coordinates are free until the track is written."""

    def __init__(self, start_id, terrain=None):
        self.items = {}  # (col, s) -> byte, fillers included
        self.terrain = dict(terrain or {})
        self.used = set()
        block = blocks_of(start_id)[0]
        edge = PORT[block[1]][2]
        self.start = (0, 0)
        self.items[self.start] = start_id
        self.used.add(start_id)
        self.heading = edge
        self.first_heading = edge
        self.tile = (STEP[edge][0], STEP[edge][1])
        self.type = 0
        self.closed = False

    def _footprint(self, ident, anchor):
        span = int(TABLE[ident][4])
        tiles = [(anchor, ident)]
        if span & 2:
            tiles.append(((anchor[0] + 1, anchor[1]), 0xFF))
        if span & 1:
            tiles.append(((anchor[0], anchor[1] + 1), 0xFE))
        if span == 3:
            tiles.append(((anchor[0] + 1, anchor[1] + 1), 0xFD))
        return tiles

    def step(self, names, turn='F', paint=None, only=None, out_type=None):
        """Places the first matching element whose exit turns the given way."""
        if self.closed:
            raise Blocked('already closed')
        want = {'F': self.heading, 'R': RIGHT[self.heading], 'L': LEFT[self.heading]}[turn]
        names = names.split()
        candidates = [i for i, row in enumerate(TABLE) if row[0] in names
                      and (paint is None or int(row[3]) == paint) and (only is None or i in only)]
        # variants this track has not used yet come first, so every rotation shows up
        candidates.sort(key=lambda i: i in self.used)
        for ident in candidates:
            if self._try(ident, want, need_type=out_type):
                return self
        raise Blocked('no %s turning %s at %s heading %s type %d' % (names, turn, self.tile, self.heading, self.type))

    def _try(self, ident, want, reuse=False, need_type=None):
        arrive = OPPOSITE[self.heading]
        ground = ident
        slope = self.terrain.get(self.tile, 0)
        if slope in SUBST:
            ground = SUBST[slope].get(ident, 0)
            if not ground:
                return False
        for entry, exit_, in_type, out_type in blocks_of(ground):
            for a, b, ta, tb in ((entry, exit_, in_type, out_type), (exit_, entry, out_type, in_type)):
                dx, ds, edge = PORT[a]
                if edge != arrive or ta != self.type:
                    continue
                ex, es, out_edge = PORT[b]
                if out_edge != want or (need_type is not None and tb != need_type):
                    continue
                anchor = (self.tile[0] - dx, self.tile[1] - ds)
                tiles = self._footprint(ident, anchor)
                if reuse:
                    if any(self.items.get(tile) != byte for tile, byte in tiles):
                        continue
                elif any(tile in self.items for tile, _ in tiles):
                    continue
                for tile, byte in tiles:
                    self.items[tile] = byte
                self.used.add(ident)
                self.tile = (anchor[0] + ex + STEP[out_edge][0], anchor[1] + es + STEP[out_edge][1])
                self.heading = out_edge
                self.type = tb
                if self.tile == self.start:
                    if self.heading != self.first_heading or self.type != 0:
                        raise Blocked('returned to the start the wrong way')
                    self.closed = True
                return True
        return False

    def snapshot(self):
        return (dict(self.items), set(self.used), self.tile, self.heading, self.type, self.closed)

    def restore(self, state):
        items, used, self.tile, self.heading, self.type, self.closed = state
        self.items, self.used = dict(items), set(used)

    def chicane_pair(self):
        """Two chicanes that shift the road one way and back."""
        side = lambda t: t[0] if self.heading in 'NS' else t[1]
        before = side(self.tile)
        self.step('chi1 chi2')
        self.road(2)
        ids = [i for i, row in enumerate(TABLE) if row[0] in ('chi1', 'chi2')]
        ids.sort(key=lambda i: i in self.used)
        for ident in ids:
            state = self.snapshot()
            try:
                self.step('chi1 chi2', only={ident})
                if side(self.tile) == before:
                    return self
            except Blocked:
                pass
            self.restore(state)
        raise Blocked('no chicane shifts back')

    def through(self):
        """Drives straight through the element already on the next tile (a crossroads)."""
        ident = self.items.get(self.tile)
        if ident is None or not self._try(ident, self.heading, reuse=True):
            raise Blocked('cannot cross at %s' % (self.tile,))
        return self

    def road(self, count=1, paint=0):
        for _ in range(count):
            self.step('road', paint=paint)
        return self

    def road_until(self, done, paint=0):
        """Straight road until the next tile to fill satisfies done(tile)."""
        for _ in range(SIZE):
            if done(self.tile):
                return self
            self.step('road', paint=paint)
        raise Blocked('road_until never reached its target')

    def put(self, offset_from_here, ident):
        """A piece of scenery, relative to the turtle."""
        anchor = (self.tile[0] + offset_from_here[0], self.tile[1] + offset_from_here[1])
        tiles = self._footprint(ident, anchor)
        if any(tile in self.items for tile, _ in tiles):
            raise Blocked('scenery overlap')
        for tile, byte in tiles:
            self.items[tile] = byte
        self.used.add(ident)


def write(name, route, sky):
    """Centres the route on the map and writes NAME.TRK."""
    tiles = list(route.items) + list(route.terrain)
    min_c, max_c = min(t[0] for t in tiles), max(t[0] for t in tiles)
    min_s, max_s = min(t[1] for t in tiles), max(t[1] for t in tiles)
    if max_c - min_c >= SIZE or max_s - min_s >= SIZE:
        raise Blocked('%s does not fit: %d x %d' % (name, max_c - min_c + 1, max_s - min_s + 1))
    shift_c = (SIZE - (max_c - min_c + 1)) // 2 - min_c
    shift_s = (SIZE - (max_s - min_s + 1)) // 2 - min_s
    items = bytearray(SIZE * SIZE)
    terrain = bytearray(SIZE * SIZE)
    for (c, s), byte in route.items.items():
        items[(SIZE - 1 - (s + shift_s)) * SIZE + c + shift_c] = byte
    for (c, s), t in route.terrain.items():
        terrain[(s + shift_s) * SIZE + c + shift_c] = t
    data = bytes(items) + bytes([sky]) + bytes(terrain) + bytes([0])
    assert len(data) == 1802
    folder = os.path.join(ROOT, 'tracks', 'validation')
    os.makedirs(folder, exist_ok=True)
    open(os.path.join(folder, name + '.TRK'), 'wb').write(data)


def solve(start_id, build, terrain=None):
    """Tries lengths for the last two sides until the circuit closes on the start."""
    for p3 in range(0, 27):
        for p4 in range(0, 27):
            route = Route(start_id, terrain)
            try:
                build(route, p3, p4)
            except Blocked:
                continue
            if route.closed:
                return route
    raise SystemExit('no closed layout for start %02X' % start_id)


def surface_track(paint, start):
    """Straights, four tight corners and four wide corners of one road surface."""
    def build(r, p3, p4):
        tight = lambda: r.step('turn', 'R', paint=paint)
        r.road(2, paint)
        r.step('stur', 'L', paint=paint).road(2, paint).step('stur', 'R', paint=paint).road(3, paint)
        tight()
        r.road(2, paint)
        r.step('stur', 'L', paint=paint).road(2, paint).step('stur', 'R', paint=paint).road(3, paint)
        tight()
        r.road(p3 + 2, paint)
        tight()
        r.road(p4 + 2, paint)
        tight()
    return solve(start, build)


def up_and_down(r, names, deck, count=2):
    """Road, one way up, deck pieces, the matching way down, road."""
    r.road(1)
    r.step(names)
    for _ in range(count):
        r.step(deck)
    r.step(names)
    r.road(1)


def ramps_track(start):
    """Every way up to and down from elevated road, on both axes."""
    def side(r):
        for names in ('ramp', 'sram', 'brid'):
            up_and_down(r, names, 'elrd')

    def build(r, p3, p4):
        side(r)
        r.step('turn', 'R', paint=0)
        side(r)
        r.step('turn', 'R', paint=0).road(p3 + 2).step('turn', 'R', paint=0).road(p4 + 2).step('turn', 'R', paint=0)
    return solve(start, build)


def elevated_track(start):
    """Elevated straights and all four elevated corners."""
    def build(r, p3, p4):
        r.road(1).step('ramp').step('elrd').step('selr').step('elsp', only={0x65, 0x66}).step('elsp', only={0x67, 0x68}).step('sest', 'L').step('elrd', only=None).step('sest', 'R')
        r.step('elrd', 'F').step('sest', 'R')
        r.step('elrd').step('selr').step('elsp', only={0x65, 0x66}).step('elsp', only={0x67, 0x68}).step('elrd').step('elrd').step('elrd').step('sest', 'R')
        for _ in range(p3 + 1):
            r.step('elrd')
        r.step('sest', 'R')
        for _ in range(p4):
            r.step('elrd')
        r.step('ramp').road(1).step('turn', 'R', paint=0)
    return solve(start, build)


def spiral_track(start):
    """The large spiral pieces, each up and down on both axes."""
    def side(r):
        for names in ('lco0', 'rco0'):
            up_and_down(r, names, 'elrd')

    def build(r, p3, p4):
        side(r)
        r.step('turn', 'R', paint=0)
        side(r)
        r.step('turn', 'R', paint=0).road(p3 + 2).step('turn', 'R', paint=0).road(p4 + 2).step('turn', 'R', paint=0)
    return solve(start, build)


def bank_track(start):
    """Banked straights, wide banked corners and every way on and off the bank."""
    def down_up(r, bank):
        r.step('rban lban').road(2).step('rban lban', out_type=bank)

    def build(r, types, p3, p4):
        r.road(1).step('rban lban', out_type=types[0]).step('bank')
        down_up(r, types[0])
        r.step('bank').step('btur', 'R').step('bank')
        down_up(r, types[1])
        r.step('bank').step('btur', 'R').step('bank')
        down_up(r, types[2])
        for _ in range(p3 + 1):
            r.step('bank')
        r.step('btur', 'R').step('bank')
        down_up(r, types[3])
        for _ in range(p4 + 1):
            r.step('bank')
        r.step('btur', 'R').step('bank')
        r.step('rban lban').road(1)

    # which bank type each side needs depends on the circuit's direction
    for types in itertools.product((2, 3), repeat=4):
        try:
            return solve(start, lambda r, p3, p4: build(r, types, p3, p4))
        except SystemExit:
            continue
    raise SystemExit('no banked layout for start %02X' % start)


def tube_track(start, entry, tube, extra):
    """Pipes or highway: every way on and off, straights and specials, both axes."""
    def side(r):
        r.road(1).step(entry)
        r.step(tube)
        for name in extra:
            r.step(name).step(tube)
        r.step(entry).road(1)

    def build(r, p3, p4):
        side(r)
        r.step('turn', 'R', paint=0)
        side(r)
        r.step('turn', 'R', paint=0)
        side(r)
        r.road(p3).step('turn', 'R', paint=0)
        side(r)
        r.road(p4).step('turn', 'R', paint=0)
    return solve(start, build)


def special_track(start):
    """Loops, tunnels, corkscrews, chicanes and slalom, one of each per heading."""
    def side(r):
        for name in ('tunn', 'loop', 'vcor', 'barr'):
            r.road(2).step(name)
        r.road(2).chicane_pair().road(2)

    def build(r, p3, p4):
        side(r)
        r.step('turn', 'R', paint=0)
        side(r)
        r.step('turn', 'R', paint=0)
        side(r)
        r.road(p3).step('turn', 'R', paint=0)
        side(r)
        r.road(p4).step('turn', 'R', paint=0)
    return solve(start, build)


def junction_track(start):
    """T junctions of every surface on every heading; side branches stop short."""
    def side(r):
        for paint in (0, 1, 2):
            for name in ('offl', 'offr'):
                r.road(2).step(name, paint=paint)
        r.road(2)

    def build(r, p3, p4):
        side(r)
        r.step('turn', 'R', paint=0)
        side(r)
        r.step('turn', 'R', paint=0)
        side(r)
        r.road(p3).step('turn', 'R', paint=0)
        side(r)
        r.road(p4).step('turn', 'R', paint=0)
    return solve(start, build)


def fork_track(start):
    """Crossroads of every surface on both axes and every fork; branches stop short."""
    def side(r, crossings):
        if crossings:
            for paint in (0, 1, 2):
                r.road(2).step('inte', paint=paint)
        for name in ('sofl', 'sofr'):
            r.road(3).step(name)
        r.road(3)

    def build(r, p3, p4):
        side(r, True)
        r.step('turn', 'R', paint=0)
        side(r, True)
        r.step('turn', 'R', paint=0)
        side(r, False)
        r.road(p3).step('turn', 'R', paint=0)
        side(r, False)
        r.road(p4).step('turn', 'R', paint=0)
    return solve(start, build)


def plus_plateau(center):
    """A plus-shaped hill with arms of 2: every slope, outer and inner corner."""
    x, y = center
    t = {}
    arms = [(0, 0)] + [(k * dx, k * dy) for k in (1, 2) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))]
    for dx, dy in arms:
        t[(x + dx, y + dy)] = 6
    for k in (1, 2):
        pass
    # inner corners between the arms
    t[(x - 1, y - 1)] = 17
    t[(x + 1, y - 1)] = 16
    t[(x - 1, y + 1)] = 18
    t[(x + 1, y + 1)] = 15
    # the arms' long sides
    t[(x - 1, y - 2)] = 10
    t[(x + 1, y - 2)] = 8
    t[(x - 1, y + 2)] = 10
    t[(x + 1, y + 2)] = 8
    t[(x - 2, y - 1)] = 9
    t[(x + 2, y - 1)] = 9
    t[(x - 2, y + 1)] = 7
    t[(x + 2, y + 1)] = 7
    # the arm tips
    t[(x, y - 3)] = 9
    t[(x, y + 3)] = 7
    t[(x - 3, y)] = 10
    t[(x + 3, y)] = 8
    # outer corners
    t[(x - 1, y - 3)] = 13
    t[(x + 1, y - 3)] = 12
    t[(x - 1, y + 3)] = 14
    t[(x + 1, y + 3)] = 11
    t[(x - 3, y - 1)] = 13
    t[(x - 3, y + 1)] = 14
    t[(x + 3, y - 1)] = 12
    t[(x + 3, y + 1)] = 11
    return t


def hill_track(start, paint, ramps):
    """Crosses a plus-shaped hill on both axes; with ramps it leaves it over ramps."""
    heading = PORT[blocks_of(start)[0][1]][2]
    fwd, right = STEP[heading], STEP[RIGHT[heading]]
    ahead = lambda t: t[0] * fwd[0] + t[1] * fwd[1]
    across = lambda t: t[0] * right[0] + t[1] * right[1]
    # the hill's centre is 8 tiles ahead of the start
    r = Route(start, plus_plateau((fwd[0] * 8, fwd[1] * 8)))
    corner = lambda turn: r.step('turn', turn, paint=paint)

    def cross(second):
        r.road(1, paint)  # up the slope
        r.road(2, paint)
        if second:
            r.through()
        else:
            r.step('inte', paint=paint)
        r.road(2, paint)
        if ramps:  # off the far slope over a ramp, a deck and a ramp down
            r.step('ramp').step('elrd').step('ramp')
        else:
            r.road(3, paint)
        r.road(1, paint)

    r.road(4, paint)  # to the foot of the hill
    cross(False)
    corner('R')
    r.road(6, paint)
    corner('R')
    r.road_until(lambda t: ahead(t) == 8, paint)
    corner('R')
    r.road_until(lambda t: across(t) == 3, paint)  # the far slope of the other axis
    cross(True)
    corner('L')
    r.road_until(lambda t: ahead(t) == -1, paint)
    corner('L')
    r.road_until(lambda t: across(t) == 0, paint)
    corner('L')
    if not r.closed:
        raise Blocked('hill track did not close at %s heading %s' % (r.tile, r.heading))
    return r


def lake_track(start):
    """A circuit around water and all four coast pieces."""
    def build(r, p3, p4):
        r.road(11).step('turn', 'R', paint=0).road(11).step('turn', 'R', paint=0)
        r.road(p3 + 9).step('turn', 'R', paint=0).road(p4 + 9).step('turn', 'R', paint=0)
    route = solve(start, build)
    x, y = 6, -6
    route.terrain.update({(x + dx, y + dy): 1 for dx in range(-1, 2) for dy in range(-1, 2)})
    route.terrain[(x - 2, y - 2)] = 2
    route.terrain[(x + 2, y - 2)] = 3
    route.terrain[(x + 2, y + 2)] = 4
    route.terrain[(x - 2, y + 2)] = 5
    return route


def scenery_track(start):
    """A circuit with every building and plant inside it, spaced on a grid."""
    def build(r, p3, p4):
        r.road(25).step('turn', 'R', paint=0).road(25).step('turn', 'R', paint=0)
        r.road(p3 + 23).step('turn', 'R', paint=0).road(p4 + 23).step('turn', 'R', paint=0)
    route = solve(start, build)
    scenery = [i for i, row in enumerate(TABLE) if row[0] in ('palm', 'cact', 'tree', 'tenn', 'gass', 'barn', 'offi', 'wind', 'boat', 'rest')]
    cells = [(col, row) for row in range(-22, -2, 4) for col in range(3, 24, 4)]
    if len(scenery) > len(cells):
        raise SystemExit('not enough scenery cells: %d for %d' % (len(cells), len(scenery)))
    for ident, (c, s) in zip(scenery, cells):
        anchor = (c, s)
        for tile, byte in route._footprint(ident, anchor):
            route.items[tile] = byte
        route.used.add(ident)
    return route


# Track name, route, scenery byte (0 desert, 1 tropical, 2 alpine, 3 city, 4 country).
TRACKS = [
    ('V01ROAD', lambda: surface_track(0, 0x01), 0),
    ('V02DIRT', lambda: surface_track(1, 0x86), 1),
    ('V03ICE', lambda: surface_track(2, 0x93), 2),
    ('V04RAMPS', lambda: ramps_track(0x87), 3),
    ('V05ELEV', lambda: elevated_track(0x88), 4),
    ('V06SPIRL', lambda: spiral_track(0x89), 1),
    ('V07BANK', lambda: bank_track(0x94), 1),
    ('V08PIPE', lambda: tube_track(0x95, 'spip', 'pipe', ['hpip']), 1),
    ('V09HIWAY', lambda: tube_track(0x96, 'gwro', 'wroa', []), 1),
    ('V10SPEC', lambda: special_track(0xB3), 1),
    ('V11JUNC', lambda: junction_track(0xB4), 1),
    ('V12FORK', lambda: fork_track(0x01), 1),
    ('V13HILL', lambda: hill_track(0x01, 0, False), 1),
    ('V14HILL2', lambda: hill_track(0x01, 0, True), 1),
    ('V15HILL3', lambda: hill_track(0x87, 0, True), 1),
    ('V16HILL4', lambda: hill_track(0x87, 1, False), 1),
    ('V17HILL5', lambda: hill_track(0x88, 2, False), 1),
    ('V18LAKE', lambda: lake_track(0xB5), 1),
    ('V19SCENE', lambda: scenery_track(0x01), 1),
]


def main():
    used = set()
    for name, make, sky in TRACKS:
        try:
            route = make()
            write(name, route, sky)
        except (SystemExit, Blocked) as error:
            print('%-9s NOT BUILT: %s' % (name, error))
            continue
        used |= route.used
        print('%-9s %3d elements placed' % (name, len(route.items)))
    missing = [i for i, row in enumerate(TABLE) if i and not row[0].startswith('?') and i not in used and i < 0xB6]
    print('placeable elements not used:', ' '.join('%02X:%s' % (i, TABLE[i][0]) for i in missing) or 'none')
    hill = sorted({v for table in SUBST.values() for v in table.values()})
    print('hill substitutes reachable:', ' '.join('%02X' % v for v in hill))


if __name__ == '__main__':
    main()
