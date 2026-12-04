#include "bto_core.h"

#include <algorithm>
#include <cstdlib>

namespace {

// BtoData.OPS order (game/sim/bto_vm.gd's opcode constants)
enum Op {
	MOV, CMP, ADD, SUB, SHL, SAR, TEST, OR, XCHG, CALL, PUSH, POP, LES, IMUL, NEG, INC, DEC, CWD, CBW, JMP,
	JZ, JNZ, JL, JLE, JG, JGE, JB, JBE, JA, JNB, RETF, AND, SBB, ADC, XOR, SHR, LEA, MOVSW, IDIV, RCR, DIV,
	REPMOVSW, MUL, RCL, LOOP, NOP, JNS, LDS, MOVSB, REPNESCASB, NOT, IN, OUT, STC, CLC, RETN, CALLFAR,
	CALLNEAR, ROL, REPMOVSB,
};

// the natives the sound code and track_setup call (BtoVm._call), and the easy
// maths ones
enum Native {
	N_UNKNOWN, N_SIN, N_COS, N_POLAR_ANGLE, N_POLAR_RADIUS, N_LMUL, N_LDIV, N_ULDIV, N_COMPARE_DS_SS,
	N_TIMER_REG, N_TIMER_REMOVE, N_NOTHING, N_REPLAY_UNK2, N_FATAL, N_TOUPPER, N_MAKE_FILENAME,
	N_LOAD_BINARY, N_LOAD_DECOMP, N_LOCATE_FATAL, N_LOCATE_NOFATAL, N_MULTIPLY_AND_SCALE, N_TIMER_COPY,
	N_TIMER_WAIT, N_ALLOC_TCOMP,
};

const std::unordered_map<std::string, int> NATIVES = {
	{"sin_fast", N_SIN}, {"cos_fast", N_COS}, {"polarAngle", N_POLAR_ANGLE}, {"polarRadius2D", N_POLAR_RADIUS},
	{"__aFlmul", N_LMUL}, {"__aFldiv", N_LDIV}, {"__aFuldiv", N_ULDIV}, {"compare_ds_ss", N_COMPARE_DS_SS},
	{"timer_reg_callback", N_TIMER_REG}, {"timer_remove_callback", N_TIMER_REMOVE},
	{"add_exit_handler", N_NOTHING}, {"nopsub_3219D", N_NOTHING}, {"flush_stdin", N_NOTHING},
	{"mmgr_release", N_NOTHING}, {"timer_copy_counter", N_TIMER_COPY}, {"timer_wait_for_dx", N_TIMER_WAIT},
	{"replay_unk2", N_REPLAY_UNK2}, {"far ptr fatal_error", N_FATAL}, {"toupper", N_TOUPPER},
	{"audio_make_filename", N_MAKE_FILENAME}, {"file_load_binary_nofatal", N_LOAD_BINARY},
	{"file_decomp_nofatal", N_LOAD_DECOMP}, {"locate_shape_fatal", N_LOCATE_FATAL},
	{"locate_shape_nofatal", N_LOCATE_NOFATAL}, {"multiply_and_scale", N_MULTIPLY_AND_SCALE},
	{"mmgr_alloc_resbytes", N_ALLOC_TCOMP},
};

inline int64_t mask_of(int bits) {
	return (int64_t(1) << bits) - 1;
}

std::string upper(std::string s) {
	for (char &c : s) {
		if (c >= 'a' && c <= 'z') {
			c = char(c - 32);
		}
	}
	return s;
}

}  // namespace

std::string BtoCore::layout_problem(const Layout &values) {
	if (values.record != RECORD) {
		return "record must be " + std::to_string(RECORD);
	}
	// pcs, offsets and segments are 16 bits; the far pointer takes 4 bytes
	for (int64_t v : {values.end, values.stack_top, values.code_seg, values.driver_seg, values.heap_seg,
			values.tcomp_offset, values.far_segment}) {
		if (v < 0 || v > 0xFFFF) {
			return "an address or segment is outside 0..65535";
		}
	}
	if (values.far_target < 0 || values.far_target + 3 > 0xFFFF) {
		return "far_target does not fit in a segment";
	}
	if (values.interrupt_gap < 0 || values.interrupt_gap > values.stack_top) {
		return "interrupt_gap must be within 0..stack_top";
	}
	return "";
}

bool BtoCore::set_program(const int32_t *packed, int64_t count, const std::vector<std::string> &natives) {
	if (!layout_ok || count < 0) {
		return false;
	}
	native_ids.clear();
	native_names = natives;
	for (const std::string &name : natives) {
		auto it = NATIVES.find(name);
		native_ids.push_back(it == NATIVES.end() ? N_UNKNOWN : it->second);
	}
	program.resize(size_t(count));
	for (int64_t i = 0; i < count; i++) {
		const int32_t *r = packed + i * layout.record;
		program[i] = {r[0], r[1], {r[2], r[3], r[4], r[5], r[6]}, {r[7], r[8], r[9], r[10], r[11]}};
	}
	return true;
}

// Mute and key off every OPL voice, then free every MIDI channel's notes,
// pedal included; nothing else runs once the driver is stopped.
void BtoCore::silence_ports() {
	if (!port_out) {
		return;
	}
	for (int group = 0; group < 3; group++) {
		for (int op = 0; op < 6; op++) {
			int offset = group * 8 + op;
			port_out(0x388, 0x40 + offset);
			port_out(0x389, 0x3F);
			port_out(0x388, 0x80 + offset);
			port_out(0x389, 0xFF);
		}
	}
	for (int reg = 0xB0; reg <= 0xB8; reg++) {
		port_out(0x388, reg);
		port_out(0x389, 0);
	}
	port_out(0x388, 0xBD);
	port_out(0x389, 0);
	for (int ch = 0; ch < 16; ch++) {
		for (int controller : {0x40, 0x7B, 0x78}) {
			port_out(0x330, 0xB0 | ch);
			port_out(0x330, controller);
			port_out(0x330, 0);
		}
	}
}

void BtoCore::stop_driver(const std::string &why) {
	if (stopped) {
		return;
	}
	stopped = true;
	timer_callbacks.clear();
	waiting = false;
	pc = layout.end;
	silence_ports();
	if (warn) {
		warn("The sound driver " + why + " and was stopped: no more sound.");
	}
}

void BtoCore::error(const std::string &text) {
	if (running) {
		if (faulted) {
			return;
		}
		faulted = true;
	}
	if (stop_on_cap) {  // the sound driver: a fault stops it, as the cap does
		std::string file = last_file.empty() ? "" : " on " + last_file;
		stop_driver("failed (" + text + ")" + file);
		return;
	}
	if (report) {
		report(text);
	}
}

uint8_t &BtoCore::at(int64_t a) {
	if (a < 0 || a >= int64_t(mem.size())) {
		error("memory access out of range: " + std::to_string(a));
		scratch = 0;
		return scratch;
	}
	return mem[size_t(a)];
}

uint8_t BtoCore::peek(int64_t a) {
	return at(a);
}

void BtoCore::put(int64_t a, int64_t v) {
	if (a < 0 || a >= int64_t(mem.size())) {
		error("memory access out of range: " + std::to_string(a));
		return;
	}
	if (track_writes) {
		if (written.size() != mem.size()) {
			written.assign(mem.size(), 0);
		}
		if (!written[size_t(a)]) {
			written[size_t(a)] = 1;
			writes.push_back(int32_t(a));
			before.push_back(mem[size_t(a)]);
		}
	}
	mem[size_t(a)] = uint8_t(v & 0xFF);
}

void BtoCore::clear_writes() {
	for (int32_t a : writes) {
		written[size_t(a)] = 0;
	}
	writes.clear();
	before.clear();
}

void BtoCore::poke(int64_t a, int64_t v) {
	put(a, v);
}

int64_t BtoCore::r16(int64_t a) {
	return int64_t(at(a)) | (int64_t(at(a + 1)) << 8);
}

int64_t BtoCore::r16s(int64_t a) {
	return to_signed(r16(a), 16);
}

int64_t BtoCore::r32s(int64_t a) {
	return to_signed(r16(a) | (r16(a + 2) << 16), 32);
}

void BtoCore::w16(int64_t a, int64_t v) {
	put(a, v);
	put(a + 1, v >> 8);
}

int64_t BtoCore::to_signed(int64_t v, int bits) {
	v &= mask_of(bits);
	return v >= (int64_t(1) << (bits - 1)) ? v - (int64_t(1) << bits) : v;
}

void BtoCore::push(int64_t v) {
	regs[4] = (regs[4] - 2) & 0xFFFF;
	w16(regs[4], v);
}

int64_t BtoCore::pop() {
	int64_t v = r16(regs[4]);
	regs[4] = (regs[4] + 2) & 0xFFFF;
	return v;
}

// --- operands ---

int64_t BtoCore::ea(const BtoOperand &o) {
	int64_t a = o.c;
	if (o.a >= 0) {
		a += regs[o.a];
	}
	if (o.b >= 0) {
		a += regs[o.b];
	}
	a &= 0xFFFF;
	switch (o.d) {
		case 0:  // ds, or ss through bp
			a += (o.a == 5 || o.b == 5 ? ss : ds) << 4;
			break;
		case 1:
			a += es << 4;
			break;
		case 2:
			a += cs << 4;
			break;
		case 3:
			a += ss << 4;
			break;
	}
	return a;
}

int64_t BtoCore::rd(const BtoOperand &o, int bits) {
	if (o.kind == 0) {
		int r = o.a;
		if (r < 8) {
			return bits == 8 ? regs[r] & mask_of(bits) : regs[r];
		}
		if (r < 12) {
			return regs[r - 8] & 0xFF;
		}
		if (r < 16) {
			return (regs[r - 12] >> 8) & 0xFF;
		}
		switch (r) {
			case 16:
				return es;
			case 17:
				return cs;
			case 18:
				return ds;
			case 19:
				return ss;
		}
		return 0;
	}
	if (o.kind == 1) {
		return int64_t(o.a) & mask_of(bits);
	}
	int64_t a = ea(o);
	return bits == 8 ? int64_t(at(a)) : r16(a);
}

void BtoCore::wr(const BtoOperand &o, int bits, int64_t value) {
	if (o.kind == 0) {
		int r = o.a;
		if (r < 8) {
			if (bits == 8) {
				regs[r] = (regs[r] & 0xFF00) | (value & 0xFF);
			} else {
				regs[r] = value & 0xFFFF;
			}
		} else if (r < 12) {
			regs[r - 8] = (regs[r - 8] & 0xFF00) | (value & 0xFF);
		} else if (r < 16) {
			regs[r - 12] = (regs[r - 12] & 0x00FF) | ((value & 0xFF) << 8);
		} else if (r == 16) {
			es = value & 0xFFFF;
		} else if (r == 18) {
			ds = value & 0xFFFF;
		} else if (r == 19) {
			ss = value & 0xFFFF;
		}
		return;
	}
	int64_t a = ea(o);
	if (bits == 8) {
		put(a, value);
	} else {
		w16(a, value);
	}
}

// --- flags ---

void BtoCore::flags_zs(int64_t r, int bits) {
	zf = (r & mask_of(bits)) == 0;
	sf = (r & (int64_t(1) << (bits - 1))) != 0;
}

void BtoCore::sub_flags(int64_t a, int64_t b, int bits) {
	int64_t mask = mask_of(bits);
	int64_t sign = int64_t(1) << (bits - 1);
	a &= mask;
	b &= mask;
	int64_t r = (a - b) & mask;
	cf = a < b;
	of = ((a ^ b) & (a ^ r) & sign) != 0;
	flags_zs(r, bits);
}

void BtoCore::add_flags(int64_t a, int64_t b, int64_t r, int bits) {
	int64_t mask = mask_of(bits);
	int64_t sign = int64_t(1) << (bits - 1);
	a &= mask;
	b &= mask;
	cf = (a + b) > mask;
	int64_t rr = r & mask;
	of = ((a ^ rr) & (b ^ rr) & sign) != 0;
	flags_zs(rr, bits);
}

void BtoCore::shift(int op, const BtoIns &ins) {
	int bits = ins.bits;
	int64_t mask = mask_of(bits);
	int64_t count = rd(ins.src, 8) & 0x1F;
	int64_t a = rd(ins.dst, bits);
	if (count == 0) {
		return;
	}
	int64_t r;
	if (op == SHL) {
		r = (a << count) & mask;
		cf = ((a << (count - 1)) & (int64_t(1) << (bits - 1))) != 0;
	} else if (op == SAR) {
		r = (to_signed(a, bits) >> count) & mask;
		cf = ((to_signed(a, bits) >> (count - 1)) & 1) != 0;
	} else {
		r = (a & mask) >> count;
		cf = ((a >> (count - 1)) & 1) != 0;
	}
	flags_zs(r, bits);
	wr(ins.dst, bits, r);
}

// --- running ---

void BtoCore::call_proc(int64_t entry, const std::vector<int64_t> &args) {
	if (stopped) {
		return;
	}
	if (waiting) {
		finish_waits();  // its stack is where this call's goes
	}
	for (int64_t &r : regs) {
		r = 0;
	}
	es = ds = ss = 0;
	cs = layout.code_seg;
	regs[4] = layout.stack_top;
	for (size_t i = args.size(); i-- > 0;) {  // cdecl: last argument pushed first
		push(args[i]);
	}
	push(0);  // cs
	push(layout.end);
	pc = entry;
	run();
	pause_if_blocked();
}

int64_t BtoCore::r32u(int64_t a) {
	return r16(a) | (r16(a + 2) << 16);
}

void BtoCore::timer_tick() {
	if (stopped) {
		return;
	}
	if (counter_at >= 0) {  // unset until set_timer_symbols
		int64_t count = (r32u(counter_at) + 1) & 0xFFFFFFFF;
		w16(counter_at, count & 0xFFFF);
		w16(counter_at + 2, count >> 16);
	}
	tick_callbacks.assign(timer_callbacks.begin(), timer_callbacks.end());  // no allocation once grown
	for (const auto &cb : tick_callbacks) {
		call_far_proc(cb.first, cb.second, {});
	}
	if (waiting) {
		resume();
	}
}

void BtoCore::resume() {
	if (!waiting || stopped) {
		return;
	}
	for (int i = 0; i < 8; i++) {
		regs[i] = paused.regs[i];
	}
	zf = paused.zf;
	sf = paused.sf;
	of = paused.of;
	cf = paused.cf;
	pc = paused.pc;
	es = paused.es;
	ds = paused.ds;
	ss = paused.ss;
	cs = paused.cs;
	waiting = false;
	run();
	pause_if_blocked();
}

void BtoCore::finish_waits() {
	bool on = timer_waits;
	timer_waits = false;
	resume();
	timer_waits = on;
}

void BtoCore::pause_if_blocked() {
	if (!blocked) {
		return;
	}
	blocked = false;
	waiting = true;
	for (int i = 0; i < 8; i++) {
		paused.regs[i] = regs[i];
	}
	paused.zf = zf;
	paused.sf = sf;
	paused.of = of;
	paused.cf = cf;
	paused.pc = pc;
	paused.es = es;
	paused.ds = ds;
	paused.ss = ss;
	paused.cs = cs;
}

void BtoCore::call_far_proc(int64_t offset, int64_t segment, const std::vector<int64_t> &args) {
	if (stopped) {
		return;
	}
	for (int64_t &r : regs) {
		r = 0;
	}
	es = ds = ss = 0;
	cs = layout.code_seg;
	// below a waiting routine's stack, as the interrupt runs on the stack it finds
	regs[4] = waiting ? ((paused.regs[4] - layout.interrupt_gap) & 0xFFFF) : layout.stack_top;
	for (size_t i = args.size(); i-- > 0;) {
		push(args[i]);
	}
	w16(layout.far_target, offset);
	w16(layout.far_target + 2, segment);
	pc = layout.end;
	call_far(layout.far_target);
	run();
}

void BtoCore::jump(const BtoOperand &target) {
	if (target.kind == 3) {
		pc = target.a;
		return;
	}
	// a table, indexed by the register given (bx unless another)
	if (target.a < 0 || size_t(target.a) >= tables.size()) {
		error("jump through a table not translated");
		pc = layout.end;
		return;
	}
	const std::vector<int32_t> &table = tables[size_t(target.a)];
	size_t index = size_t(regs[target.b] >> 1);
	if (index >= table.size()) {
		error("jump table index out of range");
		pc = layout.end;
		return;
	}
	pc = table[index];
}

void BtoCore::call_far(int64_t addr) {
	int64_t offset = r16(addr);
	int64_t segment = r16(addr + 2);
	push(cs);
	push(pc);
	if (segment == layout.code_seg) {
		pc = offset;
	} else if (segment == layout.driver_seg && driver[size_t(offset)] >= 0) {
		cs = layout.driver_seg;
		pc = driver[size_t(offset)];
	} else {
		error("far call to " + std::to_string(segment) + ":" + std::to_string(offset));
		pc = layout.end;
	}
}

int BtoCore::sin_fast(int64_t angle) const {
	int64_t s = angle & 0xFFFF;
	int64_t c = s & 0xFF;
	switch ((s >> 8) & 3) {
		case 0:
			return sintab[c];
		case 1:
			return sintab[0x100 - c];
		case 2:
			return -sintab[c];
	}
	return -sintab[0x100 - c];
}

int64_t BtoCore::polar_angle(int64_t z, int64_t y) const {
	int flags = 0;
	int64_t a = z;
	int64_t b = y;
	if (a < 0) {
		flags |= 8;
		a = -a;
	}
	if (b < 0) {
		flags |= 4;
		b = -b;
	}
	int64_t result = 0x80;
	if (a == b) {
		if (a == 0) {
			return 0;
		}
	} else {
		if (a > b) {
			std::swap(a, b);
			flags |= 2;
		}
		int64_t q = (a << 16) / b;
		result = atan_table[(q >> 8) + ((q & 0xFF) >= 0x80 ? 1 : 0)];
	}
	switch (flags) {
		case 0:
			return result;
		case 2:
			return -result + 0x100;
		case 4:
			return -result + 0x200;
		case 6:
			return result + 0x100;
		case 8:
			return -result;
		case 10:
			return result - 0x100;
		case 12:
			return result - 0x200;
	}
	return -(result + 0x100);
}

int64_t BtoCore::polar_radius(int64_t z, int64_t y) const {
	int64_t r = std::llabs(polar_angle(z, y));
	if (r >= 0x100) {
		r = 0x200 - r;
	}
	if (r <= 0x80) {
		return (std::llabs(y) << 14) / sin_fast(r + 0x100);
	}
	return (std::llabs(z) << 14) / sin_fast(r);
}

std::string BtoCore::string_at(int64_t a) {
	std::string s;
	while (at(a) != 0 && s.size() < 256) {
		s.push_back(char(at(a)));
		a++;
	}
	return s;
}

int64_t BtoCore::make_filename(const std::string &name, const std::string &ext, const std::string &prefix) {
	size_t slash = name.rfind('\\');
	size_t cut = slash == std::string::npos ? 0 : slash + 1;
	std::string text = name.substr(0, cut) + prefix + name.substr(cut) + "." + ext;
	for (size_t i = 0; i < text.size(); i++) {
		put(filetemp_at + int64_t(i), uint8_t(text[i]));
	}
	put(filetemp_at + int64_t(text.size()), 0);
	return filetemp_at;
}

int64_t BtoCore::load_file(const std::string &name, bool packed) {
	if (!file_loader) {
		return 0;
	}
	std::vector<uint8_t> bytes = file_loader(name, packed);
	if (bytes.empty()) {
		return 0;
	}
	last_file = name;
	int64_t segment = heap;
	std::string up = upper(name);
	if (up.size() >= 4 && up.compare(up.size() - 4, 4, ".DRV") == 0) {
		segment = layout.driver_seg;  // the sound driver's code is translated for this segment
	} else if ((segment << 4) + int64_t(bytes.size()) > int64_t(mem.size())) {
		error("sound memory full");
		return 0;
	}
	for (size_t i = 0; i < bytes.size(); i++) {
		put((segment << 4) + int64_t(i), bytes[i]);
	}
	if (segment == heap) {
		heap += (int64_t(bytes.size()) + 15) >> 4;
	}
	return segment;
}

int64_t BtoCore::locate_chunk(int64_t res, const std::string &name) {
	int64_t count = r16(res + 4);
	std::string want = name.substr(0, 4);
	for (int64_t i = 0; i < count; i++) {
		std::string id;
		for (int k = 0; k < 4 && at(res + 6 + i * 4 + k) != 0; k++) {
			id.push_back(char(at(res + 6 + i * 4 + k)));
		}
		if (id == want) {
			return res + 6 + count * 8 + (r16(res + 6 + count * 4 + i * 4) | (r16(res + 8 + count * 4 + i * 4) << 16));
		}
	}
	return -1;
}

void BtoCore::call(const BtoOperand &target) {
	if (target.kind == 3) {
		push(pc);
		pc = target.a;
		return;
	}
	int64_t sp = regs[4];
	int id = target.a >= 0 && size_t(target.a) < native_ids.size() ? native_ids[size_t(target.a)] : N_UNKNOWN;
	switch (id) {
		case N_SIN:
			regs[0] = sin_fast(r16(sp)) & 0xFFFF;
			break;
		case N_COS:
			regs[0] = sin_fast(r16(sp) + 0x100) & 0xFFFF;
			break;
		case N_POLAR_ANGLE:
			if (r16(sp) != 0 || r16(sp + 2) != 0) { // (0, 0) leaves AX
				regs[0] = polar_angle(r16s(sp), r16s(sp + 2)) & 0xFFFF;
			}
			break;
		case N_POLAR_RADIUS:
			regs[0] = polar_radius(r16s(sp), r16s(sp + 2)) & 0xFFFF;
			break;
		case N_LMUL: {
			int64_t r = (r32s(sp) * r32s(sp + 4)) & 0xFFFFFFFF;
			regs[0] = r & 0xFFFF;
			regs[2] = (r >> 16) & 0xFFFF;
			regs[4] += 8;
			break;
		}
		case N_LDIV: {
			int64_t num = r32s(sp);
			int64_t den = r32s(sp + 4);
			int64_t q = 0;
			if (den != 0) {
				q = std::llabs(num) / std::llabs(den);
				if ((num < 0) != (den < 0)) {
					q = -q;
				}
			}
			q &= 0xFFFFFFFF;
			regs[0] = q & 0xFFFF;
			regs[2] = (q >> 16) & 0xFFFF;
			regs[4] += 8;
			break;
		}
		case N_ULDIV: {
			int64_t unum = r16(sp) | (r16(sp + 2) << 16);
			int64_t uden = r16(sp + 4) | (r16(sp + 6) << 16);
			int64_t uq = uden != 0 ? unum / uden : 0;
			regs[0] = uq & 0xFFFF;
			regs[2] = (uq >> 16) & 0xFFFF;
			regs[4] += 8;
			break;
		}
		case N_MULTIPLY_AND_SCALE: {
			int64_t product = r16s(sp) * r16s(sp + 2) * 4;
			regs[0] = ((product >> 16) + ((product & 0x8000) >> 15)) & 0xFFFF;
			break;
		}
		case N_COMPARE_DS_SS:
			regs[0] = 1;
			break;
		case N_ALLOC_TCOMP:
			regs[0] = layout.tcomp_offset;
			regs[2] = layout.far_segment;
			break;
		case N_TIMER_REG:
			if (timer_callbacks.size() < 5) {
				timer_callbacks.emplace_back(r16(sp), r16(sp + 2));
			}
			break;
		case N_TIMER_REMOVE: {
			auto it = std::find(timer_callbacks.begin(), timer_callbacks.end(), std::make_pair(r16(sp), r16(sp + 2)));
			if (it != timer_callbacks.end()) {
				timer_callbacks.erase(it);
			}
			break;
		}
		case N_NOTHING:
			break;
		case N_TIMER_COPY: {  // timer_copy_unk = timer_callback_counter + the ticks given
			if (counter_at < 0 || copy_at < 0) {
				break;
			}
			int64_t until = (r32u(counter_at) + r32u(sp)) & 0xFFFFFFFF;
			w16(copy_at, until & 0xFFFF);
			w16(copy_at + 2, until >> 16);
			break;
		}
		case N_TIMER_WAIT:  // until timer_callback_counter reaches timer_copy_unk (unsigned)
			if (timer_waits && counter_at >= 0 && copy_at >= 0 && r32u(counter_at) < r32u(copy_at)) {
				blocked = true;
				pc -= 1;  // the call again when it goes on
			}
			break;
		case N_REPLAY_UNK2:
			pop();  // called as `push cs; call near ptr`: the retf's word
			break;
		case N_FATAL:
			error("original fatal_error: " + string_at(r16(sp)));
			pc = layout.end;
			break;
		case N_TOUPPER: {
			int64_t ch = r16(sp) & 0xFF;
			regs[0] = ch >= 0x61 && ch <= 0x7A ? ch - 32 : ch;
			break;
		}
		case N_MAKE_FILENAME:
			regs[0] = make_filename(string_at(r16(sp)), string_at(r16(sp + 2)), string_at(r16(sp + 4)));
			break;
		case N_LOAD_BINARY:
		case N_LOAD_DECOMP: {
			int64_t loaded = load_file(string_at(r16(sp)), id == N_LOAD_DECOMP);
			regs[0] = 0;
			regs[2] = loaded;
			break;
		}
		case N_LOCATE_FATAL:
		case N_LOCATE_NOFATAL: {
			int64_t res = r16(sp) + (r16(sp + 2) << 4);
			int64_t chunk = locate_chunk(res, string_at(r16(sp + 4)));
			if (chunk < 0 && id == N_LOCATE_FATAL) {
				error("original locate_shape_fatal: no " + string_at(r16(sp + 4)));
			}
			regs[0] = std::max<int64_t>(chunk, 0) & 0xF;
			regs[2] = std::max<int64_t>(chunk, 0) >> 4;
			break;
		}
		default:
			error("native not in the C++ interpreter: " +
					(target.a >= 0 && size_t(target.a) < native_names.size() ? native_names[size_t(target.a)] : std::to_string(target.a)));
			pc = layout.end;
	}
}

void BtoCore::run() {
	struct Running {
		BtoCore &core;
		~Running() { core.running = false; }
	} scope{*this};
	running = true;
	faulted = false;
	int64_t guard = 0;
	const int64_t size = int64_t(program.size());
	while (pc != layout.end && !blocked && !faulted) {
		if (++guard > max_steps) {  // the MT-32 song fade-out busy-waits about 6.8 million
			if (stop_on_cap) {
				stop_driver("ran too long");
			} else {
				error("original routine did not finish");
			}
			return;
		}
		if (pc < 0 || pc >= size) {
			error("pc out of the program: " + std::to_string(pc));
			return;
		}
		const BtoIns &ins = program[size_t(pc)];
		pc++;
		const int bits = ins.bits;
		switch (ins.op) {
			case MOV:
				wr(ins.dst, bits, rd(ins.src, bits));
				break;
			case CMP:
				sub_flags(rd(ins.dst, bits), rd(ins.src, bits), bits);
				break;
			case JMP:
				jump(ins.dst);
				break;
			case JZ:
				if (zf) {
					pc = ins.dst.a;
				}
				break;
			case JNZ:
				if (!zf) {
					pc = ins.dst.a;
				}
				break;
			case JL:
				if (sf != of) {
					pc = ins.dst.a;
				}
				break;
			case JLE:
				if (zf || sf != of) {
					pc = ins.dst.a;
				}
				break;
			case JG:
				if (!zf && sf == of) {
					pc = ins.dst.a;
				}
				break;
			case JGE:
				if (sf == of) {
					pc = ins.dst.a;
				}
				break;
			case JB:
				if (cf) {
					pc = ins.dst.a;
				}
				break;
			case JBE:
				if (cf || zf) {
					pc = ins.dst.a;
				}
				break;
			case JA:
				if (!cf && !zf) {
					pc = ins.dst.a;
				}
				break;
			case JNB:
				if (!cf) {
					pc = ins.dst.a;
				}
				break;
			case JNS:
				if (!sf) {
					pc = ins.dst.a;
				}
				break;
			case ADD: {
				int64_t a = rd(ins.dst, bits);
				int64_t b = rd(ins.src, bits);
				int64_t r = a + b;
				add_flags(a, b, r, bits);
				wr(ins.dst, bits, r);
				break;
			}
			case SBB: {
				int64_t a = rd(ins.dst, bits);
				int64_t b = rd(ins.src, bits);
				int64_t mask = mask_of(bits);
				int64_t borrow = cf ? 1 : 0;
				int64_t sign = int64_t(1) << (bits - 1);
				int64_t r = ((a & mask) - (b & mask) - borrow) & mask;
				cf = (a & mask) < (b & mask) + borrow;
				of = ((a ^ b) & (a ^ r) & sign) != 0;
				flags_zs(r, bits);
				wr(ins.dst, bits, r);
				break;
			}
			case ADC: {
				int64_t a = rd(ins.dst, bits);
				int64_t b = rd(ins.src, bits);
				int64_t mask = mask_of(bits);
				int64_t carry = cf ? 1 : 0;
				int64_t r = (a & mask) + (b & mask) + carry;
				int64_t sign = int64_t(1) << (bits - 1);
				cf = r > mask;
				of = ((a ^ r) & (b ^ r) & sign) != 0;
				flags_zs(r & mask, bits);
				wr(ins.dst, bits, r);
				break;
			}
			case SUB: {
				int64_t a = rd(ins.dst, bits);
				int64_t b = rd(ins.src, bits);
				sub_flags(a, b, bits);
				wr(ins.dst, bits, a - b);
				break;
			}
			case PUSH:
				push(rd(ins.dst, 16));
				break;
			case POP:
				wr(ins.dst, 16, pop());
				break;
			case CALL:
				call(ins.dst);
				break;
			case RETF:
				pc = pop();
				cs = pop();
				break;
			case RETN:
				pc = pop();
				break;
			case CALLFAR:
				call_far(ea(ins.dst));
				break;
			case CALLNEAR: {  // the sound driver's call through a table of its offsets
				push(pc);
				int64_t target = driver[size_t(rd(ins.dst, 16) & 0xFFFF)];
				if (target < 0) {
					error("driver call to an offset not translated");
					pc = layout.end;
				} else {
					pc = target;
				}
				break;
			}
			case LDS: {
				int64_t a = ea(ins.src);
				wr(ins.dst, 16, r16(a));
				ds = r16(a + 2);
				break;
			}
			case MOVSB:
				put(regs[7] + (es << 4), at(regs[6] + (ds << 4)));
				regs[6] = (regs[6] + 1) & 0xFFFF;
				regs[7] = (regs[7] + 1) & 0xFFFF;
				break;
			case REPNESCASB:  // until cx runs out or al matches es:[di]
				while (regs[1] != 0) {
					regs[1] = (regs[1] - 1) & 0xFFFF;
					int64_t scanned = at(regs[7] + (es << 4));
					regs[7] = (regs[7] + 1) & 0xFFFF;
					sub_flags(regs[0] & 0xFF, scanned, 8);
					if (zf) {
						break;
					}
				}
				break;
			case NOT:
				wr(ins.dst, bits, ~rd(ins.dst, bits));
				break;
			case IN: {
				int64_t port = rd(ins.src, 16);
				wr(ins.dst, 8, port_in ? port_in(int(port)) : 0);
				break;
			}
			case OUT:
				if (port_out) {
					port_out(int(rd(ins.dst, 16)), int(rd(ins.src, 8)));
				}
				break;
			case STC:
				cf = true;
				break;
			case CLC:
				cf = false;
				break;
			case SHL:
			case SAR:
			case SHR:
				shift(ins.op, ins);
				break;
			case RCR: {  // by 1
				int64_t a = rd(ins.dst, bits);
				int64_t carry_in = cf ? (int64_t(1) << (bits - 1)) : 0;
				cf = (a & 1) != 0;
				wr(ins.dst, bits, ((a & mask_of(bits)) >> 1) | carry_in);
				break;
			}
			case DIV: {  // unsigned dx:ax / 16 bit operand, or ax / 8 bit operand
				if (bits == 8) {
					int64_t divisor8 = rd(ins.dst, 8);
					if (divisor8 == 0) {
						error("division by zero in original routine");
						return;
					}
					int64_t ax = regs[0];
					regs[0] = ((ax / divisor8) & 0xFF) | ((ax % divisor8) << 8);
					break;
				}
				int64_t dividend = regs[0] | (regs[2] << 16);
				int64_t divisor = rd(ins.dst, 16);
				if (divisor == 0) {
					error("division by zero in original routine");
					return;
				}
				regs[0] = (dividend / divisor) & 0xFFFF;
				regs[2] = (dividend % divisor) & 0xFFFF;
				break;
			}
			case NEG: {
				int64_t a = rd(ins.dst, bits);
				int64_t mask = mask_of(bits);
				int64_t r = (-a) & mask;
				cf = (a & mask) != 0;
				of = (a & mask) == (int64_t(1) << (bits - 1));
				flags_zs(r, bits);
				wr(ins.dst, bits, r);
				break;
			}
			case INC:
			case DEC: {
				int64_t a = rd(ins.dst, bits);
				int64_t r = a + (ins.op == INC ? 1 : -1);
				bool keep = cf;
				if (ins.op == INC) {
					add_flags(a, 1, r, bits);
				} else {
					sub_flags(a, 1, bits);
				}
				cf = keep;
				wr(ins.dst, bits, r);
				break;
			}
			case OR:
			case AND:
			case XOR:
			case TEST: {
				int64_t a = rd(ins.dst, bits);
				int64_t b = rd(ins.src, bits);
				int64_t r = ins.op == OR ? (a | b) : (ins.op != XOR ? (a & b) : (a ^ b));
				cf = false;
				of = false;
				flags_zs(r, bits);
				if (ins.op != TEST) {
					wr(ins.dst, bits, r);
				}
				break;
			}
			case CWD:
				regs[2] = (regs[0] & 0x8000) ? 0xFFFF : 0;
				break;
			case CBW: {
				int64_t low = regs[0] & 0xFF;
				regs[0] = (low & 0x80) ? (low | 0xFF00) : low;
				break;
			}
			case XCHG: {
				int64_t a = rd(ins.dst, bits);
				int64_t b = rd(ins.src, bits);
				wr(ins.dst, bits, b);
				wr(ins.src, bits, a);
				break;
			}
			case LES: {
				int64_t a = ea(ins.src);
				wr(ins.dst, 16, r16(a));
				es = r16(a + 2);
				break;
			}
			case LEA:
				wr(ins.dst, 16, ea(ins.src));
				break;
			case MOVSW:
				w16(regs[7] + (es << 4), r16(regs[6] + (ds << 4)));
				regs[6] = (regs[6] + 2) & 0xFFFF;
				regs[7] = (regs[7] + 2) & 0xFFFF;
				break;
			case MUL:  // unsigned: ax * operand -> dx:ax, or al * operand -> ax
				if (bits == 8) {
					int64_t product8 = (regs[0] & 0xFF) * (rd(ins.dst, 8) & 0xFF);
					regs[0] = product8 & 0xFFFF;
					cf = (product8 >> 8) != 0;
				} else {
					int64_t product = regs[0] * rd(ins.dst, 16);
					regs[0] = product & 0xFFFF;
					regs[2] = (product >> 16) & 0xFFFF;
					cf = regs[2] != 0;
				}
				of = cf;
				break;
			case RCL: {  // by 1
				int64_t a = rd(ins.dst, bits);
				int64_t carry_in = cf ? 1 : 0;
				cf = (a & (int64_t(1) << (bits - 1))) != 0;
				wr(ins.dst, bits, ((a << 1) | carry_in) & mask_of(bits));
				break;
			}
			case ROL: {  // by 1
				int64_t a = rd(ins.dst, bits);
				cf = (a & (int64_t(1) << (bits - 1))) != 0;
				int64_t rolled = ((a << 1) | (cf ? 1 : 0)) & mask_of(bits);
				of = (((rolled >> (bits - 1)) & 1) == 1) != cf;
				wr(ins.dst, bits, rolled);
				break;
			}
			case REPMOVSB:
				while (regs[1] != 0) {
					put(regs[7] + (es << 4), at(regs[6] + (ds << 4)));
					regs[6] = (regs[6] + 1) & 0xFFFF;
					regs[7] = (regs[7] + 1) & 0xFFFF;
					regs[1] = (regs[1] - 1) & 0xFFFF;
				}
				break;
			case LOOP:
				regs[1] = (regs[1] - 1) & 0xFFFF;
				if (regs[1] != 0) {
					pc = ins.dst.a;
				}
				break;
			case NOP:
				break;
			case REPMOVSW:
				while (regs[1] != 0) {
					w16(regs[7] + (es << 4), r16(regs[6] + (ds << 4)));
					regs[6] = (regs[6] + 2) & 0xFFFF;
					regs[7] = (regs[7] + 2) & 0xFFFF;
					regs[1] = (regs[1] - 1) & 0xFFFF;
				}
				break;
			case IDIV: {
				int64_t dividend = to_signed(regs[0] | (regs[2] << 16), 32);
				int64_t divisor = to_signed(rd(ins.dst, 16), 16);
				if (divisor == 0) {
					error("division by zero in original routine");
					return;
				}
				int64_t quotient = std::llabs(dividend) / std::llabs(divisor);
				if ((dividend < 0) != (divisor < 0)) {
					quotient = -quotient;
				}
				regs[0] = quotient & 0xFFFF;
				regs[2] = (dividend - quotient * divisor) & 0xFFFF;
				break;
			}
			case IMUL: {
				int64_t a = to_signed(regs[0], 16);
				int64_t b = to_signed(rd(ins.dst, bits), 16);
				int64_t r = a * b;
				regs[0] = r & 0xFFFF;
				regs[2] = (r >> 16) & 0xFFFF;
				cf = r != to_signed(r & 0xFFFF, 16);
				of = cf;
				break;
			}
			default:
				error("unsupported opcode " + std::to_string(ins.op));
				return;
		}
	}
}
