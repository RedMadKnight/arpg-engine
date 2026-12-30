#include "d3/sound.h"

#include "d3/view.h"
#include "d3/vorbis_headers.h"
#include "d3/vorbis_headers_22k.h"

#include <algorithm>

namespace d3 {

namespace {

const uint32_t SIGNATURE = 0xDEADBEEF;
const uint64_t RECORD = 0x10;

bin::View open_view(const uint8_t *data, size_t size, const std::string &build, uint64_t need) {
	bin::View v{ data, size, build != "switch" };
	v.need(0, need, "file");
	if (v.u32(0) != SIGNATURE) {
		bin::raise("bad SNO signature");
	}
	return v;
}

// count records of `row` bytes at a pair whose size must match
bin::View table(const bin::View &v, uint64_t pair_at, int32_t count, uint64_t row, const char *what) {
	bin::Pair pair = v.pair(pair_at, what);
	if (count < 0 || uint64_t(pair.size) != uint64_t(count) * row) {
		bin::raise(std::string(what) + ": " + std::to_string(pair.size) + " bytes for " + std::to_string(count));
	}
	return v.pair_data(pair, what);
}

RandomSound random_at(const bin::View &v, uint64_t at, bool ambient) {
	RandomSound r;
	r.sound = v.i32(at);
	if (ambient) {
		r.radius_min = v.f32(at + 4);
		r.radius_delta = v.f32(at + 8);
		r.period_min = v.i32(at + 12);
		r.period_delta = v.i32(at + 16);
	} else {
		r.period_min = v.i32(at + 4);
		r.period_delta = v.i32(at + 8);
		r.offset = v.i32(at + 12);
	}
	return r;
}

}  // namespace

bool parse_sound(const uint8_t *data, size_t size, const std::string &build, std::vector<SoundPermutation> &out,
		std::string &error, SoundRecord *record) {
	out.clear();
	try {
		bool ps3 = build == "ps3";
		bin::View v = open_view(data, size, build, 0x60);
		if (record != nullptr && !ps3 && v.size >= 0xA0) {
			SoundRecord &r = *record;
			r.flags = v.u32(0x1C);
			r.priority = v.i32(0x20);
			r.falloff_min = v.f32(0x24);
			r.falloff_delta = v.f32(0x28);
			r.rolloff = v.f32(0x2C);
			r.falloff_type = v.i32(0x30);
			r.doppler = v.f32(0x34);
			r.duck = v.f32(0x38);
			r.volume = v.f32(0x3C);
			r.pitch = v.f32(0x40);
			r.impulse_min = v.f32(0x44);
			r.impulse_delta = v.f32(0x48);
			r.impulse_att_min = v.f32(0x4C);
			r.impulse_att_max = v.f32(0x50);
			r.type = v.i32(0x68);
			r.limit = v.i32(0x6C);
			r.limit_rule = v.i32(0x70);
			r.cooldown = v.i32(0x9C);
			r.cross_fade = v.i32(0x98);
			const uint64_t effect = 264;
			bin::View fx = v.pair_data(v.pair(0x80, "effects"), "effects");
			for (uint64_t at = 0; at + effect <= fx.size; at += effect) {
				SoundDsp d;
				d.type = fx.i32(at);
				for (int k = 0; k < 8; k++) {
					d.min[k] = fx.f32(at + 8 + uint64_t(k) * 16);
					d.delta[k] = fx.f32(at + 12 + uint64_t(k) * 16);
				}
				if (d.type >= 0) {
					r.dsp.push_back(d);
				}
			}
			r.known = true;
		}
		uint64_t pair_at = ps3 ? 0x50 : 0x54, count_at = ps3 ? 0x58 : 0x5C, row = ps3 ? 44 : 64;
		bin::View t = table(v, pair_at, v.i32(count_at), row, "permutations");
		for (uint64_t at = 0; at + row <= t.size; at += row) {
			SoundPermutation p;
			p.bank = t.i32(at);
			p.sample_hash = t.u32(at + 4);
			p.weight = t.u32(at + 8);
			if (!ps3) {
				p.volume_min = t.f32(at + 0xC);
				p.volume_delta = t.f32(at + 0x10);
				p.pitch_min = t.f32(at + 0x14);
				p.pitch_delta = t.f32(at + 0x18);
				p.fade_in = t.i32(at + 0x1C);
				p.fade_out = t.i32(at + 0x20);
				p.delay = t.i32(at + 0x34);
			}
			out.push_back(p);
		}
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

bool parse_sound_bank(const uint8_t *data, size_t size, const std::string &build, std::vector<uint32_t> &out,
		std::string &error) {
	out.clear();
	try {
		bool ps3 = build == "ps3";
		bin::View v = open_view(data, size, build, 0x34);
		uint64_t row = ps3 ? 40 : 16;
		bin::View t = table(v, 0x1C, v.i32(ps3 ? 0x24 : 0x30), row, "sample table");
		for (uint64_t at = 0; at + row <= t.size; at += row) {
			out.push_back(t.u32(at));
		}
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

bool parse_music(const uint8_t *data, size_t size, const std::string &build, Music &out, std::string &error) {
	out = Music();
	try {
		if (build == "ps3") {
			bin::raise("ps3 music is not read");
		}
		bin::View v = open_view(data, size, build, RECORD + 80);
		out.flags = v.u32(RECORD + 12);
		out.volume_db = v.f32(RECORD + 16);
		out.delay_min = v.i32(RECORD + 20);
		out.delay_delta = v.i32(RECORD + 24);
		const uint64_t row = 76;
		bin::View t = table(v, RECORD + 28, v.i32(RECORD + 36), row, "playlist");
		for (uint64_t at = 0; at + row <= t.size; at += row) {
			MusicEntry e;
			e.bank = t.i32(at);
			e.sample_hash = t.u32(at + 4);
			e.volume_db = t.f32(at + 8);
			e.start_min = t.i32(at + 12);
			e.start_delta = t.i32(at + 16);
			e.end = t.i32(at + 20);
			e.loop_count = t.i32(at + 24);
			e.loop_start = t.i32(at + 28);
			e.loop_end = t.i32(at + 32);
			e.fade_in_offset = t.i32(at + 36);
			e.fade_in_time = t.i32(at + 40);
			e.fade_out_offset = t.i32(at + 44);
			e.fade_out_time = t.i32(at + 48);
			out.entries.push_back(e);
		}
		out.random[0] = random_at(v, RECORD + 48, false);
		out.random[1] = random_at(v, RECORD + 64, false);
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

bool parse_ambient(const uint8_t *data, size_t size, const std::string &build, Ambient &out, std::string &error) {
	out = Ambient();
	try {
		if (build == "ps3") {
			bin::raise("ps3 ambience is not read");
		}
		bin::View v = open_view(data, size, build, RECORD + 76);
		out.flags = v.u32(RECORD + 12);
		out.joint = v.u32(RECORD + 72);
		out.background = v.i32(RECORD + 16);
		out.random[0] = random_at(v, RECORD + 20, true);
		out.random[1] = random_at(v, RECORD + 40, true);
		out.fixed = v.i32(RECORD + 60);
		out.interval_offset = v.i32(RECORD + 64);
		out.interval_length = v.i32(RECORD + 68);
		if (size >= size_t(RECORD) + 96) {
			for (int i = 0; i < 2; i++) {
				out.joint_volume[i] = v.f32(RECORD + 76 + 4 * i);
				out.joint_pitch[i] = v.f32(RECORD + 84 + 4 * i);
			}
			out.joint_semitones = v.f32(RECORD + 92);
		}
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

namespace {

const int FSB5_HEADER = 60, MODE_VORBIS = 15, MODE_FRAMES = 16, FRAME_SIZE = 140, FRAME_SAMPLES = 256;
const int RATES[16] = { 0, 8000, 11000, 11025, 16000, 22050, 24000, 32000, 44100, 48000 };
const int FILTERS[5][2] = { { 0, 0 }, { 60, 0 }, { 122, -60 }, { 115, -52 }, { 98, -55 } };

void decode_frame(const uint8_t *f, int16_t *out, int stride) {
	uint32_t pred = uint32_t(f[0]) | uint32_t(f[1]) << 8 | uint32_t(f[2]) << 16 | uint32_t(f[3]) << 24;
	uint32_t shift = uint32_t(f[4]) | uint32_t(f[5]) << 8 | uint32_t(f[6]) << 16 | uint32_t(f[7]) << 24;
	int32_t last = int16_t(f[8] | f[9] << 8), before = int16_t(f[10] | f[11] << 8);
	for (int i = 0; i < FRAME_SAMPLES; i++) {
		int sub = i / 32;
		int p = std::min<int>(pred >> (4 * sub) & 15, 4);
		int s = shift >> (4 * sub) & 15;
		int n = (i & 1) ? f[12 + i / 2] >> 4 : f[12 + i / 2] & 15;
		if (n >= 8) {
			n -= 16;
		}
		int32_t v = n * (1 << s) + ((FILTERS[p][0] * last + FILTERS[p][1] * before) >> 6);
		v = std::clamp<int32_t>(v, -32768, 32767);
		before = last;
		last = v;
		out[size_t(i) * stride] = int16_t(v);
	}
}

// Ogg framing (RFC 3533): CRC-32 with polynomial 0x04C11DB7, not reflected, initial value 0.
uint32_t ogg_crc(const uint8_t *p, size_t n) {
	struct Table {
		uint32_t at[256];
		Table() {
			for (uint32_t i = 0; i < 256; i++) {
				uint32_t r = i << 24;
				for (int k = 0; k < 8; k++) {
					r = (r & 0x80000000u) ? (r << 1) ^ 0x04C11DB7u : r << 1;
				}
				at[i] = r;
			}
		}
	};
	static const Table built;  // once, safely when several threads use the module
	const uint32_t *table = built.at;
	uint32_t crc = 0;
	for (size_t i = 0; i < n; i++) {
		crc = (crc << 8) ^ table[((crc >> 24) ^ p[i]) & 0xFF];
	}
	return crc;
}

void put32(std::vector<uint8_t> &o, size_t at, uint32_t v) {
	for (int i = 0; i < 4; i++) {
		o[at + i] = uint8_t(v >> (8 * i));
	}
}

// One Ogg page of whole packets (each under 64 KiB).
void ogg_page(std::vector<uint8_t> &out, const std::vector<std::vector<uint8_t>> &packets, uint8_t flags,
		int64_t granule, uint32_t sequence) {
	std::vector<uint8_t> lacing;
	size_t body = 0;
	for (const auto &p : packets) {
		size_t n = p.size();
		while (n >= 255) {
			lacing.push_back(255);
			n -= 255;
		}
		lacing.push_back(uint8_t(n));
		body += p.size();
	}
	size_t at = out.size();
	out.resize(at + 27 + lacing.size() + body, 0);
	uint8_t *h = out.data() + at;
	h[0] = 'O', h[1] = 'g', h[2] = 'g', h[3] = 'S';
	h[4] = 0;
	h[5] = flags;
	for (int i = 0; i < 8; i++) {
		h[6 + i] = uint8_t(uint64_t(granule) >> (8 * i));
	}
	put32(out, at + 14, 0x44334433u);  // stream serial
	put32(out, at + 18, sequence);
	h = out.data() + at;
	h[26] = uint8_t(lacing.size());
	std::copy(lacing.begin(), lacing.end(), h + 27);
	size_t pos = at + 27 + lacing.size();
	for (const auto &p : packets) {
		std::copy(p.begin(), p.end(), out.begin() + pos);
		pos += p.size();
	}
	put32(out, at + 22, ogg_crc(out.data() + at, out.size() - at));
}

// FSB5 mode 15 data (u16-length-prefixed audio packets) as an Ogg Vorbis file with the libvorbis
// headers. Granule positions follow the Vorbis rule: each audio packet after the first adds a quarter
// of the previous block size plus a quarter of its own (the first bit is 0, the next bit the mode:
// libvorbis writes mode 0 short and mode 1 long blocks); the last page ends at the sample count.
void vorbis_to_ogg(const uint8_t *p, uint64_t n, uint32_t sample_count, bool stereo, bool low_rate,
		std::vector<uint8_t> &out) {
	out.clear();
	const uint8_t *ident = low_rate ? vorbis_22k::IDENT : stereo ? vorbis_q7::STEREO_IDENT : vorbis_q7::IDENT;
	const uint8_t *setup = low_rate ? vorbis_22k::SETUP : stereo ? vorbis_q7::STEREO_SETUP : vorbis_q7::SETUP;
	const size_t setup_size = low_rate ? sizeof(vorbis_22k::SETUP) : stereo ? sizeof(vorbis_q7::STEREO_SETUP) : sizeof(vorbis_q7::SETUP);
	const int short_block = 1 << (ident[28] & 15), long_block = 1 << (ident[28] >> 4);
	ogg_page(out, { std::vector<uint8_t>(ident, ident + sizeof(vorbis_q7::IDENT)) }, 2, 0, 0);
	std::vector<uint8_t> comment = { 3, 'v', 'o', 'r', 'b', 'i', 's', 0, 0, 0, 0, 0, 0, 0, 0, 1 };
	ogg_page(out, { comment, std::vector<uint8_t>(setup, setup + setup_size) },
			0, 0, 1);
	std::vector<std::vector<uint8_t>> page;
	size_t page_bytes = 0;
	uint32_t sequence = 2;
	int64_t granule = 0;
	int previous = 0;
	uint64_t pos = 0;
	while (pos + 2 <= n) {
		uint32_t len = uint32_t(p[pos]) | uint32_t(p[pos + 1]) << 8;
		if (len == 0 || pos + 2 + len > n) {
			break;
		}
		const uint8_t *packet = p + pos + 2;
		pos += 2 + len;
		int block = (packet[0] >> 1 & 1) ? long_block : short_block;
		if (previous) {
			granule += previous / 4 + block / 4;
		}
		previous = block;
		page.emplace_back(packet, packet + len);
		page_bytes += len;
		bool last = pos + 2 > n || (uint32_t(p[pos]) | uint32_t(p[pos + 1]) << 8) == 0;
		if (page_bytes >= 4096 || page.size() >= 200 || last) {
			int64_t g = last ? std::min<int64_t>(granule, sample_count) : granule;
			ogg_page(out, page, last ? 4 : 0, g, sequence++);
			page.clear();
			page_bytes = 0;
		}
	}
}

}  // namespace

bool decode_fsb5(const uint8_t *data, size_t size, DecodedSample &out, std::string &error) {
	out = DecodedSample();
	try {
		bin::View v{ data, size, false };
		v.need(0, FSB5_HEADER + 8, "FSB5 header");
		if (v.u32(0) != 0x35425346) {  // "FSB5"
			bin::raise("not an FSB5 file");
		}
		if (v.u32(4) != 1 || v.u32(8) != 1) {
			bin::raise("FSB5 version or sample count not 1");
		}
		uint32_t headers = v.u32(0x0C), names = v.u32(0x10), data_size = v.u32(0x14);
		out.mode = int(v.u32(0x18));
		uint64_t word = uint64_t(v.u32(FSB5_HEADER)) | uint64_t(v.u32(FSB5_HEADER + 4)) << 32;
		out.rate = RATES[word >> 1 & 15];
		out.channels = (word >> 5 & 1) ? 2 : 1;
		uint64_t data_offset = (word >> 6 & ((uint64_t(1) << 28) - 1)) * 16;
		out.sample_count = uint32_t(word >> 34);
		uint64_t pos = FSB5_HEADER + 8;
		bool more = word & 1;
		while (more) {
			uint32_t chunk = v.u32(pos, "chunk header");
			more = chunk & 1;
			uint32_t chunk_size = chunk >> 1 & 0xFFFFFF, type = chunk >> 25 & 0x7F;
			v.need(pos + 4, chunk_size, "chunk");
			if (type == 11 && chunk_size >= 4) {
				out.setup_crc = v.u32(pos + 4);
			}
			if (type == 3 && chunk_size >= 8) {
				out.has_loop = true;
				out.loop_start = v.u32(pos + 4);
				out.loop_end = v.u32(pos + 8);
			}
			pos += 4 + uint64_t(chunk_size);
		}
		if (pos > uint64_t(FSB5_HEADER) + headers) {
			bin::raise("sample chunks run past the sample headers");
		}
		if (out.rate == 0) {
			bin::raise("unknown rate index");
		}
		uint64_t start = uint64_t(FSB5_HEADER) + headers + names;
		v.need(start, data_size, "FSB5 data");
		if (out.mode == MODE_VORBIS) {
			const bool stereo = out.channels == 2;
			const bool low_rate = out.setup_crc == vorbis_22k::SETUP_CRC && !stereo && out.rate == 22050;
			if (!low_rate && (out.setup_crc != (stereo ? vorbis_q7::STEREO_SETUP_CRC : vorbis_q7::SETUP_CRC) ||
					out.channels > 2 || out.rate != 44100)) {
				bin::raise("no Vorbis setup header for CRC " + std::to_string(out.setup_crc));
			}
			vorbis_to_ogg(data + start + data_offset, data_size - std::min<uint64_t>(data_offset, data_size),
					out.sample_count, stereo, low_rate, out.ogg);
			return true;
		}
		if (out.mode != MODE_FRAMES) {
			bin::raise("FSB5 mode " + std::to_string(out.mode) + " is not decoded");
		}
		uint64_t frames = (uint64_t(out.sample_count) + FRAME_SAMPLES - 1) / FRAME_SAMPLES;
		uint64_t bytes = frames * FRAME_SIZE * out.channels;
		if (data_offset + bytes > data_size) {
			bin::raise("frames run past the data");
		}
		const uint8_t *frame = data + start + data_offset;
		out.pcm.assign(size_t(frames * FRAME_SAMPLES * out.channels), 0);
		for (uint64_t k = 0; k < frames; k++) {
			for (int c = 0; c < out.channels; c++) {
				decode_frame(frame, out.pcm.data() + (k * FRAME_SAMPLES * out.channels + c), out.channels);
				frame += FRAME_SIZE;
			}
		}
		out.pcm.resize(size_t(out.sample_count) * out.channels);
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

}  // namespace d3
