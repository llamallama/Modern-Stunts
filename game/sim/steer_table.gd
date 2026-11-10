class_name SteerTable
extends RefCounted
## Steering wheel response per tick at 20 ticks per second (restunts
## steerWhlRespTable_20fps). Four signed bytes per speed bucket, indexed by
## ((speed2 >> 10) & 0xFC) + input: none, left, right, unused.

const TABLE: Array[int] = [0, 8, -8, 0, 0, 7, -7, 0, 0, 6, -6, 0, 0, 5, -5, 0, 0, 4, -4, 0, 0, 4, -4, 0, 0, 3, -3, 0, 0, 3, -3, 0, 0, 2, -2, 0, 0, 2, -2, 0, 0, 2, -2, 0, 0, 1, -1, 0, 0, 1, -1, 0, 0, 1, -1, 0, 0, 1, -1, 0, 0, 1, -1, 0]
