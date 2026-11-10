#!/usr/bin/env python3
"""Translates restunts' build_track_object and subst_hillroad_track (seg004.asm)
into game/sim/bto_data.gd: a decoded instruction list plus the read-only data
those procedures index (dseg.asm), for the interpreter in game/sim/bto_vm.gd.

Usage: gen_bto.py <restunts>/src/restunts/asm
"""
import os
import re
import sys

asm_dir = sys.argv[1]
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
seg = open(os.path.join(asm_dir, 'seg004.asm'), errors='replace').read().split('\n')
dseg = open(os.path.join(asm_dir, 'dseg.asm'), errors='replace').read().split('\n')

REG16 = ['ax', 'cx', 'dx', 'bx', 'sp', 'bp', 'si', 'di']
REG8 = ['al', 'cl', 'dl', 'bl', 'ah', 'ch', 'dh', 'bh']
NAMES = REG16 + REG8 + ['es', 'cs']
REGIDX = {n: i for i, n in enumerate(NAMES)}  # 0-7 word regs, 8-15 byte regs, 16 es, 17 cs

# ---------------------------------------------------------------- dseg image
CONSTS = {'grass': 4, 'water': 5}


def parse_values(text):
    """Values of a db/dw/dd directive operand list as ints."""
    out = []
    text = text.split(';')[0].strip()
    for part in re.split(r',(?![^()]*\))', text):
        part = part.strip()
        if not part:
            continue
        m = re.match(r'(\d+|[0-9A-Fa-f]+h)\s+dup\s*\((.*)\)$', part)
        if m:
            n = int(m.group(1)[:-1], 16) if m.group(1).endswith('h') else int(m.group(1))
            inner = parse_values(m.group(2))
            out.extend((inner or [0]) * n)
        elif part == '?':
            out.append(0)
        elif part.startswith("'"):
            out.extend(ord(c) for c in part.strip("'"))
        elif re.fullmatch(r'-?[0-9][0-9A-Fa-f]*h', part):
            out.append(int(part[:-1], 16))
        elif re.fullmatch(r'-?\d+', part):
            out.append(int(part))
        else:
            out.append(0)  # symbolic (offsets): unused here
    return out


image = bytearray()
labels = {}
types = {}
for line in dseg:
    m = re.match(r'^(\w+)?\s+(db|dw|dd)\s+(.*)$', line.rstrip()) or re.match(r'^(\w+)\s+(db|dw|dd)\s*$', line)
    if not m:
        m2 = re.match(r'^\s+(db|dw|dd)\s+(.*)$', line)
        if not m2:
            continue
        label, kind, rest = None, m2.group(1), m2.group(2)
    else:
        label, kind, rest = m.group(1), m.group(2), m.group(3) if m.lastindex >= 3 else ''
    if label and not line.startswith(' '):
        labels[label] = len(image)
        types[label] = kind
    size = {'db': 1, 'dw': 2, 'dd': 4}[kind]
    for v in parse_values(rest):
        image.extend((v & ((1 << (8 * size)) - 1)).to_bytes(size, 'little'))

# ---------------------------------------------------------------- proc text
procs = {}
current = None
for line in seg:
    m = re.match(r'^(build_track_object|subst_hillroad_track) proc', line)
    if m:
        current = m.group(1)
        procs[current] = []
        continue
    if current and re.match(r'^%s endp' % current, line):
        current = None
        continue
    if current:
        procs[current].append(line)
# jump tables live after the proc body inside the text range
tables_text = []
grab = False
for line in seg:
    if re.match(r'^(bto_branches|off_1F87E)\s', line) or re.match(r'^\s+dw offset', line):
        grab = True
    if grab:
        tables_text.append(line)
    if grab and not re.match(r'^(\w+\s+)?\s*dw offset', line.strip() if line.strip().startswith('dw') else line):
        pass

local_types = {}
local_offsets = {}
instrs = []  # (op, size, a, b)
label_pc = {}
table_defs = {}  # name -> list of labels

OPS = ['mov', 'cmp', 'add', 'sub', 'shl', 'sar', 'test', 'or', 'xchg', 'call', 'push', 'pop', 'les', 'imul',
       'neg', 'inc', 'dec', 'cwd', 'cbw', 'jmp', 'jz', 'jnz', 'jl', 'jle', 'jg', 'jge', 'jb', 'jbe', 'ja', 'jnb',
       'retf', 'and', 'sbb', 'adc', 'xor', 'shr']
OPID = {o: i for i, o in enumerate(OPS)}

# scalar data and table symbols placed in the interpreter's memory
placed = {}  # name -> address
mem_blobs = []  # (address, bytes)
next_addr = [0x0200]
runtime_syms = {  # filled by the interpreter: name -> byte size
    'trkObjectList': 216 * 14, 'terraincenterpos': 62, 'trackcenterpos2': 62, 'trackcenterpos': 62,
    'trackrows': 62, 'terrainrows': 62, 'trackpos': 64, 'trackpos2': 64, 'terrainpos': 64,
    'td14_elem_map_main': 4, 'td15_terr_map_main': 4, 'wallptr': 4, 'planptr': 4, 'current_planptr': 4,
    'planindex': 2, 'wallindex': 2, 'wallHeight': 2, 'elRdWallRelated': 2, 'corkFlag': 1, 'current_surf_type': 1,
    'byte_4392C': 1, 'terrainHeight': 2, 'elem_xCenter': 2, 'elem_zCenter': 2, 'wallStartX': 2, 'wallStartZ': 2,
    'wallOrientation': 2, 'state.game_inputmode': 1,
    'argScratch': 16, 'wallDataBlock': 191 * 6 + 12, 'elemMapBlock': 900, 'terrMapBlock': 900,
}
for name, size in runtime_syms.items():
    placed[name] = next_addr[0]
    next_addr[0] += (size + 3) & ~1
placed_types = {}


def sym_addr(name, extra=0):
    """Address of a data symbol; read-only tables are copied with their neighbourhood."""
    if name in placed:
        return placed[name] + extra
    if name not in labels:
        raise KeyError(name)
    start = labels[name]
    blob = bytes(image[start:start + 160])
    addr = next_addr[0]
    mem_blobs.append((addr, blob))
    placed[name] = addr
    placed_types[name] = types[name]
    next_addr[0] += len(blob) + 2
    return addr + extra


def num(tok):
    tok = tok.strip()
    if tok.endswith('h'):
        return int(tok[:-1], 16)
    return int(tok)


def parse_const(expr):
    m = re.fullmatch(r"(-?\d+|[0-9A-Fa-f]+h)", expr)
    if m:
        return num(expr)
    return None


def operand(tok, hint_size, proc):
    """Returns (encoded operand, size or None). Encoding: [0, reg] | [1, imm] | [2, base1, base2, disp]."""
    tok = tok.strip()
    tok = re.sub(r'^(byte|word)\s+ptr\s+', lambda m: '@' + m.group(1)[0] + ' ', tok)
    size = None
    if tok.startswith('@b '):
        size, tok = 8, tok[3:]
    elif tok.startswith('@w '):
        size, tok = 16, tok[3:]
    tok = re.sub(r'^(es|cs|ds):', '', tok)
    if tok in REGIDX:
        r = REGIDX[tok]
        return [0, r], (8 if 8 <= r < 16 else 16)
    c = parse_const(tok)
    if c is not None:
        return [1, c], None
    m = re.fullmatch(r'offset\s+(\w+)', tok)
    if m:
        if m.group(1) in placed or (m.group(1) in labels and not m.group(1).startswith(('code_', 'loc_'))):
            return [1, sym_addr(m.group(1))], None
        return [1, ('label', m.group(1))], None
    if tok in CONSTS:
        return [1, CONSTS[tok]], None
    # memory operand forms
    m = re.fullmatch(r'\[bp([+-][\w.]+(?:[+-]\d+h?)?)\]', tok)
    if m:
        expr = m.group(1)
        sign = -1 if expr[0] == '-' else 1
        body = expr[1:]
        base = body
        extra = 0
        mm = re.fullmatch(r'([\w.]+)([+-]\d+h?)?', body)
        # [bp+var_name+2] or [bp+var_name]
        mm = re.fullmatch(r'([A-Za-z_][\w.]*)(?:([+-])(\d+h?))?', body)
        if mm and mm.group(1) in local_offsets:
            off = local_offsets[mm.group(1)]
            if mm.group(2):
                off += (1 if mm.group(2) == '+' else -1) * num(mm.group(3))
            return [2, 5, -1, off], local_types.get(mm.group(1), 16)
        if mm is None and re.fullmatch(r'\d+h?', body):
            return [2, 5, -1, sign * num(body)], None
        raise KeyError('bp ' + tok)
    m = re.fullmatch(r'\[(b[xp]|si|di)(?:\+(b[xp]|si|di))?(?:([+-])([\w.]+))?\]', tok)
    if m:
        d = 0
        if m.group(3):
            if re.fullmatch(r'[\w.]+', m.group(4)) and not parse_const(m.group(4)):
                d = struct_off(m.group(4))
            else:
                d = (1 if m.group(3) == '+' else -1) * num(m.group(4))
        b2 = REGIDX[m.group(2)] if m.group(2) else -1
        return [2, REGIDX[m.group(1)], b2, d], None
    # name[bx], name+2[di], (name+2)[di], name
    m = re.fullmatch(r'\(?([A-Za-z_][\w.]*)(?:\+(\d+))?\)?(?:\[(bx|si|di)\])?', tok)
    if m:
        name = m.group(1)
        extra = int(m.group(2)) if m.group(2) else 0
        if '.' in name and name.split('.')[0] == 'trkObjectList':
            field = name.split('.')[1]
            base = sym_addr('trkObjectList') + struct_off(field)
            return [2, REGIDX[m.group(3)] if m.group(3) else -1, -1, base + extra], (16 if field in ('ss_rotY', 'ss_trkObjInfoPtr', 'ss_shapePtr', 'ss_loShapePtr') else 8)
        if name == 'state.game_inputmode':
            return [2, -1, -1, sym_addr(name)], 8
        a = sym_addr(name, extra)
        t = placed_types.get(name) or {'db': 'db', 'dw': 'dw', 'dd': 'dd'}.get(types.get(name, ''), None)
        sz = None
        if name in runtime_syms:
            sz = {1: 8, 2: 16, 4: 16}.get(runtime_syms[name]) if runtime_syms[name] <= 4 else None
            if name in ('planindex', 'wallindex', 'wallHeight', 'elRdWallRelated', 'terrainHeight', 'elem_xCenter',
                        'elem_zCenter', 'wallStartX', 'wallStartZ', 'wallOrientation'):
                sz = 16
        elif types.get(name) == 'db':
            sz = 8
        elif types.get(name) == 'dw':
            sz = 16
        return [2, REGIDX[m.group(3)] if m.group(3) else -1, -1, a], sz
    raise KeyError(tok)


STRUCT_FIELDS = {'ss_trkObjInfoPtr': 0, 'ss_rotY': 2, 'ss_shapePtr': 4, 'ss_loShapePtr': 6, 'ss_ssOvelay': 8,
                 'ss_surfaceType': 9, 'ss_ignoreZBias': 10, 'ss_multiTileFlag': 11, 'ss_physicalModel': 12,
                 'scene_unk5': 13}


def struct_off(field):
    field = field.replace('TRACKOBJECT.', '')
    if field in STRUCT_FIELDS:
        return STRUCT_FIELDS[field]
    raise KeyError(field)


def clean(line):
    line = line.split(';')[0].rstrip()
    return line


def process(proc_name, body):
    local_types.clear()
    local_offsets.clear()
    # equates
    for line in body:
        m = re.match(r'^\s+(\w[\w.]*)\s*=\s*(byte|word|dword)\s+ptr\s+(-?\d+)', clean(line))
        if m:
            name = m.group(1)
            if name in ('s', 'r'):
                continue
            local_offsets[name] = int(m.group(3))
            local_types[name] = 8 if m.group(2) == 'byte' else 16
        m = re.match(r'^\s+(\w+)\s*=\s*(\w+) ptr (-?\d+)', clean(line))
    # VECTOR typed locals (name = VECTOR ptr -N) occupy 3 words with fields
    for line in body:
        m = re.match(r'^\s+(\w+)\s*=\s*VECTOR ptr\s+(-?\d+)', clean(line))
        if m:
            name, off = m.group(1), int(m.group(2))
            local_offsets[name] = off
            local_offsets[name + '.vx'] = off
            local_offsets[name + '.vy'] = off + 2
            local_offsets[name + '.vz'] = off + 4
            for f in ('.vx', '.vy', '.vz'):
                local_types[name + f] = 16
    start_pc = len(instrs)
    label_pc[proc_name] = start_pc
    for line in body:
        raw = clean(line)
        if not raw.strip():
            continue
        if re.match(r'^\s+(\w[\w.]*)\s*=', raw):
            continue
        if re.match(r'^\s+(db|dw)\s', raw) and 'offset' not in raw:
            continue  # alignment padding
        m = re.match(r'^(\w+):\s*(.*)$', raw)
        if m:
            label_pc[m.group(1)] = len(instrs)
            raw = m.group(2)
            if not raw.strip():
                continue
        m = re.match(r'^\s*(\w+)\s+(.*)$', raw) or re.match(r'^\s*(\w+)\s*$', raw)
        if not m:
            continue
        op = m.group(1)
        rest = m.group(2).strip() if m.lastindex and m.lastindex >= 2 else ''
        if op in ('smart', 'nosmart', 'align'):
            continue
        if op == 'ret':
            op = 'retf'
        if op not in OPID:
            raise ValueError('unsupported ' + raw)
        if op in ('retf', 'cwd', 'cbw'):
            instrs.append([OPID[op], 16, None, None])
            continue
        if op.startswith('j') or op == 'call':
            tgt = rest.replace('short ', '').replace('near ptr ', '').strip()
            mt = re.fullmatch(r'word ptr cs:(\w+)\[bx\]', tgt) or re.fullmatch(r'cs:(\w+)\[bx\]', tgt)
            if mt:
                instrs.append([OPID[op], 16, ['table', mt.group(1)], None])
            else:
                instrs.append([OPID[op], 16, ['label', tgt], None])
            continue
        parts = split_ops(rest)
        encoded = []
        size = None
        sizes = []
        for p in parts:
            e, s = operand(p, None, proc_name)
            encoded.append(e)
            sizes.append(s)
        known = [x for x in sizes if x is not None]
        size = 8 if 8 in known else (known[0] if known else 16)
        if op in ('shl', 'sar', 'shr'):
            size = sizes[0] or 16
        instrs.append([OPID[op], size] + encoded + [None] * (2 - len(encoded)))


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


def parse_jump_tables():
    cur = None
    for line in tables_text:
        raw = clean(line)
        m = re.match(r'^(\w+)\s+dw offset (\w+)', raw)
        if m:
            cur = m.group(1)
            table_defs[cur] = [m.group(2)]
            continue
        m = re.match(r'^\s+dw offset (\w+)', raw)
        if m and cur:
            table_defs[cur].append(m.group(1))


# bto_branches / off_1F87E are inside build_track_object's body; pull them out of it
bto = procs['build_track_object']
tables_text = bto
parse_jump_tables()
process('build_track_object', [l for l in bto if not re.match(r'^(bto_branches|off_1F87E)\b', l) and not re.match(r'^\s+dw offset', l)])
process('subst_hillroad_track', procs['subst_hillroad_track'])

# resolve labels
for ins in instrs:
    for k in (2, 3):
        o = ins[k]
        if isinstance(o, list) and o and o[0] == 'label':
            ins[k] = ['pc', label_pc[o[1]]] if o[1] in label_pc else ['native', o[1]]
        elif isinstance(o, list) and o and o[0] == 'table':
            ins[k] = ['tbl', o[1]]
        elif isinstance(o, list) and o and o[0] == 1 and isinstance(o[1], tuple):
            o[1] = label_pc[o[1][1]]
    if ins[0] == OPID['call'] and ins[2] and ins[2][0] == 'pc':
        pass


def enc(o):
    if o is None:
        return 'null'
    if o[0] == 'pc':
        return '[3, %d]' % o[1]
    if o[0] == 'native':
        return '[5, "%s"]' % o[1]
    if o[0] == 'tbl':
        return '[4, "%s"]' % o[1]
    return '[' + ', '.join(str(x) for x in o) + ']'


# natives: calls to names with no label
native_names = set()
for ins in instrs:
    pass

out = ['# Generated by tools/gen_bto.py from restunts seg004.asm and dseg.asm. Do not edit.',
       'class_name BtoData', '']
out.append('## Opcode names, index = opcode.')
out.append('const OPS := %s' % ('[' + ', '.join('"%s"' % o for o in OPS) + ']'))
out.append('')
out.append('## [opcode, size in bits, destination, source]; operands: [0, reg] [1, imm] [2, base1, base2, disp] [3, pc] [4, table] [5, native].')
out.append('const PROGRAM := [')
unresolved = set()
for ins in instrs:
    a, b = ins[2], ins[3]
    if a and a[0] == 'pc' and a[1] is None:
        pass
    out.append('\t[%d, %d, %s, %s],' % (ins[0], ins[1], enc(a), enc(b)))
out.append(']')
out.append('')
out.append('const ENTRY := {"build_track_object": %d, "subst_hillroad_track": %d}' % (label_pc['build_track_object'], label_pc['subst_hillroad_track']))
out.append('')
tabs = {name: [label_pc[l] for l in lbls] for name, lbls in table_defs.items()}
out.append('const TABLES := %s' % repr(tabs).replace("'", '"'))
out.append('')
out.append('## Read-only data blobs: [address, bytes].')
out.append('const BLOBS := [')
for addr, blob in mem_blobs:
    out.append('\t[%d, [%s]],' % (addr, ', '.join(str(b) for b in blob)))
out.append(']')
out.append('')
out.append('## Addresses of the scalars and runtime filled tables.')
out.append('const LABELS := %s' % repr(label_pc).replace("'", '"'))
out.append('')
out.append('const SYMBOLS := %s' % repr({k: v for k, v in placed.items() if k in runtime_syms}).replace("'", '"'))
open(os.path.join(root, 'game/sim/bto_data.gd'), 'w').write('\n'.join(out) + '\n')
print('instructions:', len(instrs), 'blobs:', len(mem_blobs), 'tables:', list(tabs))
