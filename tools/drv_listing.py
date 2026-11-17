"""Disassembles a Stunts sound driver (.DRV, 16 bit code loaded at offset 0 of its own segment) with
objdump and rewrites it in the IDA syntax tools/gen_bto.py reads, as one procedure whose every
instruction is labeled by its offset (drv_XXXX by default). The disassembly follows the code from the entry table
(a jmp every 3 bytes up to the first non-jmp) and every jump and call target, so the data between
routines is never read as code.
"""
import re
import subprocess


def _objdump(path, start, size):
    out = subprocess.run(['objdump', '-D', '-b', 'binary', '-m', 'i8086', '-M', 'intel',
                          '--start-address=%d' % start, '--stop-address=%d' % min(size, start + 512), path],
                         capture_output=True, text=True, check=True).stdout
    for line in out.split('\n'):
        m = re.match(r'^\s*([0-9a-f]+):\t[0-9a-f ]+\t(.*)$', line)
        if m:
            yield int(m.group(1), 16), m.group(2).strip()


def _hex(value):
    text = '%Xh' % value
    return text if text[0].isdigit() else '0' + text


def _operand(text):
    text = re.sub(r'\b(BYTE|WORD|DWORD) PTR\b', lambda m: m.group(1).lower() + ' ptr', text)
    # a direct address (cs:0x972) becomes a memory operand
    text = re.sub(r'\b(cs|ds|es|ss):0x([0-9a-f]+)\b', lambda m: '%s:[%s]' % (m.group(1), _hex(int(m.group(2), 16))), text)
    return re.sub(r'0x([0-9a-f]+)', lambda m: _hex(int(m.group(1), 16)), text)


RENAME = {'jne': 'jnz', 'je': 'jz', 'jae': 'jnb', 'ret': 'retn', 'cli': 'nop', 'sti': 'nop',
          # the direction flag is always clear in the interpreters; the flags are pushed only to keep the
          # interrupt flag (MT15.DRV), and nothing reads the stack between them
          'cld': 'nop', 'pushf': 'nop', 'popf': 'nop'}


def listing(path, prefix='drv_'):
    """Returns (lines, entry offsets): the procedure body, its labels `prefix` + offset, and the offsets of
    its instructions."""
    data = open(path, 'rb').read()
    entries = []
    while data[len(entries) * 3] in (0xE9, 0xEB):  # jmp near, or jmp short + nop
        entries.append(len(entries) * 3)
    code = {}
    todo = list(entries)
    while todo:
        start = todo.pop()
        for addr, text in _objdump(path, start, len(data)):
            if addr in code:
                break
            code[addr] = text
            m = re.match(r'^(j\w+|call|loop)\s+0x([0-9a-f]+)$', text)
            if m:
                todo.append(int(m.group(2), 16))
            if re.match(r'^(jmp|ret|retf|iret)\b', text):
                break
    lines = []
    for addr in sorted(code):
        op, _, rest = code[addr].partition(' ')
        rest = rest.strip()
        op = RENAME.get(op, op)
        m = re.match(r'^0x([0-9a-f]+)$', rest)
        if (op.startswith('j') or op in ('call', 'loop')) and m:
            rest = prefix + '%04X' % int(m.group(1), 16)
        elif op == 'call' and rest.startswith('WORD PTR'):
            op, rest = 'callnear', rest[len('WORD PTR'):].strip()
        lines.append(prefix + '%04X:' % addr)
        lines.append('    %s %s' % (op, _operand(rest)) if rest else '    ' + op)
    return lines, sorted(code)
