#include "d3/conversation.h"

#include "d3/view.h"

namespace d3 {

namespace {

const uint32_t SIGNATURE = 0xDEADBEEF;
const uint64_t RECORD = 0x10, NODE = 136;
const int MAX_DEPTH = 32;

void read_nodes(const bin::View &file, uint64_t pair_at, std::vector<ConversationNode> &out, int depth) {
	if (depth > MAX_DEPTH) {
		bin::raise("conversation nodes nest too deep");
	}
	bin::Pair pair = file.pair(pair_at, "nodes");
	if (pair.size % NODE) {
		bin::raise("node list of " + std::to_string(pair.size) + " bytes");
	}
	file.pair_data(pair, "nodes");  // bounds
	for (uint64_t at = pair.file_offset(); at < pair.file_offset() + pair.size; at += NODE) {
		ConversationNode n;
		n.kind = file.i32(at);
		n.branch = file.i32(at + 0x50);
		n.line_uid = file.i32(at + 8);
		n.speaker = file.i32(at + 0xC);
		n.listener = file.i32(at + 0x10);
		n.anim_tag = file.i32(at + 0x14);
		n.time_adjust = file.i32(at + 0x18);
		n.check_var = file.i32(at + 0x38);
		n.check_op = file.i32(at + 0x3C);
		n.check_value = file.i32(at + 0x40);
		n.set_var = file.i32(at + 0x44);
		n.set_op = file.i32(at + 0x48);
		n.set_value = file.i32(at + 0x4C);
		n.gender = file.i32(at + 0x20);
		n.player_class = file.i32(at + 0x24);
		bin::Pair times = file.pair(at + 0x30, "display times");
		bin::View t = file.pair_data(times, "display times");
		for (uint64_t k = 0; k + 4 <= t.size; k += 4) {
			n.display_times.push_back(t.u32(k));
		}
		read_nodes(file, at + 0x60, n.true_nodes, depth + 1);
		read_nodes(file, at + 0x70, n.false_nodes, depth + 1);
		read_nodes(file, at + 0x80, n.children, depth + 1);
		out.push_back(std::move(n));
	}
}

void read_head(const bin::View &v, Conversation &out) {
	v.need(0, RECORD + 0xD0, "conversation record");
	if (v.u32(0) != SIGNATURE) {
		bin::raise("bad SNO signature");
	}
	out.kind = v.i32(RECORD + 0xC);
	out.icon = v.i32(RECORD + 0x10);
	out.piggyback = v.i32(RECORD + 0x14);
	for (int i = 0; i < 3; i++) {
		out.unlocks[i] = v.i32(RECORD + 0x18 + 4 * uint64_t(i));
	}
	out.flags = v.i32(RECORD + 0x24);
	for (int i = 0; i < 5; i++) {
		out.npcs[i] = v.i32(RECORD + 0xA8 + 4 * uint64_t(i));
	}
	for (uint64_t i = 0; i < 128 && v.data[RECORD + 0x28 + i] != 0; i++) {
		out.player_flag.push_back(char(v.data[RECORD + 0x28 + i]));
	}
	if (v.size >= RECORD + 0x10C) {
		out.boss_encounter = v.i32(RECORD + 0x108);
	}
}

}  // namespace

bool parse_conversation(const uint8_t *data, size_t size, const std::string &build, Conversation &out,
		std::string &error) {
	out = Conversation();
	try {
		if (build == "ps3") {
			bin::raise("ps3 conversations are not read");
		}
		bin::View v{ data, size, build != "switch" };
		read_head(v, out);
		read_nodes(v, RECORD + 0xC8, out.roots, 0);
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

bool parse_conversation_head(const uint8_t *data, size_t size, const std::string &build, Conversation &out) {
	out = Conversation();
	try {
		if (build == "ps3") {
			return false;
		}
		read_head(bin::View{ data, size, build != "switch" }, out);
	} catch (const bin::FormatError &) {
		return false;
	}
	return true;
}

}  // namespace d3
