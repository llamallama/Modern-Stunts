"""The track object table of game/sim/track_objects.gd, read once for the
tools: run_tests.sh, render_check.sh, gen_test_tracks.py and
gen_validation_tracks.py."""
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TERRAIN_IDS = range(1, 19)  # terrain byte 0 is flat ground; the game checks 19 rows


def _rows():
    path = os.path.join(ROOT, 'game/sim/track_objects.gd')
    src = open(path).read().split('const TERRAIN')[0]
    # name, then six numbers (span is the fifth), then the low-detail name
    row = r'\["([^"]*)", (-?\d+), (\d+), (-?\d+), (\d+), (\d+)(?:, "[^"]*")?\]'
    return re.findall(row, src)


TABLE = _rows()


def element_ids():
    """Ids of the elements a track can hold: named, and not a '?' filler."""
    return [i for i, r in enumerate(TABLE) if i and r[0] and not r[0].startswith('?')]
