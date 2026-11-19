// The interpreter of game/sim/bto_vm.gd (BtoVm._run and the natives the sound code and
// build_track_object call) in C++, for the original's sound engine and AdLib driver (NativeSound) and
// build_track_object (NativeTrack) translated by tools/gen_bto.py. It follows BtoVm
// instruction by instruction, quirks included, so both make the same sound: game/tools/test_vm.gd
// runs its instruction checks against both, game/tools/sound_wav.gd compares their output.
// The program comes from game/sim/native_program.gd (BtoData packed into ints at startup).
#pragma once

#include <cstdint>
#include <functional>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

struct BtoOperand {
	// kind: -1 none, 0 register, 1 immediate, 2 memory, 3 program counter, 4 jump table, 5 native;
	// a, b, c, d: [0] reg; [1] value; [2] base1, base2, disp, segment (0 ds, or ss through bp; 1 es, 2 cs, 3 ss);
	// [3] pc; [4] table index, register; [5] native index
	int32_t kind, a, b, c, d;
};

struct BtoIns {
	int32_t op, bits;
	BtoOperand dst, src;
};

class BtoCore {
public:
	static constexpr int64_t END = 0xFFFF;
	static constexpr int64_t STACK_TOP = 0xFE00;
	static constexpr int64_t ARGS = 0xF000;
	static constexpr int64_t CODE_SEG = 0xC0DE;
	static constexpr int64_t DRIVER_SEG = 0x2000;
	static constexpr int64_t HEAP_SEG = 0x2200;
	static constexpr int RECORD = 12;  // ints per packed instruction

	std::vector<uint8_t> mem;
	std::vector<BtoIns> program;
	std::vector<std::vector<int32_t>> tables;
	std::vector<int32_t> driver = std::vector<int32_t>(0x10000, -1);  // driver offset -> pc
	int64_t regs[8] = {0, 0, 0, 0, 0, 0, 0, 0};  // ax cx dx bx sp bp si di
	bool zf = false, sf = false, of = false, cf = false;
	int64_t pc = 0, es = 0, ds = 0, ss = 0, cs = CODE_SEG;
	std::vector<std::pair<int64_t, int64_t>> timer_callbacks;
	// BtoVm's timer waits: timer_callback_counter and timer_copy_unk (data segment offsets), the waits
	// taking their time (timer_waits), a routine paused in timer_wait_for_dx (waiting)
	int64_t counter_at = -1, copy_at = -1;
	bool timer_waits = false;
	bool waiting = false;
	void timer_tick();
	void resume();
	void finish_waits();
	int64_t heap = HEAP_SEG;
	int64_t filetemp_at = 0;
	int32_t sintab[257] = {};
	uint8_t atan_table[257] = {};
	std::function<int(int)> port_in;
	std::function<void(int, int)> port_out;
	// a file of the game folder by name, unpacked when `packed`; empty if missing
	std::function<std::vector<uint8_t>(const std::string &, bool)> file_loader;
	std::function<void(const std::string &)> report;  // errors
	// with track_writes on, each byte written since clear_writes: its address once, in `writes`, and
	// its value before the first write, in `before` (NativeTrack's copy back into BtoVm's memory)
	bool track_writes = false;
	std::vector<int32_t> writes;
	std::vector<uint8_t> before;
	void clear_writes();

	// program: RECORD ints per instruction (op, bits, dst kind a b c d, src kind a b c d);
	// natives: the names native operands index
	void set_program(const int32_t *packed, int64_t count, const std::vector<std::string> &natives);
	void call_proc(int64_t entry, const std::vector<int64_t> &args);
	void call_far_proc(int64_t offset, int64_t segment, const std::vector<int64_t> &args);
	void run();

	int64_t r16(int64_t a);
	void w16(int64_t a, int64_t v);
	uint8_t peek(int64_t a);
	void poke(int64_t a, int64_t v);

	static int64_t to_signed(int64_t v, int bits);
	int sin_fast(int64_t angle) const;
	int64_t polar_angle(int64_t z, int64_t y) const;
	int64_t polar_radius(int64_t z, int64_t y) const;

private:
	std::vector<int32_t> native_ids;
	bool blocked = false;
	struct Paused {
		int64_t regs[8];
		bool zf, sf, of, cf;
		int64_t pc, es, ds, ss, cs;
	} paused = {};
	void pause_if_blocked();
	int64_t r32u(int64_t a);
	uint8_t scratch = 0;
	std::vector<std::pair<int64_t, int64_t>> tick_callbacks;  // timer_tick's copy, its storage kept
	bool running = false;  // in run(): its first error stops the routine and is the only one reported
	bool faulted = false;

	uint8_t &at(int64_t a);
	void put(int64_t a, int64_t v);
	std::vector<uint8_t> written;  // per byte: in `writes`
	void error(const std::string &text);
	int64_t ea(const BtoOperand &o);
	int64_t rd(const BtoOperand &o, int bits);
	void wr(const BtoOperand &o, int bits, int64_t value);
	int64_t r16s(int64_t a);
	int64_t r32s(int64_t a);
	void push(int64_t v);
	int64_t pop();
	void flags_zs(int64_t r, int bits);
	void sub_flags(int64_t a, int64_t b, int bits);
	void add_flags(int64_t a, int64_t b, int64_t r, int bits);
	void shift(int op, const BtoIns &ins);
	void jump(const BtoOperand &target);
	void call_far(int64_t addr);
	void call(const BtoOperand &target);
	std::string string_at(int64_t a);
	int64_t make_filename(const std::string &name, const std::string &ext, const std::string &prefix);
	int64_t load_file(const std::string &name, bool packed);
	int64_t locate_chunk(int64_t res, const std::string &name);
};
