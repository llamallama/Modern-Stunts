#include "native_pack.h"

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <vector>

using namespace godot;

namespace {

using Bytes = std::vector<uint8_t>;

struct Limits {
	int64_t max_size;
	int64_t max_work;
	int64_t max_seq_work;
};

int64_t length_of(const Bytes &data) {
	return data[1] | (data[2] << 8) | (data[3] << 16);
}

int64_t at(const Bytes &data, int64_t i) {
	return i >= 0 && i < int64_t(data.size()) ? data[i] : 0;
}

Bytes rle_seq(const Bytes &data, int64_t start, int64_t srclen, int64_t esc, const Limits &limits) {
	const int64_t n = data.size();
	const int64_t end = start + srclen;
	if (srclen > limits.max_size || end > n) {
		return {};
	}
	Bytes out;
	int64_t pos = start;
	while (pos < end) {
		const uint8_t cur = data[pos++];
		if (cur != esc) {
			out.push_back(cur);
			continue;
		}
		const int64_t seq_start = pos;
		while (pos < n && data[pos] != esc) {
			out.push_back(data[pos++]);
		}
		const int64_t seq_end = pos;
		if (int64_t(out.size()) > limits.max_size) {
			return {};
		}
		pos += 1;
		if (pos >= n) {
			return {};
		}
		int64_t rep = (data[pos] - 1) & 0xff;
		if (rep == 0) {
			rep = 256;
		}
		pos += 1;
		if (seq_end == seq_start) {
			continue;
		}
		for (int64_t r = 0; r < rep; r++) {
			if (int64_t(out.size()) + seq_end - seq_start > limits.max_size) {
				return {};
			}
			out.insert(out.end(), data.begin() + seq_start, data.begin() + seq_end);
		}
	}
	return out;
}

Bytes rle(const Bytes &data, int64_t work[2], const Limits &limits) {
	const int64_t length = length_of(data);
	const int64_t base = 4;
	const int64_t srclen = at(data, base) | (at(data, base + 1) << 8) | (at(data, base + 2) << 16);
	int64_t esclen = at(data, base + 4);
	const bool skip_seq = esclen > 0x80;
	esclen &= 0x7f;
	if (esclen > 0 && base + 5 + esclen > int64_t(data.size())) {
		return {};
	}
	int64_t pos = base + 5 + esclen;
	uint8_t lookup[256] = {};
	for (int64_t i = 0; i < esclen; i++) {
		lookup[data[base + 5 + i]] = uint8_t(i + 1);
	}
	const Bytes *src = &data;
	Bytes seq;
	if (!skip_seq) {
		seq = rle_seq(data, pos, srclen, at(data, base + 6), limits);
		if (seq.empty() && srclen > 0) {
			return {};
		}
		work[1] += srclen + int64_t(seq.size());
		if (work[1] > limits.max_seq_work) {
			return {};
		}
		src = &seq;
		pos = 0;
	}
	const int64_t src_size = src->size();
	Bytes out(length);
	int64_t o = 0;
	while (o < length) {
		const int64_t cur = at(*src, pos++);
		const int64_t kind = lookup[cur];
		if (kind == 0) {
			out[o++] = uint8_t(cur);
			continue;
		}
		int64_t rep;
		if (kind == 3) {
			rep = at(*src, pos) | (at(*src, pos + 1) << 8);
			pos += 2;
		} else if (kind == 1) {
			rep = at(*src, pos);
			pos += 1;
		} else {
			rep = kind - 1;
		}
		const int64_t value = at(*src, pos++);
		if (rep == 0 && pos > src_size) {
			return {};
		}
		const int64_t count = std::min(rep, length - o);
		std::fill(out.begin() + o, out.begin() + o + count, uint8_t(value));
		o += count;
	}
	return out;
}

Bytes vle(const Bytes &data) {
	const int64_t n = data.size();
	const int64_t length = length_of(data);
	int64_t pos = 4;
	int64_t esclen = at(data, pos++);
	const bool additive = (esclen & 0x80) != 0;
	esclen &= 0x7f;
	if (pos + esclen > n) {
		return {};
	}
	const int64_t wdtpos = pos;
	std::vector<int64_t> esc1;
	std::vector<int64_t> esc2;
	int64_t alphlen = 0;
	uint64_t j = 0;  // doubles past 64 bits; only its low 16 count
	for (int64_t i = 0; i < esclen; i++) {
		esc1.push_back((uint64_t(alphlen) - j) & 0xffff);
		const int64_t tmp = data[pos++];
		j += tmp;
		alphlen += tmp;
		esc2.push_back(j & 0xffff);
		j *= 2;
	}
	if (pos + alphlen > n) {
		return {};
	}
	const Bytes alph(data.begin() + pos, data.begin() + pos + alphlen);
	const int64_t codpos = pos + alphlen;

	uint8_t symb[256] = {};
	uint8_t wdth[256] = {};
	const int64_t widthdistr = std::min<int64_t>(esclen, 8);
	int64_t numsymb = 0x80;
	int64_t i = 0;
	int64_t letter = 0;
	pos = wdtpos;
	for (int64_t width = 1; width <= widthdistr; width++) {
		int64_t symbwdth = data[pos++];
		while (symbwdth > 0) {
			for (int64_t k = 0; k < numsymb; k++) {
				if (i >= 256 || letter >= alphlen) {
					return {};
				}
				symb[i] = alph[letter];
				wdth[i] = uint8_t(width);
				i++;
			}
			symbwdth--;
			letter++;
		}
		numsymb >>= 1;
	}
	for (; i < 256; i++) {
		wdth[i] = 0x40;
	}

	pos = codpos;
	int64_t curword = (at(data, pos) << 8) | at(data, pos + 1);
	pos += 2;
	int64_t curwdt = 8;
	int64_t cursymb = 0;
	Bytes out(length + 1);
	int64_t o = 0;
	while (o < length + 1) {
		int64_t code = curword >> 8;
		int64_t nextwdt = wdth[code];
		if (nextwdt > 8) {
			code = curword & 0xff;
			curword >>= 8;
			int64_t k = 7;
			while (true) {
				if (curwdt == 0) {
					code = at(data, pos++);
					curwdt = 8;
				}
				curword = ((curword << 1) + ((code & 0x80) ? 1 : 0)) & 0xffff;
				code = (code << 1) & 0xff;
				curwdt--;
				k++;
				if (k >= esclen) {
					return {};
				}
				if (curword < esc2[k]) {
					curword = (curword + esc1[k]) & 0xffff;
					if (curword >= alphlen) {
						return {};
					}
					cursymb = (additive ? cursymb + alph[curword] : alph[curword]) & 0xff;
					out[o++] = uint8_t(cursymb);
					break;
				}
			}
			curword = ((code << curwdt) | at(data, pos++)) & 0xffff;
			nextwdt = 8 - curwdt;
			curwdt = 8;
		} else {
			cursymb = (additive ? cursymb + symb[code] : symb[code]) & 0xff;
			out[o++] = uint8_t(cursymb);
			if (curwdt < nextwdt) {
				curword = (curword << curwdt) & 0xffff;
				nextwdt -= curwdt;
				curwdt = 8;
				curword |= at(data, pos++);
			}
		}
		curword = (curword << nextwdt) & 0xffff;
		curwdt -= nextwdt;
	}
	out.resize(length);
	return out;
}

Bytes unpack_bytes(const Bytes &src, const Limits &limits) {
	if (src.empty()) {
		return {};
	}
	int64_t passes = 1;
	int64_t pos = 0;
	if (src[0] & 0x80) {
		passes = src[0] & 0x7f;
		pos = 4;
	}
	Bytes data(src.begin() + std::min<int64_t>(pos, src.size()), src.end());
	int64_t work[2] = { 0, 0 };  // stated sizes, then sequence work
	for (int64_t p = 0; p < std::max<int64_t>(passes, 1); p++) {
		if (data.size() < 4 || length_of(data) > limits.max_size) {
			return {};
		}
		work[0] += length_of(data);
		if (work[0] > limits.max_work) {
			return {};
		}
		switch (data[0]) {
			case 1:
				data = rle(data, work, limits);
				break;
			case 2:
				data = vle(data);
				break;
			default:
				return {};
		}
	}
	return data;
}

} // namespace

PackedByteArray NativePack::unpack(const PackedByteArray &src, int64_t max_size, int64_t max_work,
		int64_t max_seq_work) {
	PackedByteArray result;
	if (src.is_empty()) {
		return result;
	}
	const Bytes in(src.ptr(), src.ptr() + src.size());
	const Bytes out = unpack_bytes(in, { max_size, max_work, max_seq_work });
	result.resize(out.size());
	if (!out.empty()) {
		memcpy(result.ptrw(), out.data(), out.size());
	}
	return result;
}

void NativePack::_bind_methods() {
	ClassDB::bind_static_method("NativePack", D_METHOD("unpack", "src", "max_size", "max_work", "max_seq_work"),
			&NativePack::unpack);
}
