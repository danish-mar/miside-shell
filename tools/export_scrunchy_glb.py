#!/usr/bin/env python3
"""Export the Unity 'Scrunchy' hair-tie mesh -> project/assets/scrunchy.glb (static, textured, centred)."""
import json, math, re, struct

A = "/home/keqing/git/MiSide-Demo-Unity-Project/Assets"
OUT = "/home/keqing/git/miside-land/project/assets/scrunchy.glb"

txt = open(f"{A}/Mesh/Scrunchy.asset", errors="ignore").read()
vc = int(re.search(r"m_VertexCount:\s*(\d+)", txt).group(1))
stride = int(re.search(r"m_DataSize:\s*(\d+)", txt).group(1)) // vc
idx_fmt = int(re.search(r"m_IndexFormat:\s*(\d+)", txt).group(1))
ib = bytes.fromhex(re.search(r"m_IndexBuffer:\s*([0-9a-fA-F]+)", txt).group(1))
vb = bytes.fromhex(re.search(r"_typelessdata:\s*([0-9a-fA-F]+)", txt).group(1))
ch = [tuple(map(int, m)) for m in re.findall(r"- stream:\s*(\d+)\s+offset:\s*(\d+)\s+format:\s*(\d+)\s+dimension:\s*(\d+)", txt)]
sub = re.search(r"firstByte:\s*(\d+)\s+indexCount:\s*(\d+)\s+topology:\s*(\d+)\s+baseVertex:\s*(\d+)", txt)
fb, ic, _, bv = map(int, sub.groups())
esz, ifmt = (2, "<H") if idx_fmt == 0 else (4, "<I")


def rd(vi, spec, n):
    _, off, fmt, _ = spec
    return struct.unpack_from(f"<{n}{'f' if fmt == 0 else 'e'}", vb, vi * stride + off)


raw = [struct.unpack_from(ifmt, ib, fb + i * esz)[0] + bv for i in range(ic)]
remap, pos, nrm, uv, idx = {}, [], [], [], []
for t in range(0, len(raw), 3):
    for g in (raw[t], raw[t + 2], raw[t + 1]):  # reversed winding: X is mirrored for Godot
        if g not in remap:
            remap[g] = len(pos)
            x, y, z = rd(g, ch[0], 3)
            pos.append((-x, y, z))
            nx, ny, nz = rd(g, ch[1], 3)
            n = math.sqrt(nx * nx + ny * ny + nz * nz) or 1.0
            nrm.append((-nx / n, ny / n, nz / n))
            u, v = rd(g, ch[4], 2)
            uv.append((u, v))
        idx.append(remap[g])

cx = sum(p[0] for p in pos) / len(pos)
cy = sum(p[1] for p in pos) / len(pos)
cz = sum(p[2] for p in pos) / len(pos)
pos = [(x - cx, y - cy, z - cz) for x, y, z in pos]  # centre so it rotates about its own middle

buf = bytearray()
views, accs = [], []


def add(data, target, ctype, count, typ, mm=None):
    while len(buf) % 4:
        buf.append(0)
    views.append({"buffer": 0, "byteOffset": len(buf), "byteLength": len(data), **({"target": target} if target else {})})
    buf.extend(data)
    a = {"bufferView": len(views) - 1, "componentType": ctype, "count": count, "type": typ}
    if mm:
        a["min"], a["max"] = mm
    accs.append(a)
    return len(accs) - 1


mm = ([min(p[k] for p in pos) for k in range(3)], [max(p[k] for p in pos) for k in range(3)])
ap = add(b"".join(struct.pack("<3f", *p) for p in pos), 34962, 5126, len(pos), "VEC3", mm)
an = add(b"".join(struct.pack("<3f", *n) for n in nrm), 34962, 5126, len(nrm), "VEC3")
au = add(b"".join(struct.pack("<2f", *u) for u in uv), 34962, 5126, len(uv), "VEC2")
ai = add(b"".join(struct.pack("<I", i) for i in idx), 34963, 5125, len(idx), "SCALAR")

gltf = {
    "asset": {"version": "2.0", "generator": "miside-scrunchy"},
    "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"name": "Scrunchy", "mesh": 0}],
    "meshes": [{"name": "Scrunchy", "primitives": [{"attributes": {"POSITION": ap, "NORMAL": an, "TEXCOORD_0": au}, "indices": ai, "material": 0}]}],
    "materials": [{"name": "Scrunchy", "doubleSided": True, "emissiveFactor": [0.10, 0.22, 0.38], "pbrMetallicRoughness": {"baseColorFactor": [0.30, 0.62, 1.0, 1.0], "metallicFactor": 0.0, "roughnessFactor": 0.85}}],
        "buffers": [{"byteLength": len(buf)}], "bufferViews": views, "accessors": accs,
}
jb = json.dumps(gltf, separators=(",", ":")).encode()
jb += b" " * ((4 - len(jb) % 4) % 4)
while len(buf) % 4:
    buf.append(0)
with open(OUT, "wb") as f:
    f.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(jb) + 8 + len(buf)))
    f.write(struct.pack("<II", len(jb), 0x4E4F534A) + jb)
    f.write(struct.pack("<II", len(buf), 0x004E4942) + bytes(buf))
ext = [round(mm[1][k] - mm[0][k], 3) for k in range(3)]
assert len(idx) % 3 == 0 and ext[0] > 0.05, ext
print(f"Wrote {OUT}: {len(pos)} verts, {len(idx)//3} tris, size {ext} m")
