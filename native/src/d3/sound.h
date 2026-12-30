// Sounds, sound banks, music and ambience, ported from d3sno sound.py, presentation.py (FSB5) and
// the Switch layouts of d3sno's f56_layouts.tsv (MusicDefinition, PlaylistEntry, AmbientSoundDefinition).
//
// A sound (.snd, group 40) holds weighted permutations {bank handle (group 41), sample hash, weight}
// (pair 0x54, count 0x5C, 64-byte records on Switch; 0x50, 0x58, 44 on ps3). A sound bank (.sbk)
// holds sample rows (pair 0x1C, count 0x30, 16-byte rows on Switch; count 0x24, 40-byte rows on ps3),
// each starting with its sample hash; row i's sound is the file SoundBank\<bank>\<i:04d>.fsb, or .ogg
// on Switch (a plain Ogg Vorbis file).
//
// An .fsb file is FSB5 with one sample: 60-byte header {magic, version, count, sample headers size,
// name table size, data size, mode}, a 64-bit sample word (bit 0 chunks follow, bits 1-4 rate index,
// bit 5 stereo, bits 6-33 data offset / 16, bits 34-63 sample count), its chunks (3 = loop start and
// end), the name table, the data. Mode 16, the Switch frame codec, holds frames of 140 bytes for 256
// samples of one channel: a u32 of eight 4-bit predictor indexes, a u32 of eight 4-bit shifts (one
// each per 32-sample sub-frame, lowest nibble first), two int16 history samples (the last and the
// second-to-last output before the frame), then 256 signed 4-bit values, low nibble first.
//
// Decoding mode 16 is not in the description (W15-B7 leaves the predictor coefficients open). The
// engine decodes it as 4-bit ADPCM with the five filters of the public XA ADPCM table, matched to
// predictor indexes by fitting them to the game's data (each frame decoded from its history must end
// on the next frame's history): index 0 (0, 0), 1 (60, 0), 2 (122, -60), 3 (115, -52), 4 (98, -55),
// in 64ths; output = value << shift + (c0 * last + c1 * second-to-last) >> 6, clamped to int16. A
// stereo file holds its frames channel-interleaved, one frame per channel in turn (the same fit).
// Mode 15 holds u16-length-prefixed Vorbis audio packets and names its setup header by CRC-32 (the
// type-11 chunk). The one the voices use at 44,100 Hz mono is libvorbis's at quality 7 (vorbis_headers.h);
// such a sample comes back as an Ogg Vorbis file built around its packets. Other CRCs are not decoded.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

const int SOUND_GROUP = 40, SOUND_BANK_GROUP = 41, MUSIC_GROUP = 62, AMBIENT_GROUP = 5, REVERB_GROUP = 60;

// A permutation row (64 bytes on switch and x360): bank +0, sample hash +4, weight +8, volume dB min
// +0xC and delta +0x10, pitch semitones min +0x14 and delta +0x18, fade-in ticks +0x1C, fade-out ticks
// +0x20, delay ticks +0x34 (braki 62; the ps3 rows of 44 bytes give only bank, hash and weight).
struct SoundPermutation {
	int32_t bank = -1;  // SNO handle of the bank (group 41)
	uint32_t sample_hash = 0;
	uint32_t weight = 0;
	float volume_min = 0, volume_delta = 0, pitch_min = 0, pitch_delta = 0;
	int32_t fade_in = 0, fade_out = 0, delay = 0;  // ticks (1/60 s)
};

// What a Sound record (.snd, group 40) decides at play time, file offsets (braki 62): flags 0x1C,
// priority 0x20, falloff radius min 0x24 and delta 0x28, roll-off 0x2C, falloff type 0x30 (0 none,
// 1 inverse, 2 linear, 3 linear in dB), Doppler 0x34, duck dB 0x38, volume dB 0x3C, pitch semitones
// 0x40, impulse min 0x44 and delta 0x48, impulse attenuation dB at min 0x4C and at max 0x50, sound type
// 0x68 (0 effect, 1 music, 2 narration, 3 ambient, 4 UI effect), instance limit 0x6C, limit rule 0x70
// (0 refuse, 1 stop oldest, 2 newest, 3 quietest, 4 farthest), cooldown ticks 0x9C. Not read on ps3.
// The effects it is played through: the pair at 0x80, 264 bytes each: the type (0 chorus, 1 compressor,
// 2 distortion, 3 echo, 4 flange, 5 high pass, 6 low pass, 7 simple low pass, 8 parametric EQ, 9 reverb,
// -1 none), flags, then 16 parameters {min, delta, flags, scaler}. Cross fade ticks 0x98.
struct SoundDsp {
	int32_t type = -1;
	float min[8] = {}, delta[8] = {};  // (no type has more than eight)
};

struct SoundRecord {
	std::vector<SoundDsp> dsp;
	int32_t cross_fade = 0;
	uint32_t flags = 0;
	int32_t priority = 0, falloff_type = 1, type = 0, limit = 0, limit_rule = 0, cooldown = 0;
	float falloff_min = 10, falloff_delta = 150, rolloff = 1, doppler = 0, duck = 0, volume = 0, pitch = 0;
	float impulse_min = 0, impulse_delta = 0, impulse_att_min = 0, impulse_att_max = 0;
	bool known = false;  // the fields were read
};

bool parse_sound(const uint8_t *data, size_t size, const std::string &build, std::vector<SoundPermutation> &out,
		std::string &error, SoundRecord *record = nullptr);

// The sample hash of every row, in row order (the row index names the sample's file).
bool parse_sound_bank(const uint8_t *data, size_t size, const std::string &build, std::vector<uint32_t> &out,
		std::string &error);

// A .mus playlist entry (Switch PlaylistEntry, 76 bytes); positions in samples.
struct MusicEntry {
	int32_t bank = -1;
	uint32_t sample_hash = 0;
	float volume_db = 0;
	int32_t start_min = 0, start_delta = 0, end = 0, loop_count = 0, loop_start = 0, loop_end = 0;
	int32_t fade_in_offset = 0, fade_in_time = 0, fade_out_offset = 0, fade_out_time = 0;
};

struct RandomSound {
	int32_t sound = -1;  // group 40, -1 none
	float radius_min = 0, radius_delta = 0;  // ambience only
	int32_t period_min = 0, period_delta = 0;  // ticks, 60 per second
	int32_t offset = 0;  // music only
};

// A .mus file (Switch MusicDefinition; record at 0x10): flags (+12, bit 0 loops), volume (+16, dB),
// the delay between entries (+20, +24, ticks), the playlist (pair +28, count +36, 76-byte entries),
// two random sounds (+48, +64: sound, period min, delta, offset).
struct Music {
	uint32_t flags = 0;
	float volume_db = 0;
	int32_t delay_min = 0, delay_delta = 0;
	std::vector<MusicEntry> entries;
	RandomSound random[2];
};

bool parse_music(const uint8_t *data, size_t size, const std::string &build, Music &out, std::string &error);

// An .ams file (Switch AmbientSoundDefinition; record at 0x10): the background sound (+16), two
// random sounds (+20, +40: sound, radius min, delta, period min, delta), a sound at a fixed interval
// (+60, offset +64, length +68). Flag 0 (+12): the background is controlled by how fast a joint turns: the
// bone (+72, its name's hash), the speeds its volume (+76 least, +80 more) and its pitch (+84, +88) go by,
// and the pitch's whole change (+92, semitones).
struct Ambient {
	uint32_t flags = 0, joint = 0;
	float joint_volume[2] = { 0, 0 }, joint_pitch[2] = { 0, 0 }, joint_semitones = 0;
	int32_t background = -1;
	RandomSound random[2];
	int32_t fixed = -1, interval_offset = 0, interval_length = 0;
};

bool parse_ambient(const uint8_t *data, size_t size, const std::string &build, Ambient &out, std::string &error);

// One FSB5 sample: mode 16 decoded to interleaved 16-bit PCM, mode 15 as an Ogg Vorbis file.
struct DecodedSample {
	int mode = 0;
	int rate = 0;
	int channels = 1;
	uint32_t sample_count = 0;
	bool has_loop = false;
	uint32_t loop_start = 0, loop_end = 0;
	uint32_t setup_crc = 0;
	std::vector<int16_t> pcm;
	std::vector<uint8_t> ogg;  // mode 15
};

bool decode_fsb5(const uint8_t *data, size_t size, DecodedSample &out, std::string &error);

}  // namespace d3
