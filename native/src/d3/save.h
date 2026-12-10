// Console save files (account.dat, profile.dat, heroes/<16 hex>.dat), written from the clean-room
// save specification only (save_cleanroom_spec.md).
//
// Each file is one protocol-buffer message (proto2) run through a byte-wise XOR stream (spec 2).
// The message is read into a Node tree: one Entry per field occurrence, in stored order, with the
// field's schema row when this file knows the field and raw (number, wire type, bytes) when it does
// not. Writing sorts the entries by field number (stable, as the game writes them), so a file the
// game wrote comes back byte for byte, unknown fields included. Varints are written in their
// shortest form; a file holding longer forms is the one thing that does not round-trip unchanged.
#pragma once

#include <cstddef>
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

namespace d3 {
namespace save {

// The XOR stream (spec 2): the state starts at this value for every file.
constexpr uint64_t XOR_SEED = 0x305F92D82EC9A01Bull;
void xor_decode(uint8_t *data, size_t size);  // stored -> plain, in place
void xor_encode(uint8_t *data, size_t size);  // plain -> stored, in place

// ---- the wire format ----
enum Wire : uint8_t { VARINT = 0, FIXED64 = 1, LENGTH = 2, FIXED32 = 5 };

void put_varint(std::string &out, uint64_t v);
// Reads a varint at p (at most 10 bytes); false when the bytes end first or it runs past 10 bytes.
bool get_varint(const uint8_t *&p, const uint8_t *end, uint64_t &v);
inline uint32_t zigzag32(int32_t n) { return (uint32_t(n) << 1) ^ uint32_t(n >> 31); }
inline uint64_t zigzag64(int64_t n) { return (uint64_t(n) << 1) ^ uint64_t(n >> 63); }
inline int32_t unzigzag32(uint32_t n) { return int32_t((n >> 1) ^ (~(n & 1) + 1)); }
inline int64_t unzigzag64(uint64_t n) { return int64_t((n >> 1) ^ (~(n & 1) + 1)); }

// ---- schema ----
enum class Type : uint8_t {
	UInt32, UInt64, Int32, Int64, SInt32, SInt64, Bool,  // varint
	Fixed32, SFixed32, Float,  // 32-bit
	Fixed64, SFixed64, Double,  // 64-bit
	String, Bytes, Message  // length-delimited
};
enum class Label : uint8_t { Required, Optional, Repeated };

struct Message;
struct Field {
	uint32_t number;
	const char *name;
	Type type;
	Label label;
	int64_t def = 0;  // the default of an integer field (-1, 2, 666, ...)
	const Message *msg = nullptr;  // for Type::Message
	bool packed = false;  // written packed (repeated scalars only)
};
struct Message {
	const char *name;
	std::vector<Field> fields;
	const Field *by_number(uint32_t n) const;
	const Field *by_name(const std::string &name) const;
};

Wire wire_of(Type t);
bool is_scalar(Type t);  // a number or bool (may be packed)
// A scalar's value as the wire bits (zigzag applied, int32 sign-extended, 32-bit values masked)
// and back; float and double travel as their IEEE bits.
uint64_t bits_of(Type t, int64_t value);
int64_t value_of(Type t, uint64_t bits);
uint64_t bits_of_real(Type t, double value);
double real_of(Type t, uint64_t bits);

// The three records (spec 5, 8).
extern const Message HERO;  // D3.Hero.SavedDefinition
extern const Message ACCOUNT;  // D3.Account.SavedDefinition
extern const Message PROFILE;  // D3.Console.Profile

// ---- the tree ----
struct Node;
struct Entry {
	uint32_t number = 0;
	Wire wire = VARINT;
	const Field *field = nullptr;  // null: a field this file does not know, kept raw
	uint64_t bits = 0;  // a varint's value or a fixed field's bits
	std::string bytes;  // string, bytes, or an unknown length-delimited field
	std::unique_ptr<Node> sub;  // a known message field
};
struct Node {
	const Message *schema = nullptr;
	std::vector<Entry> entries;
};

// Parses a plain (already decoded) message. A known message field whose bytes do not parse, or a
// known field stored with another wire type, is kept as an unknown field. false with *error set
// when the bytes are not a protocol-buffer message at all (truncated, groups, wire types 3, 4, 6, 7).
bool parse(const uint8_t *data, size_t size, const Message &schema, Node &out, std::string *error);
// The paths of required fields missing anywhere in the tree ("digest.level", "saved_quest[2].sno_quest").
void missing_required(const Node &node, std::vector<std::string> &out, const std::string &prefix = "");
// Adds every missing required field with its default (a message gets its own required fields).
void fill_required(Node &node);
// The plain bytes, entries in ascending field order (stable); packed fields as one blob.
std::string encode(const Node &node);

// ---- helpers for the records ----
// A saved attribute's key (spec 7.2): saved_id OR (parameter << 12), as int32; parameter -1 = none.
int32_t attribute_key(int32_t saved_id, int32_t parameter = -1);
constexpr int32_t SAVED_LEVEL = 80;
// Bit-packed id lists (spec 7.3): set indices of a stored bitfield (bytes after `leading` zero bytes),
// and the stored form of a set of indices (sorted, unique, >= 0): the bytes and the leading count.
std::vector<int32_t> unpack_bits(const uint8_t *bits, size_t size, int32_t leading);
void pack_bits(std::vector<int32_t> indices, std::string &bits, int32_t &leading);
// A new hero's id (spec 11): FNV-1a 64 of the name's UTF-8 bytes, plus 1 while it is 0 or its low
// 32 bits match one of `taken`.
uint64_t hero_id_for_name(const std::string &utf8_name, const std::vector<uint64_t> &taken);

}  // namespace save
}  // namespace d3
