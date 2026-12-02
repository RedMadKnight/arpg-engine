"""Write a tiny synthetic export folder for the viewer tests: tests/fixture/export/.

Everything is made here from scratch (programmer art): a box on two bones, a 4x4 checker
texture, one animation that bends the upper bone, an actor and an animation set. Nothing is
read or derived from game files. The layout follows `d3sno export` (manifest.json,
meshes/, anims/, textures/, data/<group>/), stored coordinates z-up.

    python -I -B tests/make_fixture.py
"""

from __future__ import annotations

import json
import math
import os
import struct
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "fixture", "export")

APP, TEX, ANI, ANI_MISSING, ACR, ANS = 9001, 9002, 9003, 9004, 9101, 9201


def dumps(doc) -> bytes:
    return (json.dumps(doc, sort_keys=True, indent=1) + "\n").encode()


def write(rel: str, blob: bytes) -> None:
    path = os.path.join(OUT, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(blob)


def png(width: int, height: int, rgba_rows) -> bytes:
    raw = b"".join(b"\x00" + bytes(row) for row in rgba_rows)

    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


class Glb:
    def __init__(self) -> None:
        self.doc: dict = {"asset": {"version": "2.0", "generator": "arpg-engine test fixture"},
                          "buffers": [], "bufferViews": [], "accessors": []}
        self.bin = bytearray()

    def accessor(self, fmt: str, rows: list, kind: str, component: int, target=None, minmax=False) -> int:
        while len(self.bin) % 4:
            self.bin.append(0)
        start = len(self.bin)
        for row in rows:
            self.bin += struct.pack("<" + fmt, *(row if isinstance(row, (list, tuple)) else [row]))
        view = {"buffer": 0, "byteOffset": start, "byteLength": len(self.bin) - start}
        if target:
            view["target"] = target
        self.doc["bufferViews"].append(view)
        acc = {"bufferView": len(self.doc["bufferViews"]) - 1, "componentType": component, "count": len(rows),
               "type": kind}
        if minmax:
            width = len(rows[0]) if isinstance(rows[0], (list, tuple)) else 1
            cols = [[(r if isinstance(r, (list, tuple)) else [r])[i] for r in rows] for i in range(width)]
            acc["min"] = [min(c) for c in cols]
            acc["max"] = [max(c) for c in cols]
        self.doc["accessors"].append(acc)
        return len(self.doc["accessors"]) - 1

    def pack(self) -> bytes:
        while len(self.bin) % 4:
            self.bin.append(0)
        self.doc["buffers"] = [{"byteLength": len(self.bin)}]
        text = json.dumps(self.doc, sort_keys=True).encode()
        while len(text) % 4:
            text += b" "
        body = struct.pack("<II", len(text), 0x4E4F534A) + text + struct.pack("<II", len(self.bin), 0x004E4942) + self.bin
        return struct.pack("<III", 0x46546C67, 2, 12 + len(body)) + body


FLOAT, USHORT, UBYTE, UINT = 5126, 5123, 5121, 5125
JOINTS = [("Root", None, [0.0, 0.0, 0.0]), ("Bip01 Top", 0, [0.0, 0.0, 1.0])]


def joint_nodes(doc: dict, first: int) -> list[int]:
    nodes = []
    for name, parent, translation in JOINTS:
        nodes.append({"name": name, "translation": translation})
    for i, (_, parent, _) in enumerate(JOINTS):
        if parent is not None:
            nodes[parent].setdefault("children", []).append(first + i)
    doc["nodes"].extend(nodes)
    return [first + i for i in range(len(JOINTS))]


def mesh_glb() -> bytes:
    g = Glb()
    positions, normals, uvs, joints, weights, indices = [], [], [], [], [], []
    # a 1 x 1 x 2 box standing on z = 0, its upper half on the second bone
    faces = [((1, 0, 0), (0, 1, 0)), ((-1, 0, 0), (0, -1, 0)), ((0, 1, 0), (-1, 0, 0)),
             ((0, -1, 0), (1, 0, 0)), ((0, 0, 1), (1, 0, 0)), ((0, 0, -1), (-1, 0, 0))]
    for n, u in faces:
        v = (n[1] * u[2] - n[2] * u[1], n[2] * u[0] - n[0] * u[2], n[0] * u[1] - n[1] * u[0])
        base = len(positions)
        for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            p = [0.5 * n[i] + 0.5 * su * u[i] + 0.5 * sv * v[i] for i in range(3)]
            p = [p[0], p[1], (p[2] + 0.5) * 2.0]
            positions.append(p)
            normals.append(list(map(float, n)))
            uvs.append([(su + 1) / 2, (1 - sv) / 2])
            top = p[2] > 1.0
            joints.append([1 if top else 0, 0, 0, 0])
            weights.append([1.0, 0.0, 0.0, 0.0])
        indices += [base, base + 1, base + 2, base, base + 2, base + 3]
    attrs = {"POSITION": g.accessor("3f", positions, "VEC3", FLOAT, 34962, True),
             "NORMAL": g.accessor("3f", normals, "VEC3", FLOAT, 34962),
             "TEXCOORD_0": g.accessor("2f", uvs, "VEC2", FLOAT, 34962),
             "JOINTS_0": g.accessor("4H", joints, "VEC4", USHORT, 34962),
             "WEIGHTS_0": g.accessor("4f", weights, "VEC4", FLOAT, 34962)}
    ind = g.accessor("H", indices, "SCALAR", USHORT, 34963)
    ibm = []
    for _, _, t in JOINTS:  # world translation of each joint is its own (the root is at the origin)
        ibm.append([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, -t[0], -t[1], -t[2], 1])
    g.doc["nodes"] = [{"name": "TA_Box", "mesh": 0, "skin": 0}]
    joint_ids = joint_nodes(g.doc, 1)
    g.doc["skins"] = [{"joints": joint_ids, "skeleton": joint_ids[0],
                       "inverseBindMatrices": g.accessor("16f", ibm, "MAT4", FLOAT)}]
    g.doc["meshes"] = [{"name": "TA_Box", "primitives": [{"attributes": attrs, "indices": ind, "material": 0}]}]
    g.doc["materials"] = [{"name": "TA_Checker", "pbrMetallicRoughness": {
        "baseColorTexture": {"index": 0}, "metallicFactor": 0.0, "roughnessFactor": 1.0}}]
    g.doc["textures"] = [{"source": 0, "sampler": 0}]
    g.doc["samplers"] = [{"wrapS": 10497, "wrapT": 10497}]
    g.doc["images"] = [{"uri": f"../textures/{TEX}.png"}]
    g.doc["scenes"] = [{"nodes": [0, joint_ids[0]]}]
    g.doc["scene"] = 0
    g.doc["extras"] = {"d3sno_export": {"handle": APP}}
    return g.pack()


def anim_glb() -> bytes:
    g = Glb()
    g.doc["nodes"] = []
    joint_ids = joint_nodes(g.doc, 0)
    g.doc["nodes"].append({"name": "TA_Extra"})  # a joint the mesh does not have
    times = [i / 4 for i in range(5)]
    rotations = []
    for t in times:
        a = t * math.pi / 2  # 0 to 90 degrees about +x over one second
        rotations.append([math.sin(a / 2), 0.0, 0.0, math.cos(a / 2)])
    t_acc = g.accessor("f", times, "SCALAR", FLOAT, minmax=True)
    r_acc = g.accessor("4f", rotations, "VEC4", FLOAT)
    e_acc = g.accessor("3f", [[0, 0, t] for t in times], "VEC3", FLOAT)  # moving, so it is not dropped
    g.doc["animations"] = [{"name": "TA_Bend", "samplers": [
        {"input": t_acc, "output": r_acc, "interpolation": "LINEAR"},
        {"input": t_acc, "output": e_acc, "interpolation": "LINEAR"}],
        "channels": [{"sampler": 0, "target": {"node": joint_ids[1], "path": "rotation"}},
                     {"sampler": 1, "target": {"node": 2, "path": "translation"}}]}]
    g.doc["scenes"] = [{"nodes": [joint_ids[0], 2]}]
    g.doc["scene"] = 0
    g.doc["extras"] = {"d3sno_export": {"handle": ANI, "appearance": APP, "mesh": f"meshes/{APP}.glb"}}
    return g.pack()


def link(group: str, handle: int):
    return {"group": group, "handle": handle}


def main() -> None:
    write(f"meshes/{APP}.glb", mesh_glb())
    write(f"anims/{ANI}.glb", anim_glb())
    light, dark = [230, 200, 120, 255], [60, 40, 90, 255]
    write(f"textures/{TEX}.png", png(4, 4, [sum(([light, dark][(x + y) % 2] for x in range(4)), []) for y in range(4)]))
    write(f"data/acr/{ACR}.json", dumps({
        "actor_type": {"name": "Monster", "value": 1},
        "looks": [],  # d3sno 0.29
        "links": {"appearance": link("app", APP), "anim_set": link("ans", ANS), "collision": None, "monster": None}}))
    record = lambda tag, name, value: {"tag": tag, "name": name, "type": {"name": "sno", "value": 2},
                                       "value": value, "animation": None if value == -1 else link("ani", value)}
    write(f"data/ans/{ANS}.json", dumps({
        "parent": None,
        "default": {"records": [record(1, "Idle", ANI), record(2, None, ANI_MISSING), record(3, "Walk", -1)]},
        "weapons": [{"index": 0, "records": []}, {"index": 1, "records": [record(1, "Idle", ANI)]}]}))
    # d3sno 0.29: an appearance also has a JSON with its looks and per-look material visibility;
    # d3sno 0.30 adds its hardpoints
    write(f"data/app/{APP}.json", dumps({
        "hardpoints": [{"index": 0, "hash": 1, "name": "default", "bone": -1, "flag": 0,
                        "rotation": [0, 0, 0, 1], "position": [0, 0, 0]}],
        "looks": [{"index": 0, "hash": 97}, {"index": 1, "hash": 98}],
        "materials": [{"hash": 7, "looks": [
            {"index": 0, "flags": 1, "visible": True, "textures": [{"type": 1, "texture": link("tex", TEX)}]},
            {"index": 1, "flags": 0, "visible": False, "textures": []}]}]}))
    entries = [
        {"group": "acr", "handle": ACR, "name": "TA_Actor", "path": f"data/acr/{ACR}.json"},
        {"group": "ani", "handle": ANI, "name": "TA_Bend", "path": f"anims/{ANI}.glb"},
        {"group": "ans", "handle": ANS, "name": "TA_AnimSet", "path": f"data/ans/{ANS}.json"},
        {"group": "app", "handle": APP, "name": "TA_Box", "path": f"data/app/{APP}.json"},
        {"group": "app", "handle": APP, "name": "TA_Box", "path": f"meshes/{APP}.glb"},
        {"group": "tex", "handle": TEX, "name": "TA_Checker", "path": f"textures/{TEX}.png"},
    ]
    write("manifest.json", dumps({
        "format": "d3sno-export", "format_version": 1, "library_version": "fixture", "build": "fixture",
        "created": "fixture", "coordinates": {"up": "+z", "forward": "+x", "handedness": "right"},
        "entries": entries}))


if __name__ == "__main__":
    main()
