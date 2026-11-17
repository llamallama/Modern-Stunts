#!/usr/bin/env python3
"""Translates the original's routines (PROCS below) into game/sim/bto_data.gd for the interpreter
in game/sim/bto_vm.gd: the track building of seg004.asm from restunts' asm/, the car, camera,
opponent, maths and sound routines from the original listing (asmorig/, beside asm/), the AdLib
driver (tools/drv_listing.py), plus the whole data segment (asm/dseg.asm) at its real offsets,
because the routines index it by real addresses.

Usage: gen_bto.py <restunts>/src/restunts/asm   (ALL_ERRORS=1: list every routine that does not
translate instead of stopping at the first)
The MT-32 driver comes from the game folder (env STUNTS_DIR, default ~/Downloads/stunts).
"""
import base64
import os
import re
import sys

from drv_listing import listing

asm_dir = sys.argv[1]
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def read(name):
    return open(os.path.join(asm_dir, name), errors='replace').read().split('\n')


seg = read('seg004.asm')
# the sound engine (seg007, seg027-029): every routine in them, for game/sim/sound.gd
AUDIO_SEGS = ('seg007.asm', 'seg027.asm', 'seg028.asm', 'seg029.asm')
# the other segments come from the original listing (asmorig, beside asm)
orig_dir = os.path.join(os.path.dirname(os.path.abspath(asm_dir)), 'asmorig')
for extra in ('seg001.asm', 'seg005.asm', 'seg011.asm', 'seg012.asm', 'seg010.asm', 'seg024.asm', 'seg006.asm', 'seg002.asm') + AUDIO_SEGS:
    seg += open(os.path.join(orig_dir, extra), errors='replace').read().split('\n')
seg3 = open(os.path.join(orig_dir, 'seg003.asm'), errors='replace').read().split('\n')
dseg = read('dseg.asm')
structs_inc = read('structs.inc')

PROCS = ['build_track_object', 'subst_hillroad_track', 'bto_auxiliary1', 'track_setup', 'detect_penalty', 'sub_18D60', 'sub_2298C', 'update_frame_camera',
         # the car's tick and what it calls (seg001, seg011, seg012), for game/tools/test_physics_diff.gd
         'update_player_state', 'plane_rotate_op', 'plane_origin_op', 'vec_normalInnerProduct', 'car_car_coll_detect_maybe',
         'mat_mul_vector2', 'carState_rc_op', 'vector_op_unk', 'polarRadius3D', 'mat_invert']
# The maths helpers BtoVm implements natively (seg006, seg010, seg012, seg024). They are translated too, so
# game/tools/test_vm.gd can run the original's code against the native versions; calls from the routines
# above still go to the natives (speed), calls between helpers run the translated code.
HELPERS = ['sin_fast', 'cos_fast', 'polarAngle', 'polarRadius2D', 'multiply_and_scale', 'mat_mul_vector', 'mat_rot_x',
           'mat_rot_y', 'mat_rot_z', 'mat_rot_zxy', 'mat_multiply', '__aFlmul', '__aFldiv', '__aFuldiv']
PROCS += HELPERS
PROCS.append('player_op_tail')  # after the others, so they keep their program counters
# the opponent's route through the track's path (seg004), run by OpponentData.route
PROCS.append('load_opponent_data')
# opponent_op and what it calls besides update_player_state, for game/tools/test_opponent_diff.gd
PROCS += ['opponent_op', 'update_car_speed', 'update_grip', 'car_car_speed_adjust_maybe', 'update_rpm_from_speed', '_abs']
# the air resistance tables of the cars' SIMD (seg001), for game/tools/test_aero.gd
PROCS.append('setup_aero_trackdata')
# the sound engine and the per-tick car sound (seg001's audio_carstate), for game/sim/sound.gd
AUDIO_PROCS = ['audio_carstate', 'sub_18D06', 'frame_callback', 'audio_unk3']
for name in AUDIO_SEGS:
    AUDIO_PROCS += re.findall(r'^(\w+) proc\b', open(os.path.join(orig_dir, name), errors='replace').read(), re.M)
PROCS += AUDIO_PROCS
# the AdLib sound driver (reference/restunts/stunts/AD15.DRV), disassembled by tools/drv_listing.py; the
# game loads it at runtime into a segment of its own, BtoVm.DRIVER_SEG
PROCS.append('ad15_drv')
# the player's steering (player_op calls it before update_grip), for test_opponent_diff.gd's RPL mode;
# last, so the others keep their program counters
PROCS.append('upd_statef20_from_steer_input')
# the MT-32 driver (MT15.DRV of the game folder, a later version than restunts' copy), labeled mt_XXXX;
# after the others, so they keep their program counters
PROCS.append('mt15_drv')
MT15_PATH = os.path.join(os.environ.get('STUNTS_DIR') or os.path.expanduser('~/Downloads/stunts'), 'MT15.DRV')
CODE_SEG = 0xC0DE  # BtoVm.CODE_SEG
REG16 = ['ax', 'cx', 'dx', 'bx', 'sp', 'bp', 'si', 'di']
REG8 = ['al', 'cl', 'dl', 'bl', 'ah', 'ch', 'dh', 'bh']
NAMES = REG16 + REG8 + ['es', 'cs', 'ds', 'ss']
REGIDX = {n: i for i, n in enumerate(NAMES)}  # 0-7 word, 8-15 byte, 16-19 segment registers

OPS = ['mov', 'cmp', 'add', 'sub', 'shl', 'sar', 'test', 'or', 'xchg', 'call', 'push', 'pop', 'les', 'imul',
       'neg', 'inc', 'dec', 'cwd', 'cbw', 'jmp', 'jz', 'jnz', 'jl', 'jle', 'jg', 'jge', 'jb', 'jbe', 'ja', 'jnb',
       'retf', 'and', 'sbb', 'adc', 'xor', 'shr', 'lea', 'movsw', 'idiv', 'rcr', 'div', 'repmovsw', 'mul', 'rcl', 'loop', 'nop', 'jns',
       # the sound engine and the sound driver
       'lds', 'movsb', 'repnescasb', 'not', 'in', 'out', 'stc', 'clc', 'retn', 'callfar', 'callnear',
       # the MT-32 driver
       'rol', 'repmovsb']
OPID = {o: i for i, o in enumerate(OPS)}
NO_OPERANDS = ('retf', 'cwd', 'cbw', 'movsw', 'repmovsw', 'nop', 'movsb', 'repnescasb', 'stc', 'clc', 'retn', 'repmovsb')
SIZES = {'db': 1, 'dw': 2, 'dd': 4}

# Symbols the interpreter reads or fills at run time.
EXPORTS = ['planindex', 'wallindex', 'wallHeight', 'elRdWallRelated', 'current_surf_type', 'byte_4392C',
           'terrainHeight', 'elem_xCenter', 'elem_zCenter', 'wallStartX', 'wallStartZ', 'wallOrientation',
           'trackrows', 'terrainrows', 'trackpos', 'trackpos2', 'trackcenterpos', 'terrainpos', 'terraincenterpos',
           'trackcenterpos2', 'wallptr', 'planptr', 'startcol2', 'startrow2', 'track_angle', 'hillFlag',
           'byte_45635', 'td01_track_file_cpy', 'td02_penalty_related', 'trackdata3', 'td04_aerotable_pl',
           'td05_aerotable_op', 'trackdata6', 'trackdata7', 'td08_direction_related', 'trackdata9',
           'td10_track_check_rel', 'td11_highscores', 'trackdata12', 'td13_rpl_header', 'td14_elem_map_main',
           'td15_terr_map_main', 'td16_rpl_buffer', 'td17_trk_elem_ordered', 'trackdata18', 'trackdata19',
           'td20_trk_file_appnd', 'td21_col_from_path', 'td22_row_from_path', 'trackdata23',
           'lookahead_tiles_tables', 'byte_4616E', 'atantable', 'planindex_copy', 'vec_unk2', 'vec_planerotopresult', 'cameramode', 'custom_camera_distance', 'custom_camera_azimuth_angle', 'custom_camera_elevation_angle', 'word_44D20', 'followOpponentFlag', 'framespersec',
           'oppnentSped', 'unk_46464', 'steerWhlRespTable_ptr', 'steerWhlRespTable_10fps', 'steerWhlRespTable_20fps',
           'track_pieces_counter', 'byte_45D90', 'byte_45E16']

# ---------------------------------------------------------------- data segment


def parse_values(text):
    out = []
    text = text.split(';')[0].strip()
    for part in re.split(r',(?![^()]*\))', text):
        part = part.strip()
        if not part:
            continue
        m = re.match(r'(\d+|[0-9A-Fa-f]+h)\s+dup\s*\((.*)\)$', part)
        if m:
            n = int(m.group(1)[:-1], 16) if m.group(1).endswith('h') else int(m.group(1))
            out.extend((parse_values(m.group(2)) or [0]) * n)
        elif part == '?':
            out.append(0)
        elif part.startswith("'"):
            out.extend(ord(c) for c in part.strip("'"))
        elif re.fullmatch(r'-?[0-9][0-9A-Fa-f]*h', part):
            out.append(int(part[:-1], 16))
        elif re.fullmatch(r'-?\d+', part):
            out.append(int(part))
        else:
            out.append(0)  # symbolic offsets; none of the translated routines read these
    return out


image = bytearray()
labels = {}
types = {}
relocations = []  # (image offset, symbol, field, addend) of `dw offset ...` values
far_relocations = []  # (image offset, symbol) of `dd symbol` far pointers
for line in dseg:
    m = re.match(r'^(\w+)?\s+(db|dw|dd)\b\s*(.*)$', line)
    if not m:
        continue
    label, kind, rest = m.groups()
    if label:
        labels[label] = len(image)
        types[label] = kind
    size = SIZES[kind]
    m = re.match(r'offset\s+(\w+)(?:\.(\w+))?(?:\+([0-9A-Fa-f]+)h?)?\s*(?:;.*)?$', rest.strip())
    if kind == 'dw' and m:
        relocations.append((len(image), m.group(1), m.group(2), int(m.group(3), 16) if m.group(3) else 0))
    md = re.match(r'(?:offset\s+)?([A-Za-z_]\w*)\s*(?:;.*)?$', rest.strip())
    if kind == 'dd' and md:  # a far pointer: offset, then the segment (0 for the data segment, set below)
        far_relocations.append((len(image), md.group(1)))
    for v in parse_values(rest):
        image.extend((v & ((1 << (8 * size)) - 1)).to_bytes(size, 'little'))

# ---------------------------------------------------------------- structs and equates

structs = {}
sdefs = {}  # struct -> {field: (offset, type)}
ROOT_TYPES = {'state': 'GAMESTATE', 'simd_player': 'SIMD', 'gameconfig': 'GAMEINFO'}
fields = {}  # field name -> (offset, size in bytes of one element)
consts = {}
current = None
for line in structs_inc:
    text = line.split(';')[0].strip()
    m = re.match(r'^(\w+)\s+struc\b', text)
    if m:
        current = m.group(1)
        structs[current] = 0
        continue
    if re.match(r'^\w+\s+ends\b', text):
        current = None
        continue
    if current:
        m = re.match(r'^(\w+)\s+(\w+)\s*(.*)$', text)
        if m:
            name, kind, rest = m.groups()
            base = SIZES.get(kind) or structs[kind]
            dup = re.match(r'(\d+|[0-9A-Fa-f]+h)\s+dup', rest)
            count = 1
            if dup:
                count = int(dup.group(1)[:-1], 16) if dup.group(1).endswith('h') else int(dup.group(1))
            sdefs.setdefault(current, {})[name] = (structs[current], kind)
            fields[name] = (structs[current], base)
            fields[current + '.' + name] = (structs[current], base)
            structs[current] += base * count
        continue
    m = re.match(r'^(\w+)\s*=\s*(-?\d+|[0-9][0-9A-Fa-f]*h)$', text)
    if m:
        v = m.group(2)
        consts[m.group(1)] = int(v[:-1], 16) if v.endswith('h') else int(v)

for offset, symbol in far_relocations:
    if symbol in labels:
        image[offset:offset + 4] = labels[symbol].to_bytes(2, 'little') + bytes(2)

for offset, symbol, field, addend in relocations:
    if symbol in labels:
        value = labels[symbol] + (fields[field][0] if field else 0) + addend
        image[offset:offset + 2] = (value & 0xFFFF).to_bytes(2, 'little')

# ---------------------------------------------------------------- procedures

# Code IDA listed as data bytes: byte_3930E (sub_39088) is the target of a jump and decodes as
# 83 7E F0 FF / 75 03 / E9 (cmp word ptr [bp-10h], -1 / jnz +3 / jmp loc_390F7).
CODE_PATCHES = {'byte_3930E     db 131': ['byte_3930E:', '    cmp     word ptr [bp-10h], 0FFFFh', '    jnz     loc_39317'],
                '    db 126': None, '    db 240': None, '    push    word ptr [di+3]': None}

bodies = {}
current = None
for line in seg:
    m = re.match(r'^(\w+) proc\b', line)
    if m and m.group(1) in PROCS:
        current = m.group(1)
        bodies[current] = []
        continue
    if current and re.match(r'^%s endp' % current, line):
        current = None
        continue
    if current:
        if current == 'sub_39088' and line.rstrip() in CODE_PATCHES:
            bodies[current] += CODE_PATCHES[line.rstrip()] or []
            continue
        bodies[current].append(line)

drv_lines, drv_offsets = listing(os.path.join(root, 'reference/restunts/stunts/AD15.DRV'))
bodies['ad15_drv'] = drv_lines
mt_lines, mt_offsets = listing(MT15_PATH, 'mt_')
# DEVIATION (the user's choice): the 1991 MT15.DRV's instrument routine (entry 21h) sends the bend
# range SysEx from cs:191h first, which leaves es:bx there, so its check of the instrument's volume byte
# (+45h) reads its own code (cs:1D6h, never 0) and sends that volume even when it is 0, which silences
# sounds such as the wall hit and crash. The earlier MT15.DRV checks the instrument's byte; so does this,
# by reloading the instrument pointer first as the routine does a few instructions later.
at = mt_lines.index('mt_059F:')
assert mt_lines[at + 1].strip() == 'mov al,byte ptr es:[bx+45h]', mt_lines[at + 1]
mt_lines.insert(at + 1, '    les bx,dword ptr [bp+0Ch]')
bodies['mt15_drv'] = mt_lines

# update_frame_camera: the camera part of update_frame (seg003.asm, from `cmp followOpponentFlag, 0`
# to loc_1A4D6): its local variable names, a prologue, that code, and a return in place of the rest.
start = next(i for i, l in enumerate(seg3) if l.startswith('update_frame proc'))
first = next(i for i in range(start, len(seg3)) if seg3[i].startswith('loc_1A167:'))
last = next(i for i in range(first, len(seg3)) if seg3[i].startswith('loc_1A4D6:'))
header = [l for l in seg3[start + 1:first] if re.match(r'^\s+\w+ = ', l)]
bodies['update_frame_camera'] = header + ['    push    bp', '    mov     bp, sp', '    sub     sp, 154h', '    push    di', '    push    si'] \
    + seg3[first:last] + ['loc_1A4D6:', '    call camera_done', '    pop si', '    pop di', '    mov sp, bp', '    pop bp', '    retf']

# player_op_tail: player_op (seg001.asm) from after update_player_state (`mov al, state.field_45B`) to
# its end, with player_op's local variable names and prologue; game/tools/test_guide_diff.gd runs it
# against TrackGuide.tail.
seg1 = open(os.path.join(orig_dir, 'seg001.asm'), errors='replace').read().split('\n')
start = next(i for i, l in enumerate(seg1) if l.startswith('player_op proc'))
end = next(i for i in range(start, len(seg1)) if seg1[i].startswith('player_op endp'))
first = next(i for i in range(start, end) if seg1[i].strip() == 'mov     al, state.field_45B')
header = [l for l in seg1[start + 1:first] if re.match(r'^\s+\w+ = ', l)]
bodies['player_op_tail'] = header + ['    push    bp', '    mov     bp, sp', '    sub     sp, 52h', '    push    di', '    push    si'] \
    + seg1[first:end]

instrs = []
label_pc = {}
table_defs = {}
local_offsets = {}
local_types = {}
local_structs = {}


def constant(tok):
    if re.fullmatch(r'-?\d+', tok):
        return int(tok)
    if re.fullmatch(r'-?[0-9][0-9A-Fa-f]*h', tok):
        return int(tok[:-1], 16)
    return None


def memory(inner, seg_flag):
    bases = []
    disp = 0
    size = None
    inner = inner.replace('(', '').replace(')', '')
    for part in re.findall(r'[+-]?[^+-]+', inner):
        sign = -1 if part[0] == '-' else 1
        token = part.lstrip('+-').strip()
        if token in ('bx', 'bp', 'si', 'di'):
            bases.append(REGIDX[token])
            continue
        c = constant(token)
        if c is not None:
            disp += sign * c
        elif token in local_offsets:
            disp += sign * local_offsets[token]
            size = local_types[token]
        elif '.' in token and token.split('.')[0] in local_structs:
            offset, size = nested(local_structs[token.split('.')[0]], token.split('.')[1:])
            disp += sign * (local_offsets[token.split('.')[0]] + offset)
        elif token in fields:
            disp += sign * fields[token][0]
            size = 8 if fields[token][1] == 1 else 16
        elif '.' in token and token.split('.')[0] in sdefs:
            offset, size = nested(token.split('.')[0], token.split('.')[1:])
            disp += sign * offset
        else:
            raise KeyError('memory operand: ' + inner)
    while len(bases) < 2:
        bases.append(-1)
    return [2, bases[0], bases[1], disp, seg_flag], size


def nested(struct, path):
    """Offset and size in bits of a dotted field path such as playerstate.car_posWorld1.lx."""
    offset = 0
    for i, name in enumerate(path):
        off, kind = sdefs[struct][name]
        offset += off
        if i == len(path) - 1:
            return offset, 8 if SIZES.get(kind) == 1 else 16
        struct = kind
    raise KeyError(path)


def operand(tok):
    """Returns (encoding, size in bits or None)."""
    tok = tok.strip()
    forced = None
    m = re.match(r'^(byte|word|dword)\s+ptr\s+(.*)$', tok)
    if m:
        forced = 8 if m.group(1) == 'byte' else 16
        tok = m.group(2)
    seg_flag = 0
    m = re.match(r'^(es|cs|ds|ss):(.*)$', tok)
    if m:  # 0 the data segment (ds, or ss through bp), 1 es, 2 cs (the sound driver's own data), 3 ss
        seg_flag = {'es': 1, 'cs': 2, 'ss': 3}.get(m.group(1), 0)
        tok = m.group(2)
    if tok in REGIDX:
        r = REGIDX[tok]
        return [0, r], (8 if 8 <= r < 16 else 16)
    c = constant(tok)
    if c is not None:
        return [1, c], None
    m = re.fullmatch(r'seg\s+(\w+)', tok)
    if m:  # the data segment is at linear 0; every code segment is CODE_SEG, where offsets are program counters
        return [1, 0 if m.group(1) == 'dseg' else CODE_SEG], None
    if tok in consts:
        return [1, consts[tok]], None
    m = re.fullmatch(r'(\w+)((?:\.\w+)+)(?:\+(\w+))?', tok)
    if m and m.group(1) in sdefs:  # a struct field offset used as a number (CARSTATE.car_whlWorldCrds2)
        return [1, nested(m.group(1), m.group(2).strip('.').split('.'))[0] + (constant(m.group(3)) if m.group(3) else 0)], None
    m = re.fullmatch(r'offset\s+(\w+)((?:\.\w+)+)', tok)
    if m and m.group(1) in ROOT_TYPES:
        return [1, labels[m.group(1)] + nested(ROOT_TYPES[m.group(1)], m.group(2).strip('.').split('.'))[0]], None
    m = re.fullmatch(r'\(?offset\s+(\w+)(?:\+(\w+))?\)?', tok)
    if m and m.group(2):  # a data offset plus a constant
        return [1, labels[m.group(1)] + constant(m.group(2))], None
    if m:
        return [1, ('label', m.group(1))], None
    m = re.fullmatch(r'\[(.*)\]', tok)
    if m:
        e, s = memory(m.group(1), seg_flag)
        return e, forced or s
    m = re.fullmatch(r'\(?([A-Za-z_]\w*)((?:\.\w+)*)(?:\+(\w+))?\)?(?:\[(bx|si|di)(?:\+(bx|si|di))?\])?', tok)
    if m and m.group(1) in labels:
        name, field, extra, index, index2 = m.groups()
        addr = labels[name]
        size = {'db': 8, 'dw': 16}.get(types[name])
        if field and name in ROOT_TYPES:
            offset, size = nested(ROOT_TYPES[name], field.strip('.').split('.'))
            addr += offset
        elif field:
            key = field.split('.')[-1]
            addr += fields[key][0]
            size = 8 if fields[key][1] == 1 else 16
        if extra:
            addr += constant(extra)
        return [2, REGIDX[index] if index else -1, REGIDX[index2] if index2 else -1, addr, seg_flag], forced or size
    raise KeyError('operand: ' + tok)


def split_ops(text):
    out, depth, cur = [], 0, ''
    for ch in text:
        if ch in '[(':
            depth += 1
        elif ch in '])':
            depth -= 1
        if ch == ',' and depth == 0:
            out.append(cur)
            cur = ''
        else:
            cur += ch
    if cur.strip():
        out.append(cur)
    return out


def process(proc):
    local_offsets.clear()
    local_types.clear()
    local_structs.clear()
    body = bodies[proc]
    table = None
    code = []
    for line in body:
        text = line.split(';')[0].rstrip()
        m = re.match(r'^\s+(\w[\w.]*)\s*=\s*(byte|word|dword)\s+ptr\s+(-?\d+)', text)
        if m:
            if m.group(1) not in ('s', 'r'):
                local_offsets[m.group(1)] = int(m.group(3))
                local_types[m.group(1)] = 8 if m.group(2) == 'byte' else 16
            continue
        m = re.match(r'^\s+(\w+)\s*=\s*VECTOR ptr\s+(-?\d+)', text)
        if m:
            base = int(m.group(2))
            local_offsets[m.group(1)] = base
            local_types[m.group(1)] = 16
            for offset, axis in enumerate(('vx', 'vy', 'vz')):
                local_offsets[m.group(1) + '.' + axis] = base + offset * 2
                local_types[m.group(1) + '.' + axis] = 16
            continue
        m = re.match(r'^\s+(\w+)\s*=\s*([A-Z]\w*)\s+ptr\s+(-?\d+)', text)
        if m:  # other struct typed locals (MATRIX, VECTORLONG, RECTANGLE)
            local_offsets[m.group(1)] = int(m.group(3))
            local_types[m.group(1)] = 16
            local_structs[m.group(1)] = m.group(2)
            continue
        m = re.match(r'^(\w+)\s+dw offset (\w+)', text)
        if m:
            table = m.group(1)
            table_defs[table] = [m.group(2)]
            continue
        m = re.match(r'^\s+dw offset (\w+)', text)
        if m:
            table_defs[table].append(m.group(1))
            continue
        code.append(text)
    label_pc[proc] = len(instrs)
    for raw in code:
        if not raw.strip() or re.match(r'^\w*\s+(db|dw)\s', raw) and not re.match(r'^\w+\s+db\s.*;\s*code', raw):
            continue
        m = re.match(r'^(\w+):\s*(.*)$', raw)
        if m:
            label_pc[m.group(1)] = len(instrs)
            raw = m.group(2)
            if not raw.strip():
                continue
        m = re.match(r'^\s*(\w+)\s*(.*)$', raw)
        op, rest = m.group(1), m.group(2).strip()
        if op in ('smart', 'nosmart', 'align'):
            continue
        if op == 'repne' and rest == 'movsw':
            op, rest = 'repmovsw', ''
        if op == 'rep' and rest == 'movs byte ptr es:[di],byte ptr ds:[si]':
            op, rest = 'repmovsb', ''
        if op == 'repne' and rest == 'scasb':
            op, rest = 'repnescasb', ''
        if op not in OPID:
            raise ValueError('unsupported in %s: %s' % (proc, raw))
        if op in NO_OPERANDS:
            instrs.append([OPID[op], 16, None, None])
            continue
        if op == 'callnear':  # the driver's call through a table of its own offsets
            e, _ = operand(rest)
            instrs.append([OPID['callnear'], 16, e, None])
            continue
        if op == 'call' and ('[' in rest or rest.startswith('dword ptr') or types.get(rest.strip()) == 'dd'):
            # through a far pointer in memory: the sound driver's entries, callbacks (BtoVm._call_far)
            e, _ = operand(rest.replace('dword ptr', '').strip())
            instrs.append([OPID['callfar'], 16, e, None])
            continue
        if op.startswith('j') or op in ('call', 'loop'):
            target = rest.replace('short ', '').replace('near ptr ', '').strip()
            if op == 'call' and target in HELPERS and proc not in HELPERS:
                instrs.append([OPID[op], 16, ['native', target], None])
                continue
            if op == 'call' and 'near ptr' not in rest and target in PROCS:
                # a far call from another segment: the CPU pushes cs itself, the routine's retf pops it
                instrs.append([OPID['push'], 16, [0, REGIDX['cs']], None])
            mt = re.fullmatch(r'(?:word ptr )?cs:(\w+)\[(bx|di|si)\]', target)
            instrs.append([OPID[op], 16, ['tbl', mt.group(1), REGIDX[mt.group(2)]] if mt else ['label', target], None])
            continue
        encoded = []
        sizes = []
        for part in split_ops(rest):
            e, s = operand(part)
            encoded.append(e)
            sizes.append(s)
        known = [x for x in sizes if x is not None]
        size = 8 if 8 in known else (known[0] if known else 16)
        if op in ('shl', 'sar', 'shr', 'rcr', 'rcl'):
            size = sizes[0] or 16
        if op == 'lea':
            size = 16
        instrs.append([OPID[op], size] + encoded + [None] * (2 - len(encoded)))


errors = {}
for proc in PROCS:
    if os.environ.get('ALL_ERRORS'):
        try:
            process(proc)
        except (KeyError, ValueError) as e:
            errors.setdefault(str(e), proc)
    else:
        process(proc)
if errors:
    for e, p in errors.items():
        print(p, e)
    sys.exit(1)

for ins in instrs:
    for k in (2, 3):
        o = ins[k]
        if isinstance(o, list) and o[0] == 'label':
            ins[k] = ['pc', label_pc[o[1]]] if o[1] in label_pc else ['native', o[1]]
        elif isinstance(o, list) and o[0] == 1 and isinstance(o[1], tuple):
            o[1] = label_pc[o[1][1]] if o[1][1] in label_pc else labels[o[1][1]]


for offset, symbol in far_relocations:
    if symbol not in labels and symbol in label_pc:
        image[offset:offset + 4] = label_pc[symbol].to_bytes(2, 'little') + CODE_SEG.to_bytes(2, 'little')


def enc(o):
    if o is None:
        return 'null'
    if o[0] == 'pc':
        return '[3, %d]' % o[1]
    if o[0] == 'tbl':
        return '[4, "%s", %d]' % (o[1], o[2])
    if o[0] == 'native':
        return '[5, "%s"]' % o[1]
    return '[' + ', '.join(str(x) for x in o) + ']'


out = ['# Generated by tools/gen_bto.py from restunts seg004.asm and dseg.asm. Do not edit.',
       'class_name BtoData', '', '## Opcode names, index = opcode.',
       'const OPS := [' + ', '.join('"%s"' % o for o in OPS) + ']', '',
       '## [opcode, size in bits, destination, source]; operands: [0, reg] [1, imm]',
       '## [2, base1, base2, disp, segment: 0 ds (ss through bp), 1 es, 2 cs, 3 ss] [3, pc] [4, table] [5, native].', 'const PROGRAM := [']
for ins in instrs:
    out.append('\t[%d, %d, %s, %s],' % (ins[0], ins[1], enc(ins[2]), enc(ins[3])))
out += [']', '', 'const ENTRY := ' + repr({p: label_pc[p] for p in PROCS}).replace("'", '"'), '']
# a table whose targets were not translated (fliphandlers inside mat_invert's listing) is left out
tabs = {name: [label_pc[l] for l in lbls] for name, lbls in table_defs.items() if all(l in label_pc for l in lbls)}
out += ['const TABLES := ' + repr(tabs).replace("'", '"'), '']
out += ['## The sound drivers by name (audiodriverstring): their code offsets -> program counters (BtoVm._call_far,',
        '## callnear), and the file size each was translated from.',
        'const DRIVERS := ' + repr({'ad15': {o: label_pc['drv_%04X' % o] for o in drv_offsets},
                                    'mt15': {o: label_pc['mt_%04X' % o] for o in mt_offsets}}).replace("'", '"'),
        'const DRIVER_SIZES := ' + repr({'ad15': os.path.getsize(os.path.join(root, 'reference/restunts/stunts/AD15.DRV')),
                                         'mt15': os.path.getsize(MT15_PATH)}).replace("'", '"'), '']
out += ['## The data segment at its real offsets, base64.',
        'const IMAGE := "%s"' % base64.b64encode(bytes(image)).decode(), '']
symbols = {k: labels[k] for k in EXPORTS}
# struct fields the interpreter sets: build_track_object reads state.game_inputmode
symbols['state.game_inputmode'] = labels['state'] + fields['game_inputmode'][0]
for path in ('game_frame', 'game_vec1', 'field_3F7', 'field_45B', 'field_45C', 'playerstate.car_posWorld1.ly', 'playerstate.car_rotate', 'playerstate.car_crashBmpFlag', 'playerstate.car_vec_unk3', 'playerstate.field_48', 'playerstate.field_B6', 'playerstate.car_trackdata3_index', 'game_startcol', 'game_startcol2', 'game_startrow', 'game_startrow2', 'playerstate.car_posWorld1.lx', 'playerstate.car_posWorld1.lz',
             # player_op_tail (game/tools/test_guide_diff.gd)
             'field_45D', 'field_2F2', 'field_2F4', 'game_penalty', 'playerstate.field_CD', 'playerstate.field_CE',
             # opponent_op (game/tools/test_opponent_diff.gd)
             'field_3F9', 'field_45E', 'field_3FA'):
    symbols['state.' + path] = labels['state'] + nested('GAMESTATE', path.split('.'))[0]
symbols['state.playerstate'] = labels['state'] + nested('GAMESTATE', ['playerstate'])[0]
symbols['state.opponentstate'] = labels['state'] + nested('GAMESTATE', ['opponentstate'])[0]
symbols['simd_player'] = labels['simd_player']
symbols['simd_opponent'] = labels['simd_opponent']
# the sound engine's variables that game/sim/sound.gd sets or reads
for name in ('audio_filetemp', 'audiodriverstring', 'audiodriverstring2', 'audiodriverbinary', 'unk_3E7FC', 'unk_3E82C',
             'aEng1', 'aEng', 'word_43964', 'word_4408C', 'byte_459D8', 'byte_42D26', 'byte_42D2A', 'word_44D1E',
             'word_449E4', 'word_443F4', 'byte_3BE02', 'word_4499C', 'byte_442E4', 'word_46468', 'byte_449DA',
             'byte_46467', 'trackdata9', 'timer_callback_counter', 'timer_copy_unk'):
    symbols[name] = labels[name]
for path in ('game_vec3', 'game_frame_in_sec', 'game_frames_per_sec'):
    symbols['state.' + path] = labels['state'] + nested('GAMESTATE', [path])[0]
for name in ('game_replay_mode', 'is_in_replay', 'penalty_time', 'show_penalty_counter', 'mat_unk', 'mat_y0', 'mat_y100', 'mat_y200', 'mat_y300'):
    symbols[name] = labels[name]
symbols['simd_player.car_height'] = labels['simd_player'] + nested('SIMD', ['car_height'])[0]
symbols['gameconfig.game_opponenttype'] = labels['gameconfig'] + nested('GAMEINFO', ['game_opponenttype'])[0]
out += ['## Real data segment offsets of the symbols the interpreter uses.',
        'const SYMBOLS := ' + repr(symbols).replace("'", '"'), '']
ups, upe = label_pc['update_player_state'], label_pc['plane_rotate_op']
out += ['## Labels inside update_player_state, pc -> name, for the physics test to print the path taken.',
        'const UPS_LABELS := ' + repr({pc: name for name, pc in label_pc.items() if ups <= pc < upe}).replace("'", '"'), '']
out += ['## Field offsets of the structs the physics test fills and reads.',
        'const STRUCTS := ' + repr({name: {f: v[0] for f, v in sdefs[name].items()} for name in ('CARSTATE', 'SIMD')}).replace("'", '"')]
open(os.path.join(root, 'game/sim/bto_data.gd'), 'w').write('\n'.join(out) + '\n')
print('instructions:', len(instrs), 'image bytes:', len(image), 'tables:', list(tabs))
