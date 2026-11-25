"""The .TRK file layout the track generators share: a 30x30 item grid, the sky
byte, a 30x30 terrain grid and one closing byte (1802 bytes). Items are stored
north to south, terrain south to north."""

SIZE = 30
FILE_SIZE = 1802

# A piece wider or taller than one tile fills its other tiles with these ids.
FILL_EAST, FILL_NORTH, FILL_NORTH_EAST = 0xFF, 0xFE, 0xFD

ROAD_NS, ROAD_EW = 0x04, 0x05
START_NS, START_NS_BACK, START_EW = 0x01, 0xB3, 0xB4


def fillers(c, n, span):
    """The (column, row north, id) tiles a piece anchored at (c, n) fills.
    Span bit 1 reaches north, bit 2 east, both north east too."""
    if span & 1:
        yield c, n + 1, FILL_NORTH
    if span & 2:
        yield c + 1, n, FILL_EAST
    if span == 3:
        yield c + 1, n + 1, FILL_NORTH_EAST


def pack(items, terrain, sky):
    data = bytes(items) + bytes([sky]) + bytes(terrain) + bytes([0])
    assert len(data) == FILE_SIZE
    return data
