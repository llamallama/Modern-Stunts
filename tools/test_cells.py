"""The 3x3 cells of the test tracks that gen_test_tracks.py writes and
render_check.sh aims its close-up cameras at."""
SIZE = 30
PITCH = 3
PER_FILE = 81  # cells in one all_items_N.trk


def cells():
    # reading order: top row (north) first, left to right
    for n in range(25, 0, -PITCH):
        for c in range(1, 26, PITCH):
            yield c, n
