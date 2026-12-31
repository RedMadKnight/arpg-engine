"""Write small synthetic MPQ archives for the native module's tests (tests/fixture/mpq/).

    python3 -I -B tests/make_mpq_fixture.py

Nothing in them is read or derived from game files: the names and contents are made up here. They
stand for the PC game's: CoreData.mpq (header version 1, each way of packing a sector), enUS_Text.mpq
(version 4 with a packed block table) and d3-update-base-7447.mpq (version 2 after user data: a new
file, patches, a file taken away, a file its list leaves out) and
d3-update-base-7728.mpq (patches after the first update's). Broken.mpq is not an archive.
expected.json gives the SHA-256 of each file's bytes as a reader must give them.
"""

import bz2
import hashlib
import json
import lzma
import struct
import zlib
from pathlib import Path

OUT = Path(__file__).resolve().parent / "fixture" / "mpq"
SHIFT = 1  # sectors of 1024 bytes
SECTOR = 512 << SHIFT
MASK = 0xFFFFFFFF
COMPRESS, ENCRYPTED, FIX_KEY = 0x200, 0x10000, 0x20000
PATCH, SINGLE, DELETED, CRC, EXISTS = 0x100000, 0x1000000, 0x2000000, 0x4000000, 0x80000000


def crypt_table() -> list:
    table, seed = [0] * 0x500, 0x00100001
    for i in range(0x100):
        for j in range(i, 0x500, 0x100):
            seed = (seed * 125 + 3) % 0x2AAAAB
            high = (seed & 0xFFFF) << 16
            seed = (seed * 125 + 3) % 0x2AAAAB
            table[j] = high | (seed & 0xFFFF)
    return table


TABLE = crypt_table()


def hash_name(name: str, kind: int) -> int:
    a, b = 0x7FED7FED, 0xEEEEEEEE
    for c in name.replace("/", "\\").upper().encode("latin-1"):
        a = TABLE[kind * 0x100 + c] ^ ((a + b) & MASK)
        b = (c + a + b + (b << 5) + 3) & MASK
    return a


# the two table keys as the format's descriptions give them
assert hash_name("(hash table)", 3) == 0xC3AF3770
assert hash_name("(block table)", 3) == 0xEC83B3A3


def encrypt(data: bytes, key: int) -> bytes:
    seed, out = 0xEEEEEEEE, bytearray()
    whole = len(data) & ~3
    for (v,) in struct.iter_unpack("<I", data[:whole]):
        seed = (seed + TABLE[0x400 + (key & 0xFF)]) & MASK
        out += struct.pack("<I", v ^ ((key + seed) & MASK))
        key = ((((~key & MASK) << 21) + 0x11111111) & MASK) | (key >> 11)
        seed = (v + seed + (seed << 5) + 3) & MASK
    return bytes(out) + data[whole:]


def sparse(data: bytes) -> bytes:
    out, i = bytearray(struct.pack(">I", len(data))), 0
    while i < len(data):
        zeros = 0
        while i + zeros < len(data) and zeros < 130 and data[i + zeros] == 0:
            zeros += 1
        if zeros >= 3:
            out.append(zeros - 3)
            i += zeros
            continue
        j = i
        while j < len(data) and j - i < 128 and data[j:j + 3] != b"\0\0\0":
            j += 1
        out.append(0x80 | (j - i - 1))
        out += data[i:j]
        i = j
    return bytes(out)


def raw_lzma(data: bytes) -> bytes:
    alone = lzma.compress(data, lzma.FORMAT_ALONE, filters=[{"id": lzma.FILTER_LZMA1, "dict_size": 1 << 16}])
    return b"\0" + alone[:5] + struct.pack("<Q", len(data)) + alone[13:]


def pack(data: bytes, how: int) -> bytes:
    """The sector with its first byte saying how it is packed, or as it is when that is no shorter."""
    held = data
    if how == 0x12:
        held = raw_lzma(data)
    else:
        if how & 0x20:
            held = sparse(held)
        if how & 0x02:
            held = zlib.compress(held)
        if how & 0x10:
            held = bz2.compress(held)
    return bytes([how]) + held if len(held) + 1 < len(data) else data


class Mpq:
    def __init__(self, version: int, slots: int, user_data: int = 0):
        self.version, self.slots = version, slots
        self.lead = b""
        if user_data:
            self.lead = struct.pack("<4s3I", b"MPQ\x1b", 64, user_data, 16).ljust(user_data, b"\0")
        self.body = bytearray({1: 32, 2: 44, 4: 208}[version])
        self.blocks, self.entries, self.listed = [], [], []

    def add(self, name: str, data: bytes, how: int = 0, flags: int = 0, locale: int = 0, listed: bool = True,
            patch: bytes = b"") -> None:
        at, plain = len(self.body), patch or data
        flags |= EXISTS | (COMPRESS if how else 0) | (PATCH if patch else 0)
        key = 0
        if flags & ENCRYPTED:
            key = hash_name(name.split("\\")[-1], 3)
            if flags & FIX_KEY:
                key = ((key + at) & MASK) ^ len(data)
        stored = b""
        if patch:
            stored = struct.pack("<3I16s", 28, EXISTS, len(patch), hashlib.md5(patch).digest())
        if flags & SINGLE:
            unit = pack(plain, how) if how else plain
            stored += encrypt(unit, key) if key else unit
        elif plain:
            sectors = [plain[i:i + SECTOR] for i in range(0, len(plain), SECTOR)]
            if how:
                sectors = [pack(s, how) for s in sectors]
                table = [4 * (len(sectors) + 1 + (1 if flags & CRC else 0))]
                for s in sectors:
                    table.append(table[-1] + len(s))
                if flags & CRC:  # and the sums of the sectors after them
                    sums = struct.pack(f"<{len(sectors)}I", *(zlib.adler32(s) for s in sectors))
                    table.append(table[-1] + len(sums))
                head = struct.pack(f"<{len(table)}I", *table)
                stored += encrypt(head, (key - 1) & MASK) if key else head
            for i, s in enumerate(sectors):
                stored += encrypt(s, (key + i) & MASK) if key else s
            if how and flags & CRC:
                stored += sums
        self.body += stored
        self.entries.append((name, locale, len(self.blocks)))
        self.blocks.append((at, len(stored), len(data), flags))
        if listed:
            self.listed.append(name)

    def bytes(self) -> bytes:
        self.add("(listfile)", "\r\n".join(self.listed).encode("latin-1"), 0x02, ENCRYPTED | FIX_KEY, listed=False)
        table = [(MASK, MASK, MASK, MASK)] * self.slots
        for name, locale, block in self.entries:
            i = hash_name(name, 0) % self.slots
            while table[i][3] != MASK:
                i = (i + 1) % self.slots
            table[i] = (hash_name(name, 1), hash_name(name, 2), locale, block)
        hashes = b"".join(struct.pack("<4I", *e) for e in table)
        blocks = b"".join(struct.pack("<4I", *b) for b in self.blocks)
        block_size = len(blocks)
        if self.version == 4:
            blocks = pack(blocks, 0x02)
        at_hash = len(self.body)
        self.body += encrypt(hashes, hash_name("(hash table)", 3))
        at_block = len(self.body)
        self.body += encrypt(blocks, hash_name("(block table)", 3))
        head = struct.pack("<4s2I2H4I", b"MPQ\x1a", {1: 32, 2: 44, 4: 208}[self.version], len(self.body),
                           self.version - 1, SHIFT, at_hash, at_block, self.slots, block_size // 16)
        if self.version >= 2:
            head += struct.pack("<Q2H", 0, 0, 0)
        if self.version == 4:
            head += struct.pack("<3Q", len(self.body), 0, 0)
            head += struct.pack("<5QI", len(hashes), len(blocks), 0, 0, 0, 0)
        self.body[:len(head)] = head
        return self.lead + bytes(self.body)


def rle(data: bytes) -> bytes:
    out, i = bytearray(struct.pack("<I", len(data))), 0
    while i < len(data):
        n = 0
        while i + n < len(data) and n < 128 and data[i + n] == 0:
            n += 1
        if n >= 2:
            out.append(n - 1)
            i += n
            continue
        j = i
        while j < len(data) and j - i < 128 and data[j:j + 2] != b"\0\0":
            j += 1
        out.append(0x80 | (j - i - 1))
        out += data[i:j]
        i = j
    return bytes(out)


def make_patch(old: bytes, new: bytes, kind: bytes) -> bytes:
    if kind == b"COPY":
        data = new
        whole = len(data)
    else:  # two steps: the first half on the old file's start, some new bytes, then the old file's end
        half, tail = min(len(old), len(new)) // 2, 100
        copy = len(new) - half - tail
        steps = [(half, copy, len(old) - tail - half), (tail, 0, 0x80000000 | 5)]
        mixed = bytes((n - o) & 0xFF for n, o in zip(new[:half], old[:half]))
        mixed += bytes((n - o) & 0xFF for n, o in zip(new[-tail:], old[-tail:]))
        control = b"".join(struct.pack("<3I", *s) for s in steps)
        data = b"BSDIFF40" + struct.pack("<3Q", len(control), len(mixed), len(new))
        data += control + mixed + new[half:half + copy]
        whole = len(data)
        data = rle(data)
    out = b"MD5_" + struct.pack("<I", 40) + hashlib.md5(old).digest() + hashlib.md5(new).digest()
    out += b"XFRM" + struct.pack("<I", 12 + len(data)) + kind + data
    return b"PTCH" + struct.pack("<3I", 68 + whole, len(old), len(new)) + out


def core_toc(rows: list) -> bytes:
    """One group (1, Actor) of the index, in the layout the Switch copy has."""
    records, names = b"", b""
    for handle, name in rows:
        records += struct.pack("<3i", 1, handle, len(names))
        names += name.encode("latin-1") + b"\0"
    counts = [0] * 70
    counts[1] = len(rows)
    return struct.pack("<70i70i70iI", *counts, *([0] * 70), *counts, max(h for h, _ in rows)) + records + names


def content(seed: int, size: int) -> bytes:
    """Bytes with some order and some noise, and runs of zeros: every packing finds something."""
    out, v = bytearray(), seed
    while len(out) < size:
        v = (v * 1103515245 + 12345) & 0x7FFFFFFF
        if v % 5 == 0:
            out += b"\0" * (v % 23)
        elif v % 5 < 3:
            out += b"made up text " + str(v % 100).encode()
        else:
            out += (v >> 8).to_bytes(3, "little")
    return bytes(out[:size])


def main() -> None:
    files, sizes = {}, {}

    def want(name: str, data: bytes) -> None:
        files[name], sizes[name] = hashlib.sha256(data).hexdigest(), len(data)

    base = Mpq(1, 64)
    plain = {"Actor\\TA_Stored.acr": (content(1, 3000), 0, 0), "Actor\\TA_Zlib.acr": (content(2, 5000), 0x02, 0),
             "Actor\\TA_Bzip.acr": (content(3, 5000), 0x10, 0), "Actor\\TA_Lzma.acr": (content(4, 5000), 0x12, 0),
             "Actor\\TA_Sparse.acr": (content(5, 700) + b"\0" * 2000, 0x20, 0),
             "Actor\\TA_SparseZ.acr": (content(6, 900) + b"\0" * 2500, 0x22, 0),
             "Actor\\TA_SparseB.acr": (b"\0" * 1500 + content(7, 900), 0x30, 0),
             "Actor\\TA_Secret.acr": (content(8, 2501), 0, ENCRYPTED),
             "Actor\\TA_SecretZ.acr": (content(9, 4999), 0x02, ENCRYPTED | FIX_KEY | CRC),
             "Actor\\TA_Whole.acr": (content(10, 4000), 0x02, SINGLE),
             "Actor\\TA_WholeL.acr": (content(11, 40000), 0x12, SINGLE | ENCRYPTED),
             "Actor\\TA_WholeB.acr": (b"aaaaaaaaaaaaaaaa" * 4000 + content(12, 30000), 0x10, SINGLE),
             "Actor\\TA_Noise.acr": (hashlib.sha512(b"noise").digest() * 1, 0x02, 0),
             "Actor\\TA_Empty.acr": (b"", 0, 0)}
    for name, (data, how, flags) in plain.items():
        base.add(name, data, how, flags)
        want(name, data)
    old_copy, old_diff = content(20, 1800), content(21, 6000)
    base.add("Actor\\TA_Box.acr", old_copy, 0x02)
    base.add("Textures\\TA_Diff.tex", old_diff, 0x02)
    base.add("Textures\\TA_Twice.tex", old_diff, 0x02)
    base.add("Actor\\TA_Gone.acr", content(22, 500), 0x02)
    base.add("Actor\\TA_WrongBase.acr", content(23, 500), 0x02)
    base.add("Actor\\TA_Adpcm.acr", content(24, 900), 0x02)
    base.body[base.blocks[-1][0] + 8] = 0x41  # its first sector says it is sound
    base.add("CoreTOC.dat", core_toc([(10, "TA_Box")]), 0x02)

    text = Mpq(4, 16)
    words, other = content(30, 1500), content(31, 1400)
    text.add("StringList\\TA_Names.stl", words, 0x02)
    text.add("StringList\\TA_Names.stl", other, 0x02, locale=0x407, listed=False)
    text.add("StringList\\TA_English.stl", content(32, 1550), 0x02)
    want("StringList\\TA_Names.stl|enUS", words)
    want("StringList\\TA_Names.stl|deDE", other)

    update = Mpq(2, 32, user_data=0x400)
    new_copy = content(40, 2100)
    new_diff = old_diff[:2500] + content(41, 900) + old_diff[2600:]
    update.add("Actor\\TA_Box.acr", new_copy, 0x02, patch=make_patch(old_copy, new_copy, b"COPY"))
    update.add("Textures\\TA_Diff.tex", new_diff, 0x02, patch=make_patch(old_diff, new_diff, b"BSD0"))
    update.add("Textures\\TA_Twice.tex", new_diff, 0x02, SINGLE, patch=make_patch(old_diff, new_diff, b"BSD0"))
    update.add("Actor\\TA_Gone.acr", b"", 0, DELETED)
    update.add("Actor\\TA_WrongBase.acr", new_copy, 0x02, patch=make_patch(old_copy, new_copy, b"COPY"))
    fresh = content(42, 1234)
    update.add("Actor\\TA_New.acr", fresh, 0x02, ENCRYPTED, listed=False)
    update.add("Actor\\TA_Unnamed.acr", content(43, 50), listed=False)
    index = core_toc([(10, "TA_Box"), (11, "TA_New")])
    update.add("CoreTOC.dat", index, 0x02, patch=make_patch(core_toc([(10, "TA_Box")]), index, b"COPY"))
    english = content(44, 1600)  # a patch with no locale of a file only the language's archive has
    update.add("StringList\\TA_English.stl", english, 0x02, patch=make_patch(content(32, 1550), english, b"BSD0"))
    want("StringList\\TA_English.stl", english)

    later = Mpq(1, 16)  # the next: a patch of the patched file, one of the first file, and one that fits nothing
    chained = new_diff[:4000] + content(45, 300) + new_diff[4100:]
    later.add("Textures\\TA_Diff.tex", chained, 0x02, patch=make_patch(new_diff, chained, b"BSD0"))
    later.add("Actor\\TA_Box.acr", newest := content(46, 2200), 0x02, patch=make_patch(old_copy, newest, b"COPY"))
    later.add("StringList\\TA_Names.stl", newest, 0x02, patch=make_patch(old_copy, newest, b"COPY"))
    for name, data in (("Actor\\TA_Box.acr", newest), ("Textures\\TA_Diff.tex", chained),
                       ("Textures\\TA_Twice.tex", new_diff), ("Actor\\TA_New.acr", fresh), ("CoreTOC.dat", index)):
        want(name, data)

    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "CoreData.mpq").write_bytes(base.bytes())
    (OUT / "enUS_Text.mpq").write_bytes(text.bytes())
    (OUT / "d3-update-base-7447.mpq").write_bytes(update.bytes())
    (OUT / "d3-update-base-7728.mpq").write_bytes(later.bytes())
    (OUT / "Broken.mpq").write_bytes(b"no archive at all".ljust(2000, b"."))
    errors = {"Actor\\TA_WrongBase.acr": "another version", "Actor\\TA_Adpcm.acr": "does not have",
              "Actor\\TA_Gone.acr": "took the file away",
              "StringList\\TA_Names.stl": "another version"}
    text = json.dumps({"files": files, "sizes": sizes, "errors": errors}, indent=1, sort_keys=True) + "\n"
    (OUT / "expected.json").write_text(text, encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
