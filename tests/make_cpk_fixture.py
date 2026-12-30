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


# group -> (handle, name); 6 Anim, 8 AnimSet, 9 Appearance for the TA_Rig actor; 33 Scene, 24 MarkerSet
# for the TA_World layout (its actor marker places TA_Rig, actor 50)
TOC = {1: [(10, "TA_Box"), (-7, "TA Gate (Prison)"), (50, "TA_Rig")], 3: [(5, "TA_Long")],
       6: [(40, "TA_Rig_Idle")], 8: [(30, "TA_Rig")], 9: [(20, "TA_Rig")], 33: [(60, "TA_Scene")],
       24: [(70, "TA_Set")], 23: [(80, "TA_Light")],
       61: [(90, "TA_Phys")], 40: [(100, "TA_Bell")], 41: [(110, "TA_Bank")], 62: [(120, "TA_Tune")],
       5: [(130, "TA_Air")], 12: [(140, "TA_Chat")], 52: [(150, "TA_Loot")],
       48: [(160, "TA_World")]}
ANIM_TAG = 0x11000  # the anim set's tag for TA_Rig_Idle: Neutral (d3sno cov_tags), what a placed actor plays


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


def switch_app() -> bytes:
    """A small Switch-layout .app (little-endian): two bones (the second a child of the first,
    one unit up +z), one hardpoint on bone 1, and one sub-object with a rigid draw (one triangle,
    fixed-point positions: raw x scale + bias) and a skinned draw (one triangle on bones 0 and 1).
    The layout follows d3sno's appearance.py; the values are made up."""
    import struct

    out = bytearray(0x240)
    struct.pack_into("<7I", out, 0, 0xDEADBEEF, 306, 0, 0, 0, 0, 0)

    def put(data: bytes) -> tuple[int, int]:
        """Append a block (4-aligned); its pair: the offset counts from file position 0x10."""
        out.extend(bytes(-len(out) % 4))
        at = len(out)
        out.extend(data)
        return at - 0x10, len(data)

    def transform(t=(0.0, 0.0, 0.0)) -> bytes:
        return struct.pack("<8f", 0, 0, 0, 1, *t, 1)

    bones = bytearray()
    for i, (parent, rest) in enumerate(((-1, (0, 0, 0)), (0, (0, 0, 1)))):
        rec = bytearray(256)
        struct.pack_into("<I", rec, 0, 0x1000 + i)
        struct.pack_into("<i", rec, 8, parent)
        rec[0x34:0x54] = transform(rest)
        rec[0x54:0x74] = transform(tuple(-v for v in rest))
        rec[0x74:0x94] = transform((0, 0, 1) if parent >= 0 else (0, 0, 0))
        rec[0x94:0xB4] = transform(rest)
        rec[0xB4:0xD4] = transform(tuple(-v for v in rest))
        bones += rec
    struct.pack_into("<i2I", out, 0x24, 2, *put(bytes(bones)))
    hardpoint = struct.pack("<IIi4f3f", 0x2000, 0, 1, 0, 0, 0, 1, 0.5, 0, 0)
    hp_pair = put(hardpoint)

    def vertex(raw_pos, uv, stride, slots=b"", weights=b""):
        v = struct.pack("<3hH", *raw_pos, 0) + bytes((128, 128, 255, 0)) + bytes((255, 255, 255, 255)) * 2
        v += struct.pack("<4H", 0x8000 + uv[0], 0x8000 + uv[1], 0x8000, 0x8000)
        return v + slots + weights if stride == 36 else v

    rigid = b"".join(vertex(p, uv, 28) for p, uv in (((0, 0, 0), (0, 0)), ((100, 0, 0), (512, 0)), ((0, 100, 0), (0, 512))))
    pool = put(struct.pack("<3H", 0, 1, 2))
    skinned = b"".join(vertex(p, (0, 0), 36, bytes((0, 1, 0, 0)), bytes(w))
                       for p, w in (((0, 0, 0), (255, 0, 0, 0)), ((0, 0, 100), (128, 127, 0, 0)), ((100, 0, 100), (0, 255, 0, 0))))
    palette_pair = put(struct.pack("<2i", 0, 1))
    skin_vertices = put(skinned)
    skin_indices = put(struct.pack("<3H", 0, 1, 2))
    skin = bytearray(104)
    struct.pack_into("<i2I", skin, 0x00, 2, *palette_pair)
    struct.pack_into("<i", skin, 0x18, 3)
    struct.pack_into("<2I", skin, 0x28, *skin_vertices)
    struct.pack_into("<i", skin, 0x30, 3)
    struct.pack_into("<2I", skin, 0x40, *skin_indices)
    skin_pair = put(bytes(skin))
    rigid_pair = put(rigid)
    sub = bytearray(240)
    struct.pack_into("<I", sub, 0x00, 1 << 15 | 1 << 16)
    struct.pack_into("<i", sub, 0x28, 3)
    struct.pack_into("<II", sub, 0x64, 0xAAAA, 0xBBBB)
    struct.pack_into("<I", sub, 0x5C, 5 << 24 | 2 << 16 | 1 << 1)  # name info: slot 2, component 5
    struct.pack_into("<i", sub, 0xA0, 3)
    struct.pack_into("<2I", sub, 0xB0, *rigid_pair)
    struct.pack_into("<2I", sub, 0xB8, *skin_pair)
    struct.pack_into("<3f3f", sub, 0xD8, 1.0, 2.0, 0.0, 0.01, 0.01, 0.01)  # bias, scale
    struct.pack_into("<i2I", out, 0x70, 1, *put(bytes(sub)))
    struct.pack_into("<i2I", out, 0xC8, 1, *hp_pair)
    struct.pack_into("<2I", out, 0x220, *pool)
    return bytes(out)


def _sno(version: int, size: int) -> bytearray:
    import struct

    out = bytearray(size)
    struct.pack_into("<2I", out, 0, 0xDEADBEEF, version)
    return out


def _put(out: bytearray, data: bytes) -> tuple[int, int]:
    """Append a block (4-aligned); its pair: the offset counts from file position 0x10."""
    out.extend(bytes(-len(out) % 4))
    at = len(out)
    out.extend(data)
    return at - 0x10, len(data)


def switch_ani() -> bytes:
    """A Switch .ani (d3sno animation.py layout) with one permutation "TA_Rig_Idle": 3 key frames at
    0.5 frames per tick (30 fps), two tracks on the bones of TA_Rig.app (hashes 0x1000, 0x1001).
    Track 0: translation, 2 float keys at frames 0 and 2 from (0,0,0) to (1,0,0). Track 1: one
    byte-coded translation key (1,0,0) and 3 rotation keys: identity, 90 degrees about +z, identity.
    No scale table. Two keyed attachments: a footstep at frame 1, the sound TA_Bell at frame 2. The
    values are made up."""
    import struct

    out = _sno(129, 0x48)
    struct.pack_into("<3I", out, 0x1C, 0, 2, 20)  # flags, playback mode wrap, appearance handle
    perm = bytearray(360)
    struct.pack_into("<2I", out, 0x28, 0x38, 360)
    out.extend(perm)  # at file 0x48 = body 0x38
    base = 0x48

    def entry(blob: bytes) -> bytes:
        return struct.pack("<2I", *_put(out, blob)) + bytes(8) if blob else bytes(16)

    t0 = bytes((2, 4, 0, 0)) + struct.pack("<3f", 0, 0, 0) + bytes((0, 2, 0, 0)) + struct.pack("<6f", 0, 0, 0, 1, 0, 0)
    t1 = bytes((1, 1, 0, 254, 127, 127))
    r1 = bytes((3, 0, 1, 2)) + struct.pack("<12h", 0, 0, 0, 32767, 0, 0, 23170, 23170, 0, 0, 0, 32767)
    translation = entry(t0) + entry(t1)
    rotation = entry(b"") + entry(r1)
    # two keyed attachments (an actor event's 192 bytes, the key frame in its message key): a walk footstep (trigger 8,
    # footstep kind 1) at frame 1, and the sound TA_Bell (attach kind 3, group 40, handle 100) at frame 2
    step = bytearray(192)
    struct.pack_into("<f", step, 0, 1.0)
    struct.pack_into("<i", step, 0x4, 8)
    struct.pack_into("<i", step, 0xA4, 1)
    step[0x8] = 255  # chance: one byte, 255 always (the game's default)
    bell = bytearray(192)
    struct.pack_into("<f", bell, 0, 2.0)
    struct.pack_into("<i", bell, 0x2C, 3)
    struct.pack_into("<2i", bell, 0x30, 40, 100)
    bell[0x8] = 255
    struct.pack_into("<2i", bell, 0xC, 6, 12)  # delay 6 ticks + up to 12 more
    fields = {0x7C: struct.pack("<2I", 0x1000, 0x1001), 0xAC: translation, 0xC0: rotation, 0x138: bytes(36),
              0x124: bytes(step + bell)}
    for at, data in fields.items():
        struct.pack_into("<2I", out, base + at, *_put(out, data))
    out[base + 0x04:base + 0x04 + 11] = b"TA_Rig_Idle"
    struct.pack_into("<f", out, base + 0x48, 0.5)
    struct.pack_into("<I", out, base + 0x78, 2)    # bones (tracks)
    struct.pack_into("<I", out, base + 0xA8, 3)    # key frames
    struct.pack_into("<I", out, base + 0x12C, 2)   # attachments
    struct.pack_into("<3f", out, base + 0x148, 0.25, 0, 0)  # average velocity
    return bytes(out)


def switch_ans() -> bytes:
    """A Switch .ans: no parent, the default tag map {ANIM_TAG: animation 40}, 28 empty weapon maps."""
    import struct

    out = _sno(0, 0x30 + 16 * 28)
    struct.pack_into("<i", out, 0x1C, -1)
    struct.pack_into("<2I", out, 0x20, *_put(out, struct.pack("<I3i", 1, 2, ANIM_TAG, 40)))
    return bytes(out)


def switch_acr() -> bytes:
    """A Switch .acr whose record (from 0x10) is a monster (eType 1) linking appearance 20, physics mesh 90
    and anim set 30, with one look; bounds (d3sno layouts): cylinder base (0,0,0), height 7, radius 1.5,
    box (0,0,3.5) + (2,3,3.5); its tag map holds one int record, Gizmo Type (0x10301) = 1."""
    import struct

    out = _sno(0, 0x10 + 448)
    struct.pack_into("<i", out, 0x10 + 16, 1)
    struct.pack_into("<i", out, 0x10 + 0x14, 20)
    struct.pack_into("<i", out, 0x10 + 0x18, 90)
    struct.pack_into("<5f", out, 0x10 + 0x1C, 0.0, 0.0, 0.0, 7.0, 1.5)
    struct.pack_into("<6f", out, 0x10 + 0x40, 0.0, 0.0, 3.5, 2.0, 3.0, 3.5)
    struct.pack_into("<i", out, 0x10 + 0x68, 30)
    struct.pack_into("<3i", out, 0x10 + 0x9C, 0x61, 0, 5)  # one look: hash of "a", weight 5
    struct.pack_into("<2I", out, 0x10 + 0x58, *_put(out, struct.pack("<I3i", 1, 0, 0x10301, 1)))
    return bytes(out)


QUARTER_Z = (0.0, 0.0, 0.70710678, 0.70710678)  # 90 degrees about +z (x, y, z, w)


def switch_scn() -> bytes:
    """A Switch .scn (d3sno world.py parse_scene_info): appearance 20 (TA_Rig.app), collision mesh 90
    (TA_Phys.phm), bounds centre (0,0,0), half extent (4,4,2), one marker set (70). Its navigation
    (d3sno navigation.py): 4 x 4 squares with an edge of 1 on each side (edge height 0, flags 0),
    heights 0 to 10; the inner 2 x 2 grid row by row: (z 0, walk), (z 65535, walk), (z 0, flags 0),
    (z 32768, walk); one cell (0,0,0)-(5,5,0) with the walk flag and no neighbours; a 1 x 1 coarse
    grid with an empty square; special flags 0x21, 0x00."""
    import struct

    out = _sno(0, 0x10 + 0x218)
    b = 0x10
    struct.pack_into("<6f", out, b + 0x10, 0, 0, 0, 4, 4, 2)
    struct.pack_into("<8I3fI", out, b + 0x40, 4, 4, 0, 16, 1, 1, 1, 1, 0.0, 10.0, 0.0, 0)
    struct.pack_into("<I", out, b + 0x180, 1)  # cells
    struct.pack_into("<2f3I", out, b + 0x1B0, 2.5, 0.4, 1, 1, 1)  # coarse feet, inverse, squares, w, h
    struct.pack_into("<2I", out, b + 0x120, *_put(out, struct.pack("<I", 70)))
    struct.pack_into("<f2i", out, b + 0x208, 1.0, 20, 90)
    sections = {0x80: struct.pack("<8H", 0, 1, 65535, 1, 0, 0, 32768, 1),
                0x190: struct.pack("<6f2HI", 0, 0, 0, 5, 5, 0, 1, 0, 0),
                0x1D0: struct.pack("<3H", 0xFFFF, 0, 0)}
    for at, data in sections.items():
        struct.pack_into("<2I", out, b + at, *_put(out, data))
    struct.pack_into("<2I", out, 0xA0, *_put(out, bytes((0x21, 0x00))))
    return bytes(out)


def switch_phm() -> bytes:
    """A Switch .phm (d3sno collision.py): one mesh centred at (1,2,3), half extent (1,1,1), three
    vertices (0,0,0), (2,0,0), (0,2,0) stored relative to the centre, one triangle (0,1,2) with no
    neighbours, material 7, flags 1; a tree of one leaf holding triangle 0."""
    import struct

    out = _sno(0, 0x30)  # mesh count at 0x20, the meshes pair at 0x24
    mesh = bytearray(112)
    struct.pack_into("<9f", mesh, 0x18, 1, 2, 3, 1, 1, 1, 1, 1, 1)
    struct.pack_into("<4i", mesh, 0x3C, 1, 3, 1, 1)  # nodes, vertices, triangles, tree height
    struct.pack_into("<2I", mesh, 0x68, 0, 0)
    rows = struct.pack("<12f", -1, -2, -3, 0, 1, -2, -3, 0, -1, 0, -3, 0)
    struct.pack_into("<2I", mesh, 0x50, *_put(out, rows))
    struct.pack_into("<2I", mesh, 0x58, *_put(out, struct.pack("<6i2H", 0, 1, 2, -1, -1, -1, 7, 1)))
    struct.pack_into("<2I", mesh, 0x60, *_put(out, struct.pack("<6hI", 0, 0, 0, 0, 0, 0, 3 | 1 << 2)))
    struct.pack_into("<i", out, 0x20, 1)
    struct.pack_into("<2I", out, 0x24, *_put(out, bytes(mesh)))
    return bytes(out)


def switch_mrk() -> bytes:
    """A Switch .mrk (parse_marker_set), always active (label -1), two markers: actor 50 (TA_Rig) at
    (1,2,3) turned 90 degrees about +z, scale tag 2.0, World To Choose 3 (its scene's next); a light (type 1, light 80: TA_Light.lit) at the
    origin with no tags."""
    import struct

    out = _sno(0, 0x10 + 0xC8)
    markers = bytearray(2 * 88)
    struct.pack_into("<I4x", markers, 0, 0x1234)
    struct.pack_into("<I4f3f2i", markers, 8, 0, *QUARTER_Z, 1, 2, 3, 1, 50)
    struct.pack_into("<I4x", markers, 88, 0x5678)
    struct.pack_into("<I4f3f2i", markers, 88 + 8, 1, 0, 0, 0, 1, 0, 0, 0, 23, 80)
    tags = struct.pack("<3If2Ii", 2, 1, 0x80000, 2.0, 0, 0x80A01, 3)
    struct.pack_into("<2I", markers, 0x30, *_put(out, tags))
    struct.pack_into("<2I", out, 0x10 + 0x0C, *_put(out, bytes(markers)))
    struct.pack_into("<i", out, 0x10 + 0xAC, -1)
    return bytes(out)


def switch_wrl() -> bytes:
    """A Switch .wrl (parse_world) with a server block holding one scene list: scene 60 at (10,0,0)
    turned 90 degrees about +z, no world before it, after it world 160 (itself) by entrance 172; no
    generators, no marker sets of its own."""
    import struct

    out = _sno(0, 0x10 + 0xC0)
    struct.pack_into("<2i", out, 0x10 + 0x84, -1, -1)  # skybox, music
    struct.pack_into("<3i", out, 0x10 + 0x98, -1, -1, -1)  # ambient, reverb, weather
    entry = bytearray(256)
    struct.pack_into("<iI4f3f", entry, 0, 33, 60, *QUARTER_Z, 10, 0, 0)
    struct.pack_into("<6i", entry, 0x40, -1, -1, -1, 160, 172, -1)
    scene_list = struct.pack("<2Ii", *_put(out, bytes(entry)), 1) + bytes(12)
    server = bytearray(144)
    struct.pack_into("<2I", server, 0x10, *_put(out, scene_list))
    struct.pack_into("<2i", server, 0x74, -1, 0)
    struct.pack_into("<2I", out, 0x10 + 0x10, *_put(out, bytes(server)))
    return bytes(out)


def switch_lit() -> bytes:
    """A Switch .lit (d3sno's LightDefinition rows): point linear (type 4), infinite duration (flag 1),
    180 ticks, priority 3; state A: radius one node (12, 14) at time 0, colour one node RGBA
    (255, 128, 0, 255) to (255, 255, 255, 255), intensity one node 0.75, with loop (0, 1); every other
    path of both states empty. The values are made up."""
    import struct

    out = _sno(0, 0x10 + 1312)
    r = 0x10
    struct.pack_into("<i", out, r, 80)
    struct.pack_into("<3I", out, r + 12, 1, 0, 4)
    struct.pack_into("<i", out, r + 40, -1)
    struct.pack_into("<2if", out, r + 48, 180, 3, 0.0)
    paths = {1: struct.pack("<3f", 12, 14, 0), 9: bytes((255, 128, 0, 255, 255, 255, 255, 255)) + struct.pack("<f", 0),
             10: struct.pack("<3f", 0.75, 0.75, 0)}
    for state, base in ((0, 64), (1, 688)):
        for i in range(13):
            at = r + base + 48 * i
            nodes = paths.get(i) if state == 0 else None
            struct.pack_into("<i2f", out, at, 1 if nodes else 0, 0.0, 1.0)
            struct.pack_into("<2i2f", out, at + 12, 0, 0, 0.0, 1.0)
            if nodes:
                struct.pack_into("<2I", out, at + 40, *_put(out, nodes))
    return bytes(out)


def switch_efg() -> bytes:
    """A Switch .efg (d3sno's EffectGroupDefinition and EffectItem rows): pick 0..0 (all), two 200-byte
    items. Item 0: weight 100, message 5000, trigger 25, sound (attach 3) TA_Bell (group 40, handle
    100), hardpoint 0x1234, scale 1.5, delay 30 ticks + 6 ticks. Item 1: weight 50, a camera shake
    (attach 11, group 38, handle 7). The values are made up."""
    import struct

    out = _sno(0, 0x10 + 120)
    r = 0x10
    struct.pack_into("<3i", out, r + 40, 0, 0, 2)
    struct.pack_into("<i", out, r + 52, -1)
    items = bytearray(400)
    struct.pack_into("<2i2i", items, 0, 100, 0, 5000, 25)
    struct.pack_into("<2i", items, 20, 30, 6)
    struct.pack_into("<3i", items, 52, 3, 40, 100)
    struct.pack_into("<I", items, 80, 0x1234)
    struct.pack_into("<f", items, 148, 1.5)
    struct.pack_into("<2i2i", items, 200, 50, 0, 5000, 0)
    struct.pack_into("<3i", items, 200 + 52, 11, 38, 7)
    struct.pack_into("<f", items, 200 + 148, 1.0)
    struct.pack_into("<2I", out, r + 16, *_put(out, bytes(items)))
    return bytes(out)


def switch_rop() -> bytes:
    """A Switch .rop (d3sno's RopeDefinition rows): 7 knots, flags infinite and jitter by length, jitter amplitude
    one node (0, 0, 0) to (1, 2, 3), its rate 0.25, approach speed 0.5, expected length 20, a wave of x
    amplitude 1.5, and one event: message 4000, a sound (group 40, handle 100) on hardpoint 0x1234. Made up."""
    import struct

    out = _sno(0, 0x10 + 1120)
    r = 0x10
    struct.pack_into("<I i f", out, r + 12, 0x88, 7, 1.0)
    struct.pack_into("<i", out, r + 48, -1)
    struct.pack_into("<i", out, r + 152, -1)
    struct.pack_into("<2f", out, r + 848, 0.5, 20.0)
    for k, node in ((12, struct.pack("<7f", 0, 0, 0, 1, 2, 3, 0)), (13, struct.pack("<3f", 0.25, 0.25, 0)),
                    (15, struct.pack("<3f", 1.5, 1.5, 0))):
        at = r + 176 + 48 * k + (8 if k > 13 else 0)
        struct.pack_into("<i", out, at, 1)
        struct.pack_into("<2I", out, at + 40, *_put(out, node))
    event = bytearray(192)
    struct.pack_into("<2i", event, 0, 4000, 0)
    event[8] = 255
    struct.pack_into("<3i", event, 44, 3, 40, 100)
    struct.pack_into("<I", event, 72, 0x1234)
    struct.pack_into("<2I", out, r + 1096, *_put(out, bytes(event)))
    return bytes(out)


def hash33(text: str) -> int:
    """d3sno sno.hash33: value * 33 + byte (signed), modulo 2^32."""
    value = 0
    for byte in text.encode("latin-1"):
        value = (value * 33 + (byte - 256 if byte >= 0x80 else byte)) & 0xFFFFFFFF
    return value


def switch_stl() -> bytes:
    """A Switch string list (d3sno text.parse_string_list): 24-byte entries from the pair at 0x28,
    each the text's pair at +8 (UTF-8 with its NUL) and the label's hash33 at +16."""
    import struct

    rows = [("TA_Rig", "Rig of Tests"), ("TA_Turtle", "Żółw"), ("TA_Rig", "a repeat, not kept")]
    out = _sno(1, 0x38)
    texts = [_put(out, text.encode("utf-8") + bytes(1)) for _, text in rows]
    entries = bytearray()
    for (label, _), (off, size) in zip(rows, texts):
        entries += bytes(8) + struct.pack("<4I", off, size, hash33(label), 0)
    struct.pack_into("<2I", out, 0x28, *_put(out, bytes(entries)))
    return bytes(out)


def switch_prt() -> bytes:
    """A Switch particle file (d3sno particle.read_particle, the layouts.tsv nx particle offsets, from
    file 0x10): camera cards, infinite (flag bit 0), 120 ticks long, outro 30; two curves: spawn rate
    0.5 a tick (30 a second, 0x178) and colour bytes (255, 128, 0, 255) (0x198), one node each at
    time 0. No textures. The values are made up."""
    import struct

    out = _sno(0, 0x10 + 704)
    struct.pack_into("<iIiii", out, 0x10 + 0xC, 0, 1, 120, 30, 0)
    struct.pack_into("<i", out, 0x10 + 0x38, -1)
    struct.pack_into("<i", out, 0x10 + 0xC8, -1)

    def curve(slot: int, node: bytes) -> None:
        nodes = _put(out, node)
        record = bytearray(0x30)
        struct.pack_into("<iffii2f", record, 0, 1, 0.0, 1.0, 0, 0, 0.0, 1.0)
        struct.pack_into("<2I", record, 0x28, *nodes)
        struct.pack_into("<2I", out, 0x10 + slot, *_put(out, bytes(record)))

    curve(0x178, struct.pack("<3f", 0.5, 0.5, 0.0))
    curve(0x198, bytes([255, 128, 0, 255, 255, 128, 0, 255]) + struct.pack("<f", 0.0))
    return bytes(out)


def switch_pow() -> bytes:
    """A Switch power (d3sno power.parse_power): the General map (pair at 0x30) with three records:
    slot 0 (tag 0x41100) the formula "2 * 3" (PUSHF 2, PUSHF 3, MUL, END), slot 1 (0x41110)
    "Script Formula 0 + SkillLevel" (PUSHID class 23, PUSHID1 class 1, ADD, END) and Cooldown Time
    (0x50058) the float 1.5; two live formula slots (trailer 0x2F8 + 8). The values are made up."""
    import struct

    out = _sno(0, 0x2F8 + 0x28)

    def formula(tag: int, text: str, code: bytes) -> bytes:
        raw = text.encode("latin-1") + b"\0"
        padded = raw + bytes(-len(raw) % 4)
        head = struct.pack("<8I", 0, 0, 0, 0, 0, len(raw), 0, len(code))
        return struct.pack("<iI", 4, tag) + head + padded + code

    def op(code: int, *words: bytes) -> bytes:
        return bytes([code, 0, 0, 0]) + b"".join(words)

    slot0 = op(6, struct.pack("<f", 2.0)) + op(6, struct.pack("<f", 3.0)) + op(13) + op(0)
    slot1 = op(5, struct.pack("<4I", 23, 0, 0, 0)) + op(4, struct.pack("<I", 1)) + op(11) + op(0)
    block = struct.pack("<I", 3) + formula(0x41100, "2 * 3", slot0)
    block += formula(0x41110, "Script Formula 0 + SkillLevel", slot1)
    block += struct.pack("<iIf", 1, 0x50058, 1.5)
    struct.pack_into("<2I", out, 0x30, *_put(out, block))
    struct.pack_into("<i", out, 0x2F8 + 8, 2)
    return bytes(out)


def switch_skl() -> bytes:
    """A Switch skill kit (d3sno skills.parse_skill_kit): one trait (power 777, unlock level 10;
    16-byte record, pair at 0x28) and one active skill (power 12345, category 1, unlock level 1,
    granted, runes unlocking at 2 to 6; 64-byte record, pair at 0x38). Made up."""
    import struct

    out = _sno(0, 0x50)
    struct.pack_into("<2I", out, 0x28, *_put(out, struct.pack("<4i", 777, 0, 10, 0)))
    active = struct.pack("<10i", 12345, 1, 0, 1, 1, 2, 3, 4, 5, 6) + bytes(24)
    struct.pack_into("<2I", out, 0x38, *_put(out, active))
    return bytes(out)


def gbid(name: str) -> int:
    """d3sno's gbid: hash33 of the name with A-Z folded, bytes signed, as signed 32-bit."""
    value = 0
    for byte in name.encode("latin-1")[:255]:
        byte = byte + 32 if 0x41 <= byte <= 0x5A else byte
        value = (value * 33 + (byte - 256 if byte >= 0x80 else byte)) & 0xFFFFFFFF
    return value - (1 << 32) if value >= 1 << 31 else value


def _gam(kind: int, slot: int, row_size: int, rows: list) -> bytes:
    """A Switch .gam (d3sno balance.parse_balance): type word at 0x1C, the table's pair at `slot`,
    rows of `row_size` bytes; each row (name, fields {offset: (format, value)}) gets its name block,
    a zero gbid field at +0x10 (as in the game's files) and the fields."""
    import struct

    out = _sno(0, 0x248)
    struct.pack_into("<i", out, 0x1C, kind)
    table_at = len(out) + (-len(out) % 4)
    out.extend(bytes(-len(out) % 4) + bytes(row_size * len(rows)))
    struct.pack_into("<2I", out, slot, table_at - 0x10, row_size * len(rows))
    for i, (name, fields) in enumerate(rows):
        row = table_at + i * row_size
        struct.pack_into("<2I", out, row, *_put(out, name.encode() + bytes(1)))
        for offset, (fmt, value) in fields.items():
            struct.pack_into("<" + fmt, out, row + offset, value)
    return bytes(out)


def switch_item_types() -> bytes:
    """Item types (type 1, 96-byte rows): TA_Weapon (no parent) and TA_Sword (parent TA_Weapon,
    flags 0x101, body slots 4 and 5). The values are made up."""
    return _gam(1, 0x28, 96, [
        ("TA_Weapon", {0x18: ("i", -1)}),
        ("TA_Sword", {0x18: ("i", gbid("TA_Weapon")), 0x28: ("I", 0x101), 0x2C: ("i", 4), 0x30: ("i", 5)}),
    ])


def switch_items() -> bytes:
    """Items (type 2, 696-byte rows): TA_Sword_01 with actor TA_Box (handle 10), type TA_Sword, Cost 56
    (+0x48) and SellOverrideCost 7 (+0x54); TA_Nothing with no actor (-1) and no type, and a legendary
    gem's fields: upgrade attribute 1288 param 77 (+0x260, +0x264), secondary attribute 1288 param 78
    (+0x278, +0x27C) from rank 25 (+0x290), highest rank 50 (+0x294), no formulas. TA_Sword_01 is of
    the set TA_Set (+0x80)."""
    return _gam(2, 0x38, 696, [
        ("TA_Sword_01", {0x18: ("i", 10), 0x1C: ("i", gbid("TA_Sword")), 0x48: ("i", 56), 0x54: ("i", 7),
                         0x80: ("i", gbid("TA_Set"))}),
        ("TA_Nothing", {0x18: ("i", -1), 0x1C: ("i", -1), 0x260: ("i", 1288), 0x264: ("i", 77),
                        0x278: ("i", 1288), 0x27C: ("i", 78), 0x290: ("i", 25), 0x294: ("i", 50)}),
    ])


def switch_monster_levels() -> bytes:
    """Monster levels (type 5, slot 0x78, 240-byte rows): health minimum 3.5 at level 1, 8 at 2
    (the f32 at +0x14); damage 2 + 1 at level 1, 5 + 2 at 2 (Dmg +0x2C, DmgDelta +0x30). Made up."""
    return _gam(5, 0x78, 240, [
        ("TA_Level1", {0x14: ("f", 3.5), 0x2C: ("f", 2.0), 0x30: ("f", 1.0)}),
        ("TA_Level2", {0x14: ("f", 8.0), 0x2C: ("f", 5.0), 0x30: ("f", 2.0)}),
    ])


def switch_handicaps() -> bytes:
    """Handicap levels (type 28, slot 0x148, 32-byte rows of floats: health, damage, magic find, gold
    find, experience bonus): (1, 1, 0, 0, 0) and (2.5, 1.75, 0, 1.5, 1.5). The rows have no names in
    the game; the helper's name pair is written over by the first two floats. Made up."""
    return _gam(28, 0x148, 32, [
        ("TA_Normal", {0x0: ("f", 1.0), 0x4: ("f", 1.0)}),
        ("TA_Hard", {0x0: ("f", 2.5), 0x4: ("f", 1.75), 0xC: ("f", 1.5), 0x10: ("f", 1.5)}),
    ])


def switch_rift_tiers() -> bytes:
    """Tiered loot run levels (type 49, slot 0x218, 56-byte rows: health, damage, magic find, gold
    find, experience bonus, legendary bonus, blood shard bonus, ancient chance (floats), gem upgrades
    +0x20 (int), empowering cost +0x28 (int64), experience reduction +0x34): tier 1 (2, 3, ..., gem upgrades 1) and tier 2 (4, 6,
    ..., gem upgrades 2, cost 2**32 + 5, reduction 0.5). Made up."""
    return _gam(49, 0x218, 56, [
        ("TA_Tier1", {0x0: ("f", 2.0), 0x4: ("f", 3.0), 0x20: ("i", 1)}),
        ("TA_Tier2", {0x0: ("f", 4.0), 0x4: ("f", 6.0), 0x14: ("f", 0.25), 0x20: ("i", 2), 0x28: ("i", 5), 0x2C: ("i", 1),
                     0x34: ("f", 0.5)}),
    ])


def switch_set_bonuses() -> bytes:
    """Set bonuses (type 33, slot 0x178, 224-byte rows: set +0x18, pieces needed +0x1C, eight
    attributes from +0x20, 24 bytes each): TA_Set's own row (set -1) and its bonus for 2 pieces,
    Vitality_Item (1206) and an Item_Power_Passive (1288) of power 77; the other slots -1. Made up."""
    unused = {0x20 + 24 * i: ("i", -1) for i in range(8)}
    bonus = dict(unused)
    bonus.update({0x18: ("i", gbid("TA_Set")), 0x1C: ("i", 2), 0x20: ("i", 1206), 0x24: ("i", -1),
                  0x38: ("i", 1288), 0x3C: ("i", 77)})
    return _gam(33, 0x178, 224, [
        ("TA_Set", {**unused, 0x18: ("i", -1)}),
        ("TA_Set (1)", bonus),
    ])


def switch_paragon() -> bytes:
    """Paragon bonuses (type 40, slot 0x1E8, 400-byte rows: PointsMax +0x18, four attributes from
    +0x20, Category +0x80, Index +0x84, PlayerClass +0x88, icon +0x8C): TA_Str (Strength 10, core,
    place 1, class 1, most 100000, icon TA_Icon) and TA_Speed (Attacks_Per_Second_Bonus 203, offense,
    place 1, every class, most 50). Made up."""
    import struct

    out = bytearray(_gam(40, 0x1E8, 400, [
        ("TA_Str", {0x18: ("i", 100000), 0x20: ("i", 10), 0x24: ("i", -1), 0x38: ("i", -1), 0x50: ("i", -1),
                    0x68: ("i", -1), 0x80: ("i", 0), 0x84: ("i", 1), 0x88: ("i", 1)}),
        ("TA_Speed", {0x18: ("i", 50), 0x20: ("i", 203), 0x24: ("i", -1), 0x38: ("i", -1), 0x50: ("i", -1),
                      0x68: ("i", -1), 0x80: ("i", 1), 0x84: ("i", 1), 0x88: ("i", -1)}),
    ]))
    table_at = struct.unpack_from("<I", out, 0x1E8)[0] + 0x10
    out[table_at + 0x8C:table_at + 0x8C + 7] = b"TA_Icon"
    return bytes(out)


def switch_paragon_xp() -> bytes:
    """Paragon experience (type 48, slot 0x58, 128-byte rows: DeltaXP i64 +0): 7200000 and 2**33 + 5,
    the second past 32 bits. The rows have no names in the game; the helper's name pair is written over.
    Made up."""
    return _gam(48, 0x58, 128, [
        ("TA_P1", {0x0: ("q", 7200000)}),
        ("TA_P2", {0x0: ("q", 2 ** 33 + 5)}),
    ])


def switch_transmute() -> bytes:
    """Kanai's Cube recipes (type 50, slot 0x228, 136-byte rows: action +0x18, ingredients from +0x1C,
    12 bytes each [kind, value, quantity], their count +0x7C, page +0x80, hidden +0x84): TA_Extract
    (action 0: a legendary with a power, 5 of item 2087837753; page 1) and TA_Portal (action 11, one
    item, hidden). Made up."""
    return _gam(50, 0x228, 136, [
        ("TA_Extract", {0x18: ("i", 0), 0x1C: ("i", 3), 0x20: ("i", -1), 0x24: ("i", 1), 0x28: ("i", 1),
                        0x2C: ("i", 2087837753), 0x30: ("i", 5), 0x7C: ("i", 2), 0x80: ("i", 1)}),
        ("TA_Portal", {0x18: ("i", 11), 0x1C: ("i", 1), 0x20: ("i", 1234), 0x24: ("i", 1), 0x7C: ("i", 1),
                       0x84: ("i", 1)}),
    ])


def switch_mon() -> bytes:
    """A Switch monster (d3sno records "monster", record at 0x10, 1368 bytes): flags 0x10 (female),
    actor handle 10, look 0, monster type 1 (Demon), race 4, awareness radii 30 idle and 45 in combat,
    attribute modifier slot 4 (GBA_HITPOINTS) 1.25.
    Made up."""
    import struct

    out = _sno(0, 0x10 + 1368)
    struct.pack_into("<I4i", out, 0x10 + 0xC, 0x10, 10, 0, 1, 4)  # look index 0 at +0x14
    struct.pack_into("<2f", out, 0x10 + 0x24, 30.0, 45.0)  # awareness radius idle, in combat
    struct.pack_into("<f", out, 0x10 + 0x44 + 4 * 4, 1.25)
    return bytes(out)


BELL_HASH = 0xBE11


def switch_trs() -> bytes:
    """A Switch treasure class (d3sno layouts treasure_class, record at 0x10): no-drop chance 0.25,
    choose kind 0 (one of by weight), two 132-byte drop modifiers: itself again (kind 0, handle 150,
    chance 0.5, weight 3) and gold by label 46 (kind 1, weight 7, quantity 1 + 2, label mask word 1
    bit 14, gold scale 2). Made up."""
    import struct

    out = _sno(0, 0x10 + 0x34)
    struct.pack_into("<fiii", out, 0x10 + 0xC, 0.25, 0, 0, 0)
    struct.pack_into("<i", out, 0x10 + 0x1C, 2)
    nest = bytearray(132)
    struct.pack_into("<iifi", nest, 0, 0, 150, 0.5, 3)
    struct.pack_into("<i", nest, 0x1C, -1)
    gold = bytearray(132)
    struct.pack_into("<iifiii", gold, 0, 1, -1, 1.0, 7, -1, 46)
    struct.pack_into("<i", gold, 0x1C, -1)
    struct.pack_into("<2i", gold, 0x58, 1, 2)
    struct.pack_into("<I", gold, 0x64, 1 << 14)
    struct.pack_into("<f", gold, 0x7C, 2.0)
    struct.pack_into("<2I", out, 0x10 + 0x28, *_put(out, bytes(nest + gold)))
    return bytes(out)


def switch_snd() -> bytes:
    """A Switch sound (d3sno sound.py: permutations pair 0x54, count 0x5C, 64-byte records): one
    permutation of bank 110 (TA_Bank), sample hash BELL_HASH, weight 100, volume -6 dB + up to 6,
    pitch -1 semitone + up to 2, delay 6 ticks. The record (braki 62): flags 0x200 (no back-to-back
    repeat), falloff 10 + 100 units, linear in dB, volume -5 dB, cooldown 12 ticks. Made up."""
    import struct

    out = _sno(0, 0xA0)
    struct.pack_into("<I", out, 0x1C, 0x200)
    struct.pack_into("<3fi", out, 0x24, 10.0, 100.0, 1.0, 3)
    struct.pack_into("<f", out, 0x3C, -5.0)
    struct.pack_into("<2i", out, 0x98, 120, 12)
    fx = bytearray(264)  # a high pass, 90 Hz + up to 30
    struct.pack_into("<2i2f", fx, 0, 5, 0, 90.0, 30.0)
    struct.pack_into("<f", fx, 24, 1.0)
    struct.pack_into("<2I", out, 0x80, *_put(out, bytes(fx)))
    rec = bytearray(64)
    struct.pack_into("<iII4f", rec, 0, 110, BELL_HASH, 100, -6.0, 6.0, -1.0, 2.0)
    struct.pack_into("<i", rec, 0x34, 6)
    struct.pack_into("<2I", out, 0x54, *_put(out, bytes(rec)))
    struct.pack_into("<i", out, 0x5C, 1)
    return bytes(out)


def switch_sbk() -> bytes:
    """A Switch sound bank (sample table pair 0x1C, count 0x30, 16-byte rows {hash, word,
    decompressed size, stored size}): row 0 BELL_HASH (its file SoundBank\\TA_Bank\\0000.fsb), row 1
    0x0A55 (no file). Made up."""
    import struct

    out = _sno(0, 0x40)
    rows = struct.pack("<4I", BELL_HASH, 0, 512, 220) + struct.pack("<4I", 0x0A55, 0, 0, 0)
    struct.pack_into("<2I", out, 0x1C, *_put(out, rows))
    struct.pack_into("<i", out, 0x30, 2)
    return bytes(out)


def switch_fsb() -> bytes:
    """An FSB5 file (d3sno presentation.parse_fsb5) of one mode-16 frame: 256 mono samples at rate index 8
    (44,100 Hz). Sub-frame 0 has predictor 1 and shift 2, history (100, 0) and a first value of 1; the
    rest is zero. Decoded (sound.h): 1 << 2 + (60 * 100) >> 6 = 97, then (60 * 97) >> 6 = 90, ...;
    sub-frames 1 to 7 (predictor 0) give 0. Made up."""
    import struct

    frame = bytearray(140)
    struct.pack_into("<IIhh", frame, 0, 0x1, 0x2, 100, 0)
    frame[12] = 0x01
    data = bytes(frame) + bytes(20)  # to a multiple of 32
    word = (8 << 1) | (256 << 34)
    head = b"FSB5" + struct.pack("<6I", 1, 1, 8, 0, len(data), 16) + bytes(60 - 28)
    return head + struct.pack("<Q", word) + data


def switch_mus() -> bytes:
    """A Switch music file (MusicDefinition at 0x10: flags +12, volume +16, delay +20/+24, playlist
    pair +28 and count +36 of 76-byte PlaylistEntry, random sounds +48/+64): loops, -6 dB, delay 120 + 60
    ticks; one entry of TA_Bank's BELL_HASH at -1.5 dB, start 44,100 + 22,050, end 88,200, fade in 30
    ticks; random sound 0 TA_Bell every 600 + 60 ticks. Made up."""
    import struct

    out = _sno(0, 0x10 + 80)
    struct.pack_into("<If2i", out, 0x10 + 12, 1, -6.0, 120, 60)
    entry = bytearray(76)
    struct.pack_into("<iIf4i", entry, 0, 110, BELL_HASH, -1.5, 44100, 22050, 88200, 0)
    struct.pack_into("<i", entry, 40, 30)
    struct.pack_into("<2I", out, 0x10 + 28, *_put(out, bytes(entry)))
    struct.pack_into("<i", out, 0x10 + 36, 1)
    struct.pack_into("<4i", out, 0x10 + 48, 100, 600, 60, 0)
    struct.pack_into("<i", out, 0x10 + 64, -1)
    return bytes(out)


def switch_ams() -> bytes:
    """A Switch ambience (AmbientSoundDefinition at 0x10): background TA_Bell (+16), random sound 0
    none with periods 180 + 120 ticks, random 1 none, no fixed-interval sound. Made up."""
    import struct

    out = _sno(0, 0x10 + 96)
    struct.pack_into("<ii2f2i", out, 0x10 + 16, 100, -1, 0.0, 0.0, 180, 120)
    struct.pack_into("<i", out, 0x10 + 40, -1)
    struct.pack_into("<i", out, 0x10 + 60, -1)
    return bytes(out)


def switch_cnv() -> bytes:
    """A Switch conversation (d3sno layouts nx conversation, 272-byte record at 0x10; 136-byte nodes):
    kind 2 (ambient float), primary NPC actor 50 (TA_Rig); one root line group (kind 3, uid 7, speaker
    1) with one line (kind 5, any class and gender) whose English display time is 120 ticks (locale 2,
    class 7 any, gender 2 any). Made up."""
    import struct

    out = _sno(0, 0x10 + 272)
    struct.pack_into("<i", out, 0x10 + 0xC, 2)
    struct.pack_into("<5i", out, 0x10 + 0xA8, 50, -1, -1, -1, -1)
    child = bytearray(136)
    struct.pack_into("<i4x3i", child, 0, 5, 7, 1, 0)
    struct.pack_into("<2i", child, 0x20, -1, -1)
    struct.pack_into("<2I", child, 0x30, *_put(out, struct.pack("<I", 2 | 7 << 5 | 2 << 8 | 120 << 10)))
    child_pair = _put(out, bytes(child))
    group = bytearray(136)
    struct.pack_into("<i4x3i", group, 0, 3, 7, 1, 0)
    struct.pack_into("<2I", group, 0x80, *child_pair)
    struct.pack_into("<2I", out, 0x10 + 0xC8, *_put(out, bytes(group)))
    return bytes(out)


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
        ("Appearance\\TA_Rig.app", switch_app()),
        ("Anim\\TA_Rig_Idle.ani", switch_ani()),
        ("AnimSet\\TA_Rig.ans", switch_ans()),
        ("Actor\\TA_Rig.acr", switch_acr()),
        ("Scene\\TA_Scene.scn", switch_scn()),
        ("MarkerSet\\TA_Set.mrk", switch_mrk()),
        ("Worlds\\TA_World.wrl", switch_wrl()),
        ("Light\\TA_Light.lit", switch_lit()),
        ("StringList\\TA_Names.stl|enUS", switch_stl()),
        ("Particle\\TA_Sparks.prt", switch_prt()),
        ("EffectGroup\\TA_Glow.efg", switch_efg()),
        ("Rope\\TA_Bolt.rop", switch_rop()),
        ("Power\\TA_Bash.pow", switch_pow()),
        ("SkillKit\\TA_Hero.skl", switch_skl()),
        ("PhysMesh\\TA_Phys.phm", switch_phm()),
        ("GameBalance\\TA_ItemTypes.gam", switch_item_types()),
        ("GameBalance\\TA_Items.gam", switch_items()),
        ("GameBalance\\TA_MonsterLevels.gam", switch_monster_levels()),
        ("GameBalance\\TA_Handicaps.gam", switch_handicaps()),
        ("GameBalance\\TA_RiftTiers.gam", switch_rift_tiers()),
        ("GameBalance\\TA_SetBonuses.gam", switch_set_bonuses()),
        ("GameBalance\\TA_Paragon.gam", switch_paragon()),
        ("GameBalance\\TA_ParagonXP.gam", switch_paragon_xp()),
        ("GameBalance\\TA_Transmute.gam", switch_transmute()),
        ("Monster\\TA_Foe.mon", switch_mon()),
        ("Sound\\TA_Bell.snd", switch_snd()),
        ("SoundBank\\TA_Bank.sbk", switch_sbk()),
        ("SoundBank\\TA_Bank\\0000.fsb", switch_fsb()),
        ("Music\\TA_Tune.mus", switch_mus()),
        ("AmbientSound\\TA_Air.ams", switch_ams()),
        ("Conversation\\TA_Chat.cnv", switch_cnv()),
        ("TreasureClass\\TA_Loot.trs", switch_trs()),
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

    size_bits, copies_bits, first_bits = 16, 2, 6  # first: the file index, up to 63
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
