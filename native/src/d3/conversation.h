// Conversations (.cnv, group 12), ported from d3sno records.py (conversation, conversation_node) and
// the Switch layout of its layouts.tsv. The record starts at file 0x10: kind (+0xC: 2 ambient float,
// 9 ambient gossip, 10 talk menu gossip, 11 quest standard, ...), the primary NPC and four alternates
// (+0xA8.. +0xB8, actor handles), the root nodes (pair +0xC8). A node is 136 bytes: kind (+0: 1
// conditional, 3 line group, 4 random, 5 line, 6 participant conditional), line uid (+8), speaker
// (+0xC: 0 player, 1 primary NPC, 2..5 alternates, 6..8 followers), listener (+0x10), animation tag
// (+0x14), gender (+0x20, 2 any), player class (+0x24), display times (pair +0x30, i32 words: locale
// bits 0-4, class bits 5-7, gender bits 8-9, time in ticks above), then the true, false and child
// node lists (pairs +0x60, +0x70, +0x80).
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

const int CONVERSATION_GROUP = 12;

struct ConversationNode {
	int32_t kind = 0, line_uid = -1, speaker = -1, listener = -1, anim_tag = -1, gender = 2, player_class = -1;
	std::vector<uint32_t> display_times;
	std::vector<ConversationNode> true_nodes, false_nodes, children;
};

struct Conversation {
	int32_t kind = -1;
	int32_t npcs[5] = { -1, -1, -1, -1, -1 };  // primary, then the four alternates
	std::vector<ConversationNode> roots;
};

bool parse_conversation(const uint8_t *data, size_t size, const std::string &build, Conversation &out,
		std::string &error);

// The kind and NPCs only (for an index over every conversation).
bool parse_conversation_head(const uint8_t *data, size_t size, const std::string &build, Conversation &out);

}  // namespace d3
