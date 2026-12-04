// BtoVm (game/sim/bto_vm.gd) in C++, instruction for instruction, quirks too;
// test_vm.gd checks the instructions in its case list on both.
#pragma once

#include <cstdint>
#include <functional>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

struct BtoOperand {
	// kind: -1 none, 0 reg, 1 imm, 2 memory (base1, base2, disp, segment as
	// BtoData), 3 pc, 4 table (index, register), 5 native (index)
	int32_t kind, a, b, c, d;
};

struct BtoIns {
	int32_t op, bits;
	BtoOperand dst, src;
};

class BtoCore {
public:
	// the interpreter's memory map and instruction record, from BtoVm and
	// NativeProgram (GDScript is their one source); set_layout before any run
	struct Layout {
		int64_t end = 0;  // the pc that ends a routine
		int64_t stack_top = 0;
		int64_t interrupt_gap = 0;  // below a waiting routine's stack
		int64_t far_target = 0;  // the far pointer a callback call builds
		int64_t code_seg = 0;
		int64_t driver_seg = 0;
		int64_t heap_seg = 0;
		int64_t record = 0;  // ints per packed instruction
		// mmgr_alloc_resbytes' block, track_setup's scratch in the far segment
		int64_t tcomp_offset = 0;
		int64_t far_segment = 0;
	} layout;
	// the ints in a packed instruction: opcode, bits, dest and source of 5 each
	static constexpr int RECORD = 12;
	bool layout_ok = false;
	// "" when `values` is a layout BtoVm could make, else what is wrong
	static std::string layout_problem(const Layout &values);
	void set_layout(const Layout &values) {
		layout = values;
		layout_ok = true;
		cs = layout.code_seg;
		heap = layout.heap_seg;
	}

	std::vector<uint8_t> mem;
	std::vector<BtoIns> program;
	std::vector<std::vector<int32_t>> tables;
	std::vector<int32_t> driver = std::vector<int32_t>(0x10000, -1);  // driver offset -> pc
	int64_t regs[8] = {0, 0, 0, 0, 0, 0, 0, 0};  // ax cx dx bx sp bp si di
	bool zf = false, sf = false, of = false, cf = false;
	int64_t pc = 0, es = 0, ds = 0, ss = 0, cs = 0;
	std::vector<std::pair<int64_t, int64_t>> timer_callbacks;
	// BtoVm's timer waits: timer_callback_counter's and timer_copy_unk's offsets;
	// waiting: a routine paused in timer_wait_for_dx
	int64_t counter_at = -1, copy_at = -1;
	bool timer_waits = false;
	bool waiting = false;
	// the sound driver: a routine at the step cap or a fault stops it for good
	bool stop_on_cap = false;
	bool stopped = false;
	std::string last_file;  // the last file loaded, named when a fault stops it
	int64_t max_steps = 50000000;  // the track code; the sound driver sets its own
	std::function<void(const std::string &)> warn;  // the cap's one report
	void fault(const std::string &text) { error(text); }  // a file the driver cannot use
	void timer_tick();
	void resume();
	void finish_waits();
	int64_t heap = 0;
	int64_t filetemp_at = 0;
	int32_t sintab[257] = {};
	uint8_t atan_table[257] = {};
	std::function<int(int)> port_in;
	std::function<void(int, int)> port_out;
	// a file of the game folder by name, unpacked when `packed`; empty if missing
	std::function<std::vector<uint8_t>(const std::string &, bool)> file_loader;
	std::function<void(const std::string &)> report;  // errors
	// track_writes: each byte written since clear_writes, its address once and its
	// first old value (NativeTrack copies them back into BtoVm's memory)
	bool track_writes = false;
	std::vector<int32_t> writes;
	std::vector<uint8_t> before;
	void clear_writes();

	// program: RECORD ints per instruction; natives: names operands index;
	// false and nothing changed until a valid layout is set
	bool set_program(const int32_t *packed, int64_t count, const std::vector<std::string> &natives);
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
	std::vector<std::string> native_names;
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
	void silence_ports();
	void stop_driver(const std::string &why);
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
