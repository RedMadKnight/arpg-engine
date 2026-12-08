"""Write a small synthetic CPK archive for the native module's tests (tests/fixture/cpk/).

    python -I -B tests/make_cpk_fixture.py

Nothing in it is read or derived from game files: the names and contents are made up here. The
archive is version 7, little-endian (the Switch layout), compressed: zlib packets in fixed-size
sectors, some of them with the packet cipher, and one file spread over several sectors.
expected.json gives the SHA-256 of each file's bytes.
"""

import hashlib
import json
import zlib
from pathlib import Path

OUT = Path(__file__).resolve().parent / "fixture" / "cpk"
READ_SECTOR = 0x200
COMP_SECTOR = 0x400
PLAIN_PER_SECTOR = 0x700  # plain bytes per sector: compressed they fit in COMP_SECTOR
SEED = 0x873AE8E53C11D761


def fnv1a64(data: bytes) -> int:
    value = 0xCBF29CE484222325
    for b in data:
        value = ((value ^ b) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return value


def name_hash(name: str) -> int:
    return fnv1a64(name.encode("latin-1").lower())


def encrypt(plain: bytes) -> bytes:
    """Stored byte i is plain byte i XOR (seed byte i for i < 8, else stored byte i - 8)."""
    seed = SEED.to_bytes(8, "little")
    out = bytearray()
    for i, b in enumerate(plain):
        out.append(b ^ (seed[i] if i < 8 else out[i - 8]))
    return bytes(out)


class Bits:
    """MSB-first bit fields."""

    def __init__(self):
        self.value, self.count = 0, 0

    def put(self, value: int, width: int) -> None:
        self.value = (self.value << width) | (value & ((1 << width) - 1))
        self.count += width

    def align(self) -> None:
        self.put(0, -self.count % 8)

    def bytes(self) -> bytes:
        return self.value.to_bytes(self.count // 8, "big") if self.count else b""


TOC = {1: [(10, "TA_Box"), (-7, "TA Gate (Prison)")], 3: [(5, "TA_Long")]}  # group -> (handle, name)


def core_toc(groups: dict) -> bytes:
    """A Switch-layout CoreTOC: 70 counts, 70 block offsets, 70 counts again, the highest handle;
    each group's block holds (group, handle, name offset) records, then the NUL-terminated names."""
    slots = 70
    counts, offsets, blocks = [0] * slots, [0] * slots, b""
    for g, rows in sorted(groups.items()):
        counts[g], offsets[g] = len(rows), len(blocks)
        records, names = b"", b""
        for handle, name in rows:
            records += b"".join(v.to_bytes(4, "little", signed=True) for v in (g, handle, len(names)))
            names += name.encode("latin-1") + b"\0"
        blocks += records + names
    highest = max(h for rows in groups.values() for h, _ in rows)
    words = counts + offsets + counts
    return b"".join(v.to_bytes(4, "little", signed=True) for v in words) + highest.to_bytes(4, "little") + blocks


def content(i: int, size: int) -> bytes:
    text = f"synthetic file {i}: " + "".join(chr(97 + (i * 7 + k) % 26) for k in range(40)) + "\n"
    return (text.encode() * (size // len(text) + 1))[:size]


def main() -> None:
    files = [
        ("Actor\\TA_Box.acr", content(1, 300)),
        ("Actor\\TA Gate (Prison).acr", content(2, 41)),
        ("Textures\\TA_Long.tex", content(3, 5000)),  # spans several sectors
        ("Strings\\TA_Text.stl|enUS", content(4, 120)),
        ("Strings\\TA_Text.stl|deDE", content(5, 130)),
        ("Empty\\TA_Empty.dat", b""),
        ("Toc\\CoreTOC.dat", core_toc(TOC)),
    ]
    stream = b""
    locations = []
    for _, data in files:
        locations.append(len(stream))
        stream += data
    # sectors: PLAIN_PER_SECTOR plain bytes each, one zlib packet per sector; odd sectors encrypted
    sector_offsets, slots = [], []
    for k, at in enumerate(range(0, len(stream), PLAIN_PER_SECTOR)):
        plain = stream[at:at + PLAIN_PER_SECTOR]
        packed = zlib.compress(plain, 9)
        encrypted = k % 2 == 1
        stored = encrypt(packed) if encrypted else packed
        head = (len(plain) & 0xFFFF).to_bytes(2, "little") + (len(plain) >> 16).to_bytes(2, "little")
        head += (len(stored) | (0x8000 if encrypted else 0)).to_bytes(2, "little")
        slot = head + stored
        assert len(slot) <= COMP_SECTOR, "a sector's packet does not fit"
        slots.append(slot + bytes(COMP_SECTOR - len(slot)))
        sector_offsets.append(at)

    size_bits, copies_bits, first_bits = 16, 2, 4
    location_bits = max(len(stream).bit_length(), 1)
    sector_index_bits = len(slots).bit_length()
    decomp_count = -(-len(stream) // COMP_SECTOR)
    bits = Bits()
    for i, (name, data) in enumerate(files):
        bits.put(name_hash(name), 64)
        bits.put(len(data), size_bits)
        bits.put(1, copies_bits)
        bits.put(i, first_bits)
    bits.align()
    for loc in locations:
        bits.put(loc, location_bits)
    bits.align()
    for off in sector_offsets:
        bits.put(off, location_bits)
    bits.align()
    for _ in range(decomp_count):
        bits.put(0, sector_index_bits)
    bits.align()
    blob, offsets = b"", []
    for name, _ in files:
        offsets.append(len(blob))
        blob += name.encode("latin-1") + b"\0"
    tables = bits.bytes() + b"".join(o.to_bytes(4, "little") for o in offsets) + blob
    header_sector = -(-(72 + len(tables)) // READ_SECTOR)
    words = [2, len(files), len(locations), header_sector, size_bits, copies_bits, first_bits, location_bits,
             location_bits, sector_index_bits, 0, READ_SECTOR, COMP_SECTOR, 0]
    header = bytes((0xD4, 0xC3, 0xB2, 0xA1)) + (7).to_bytes(4, "little") + len(stream).to_bytes(8, "little")
    header += b"".join(w.to_bytes(4, "little") for w in words)
    assert len(header) == 72
    region = header + tables
    region += bytes(header_sector * READ_SECTOR - len(region))
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "TA_Test.cpk").write_bytes(region + b"".join(slots))
    expected = {name: hashlib.sha256(data).hexdigest() for name, data in files}
    (OUT / "expected.json").write_text(json.dumps(expected, indent=1, sort_keys=True) + "\n", encoding="utf-8")
    print(f"wrote {OUT / 'TA_Test.cpk'}: {len(files)} files, {len(slots)} sectors")


if __name__ == "__main__":
    main()
