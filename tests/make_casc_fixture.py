"""Write a small synthetic CASC storage for the native module's tests (tests/fixture/casc/).

    python3 -I -B tests/make_casc_fixture.py

Nothing in it is read or derived from game files: the names and contents are made up here. It stands for an
installed PC copy of patch 2.2.0 or later: .build.info with an old and the active build, index files (a newer
damaged one beside a good one, one in the form with a hash per entry), stored and zlib parts, files packed twice,
an encrypted one, one not installed, a language, and the platform's own files. Other/ holds the storage of
another game, which must be refused. expected.json gives the SHA-256 of each file's bytes.
"""

import hashlib
import json
import shutil
import struct
import zlib
from pathlib import Path

OUT = Path(__file__).resolve().parent / "fixture" / "casc"
MASK = 0xFFFFFFFF


def rot(x: int, k: int) -> int:
    return ((x << k) | (x >> (32 - k))) & MASK


def lookup3(data: bytes, first: int = 0, second: int = 0) -> tuple:
    a = b = (0xDEADBEEF + len(data) + first) & MASK
    c = (a + second) & MASK
    while len(data) > 12:
        x, y, z = struct.unpack("<3I", data[:12])
        a, b, c, data = (a + x) & MASK, (b + y) & MASK, (c + z) & MASK, data[12:]
        a = ((a - c) & MASK) ^ rot(c, 4); c = (c + b) & MASK
        b = ((b - a) & MASK) ^ rot(a, 6); a = (a + c) & MASK
        c = ((c - b) & MASK) ^ rot(b, 8); b = (b + a) & MASK
        a = ((a - c) & MASK) ^ rot(c, 16); c = (c + b) & MASK
        b = ((b - a) & MASK) ^ rot(a, 19); a = (a + c) & MASK
        c = ((c - b) & MASK) ^ rot(b, 4); b = (b + a) & MASK
    if data:
        x, y, z = struct.unpack("<3I", data.ljust(12, b"\0"))
        a, b, c = (a + x) & MASK, (b + y) & MASK, (c + z) & MASK
        c = ((c ^ b) - rot(b, 14)) & MASK
        a = ((a ^ c) - rot(c, 11)) & MASK
        b = ((b ^ a) - rot(a, 25)) & MASK
        c = ((c ^ b) - rot(b, 16)) & MASK
        a = ((a ^ c) - rot(c, 4)) & MASK
        b = ((b ^ a) - rot(a, 14)) & MASK
        c = ((c ^ b) - rot(b, 24)) & MASK
    return c, b


# the hash's own published example
assert lookup3(b"Four score and seven years ago")[0] == 0x17770551


def md5(data: bytes) -> bytes:
    return hashlib.md5(data).digest()


def part(data: bytes, mode: str) -> bytes:
    if mode == "E":  # a made-up key's name, its start value, the cipher, and bytes that stand for the rest
        return b"E\x08" + bytes(range(1, 9)) + b"\x04abcdS" + data
    return b"N" + data if mode == "N" else b"Z" + zlib.compress(data)


def blte(data: bytes, modes: str) -> tuple:
    """(encoded key, bytes): a part per letter of modes; "-N" and "-Z": one part and no table."""
    if modes[0] == "-":
        whole = b"BLTE" + bytes(4) + part(data, modes[1])
        return md5(whole), whole
    step = -(-len(data) // len(modes)) or 1
    plain = [data[i * step:(i + 1) * step] for i in range(len(modes))]
    packed = [part(p, m) for p, m in zip(plain, modes)]
    head = b"BLTE" + struct.pack(">I", 12 + 24 * len(modes)) + b"\x0f" + len(modes).to_bytes(3, "big")
    for p, q in zip(plain, packed):
        head += struct.pack(">II", len(q), len(p)) + md5(q)
    return md5(head), head + b"".join(packed)


class Storage:
    def __init__(self, folder: Path):
        self.folder, self.data, self.places, self.content = folder, [bytearray(), bytearray()], [], {}
        (folder / "Data" / "data").mkdir(parents=True)

    def put(self, data: bytes, modes: str = "Z", installed: bool = True) -> bytes:
        key, whole = blte(data, modes)
        self.content.setdefault(md5(data), (len(data), []))[1].append(key)
        if installed:
            n = len(self.places) % 2
            size = len(whole) + 30
            self.places.append((key[:9], n << 30 | len(self.data[n]), size))
            # its header as written, or (as in real copies) nothing
            head = key[::-1] + struct.pack("<I", size) + bytes(10) if len(self.places) % 3 else bytes(30)
            self.data[n] += head + whole
        return md5(data)

    def encoding(self) -> bytes:
        pages, page = [], b""
        for key, (size, keys) in sorted(self.content.items()):
            entry = bytes([len(keys)]) + size.to_bytes(5, "big") + key + b"".join(keys)
            if len(page) + len(entry) > 1024:
                pages.append(page.ljust(1024, b"\0"))
                page = b""
            page += entry
        pages.append(page.ljust(1024, b"\0"))
        text = b"z\0n\0"
        out = b"EN\x01\x10\x10" + struct.pack(">HHIIBI", 1, 1, len(pages), 0, 0, len(text)) + text
        return out + b"".join(p[6:22] + md5(p) for p in pages) + b"".join(pages)

    def finish(self, root: bytes) -> None:
        table = self.encoding()
        self.put(table, "ZN")
        config = (f"# Build Configuration\n\nroot = {root.hex()}\nencoding = {md5(table).hex()} "
                  f"{blte(table, 'ZN')[0].hex()}\nbuild-name = Made_Up\n").encode()
        name = md5(config).hex()
        place = self.folder / "Data" / "config" / name[:2] / name[2:4]
        place.mkdir(parents=True)
        (place / name).write_bytes(config)
        (self.folder / ".build.info").write_bytes(
            b"Branch!STRING:0|Active!DEC:1|Build Key!HEX:16|Tags!STRING:0|Version!STRING:0|Product!STRING:0\r\n"
            b"eu|0|00000000000000000000000000000000||1.0|d3\r\n"
            + f"eu|1|{name.upper()}|Windows enUS speech?:Windows plPL text?|2.0|d3\r\n".encode())
        for i, d in enumerate(self.data):
            (self.folder / "Data" / "data" / f"data.{i:03}").write_bytes(d)
        buckets = {i: [] for i in range(16)}
        for key, position, size in sorted(self.places):
            x = 0
            for b in key:
                x ^= b
            buckets[(x ^ x >> 4) & 15].append(key + position.to_bytes(5, "big") + struct.pack("<I", size))
        most = max(buckets, key=lambda i: len(buckets[i]))
        for i, entries in buckets.items():
            good = self.index(i, entries, i == most)
            (self.folder / "Data" / "data" / f"{i:02x}0000000a.idx").write_bytes(good)
            (self.folder / "Data" / "data" / f"{i:02x}00000009.idx").write_bytes(self.index(i, [], False))
            if i % 2:  # an update that broke off: the one before it counts
                bad = bytearray(good)
                bad[0x0F] = 29
                (self.folder / "Data" / "data" / f"{i:02x}0000000b.idx").write_bytes(bad)

    @staticmethod
    def index(bucket: int, entries: list, journal: bool) -> bytes:
        head = struct.pack("<HBBBBBBQ", 7, bucket, 0, 4, 5, 9, 30, 1 << 40)
        out = struct.pack("<II", 16, lookup3(head)[0]) + head + bytes(8)
        if journal:
            out = (out + bytes(8)).ljust(0x1000, b"\0")
            for at in range(0, len(entries), 21):
                page = b""
                for e in entries[at:at + 21]:
                    page += struct.pack("<I", lookup3(e + b"\0")[0] | 0x80000000) + e + bytes(2)
                out += page.ljust(0x200, b"\0")
            return out.ljust(0x8000, b"\0")
        first = second = 0
        for e in entries:
            first, second = lookup3(e, first, second)
        return (out + struct.pack("<II", 18 * len(entries), first) + b"".join(entries)).ljust(0x800, b"\0")


def folder(assets: list, parts: list, named: list) -> bytes:
    out = struct.pack("<II", 0xEAF1FE87, len(assets)) + b"".join(k + struct.pack("<I", i) for k, i in assets)
    out += struct.pack("<I", len(parts)) + b"".join(k + struct.pack("<II", i, n) for k, i, n in parts)
    return out + struct.pack("<I", len(named)) + b"".join(k + n.encode() + b"\0" for k, n in named)


def root_of(folders: list) -> bytes:
    return struct.pack("<II", 0x8007D0C4, len(folders)) + b"".join(k + n.encode() + b"\0" for k, n in folders)


def toc(groups: dict) -> bytes:
    counts, offsets, blocks = [0] * 70, [0] * 70, b""
    for g, entries in groups.items():
        counts[g], offsets[g] = len(entries), len(blocks)
        names = b""
        for i, n in entries:
            blocks += struct.pack("<III", g, i, len(names))
            names += n.encode() + b"\0"
        blocks += names
    other = [c * 2 for c in counts]  # a third table of unknown meaning, unlike the Switch copy's
    return struct.pack("<211I", *counts, *offsets, *other, 0) + blocks


def text(name: str, n: int) -> bytes:
    return b"".join(f"{name} {i * 7 % 1000}\n".encode() for i in range(n))


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for old in ("game", "other"):
        shutil.rmtree(OUT / old, ignore_errors=True)
    s = Storage(OUT / "game")
    files = {
        "Actor\\TA_Box.acr": text("box", 900), "Actor\\TA_Small.acr": b"small", "Actor\\TA_Empty.acr": b"",
        "Actor\\TA_Twice.acr": text("twice", 300), "StringList\\TA_Text.stl|enUS": text("english", 50),
        "StringList\\TA_Text.stl|plPL": text("polish", 60), "SoundBank\\TA_Bank.sbk": text("bank", 9),
        "SoundBank\\TA_Bank\\0000.fsb": text("first sound", 200), "SoundBank\\TA_Bank\\0012.smp": text("other", 30),
        "ShaderMap\\TA_Map.shm": text("the platform's", 40), "SNO\\999": text("no name", 4), "Asset50\\TA_Odd.a50": text("odd", 5),
        "Data_D3\\PC\\Misc\\TA_Table.txt": text("table", 10),
    }
    index = toc({1: [(10, "TA_Box"), (11, "TA_Small"), (12, "TA_Empty"), (13, "TA_Twice"), (14, "TA_Locked"),
                     (15, "TA_Away")],
                 36: [(40, "TA_Map")], 41: [(20, "TA_Bank")], 42: [(30, "TA_Text")], 50: [(50, "TA_Odd")]})
    packages = [b"SoundBank\\TA_Bank\\0000.fsb", b"soundbank\\ta_bank\\0012.smp", b"SoundBank\\TA_Bank.sbk"]
    packages = struct.pack("<II", 0xAABB0002, len(packages)) + b"".join(p + b"\0" for p in packages)
    s.put(files["Actor\\TA_Twice.acr"], "ZZ", installed=False)  # another packing of it, not in this copy
    box, small = s.put(files["Actor\\TA_Box.acr"], "ZNZ"), s.put(files["Actor\\TA_Small.acr"], "-N")
    base = folder(
        [(box, 10), (small, 11), (s.put(b"", "N"), 12), (s.put(files["Actor\\TA_Twice.acr"], "-Z"), 13),
         (s.put(b"locked", "E"), 14), (s.put(b"away", "N", installed=False), 15), (small, 40),
         (s.put(files["SoundBank\\TA_Bank.sbk"]), 20), (s.put(files["Asset50\\TA_Odd.a50"]), 50),
         (s.put(files["SNO\\999"]), 999)],
        [(s.put(files["SoundBank\\TA_Bank\\0000.fsb"], "ZZZZ"), 20, 0), (s.put(files["SoundBank\\TA_Bank\\0012.smp"]), 20, 12)],
        [(s.put(index), "CoreTOC.dat"), (s.put(packages), "Data_D3\\PC\\Misc\\Packages.dat"),
         (s.put(files["Data_D3\\PC\\Misc\\TA_Table.txt"]), "Data_D3\\PC\\Misc\\TA_Table.txt")])
    english = folder([(s.put(files["StringList\\TA_Text.stl|enUS"]), 30)], [], [])
    polish = folder([(s.put(files["StringList\\TA_Text.stl|plPL"]), 30)], [], [])
    windows = folder([(s.put(files["ShaderMap\\TA_Map.shm"]), 40)], [], [])
    mac = folder([(box, 40)], [], [])
    s.finish(s.put(root_of([
        (s.put(polish), "plPL"), (s.put(mac), "OSX"), (s.put(base), "Base"), (s.put(english), "enUS"),
        (s.put(folder([], [], []) + b"x", installed=False), "deDE"), (s.put(windows), "Windows")])))
    other = Storage(OUT / "other")
    other.finish(other.put(b"TVFS" + bytes(40)))
    (OUT / "expected.json").write_text(json.dumps({
        "files": {n: hashlib.sha256(d).hexdigest() for n, d in files.items()},
        "errors": {"Actor\\TA_Locked.acr": "encrypted (key 0807060504030201)", "Actor\\TA_Away.acr": "no file"},
    }, indent=1, sort_keys=True) + "\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
