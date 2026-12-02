#!/usr/bin/env python3
"""Export small Unity props (food, dishes) as individual textured GLBs, re-centred and scaled to a real-world size.
   usage: python3 -I tools/export_food_glb.py
"""
import json, math, os, re, struct

A = "/home/keqing/git/MiSide-Demo-Unity-Project/Assets"
OUT = "/home/keqing/git/miside-land/project/assets/food"

# (mesh asset, texture, longest side in metres, out name, flip_v)
ITEMS = [
    ("Carrot", "VegetablesCooking.png", 0.17, "carrot", True),
    ("Potato 1", "VegetablesCooking.png", 0.085, "potato", True),
    ("Meat 1", "PanMeat.png", 0.10, "meat", True),
    ("Cookie", "CookieAndJuice.png", 0.07, "cookie", True),
    ("Juice", "CookieAndJuice.png", 0.14, "juice", True),
    ("FoodPacket", "FoodPacket.png", 0.24, "packet", True),
    ("Plate", "Plate.png", 0.22, "plate", True),
]


def load(path):
    txt = open(path, errors="ignore").read()
    vc = int(re.search(r"m_VertexCount:\s*(\d+)", txt).group(1))
    idx_fmt = int(re.search(r"m_IndexFormat:\s*(\d+)", txt).group(1))
    ib = bytes.fromhex(re.search(r"m_IndexBuffer:\s*([0-9a-fA-F]*)", txt).group(1))
    vb = bytes.fromhex(re.search(r"_typelessdata:\s*([0-9a-fA-F]+)", txt).group(1))
    ch = [tuple(map(int, m)) for m in re.findall(r"- stream:\s*(\d+)\s+offset:\s*(\d+)\s+format:\s*(\d+)\s+dimension:\s*(\d+)", txt)]
    subs = [tuple(int(x) for x in m.groups()) for m in re.finditer(
        r"firstByte:\s*(\d+)\s+indexCount:\s*(\d+)\s+topology:\s*(\d+)\s+baseVertex:\s*(\d+)", txt)]
    return vc, idx_fmt, ib, vb, ch, subs


SZ = {0: 4, 1: 2, 2: 1, 3: 1, 4: 2, 5: 2, 6: 1, 7: 1, 8: 2, 9: 2, 10: 4, 11: 4}


def stream_layout(ch, vc):
    """byte base and stride of every vertex stream (streams are 16-byte aligned, one after another)"""
    strides = {}
    for s, off, fmt, dim in ch:
        n = dim & 0x0F or 0
        if n == 0:
            continue
        strides[s] = max(strides.get(s, 0), off + n * SZ.get(fmt, 4))
    base, out = 0, {}
    for s in sorted(strides):
        base = (base + 15) & ~15
        st = (strides[s] + 3) & ~3
        out[s] = (base, st)
        base += st * vc
    return out


def rd(vb, lay, spec, vi, n):
    s, off, fmt, _ = spec
    base, st = lay[s]
    return struct.unpack_from(f"<{n}{'f' if fmt == 0 else 'e'}", vb, base + vi * st + off)


def export(mesh, tex, size, name, flip_v):
    vc, idx_fmt, ib, vb, ch, subs = load(f"{A}/Mesh/{mesh}.asset")
    lay = stream_layout(ch, vc)
    esz, ifmt = (2, "<H") if idx_fmt == 0 else (4, "<I")
    if not subs:
        raise SystemExit(f"{mesh}: no submeshes")
    pos, nrm, uv, idx, remap = [], [], [], [], {}
    for fb, ic, _, bv in subs:
        raw = [struct.unpack_from(ifmt, ib, fb + i * esz)[0] + bv for i in range(ic)]
        for t in range(0, len(raw), 3):
            for g in (raw[t], raw[t + 2], raw[t + 1]):          # X mirrored -> reverse winding
                if g not in remap:
                    remap[g] = len(pos)
                    x, y, z = rd(vb, lay, ch[0], g, 3)
                    pos.append((-x, y, z))
                    if ch[1][3] & 0x0F:
                        nx, ny, nz = rd(vb, lay, ch[1], g, 3)
                        n = math.sqrt(nx * nx + ny * ny + nz * nz) or 1.0
                        nrm.append((-nx / n, ny / n, nz / n))
                    else:
                        nrm.append((0.0, 1.0, 0.0))
                    if ch[4][3] & 0x0F:
                        u, v = rd(vb, lay, ch[4], g, 2)
                        uv.append((u, 1.0 - v if flip_v else v))
                    else:
                        uv.append((0.0, 0.0))
                idx.append(remap[g])
    mn = [min(p[k] for p in pos) for k in range(3)]
    mx = [max(p[k] for p in pos) for k in range(3)]
    ctr = [(mn[k] + mx[k]) / 2 for k in range(3)]
    scale = size / max(mx[k] - mn[k] for k in range(3))
    pos = [tuple((p[k] - ctr[k]) * scale for k in range(3)) for p in pos]
    mn = [min(p[k] for p in pos) for k in range(3)]
    mx = [max(p[k] for p in pos) for k in range(3)]

    buf = bytearray(); views = []; accs = []

    def add(data, target, ct, count, typ, mm=None):
        while len(buf) % 4:
            buf.append(0)
        views.append({"buffer": 0, "byteOffset": len(buf), "byteLength": len(data), **({"target": target} if target else {})})
        buf.extend(data)
        a = {"bufferView": len(views) - 1, "componentType": ct, "count": count, "type": typ}
        if mm:
            a["min"], a["max"] = mm
        accs.append(a)
        return len(accs) - 1

    ap = add(b"".join(struct.pack("<3f", *p) for p in pos), 34962, 5126, len(pos), "VEC3", (mn, mx))
    an = add(b"".join(struct.pack("<3f", *n) for n in nrm), 34962, 5126, len(nrm), "VEC3")
    au = add(b"".join(struct.pack("<2f", *u) for u in uv), 34962, 5126, len(uv), "VEC2")
    ai = add(b"".join(struct.pack("<I", i) for i in idx), 34963, 5125, len(idx), "SCALAR")
    png = open(f"{A}/Texture2D/{tex}", "rb").read()
    while len(buf) % 4:
        buf.append(0)
    views.append({"buffer": 0, "byteOffset": len(buf), "byteLength": len(png)})
    buf.extend(png)
    gltf = {
        "asset": {"version": "2.0", "generator": "miside-food"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"name": name, "mesh": 0}],
        "meshes": [{"name": name, "primitives": [{"attributes": {"POSITION": ap, "NORMAL": an, "TEXCOORD_0": au}, "indices": ai, "material": 0}]}],
        "materials": [{"name": name, "doubleSided": True, "alphaMode": "MASK", "alphaCutoff": 0.5,
                       "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0.0, "roughnessFactor": 0.85}}],
        "textures": [{"source": 0, "sampler": 0}], "images": [{"bufferView": len(views) - 1, "mimeType": "image/png"}],
        "samplers": [{"magFilter": 9729, "minFilter": 9987, "wrapS": 10497, "wrapT": 10497}],
        "buffers": [{"byteLength": len(buf)}], "bufferViews": views, "accessors": accs,
    }
    jb = json.dumps(gltf, separators=(",", ":")).encode()
    jb += b" " * ((4 - len(jb) % 4) % 4)
    while len(buf) % 4:
        buf.append(0)
    os.makedirs(OUT, exist_ok=True)
    path = f"{OUT}/{name}.glb"
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(jb) + 8 + len(buf)))
        f.write(struct.pack("<II", len(jb), 0x4E4F534A) + jb)
        f.write(struct.pack("<II", len(buf), 0x004E4942) + bytes(buf))
    ext = [round(mx[k] - mn[k], 3) for k in range(3)]
    assert len(idx) % 3 == 0 and max(ext) > 0.01, (name, ext)
    print(f"{name:8s} {len(pos):5d} verts {len(idx)//3:5d} tris  size {ext} m  tex {tex}")


if __name__ == "__main__":
    for it in ITEMS:
        export(*it)
