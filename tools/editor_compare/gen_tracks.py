#!/usr/bin/env python3
"""The generated tracks of scenarios.txt, for the track check's messages that one-tile edits of DEFAULT
cannot reach. Each was made for one track_setup result and checked in the original (DOSBox).

  gen_tracks.py DIR   writes DIR/<name>.trk

Item rows are in file order (row 0 first; "north" is row - 1).
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from trk_file import (FILE_SIZE, FILL_EAST, FILL_NORTH, FILL_NORTH_EAST, ROAD_EW, ROAD_NS,  # noqa: E402
                      START_EW, START_NS, START_NS_BACK)

T_NE, T_NW, T_SE, T_SW = 0x06, 0x07, 0x08, 0x09
CROSS = 0x4A


def blank():
    return bytearray(FILE_SIZE)


def put(b, r, c, v):
    b[r * 30 + c] = v


def put2x2(b, r, c, v):
    """A two-by-two piece anchored at (r, c): 0xFF to its right, 0xFE above, 0xFD above right."""
    put(b, r, c, v); put(b, r, c + 1, FILL_EAST); put(b, r - 1, c, FILL_NORTH); put(b, r - 1, c + 1, FILL_NORTH_EAST)


def rect(b, top, left, bottom, right, start_row):
    """A rectangular loop of roads with the start line on its left side."""
    for c in range(left + 1, right):
        put(b, top, c, ROAD_EW); put(b, bottom, c, ROAD_EW)
    for r in range(top + 1, bottom):
        put(b, r, left, ROAD_NS); put(b, r, right, ROAD_NS)
    put(b, top, left, T_SE); put(b, top, right, T_SW); put(b, bottom, left, T_NE); put(b, bottom, right, T_NW)
    put(b, start_row, left, START_NS)


def runway():
    """"Straightaway before jump is too short": a ramp, a gap and a ramp just after a corner."""
    b = blank(); rect(b, 5, 10, 20, 14, 12)
    put(b, 17, 14, 0x26); put(b, 18, 14, 0); put(b, 19, 14, 0x27)
    return b


def many():
    """"Too many track pieces": a road snaking up and down 28 columns, then across the map four times
    through crossroads, past 900 path steps before it ends."""
    b = blank()
    rows = (24, 18, 12, 6)
    for c in range(1, 29):
        for r in range(2, 28):
            put(b, r, c, CROSS if r in rows else ROAD_NS)
    for c in range(1, 29, 2):
        put(b, 1, c, T_SE); put(b, 1, c + 1, T_SW)
    for c in range(2, 28, 2):
        put(b, 28, c, T_NE); put(b, 28, c + 1, T_NW)
    put(b, 26, 1, START_NS_BACK)
    put(b, 28, 28, T_NE); put(b, 28, 29, T_NW)
    for r in range(25, 28):
        put(b, r, 29, ROAD_NS)
    put(b, 24, 29, T_SW); put(b, 24, 0, T_NE)
    for r in range(19, 24):
        put(b, r, 0, ROAD_NS)
    put(b, 18, 0, T_SE); put(b, 18, 29, T_NW)
    for r in range(13, 18):
        put(b, r, 29, ROAD_NS)
    put(b, 12, 29, T_SW); put(b, 12, 0, T_NE)
    for r in range(7, 12):
        put(b, r, 0, ROAD_NS)
    put(b, 6, 0, T_SE); put(b, 6, 29, ROAD_EW)
    return b


def stack():
    """"Path stack overflow": seven columns of 13 splits (0x5D), each opening a branch."""
    b = blank()
    xs = [3, 7, 11, 15, 19, 23, 27]
    for i, x in enumerate(xs):
        for ar in range(27, 2, -2):
            put2x2(b, ar, x - 1, 0x5D)
        put(b, 1, x, T_SE); put(b, 1, x + 1, T_SW)
        for r in range(2, 28):
            put(b, r, x + 1, ROAD_NS)
        if i + 1 < len(xs):
            put(b, 28, x + 1, T_NE); put(b, 28, x + 2, ROAD_EW); put(b, 28, x + 3, ROAD_EW); put(b, 28, x + 4, T_NW)
    put(b, 28, 2, START_EW); put(b, 28, 3, T_NW)
    return b


def two_splits(upper):
    """Two splits on a loop's left side, the lower one's branch joined to the upper one's."""
    b = blank(); rect(b, 1, 3, 28, 8, 26)
    put2x2(b, 22, 2, 0x57); put2x2(b, 8, 2, upper)
    put(b, 22, 1, T_NE); put(b, 8, 1, T_SE)
    for r in range(9, 22):
        put(b, r, 1, ROAD_NS)
    return b


TRACKS = {
    "runway": runway,
    "many": many,
    "stack": stack,
    "wrongway": lambda: two_splits(0x57),  # both open the same way: "Track allows travelling wrong way"
    "twosplit": lambda: two_splits(0x5D),  # "Track ok."
}


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, make in TRACKS.items():
        open(os.path.join(out, name + ".trk"), "wb").write(bytes(make()))


if __name__ == "__main__":
    main()
