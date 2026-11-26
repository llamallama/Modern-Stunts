"""The track object table of game/sim/track_objects.gd, read once for the
tools: run_tests.sh, render_check.sh, gen_test_tracks.py and
gen_validation_tracks.py."""
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _rows():
    path = os.path.join(ROOT, 'game/sim/track_objects.gd')
    src = open(path).read().split('const TERRAIN')[0]
    # name, five numbers (span is the fourth), then the low-detail name
    row = r'\["([^"]*)", (-?\d+), (\d+), (-?\d+), (\d+), (\d+)(?:, "[^"]*")?\]'
    return re.findall(row, src)


TABLE = _rows()


def _terrain_rows():
    path = os.path.join(ROOT, 'game/sim/track_objects.gd')
    block = open(path).read().split('const TERRAIN')[1].split('\n]')[0]
    return re.findall(r'^\t\["', block, re.M)


# Terrain byte 0 is flat ground; the bytes 1 up to the row count are drawn.
TERRAIN_IDS = range(1, len(_terrain_rows()))


def element_ids():
    """Ids of the elements a track can hold: named, and not a '?' filler."""
    return [i for i, r in enumerate(TABLE) if i and r[0] and not r[0].startswith('?')]
