class_name SteerTable
extends RefCounted
## Steering response per tick: steerWhlRespTable_20fps (TABLE_10: _10fps).
## Index ((speed2 >> 10) & 0xFC) + input: none, left, right, unused.

const TABLE: Array[int] = [0, 8, -8, 0, 0, 7, -7, 0, 0, 6, -6, 0, 0, 5, -5, 0, 0, 4, -4, 0, 0, 4, -4, 0, 0, 3, -3, 0, 0, 3, -3, 0, 0, 2, -2, 0, 0, 2, -2, 0, 0, 2, -2, 0, 0, 1, -1, 0, 0, 1, -1, 0, 0, 1, -1, 0, 0, 1, -1, 0, 0, 1, -1, 0]

const TABLE_10: Array[int] = [0, 16, -16, 0, 0, 14, -14, 0, 0, 12, -12, 0, 0, 10, -10, 0, 0, 8, -8, 0, 0, 8, -8, 0, 0, 6, -6, 0, 0, 6, -6, 0, 0, 4, -4, 0, 0, 4, -4, 0, 0, 4, -4, 0, 0, 2, -2, 0, 0, 2, -2, 0, 0, 1, -1, 0, 0, 1, -1, 0, 0, 1, -1, 0]
