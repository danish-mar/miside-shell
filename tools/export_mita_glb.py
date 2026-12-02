#!/usr/bin/env python3
"""Export rigged Mita character with BlendShapes (facial expressions) and MiSide animations -> Godot GLB.
"""
import json, math, os, re, struct, zlib
import numpy as np

ASSETS  = "/home/keqing/git/MiSide-Demo-Unity-Project/Assets"
MESH_D  = os.path.join(ASSETS, "Mesh")
TEX_D   = os.path.join(ASSETS, "Texture2D")
ANIM_D  = os.path.join(ASSETS, "AnimationClip")
SCENE_P = os.path.join(ASSETS, "Scenes/Game/Scene 1 - RealRoom.unity")
OUT     = "/home/keqing/git/miside-land/project/assets/mita.glb"

PARTS = [
    ("Body_7",      ["Body.png"],                   (0.94, 0.92, 0.92, 1.0)),
    ("Head_1",      ["Face_0.png", "Hair_0.png"],   (0.94, 0.92, 0.92, 1.0)),
    ("Hair_1",      ["Hair_0.png", "Hair_0.png"],   (1.0,  1.0,  1.0,  1.0)),
    ("Sweater_1",   ["Cloth_0.png"],                (1.0,  1.0,  1.0,  1.0)),
    ("Skirt_0",     ["Cloth_0.png"],                (1.0,  1.0,  1.0,  1.0)),
    ("Pantyhose_0", ["Cloth_0.png"],                (1.0,  1.0,  1.0,  1.0)),
    ("Shoes",       ["DecorShoes.png"],             (1.0,  1.0,  1.0,  1.0)),
]

ANIM_CLIPS = [
    ("Idle",  "Mita Idle_0.anim"),
    ("Walk",  "Mita Walk_0.anim"),
    ("Tired", "Mita Tired.anim"),
    ("StartSit", "Mita StartSit.anim"),
    ("SitIdle", "Mita SitIdle.anim"),
]

CLOTH_PREFIXES = ("Skirt", "Sweater", "Tail", "BangHair", "HairSide", "Bow")

FMT_SZ = {0: 4, 1: 2, 2: 1, 10: 4, 11: 4, 12: 4}
R_Z_TO_Y = np.array([
    [1.0,  0.0,  0.0, 0.0],
    [0.0,  0.0,  1.0, 0.0],
    [0.0, -1.0,  0.0, 0.0],
    [0.0,  0.0,  0.0, 1.0],
], dtype=np.float64)
R_INV = np.linalg.inv(R_Z_TO_Y)


def _align16(n):
    return (n + 15) & ~15


def _qmul(a, b):
    x1, y1, z1, w1 = a
    x2, y2, z2, w2 = b
    return (
        w1*x2 + x1*w2 + y1*z2 - z1*y2,
        w1*y2 - x1*z2 + y1*w2 + z1*x2,
        w1*z2 + x1*y2 - y1*x2 + z1*w2,
        w1*w2 - x1*x2 - y1*y2 - z1*z2,
    )


def _axq(ax, deg):
    a = math.radians(deg) * 0.5
    s, c = math.sin(a), math.cos(a)
    if ax == "x": return (s, 0.0, 0.0, c)
    if ax == "y": return (0.0, s, 0.0, c)
    return (0.0, 0.0, s, c)


def _euler_unity_zyx_to_glb(ex, ey, ez):
    q = _qmul(_qmul(_axq("z", ez), _axq("y", ey)), _axq("x", ex))
    n = math.sqrt(sum(v*v for v in q)) or 1.0
    q = tuple(v / n for v in q)
    return (q[0], q[2], -q[1], q[3])


def _quat_unity_to_glb(qx, qy, qz, qw):
    n = math.sqrt(qx*qx + qy*qy + qz*qz + qw*qw) or 1.0
    qx, qy, qz, qw = qx/n, qy/n, qz/n, qw/n
    return (qx, qz, -qy, qw)


def _mat_to_quat(R):
    t = R[0, 0] + R[1, 1] + R[2, 2]
    if t > 0:
        s = math.sqrt(t + 1.0) * 2.0
        w = 0.25 * s; x = (R[2, 1] - R[1, 2]) / s; y = (R[0, 2] - R[2, 0]) / s; z = (R[1, 0] - R[0, 1]) / s
    elif R[0, 0] > R[1, 1] and R[0, 0] > R[2, 2]:
        s = math.sqrt(1.0 + R[0, 0] - R[1, 1] - R[2, 2]) * 2.0
        w = (R[2, 1] - R[1, 2]) / s; x = 0.25 * s; y = (R[0, 1] + R[1, 0]) / s; z = (R[0, 2] + R[2, 0]) / s
    elif R[1, 1] > R[2, 2]:
        s = math.sqrt(1.0 + R[1, 1] - R[0, 0] - R[2, 2]) * 2.0
        w = (R[0, 2] - R[2, 0]) / s; x = (R[0, 1] + R[1, 0]) / s; y = 0.25 * s; z = (R[1, 2] + R[2, 1]) / s
    else:
        s = math.sqrt(1.0 + R[2, 2] - R[0, 0] - R[1, 1]) * 2.0
        w = (R[1, 0] - R[0, 1]) / s; x = (R[0, 2] + R[2, 0]) / s; y = (R[1, 2] + R[2, 1]) / s; z = 0.25 * s
    n = math.sqrt(x*x + y*y + z*z + w*w) or 1.0
    return (x/n, y/n, z/n, w/n)


def parse_shapes(txt):
    sidx = txt.find("m_Shapes:")
    eb = txt.find("m_BindPose:", sidx)
    if sidx < 0 or eb < 0:
        return []
    blk = txt[sidx:eb]
    if "vertices: []" in blk:
        return []

    v_sec = blk.split("shapes:")[0]
    verts = []
    for m in re.finditer(
        r"- vertex:\s*\{x:\s*([^,]+),\s*y:\s*([^,]+),\s*z:\s*([^}]+)\}.*?index:\s*(\d+)", v_sec, re.S
    ):
        vx, vy, vz, gi = float(m.group(1)), float(m.group(2)), float(m.group(3)), int(m.group(4))
        verts.append((gi, (vx, vz, -vy)))

    s_sec = blk.split("shapes:")[1].split("channels:")[0]
    shapes = [
        (int(m.group(1)), int(m.group(2)))
        for m in re.finditer(r"firstVertex:\s*(\d+)\s+vertexCount:\s*(\d+)", s_sec)
    ]

    c_sec = blk.split("channels:")[1].split("fullWeights:")[0]
    channels = []
    for m in re.finditer(r"- name:\s*([^\n]+).*?frameIndex:\s*(\d+)", c_sec, re.S):
        nm = m.group(1).strip()
        fi = int(m.group(2))
        if fi < len(shapes):
            fv, vc = shapes[fi]
            delta_map = {}
            for k in range(fv, fv + vc):
                if k < len(verts):
                    gi, dpos = verts[k]
                    delta_map[gi] = dpos
            channels.append((nm, delta_map))
    return channels


def load_mesh(path):
    with open(path, "r", errors="ignore") as f:
        txt = f.read()
    vc = int(re.search(r"m_VertexCount:\s*(\d+)", txt).group(1))
    ds = int(re.search(r"m_DataSize:\s*(\d+)", txt).group(1))
    if vc == 0:
        return None
    idx_fmt = int(re.search(r"m_IndexFormat:\s*(\d+)", txt).group(1))
    ib_hex = re.search(r"m_IndexBuffer:\s*([0-9a-fA-F]+)", txt)
    vb_hex = re.search(r"_typelessdata:\s*([0-9a-fA-F]+)", txt)
    if not ib_hex or not vb_hex:
        return None
    ib = bytes.fromhex(ib_hex.group(1))
    vb = bytes.fromhex(vb_hex.group(1))

    chans = re.findall(
        r"- stream:\s*(\d+)\s+offset:\s*(\d+)\s+format:\s*(\d+)\s+dimension:\s*(\d+)", txt
    )
    ch = {ci: (int(s), int(o), int(fm), int(dm)) for ci, (s, o, fm, dm) in enumerate(chans)}
    strides = {}
    for _, (s, o, fm, dm) in ch.items():
        if dm > 0:
            strides[s] = max(strides.get(s, 0), o + dm * FMT_SZ.get(fm, 4))
    stream_off = {}
    cur = 0
    for s in sorted(strides.keys()):
        stream_off[s] = cur
        cur += _align16(vc * strides[s])

    subs = [
        tuple(int(x) for x in m.groups())
        for m in re.finditer(
            r"firstByte:\s*(\d+)\s+indexCount:\s*(\d+)\s+topology:\s*(\d+)"
            r"\s+baseVertex:\s*(\d+)\s+firstVertex:\s*(\d+)\s+vertexCount:\s*(\d+)", txt
        )
    ]

    bind_poses = []
    for m in re.finditer(r"- e00:.*?e33:\s*([^\n]+)", txt, re.S):
        vals = [float(x) for x in re.findall(r"e\d\d:\s*([^\s\n]+)", m.group(0))]
        bind_poses.append(np.array(vals, dtype=np.float64).reshape(4, 4))

    hblk = re.search(r"m_BoneNameHashes:(.*?)(?=\n  m_)", txt, re.S)
    bone_hashes = re.findall(r"- (\d+)", hblk.group(1)) if hblk else []
    blendshapes = parse_shapes(txt)

    return {
        "ib": ib, "vb": vb, "vc": vc, "ds": ds,
        "strides": strides, "stream_off": stream_off,
        "idx_fmt": idx_fmt, "ch": ch, "subs": subs,
        "bind_poses": bind_poses, "bone_hashes": bone_hashes,
        "blendshapes": blendshapes,
    }


def load_scene_skeleton(ref_hashes, ref_binds):
    with open(SCENE_P, errors="ignore") as f:
        txt = f.read()

    guid_mesh = {}
    for fn in os.listdir(MESH_D):
        if fn.endswith(".asset.meta"):
            with open(os.path.join(MESH_D, fn)) as mf:
                gm = re.search(r"guid:\s*([0-9a-f]+)", mf.read())
                if gm:
                    guid_mesh[gm.group(1)] = fn[:-5]

    bone_fids = []
    for blk in txt.split("--- !u!137 "):
        mm = re.search(r"m_Mesh:\s*\{[^}]*guid:\s*([0-9a-f]+)", blk)
        if mm and guid_mesh.get(mm.group(1)) == "Body_7.asset":
            bone_fids = re.findall(
                r"- \{fileID:\s*(\d+)\}",
                re.search(r"m_Bones:(.*?)(?=\n  m_)", blk, re.S).group(1),
            )
            break

    gos = {}
    for blk in txt.split("--- !u!1 &"):
        fid = blk.split("\n", 1)[0].strip()
        nm = re.search(r"m_Name:\s*(.+)", blk)
        if nm:
            gos[fid] = nm.group(1).strip()

    xf_info = {}
    for blk in txt.split("--- !u!4 &"):
        fid = blk.split("\n", 1)[0].strip()
        go = re.search(r"m_GameObject:\s*\{fileID:\s*(\d+)\}", blk)
        fa = re.search(r"m_Father:\s*\{fileID:\s*(\d+)\}", blk)
        if go and fa:
            xf_info[fid] = (gos.get(go.group(1), f"Bone_{fid}"), fa.group(1))

    fid_to_idx = {fid: i for i, fid in enumerate(bone_fids)}
    bones = []
    crc_to_bone_idx = {}
    used_names = {}

    def path_of(fid):
        parts, cur = [], fid
        while cur in xf_info and xf_info[cur][0] != "Mita" and cur != "0":
            parts.append(xf_info[cur][0])
            if xf_info[cur][0] == "Armature":
                break
            cur = xf_info[cur][1]
        return "/".join(reversed(parts))

    for i, fid in enumerate(bone_fids):
        raw_name, parent_fid = xf_info.get(fid, (f"Bone_{i}", "0"))
        bpath = path_of(fid)
        if bpath:
            crc_to_bone_idx[str(zlib.crc32(bpath.encode()))] = i
            crc_to_bone_idx[bpath] = i
        name = raw_name
        if name in used_names:
            used_names[name] += 1
            name = f"{name}_{used_names[name]}"
        else:
            used_names[name] = 0
        parent_idx = fid_to_idx.get(parent_fid, -1)
        b_unity = np.linalg.inv(ref_binds[i])
        b_godot = R_Z_TO_Y @ b_unity @ R_INV
        ibm_godot = R_Z_TO_Y @ ref_binds[i] @ R_INV
        bones.append({
            "name": name,
            "raw_name": raw_name,
            "parent": parent_idx,
            "global": b_godot,
            "ibm": ibm_godot,
            "pos": b_godot[:3, 3],
        })
    return bones, crc_to_bone_idx


def _f32(vb, vi, stream_base, stride, off, fmt, n):
    base = stream_base + vi * stride + off
    if fmt == 0:   return struct.unpack_from(f"<{n}f", vb, base)
    elif fmt == 1: return struct.unpack_from(f"<{n}e", vb, base)
    elif fmt == 10: return struct.unpack_from(f"<{n}I", vb, base)
    raise ValueError(f"unsupported fmt {fmt}")


def build_bone_remap(md, skel_hashes, skel_bones):
    hash_map = {h: i for i, h in enumerate(skel_hashes)}
    remap = []
    for li, h in enumerate(md["bone_hashes"]):
        if h in hash_map:
            remap.append(hash_map[h])
        else:
            b_unity = np.linalg.inv(md["bind_poses"][li])
            p_godot = (R_Z_TO_Y @ b_unity @ R_INV)[:3, 3]
            best_i = min(range(len(skel_bones)), key=lambda si: float(np.sum((skel_bones[si]["pos"] - p_godot) ** 2)))
            remap.append(best_i)
    return remap


def extract_sub(md, si, bone_remap):
    if si >= len(md["subs"]):
        return [], [], [], [], [], [], []
    fb, ic, _, bv, fv, svc = md["subs"][si]
    ib, vb, ch, idx_fmt = md["ib"], md["vb"], md["ch"], md["idx_fmt"]
    strides, stream_off = md["strides"], md["stream_off"]
    esz = 2 if idx_fmt == 0 else 4
    fmt_c = "<H" if idx_fmt == 0 else "<I"

    raw = [struct.unpack_from(fmt_c, ib, fb + i * esz)[0] + bv for i in range(ic)]
    vmap, pos_l, nrm_l, uv_l, jnt_l, wgt_l, idx_l = {}, [], [], [], [], [], []
    orig_gis = []
    pos_spec, nrm_spec, uv_spec = ch.get(0), ch.get(1), ch.get(4)
    wgt_spec, jnt_spec = ch.get(12), ch.get(13)

    for tri in range(0, len(raw), 3):
        for gi in (raw[tri], raw[tri + 1], raw[tri + 2]):
            if gi not in vmap:
                vmap[gi] = len(pos_l)
                orig_gis.append(gi)
                px, py, pz = _f32(vb, gi, stream_off[pos_spec[0]], strides[pos_spec[0]], pos_spec[1], pos_spec[2], 3)
                pos_l.append((px, pz, -py))
                if nrm_spec and nrm_spec[3] > 0:
                    nx, ny, nz = _f32(vb, gi, stream_off[nrm_spec[0]], strides[nrm_spec[0]], nrm_spec[1], nrm_spec[2], 3)
                    gnx, gny, gnz = nx, nz, -ny
                    nl = math.sqrt(gnx*gnx + gny*gny + gnz*gnz) or 1.0
                    nrm_l.append((gnx/nl, gny/nl, gnz/nl))
                else:
                    nrm_l.append((0.0, 1.0, 0.0))
                if uv_spec and uv_spec[3] > 0:
                    u, v = _f32(vb, gi, stream_off[uv_spec[0]], strides[uv_spec[0]], uv_spec[1], uv_spec[2], 2)
                    uv_l.append((u, 1.0 - v))
                else:
                    uv_l.append((0.0, 0.0))

                if wgt_spec and jnt_spec and wgt_spec[3] > 0:
                    dm = wgt_spec[3]
                    ws = list(_f32(vb, gi, stream_off[wgt_spec[0]], strides[wgt_spec[0]], wgt_spec[1], wgt_spec[2], dm))
                    js = list(_f32(vb, gi, stream_off[jnt_spec[0]], strides[jnt_spec[0]], jnt_spec[1], jnt_spec[2], dm))
                    while len(ws) < 4:
                        ws.append(0.0)
                        js.append(0)
                    js = [bone_remap[j] if j < len(bone_remap) else 0 for j in js[:4]]
                    ws = ws[:4]
                    s = sum(ws)
                    ws = [w / s for w in ws] if s > 1e-5 else [1.0, 0.0, 0.0, 0.0]
                    jnt_l.append(tuple(js))
                    wgt_l.append(tuple(ws))
                else:
                    jnt_l.append((0, 0, 0, 0))
                    wgt_l.append((1.0, 0.0, 0.0, 0.0))
            idx_l.append(vmap[gi])

    targets = []
    for bs_name, dmap in md.get("blendshapes", []):
        deltas = [dmap.get(gi, (0.0, 0.0, 0.0)) for gi in orig_gis]
        targets.append((bs_name, deltas))

    return pos_l, nrm_l, uv_l, jnt_l, wgt_l, idx_l, targets


def parse_anim_clip(path, crc_to_bone_idx, skel_bones):
    with open(path, errors="ignore") as f:
        txt = f.read()

    tracks = [] # (bone_idx, path_prop ('rotation'|'translation'), times, values)

    def parse_vec_section(sec_txt, is_quat, is_euler):
        for blk in sec_txt.split("- curve:")[1:]:
            pm = re.search(r"path:\s*([^\n]+)", blk)
            if not pm:
                continue
            pkey = pm.group(1).strip()
            bidx = crc_to_bone_idx.get(pkey, -1)
            if bidx < 0:
                continue
            bname = skel_bones[bidx]["raw_name"]
            if bname.startswith(CLOTH_PREFIXES):
                continue
            if not is_quat and not is_euler and bname != "Hips":
                continue

            keys = re.findall(
                r"time:\s*([^\n]+)\n\s*value:\s*\{([^\}]+)\}", blk
            )
            if not keys:
                continue
            times, vals = [], []
            prev_q = None
            for ts, vs in keys:
                t = float(ts.strip())
                nums = {k: float(v) for k, v in re.findall(r"([xyzw]):\s*([^\s,]+)", vs)}
                if is_quat:
                    q = _quat_unity_to_glb(nums["x"], nums["y"], nums["z"], nums["w"])
                    if prev_q is not None and sum(a*b for a, b in zip(prev_q, q)) < 0.0:
                        q = tuple(-x for x in q)
                    prev_q = q
                    times.append(t); vals.append(q)
                elif is_euler:
                    q = _euler_unity_zyx_to_glb(nums["x"], nums["y"], nums["z"])
                    if prev_q is not None and sum(a*b for a, b in zip(prev_q, q)) < 0.0:
                        q = tuple(-x for x in q)
                    prev_q = q
                    times.append(t); vals.append(q)
                else:
                    # In-place Hips Y/XZ bob without forward Z root-drift
                    vals.append((nums["x"], nums["z"], -nums["y"]))
                    times.append(t)
            if times:
                prop = "rotation" if (is_quat or is_euler) else "translation"
                tracks.append((bidx, prop, times, vals))

    r_blk = txt.split("m_RotationCurves:")[1].split("m_EulerCurves:")[0]
    e_blk = txt.split("m_EulerCurves:")[1].split("m_PositionCurves:")[0]
    p_blk = txt.split("m_PositionCurves:")[1].split("m_ScaleCurves:")[0]

    parse_vec_section(r_blk, True, False)
    parse_vec_section(e_blk, False, True)
    parse_vec_section(p_blk, False, False)
    return tracks


class GlbBuilder:
    def __init__(self):
        self.buf = bytearray()
        self.bvs, self.accs, self.imgs, self.texs = [], [], [], []
        self.mats, self.meshes, self.nodes, self.skins, self.anims, self.roots = [], [], [], [], [], []
        self.samps = [{"magFilter": 9729, "minFilter": 9987, "wrapS": 10497, "wrapT": 10497}]
        self._ti, self._mi = {}, {}

    def _align(self):
        p = (4 - len(self.buf) % 4) % 4
        if p:
            self.buf.extend(b"\x00" * p)

    def _bv(self, data, tgt=None):
        self._align()
        off = len(self.buf)
        self.buf.extend(data)
        bv = {"buffer": 0, "byteOffset": off, "byteLength": len(data)}
        if tgt:
            bv["target"] = tgt
        i = len(self.bvs)
        self.bvs.append(bv)
        return i

    def _acc(self, bvi, ctype, count, atype, mn=None, mx=None):
        a = {"bufferView": bvi, "componentType": ctype, "count": count, "type": atype}
        if mn is not None:
            a["min"] = mn
            a["max"] = mx
        i = len(self.accs)
        self.accs.append(a)
        return i

    def tex(self, path):
        if not path or not os.path.exists(path):
            return None
        if path in self._ti:
            return self._ti[path]
        with open(path, "rb") as f:
            raw = f.read()
        bvi = self._bv(raw)
        ii = len(self.imgs)
        self.imgs.append({"bufferView": bvi, "mimeType": "image/png"})
        ti = len(self.texs)
        self.texs.append({"sampler": 0, "source": ii})
        self._ti[path] = ti
        return ti

    def mat(self, name, tex_path, color=(1, 1, 1, 1)):
        key = (name, tex_path)
        if key in self._mi:
            return self._mi[key]
        ti = self.tex(tex_path)
        m = {
            "name": name,
            "doubleSided": True,
            "pbrMetallicRoughness": {"baseColorFactor": list(color), "metallicFactor": 0.0, "roughnessFactor": 0.94},
        }
        if ti is not None:
            m["pbrMetallicRoughness"]["baseColorTexture"] = {"index": ti}
        i = len(self.mats)
        self.mats.append(m)
        self._mi[key] = i
        return i

    def mesh(self, name, prims):
        gp = []
        target_names = []
        for pos, nrm, uv, jnt, wgt, idx, mi, targets in prims:
            if not pos or not idx:
                continue
            pb, nb, ub, jb, wb = bytearray(), bytearray(), bytearray(), bytearray(), bytearray()
            mn, mx = [1e9]*3, [-1e9]*3
            for p, n, u, j, w in zip(pos, nrm, uv, jnt, wgt):
                pb.extend(struct.pack("<3f", *p))
                nb.extend(struct.pack("<3f", *n))
                ub.extend(struct.pack("<2f", *u))
                jb.extend(struct.pack("<4H", *j))
                wb.extend(struct.pack("<4f", *w))
                for k in range(3):
                    mn[k] = min(mn[k], p[k])
                    mx[k] = max(mx[k], p[k])
            u32 = len(pos) > 65535
            fmt_i = "<I" if u32 else "<H"
            ib2 = bytearray()
            for ix in idx:
                ib2.extend(struct.pack(fmt_i, ix))
            ap = self._acc(self._bv(bytes(pb), 34962), 5126, len(pos), "VEC3", mn, mx)
            an = self._acc(self._bv(bytes(nb), 34962), 5126, len(nrm), "VEC3")
            au = self._acc(self._bv(bytes(ub), 34962), 5126, len(uv), "VEC2")
            aj = self._acc(self._bv(bytes(jb), 34962), 5123, len(jnt), "VEC4")
            aw = self._acc(self._bv(bytes(wb), 34962), 5126, len(wgt), "VEC4")
            ai = self._acc(self._bv(bytes(ib2), 34963), 5125 if u32 else 5123, len(idx), "SCALAR")
            prim_dict = {
                "attributes": {"POSITION": ap, "NORMAL": an, "TEXCOORD_0": au, "JOINTS_0": aj, "WEIGHTS_0": aw},
                "indices": ai,
                "material": mi,
            }
            if targets:
                t_arr = []
                if not target_names:
                    target_names = [t[0] for t in targets]
                for _, deltas in targets:
                    db = bytearray()
                    tmn, tmx = [1e9]*3, [-1e9]*3
                    for d in deltas:
                        db.extend(struct.pack("<3f", *d))
                        for k in range(3):
                            tmn[k] = min(tmn[k], d[k])
                            tmx[k] = max(tmx[k], d[k])
                    ad = self._acc(self._bv(bytes(db), 34962), 5126, len(deltas), "VEC3", tmn, tmx)
                    t_arr.append({"POSITION": ad})
                prim_dict["targets"] = t_arr
            gp.append(prim_dict)
        if not gp:
            return None
        m_dict = {"name": name, "primitives": gp}
        if target_names:
            m_dict["weights"] = [0.0] * len(target_names)
            m_dict["extras"] = {"targetNames": target_names}
        i = len(self.meshes)
        self.meshes.append(m_dict)
        return i

    def node(self, name, mi=None, skin=None, t=None, r=None, s=None, ch=None, root=False):
        n = {"name": name}
        if mi is not None: n["mesh"] = mi
        if skin is not None: n["skin"] = skin
        if t is not None: n["translation"] = list(t)
        if r is not None: n["rotation"] = list(r)
        if s is not None: n["scale"] = list(s)
        if ch: n["children"] = list(ch)
        i = len(self.nodes)
        self.nodes.append(n)
        if root:
            self.roots.append(i)
        return i

    def skin(self, joints, ibm_mats, skel_root=None):
        ib = bytearray()
        for m in ibm_mats:
            for c in range(4):
                for r in range(4):
                    ib.extend(struct.pack("<f", float(m[r, c])))
        ai = self._acc(self._bv(bytes(ib)), 5126, len(joints), "MAT4")
        sk = {"joints": joints, "inverseBindMatrices": ai}
        if skel_root is not None:
            sk["skeleton"] = skel_root
        i = len(self.skins)
        self.skins.append(sk)
        return i

    def animation(self, name, tracks, bone_node_idx):
        samplers, channels = [], []
        for bidx, prop, times, vals in tracks:
            tb = bytearray()
            for t in times:
                tb.extend(struct.pack("<f", float(t)))
            at = self._acc(self._bv(bytes(tb)), 5126, len(times), "SCALAR", [min(times)], [max(times)])

            vb = bytearray()
            if prop == "rotation":
                for v in vals:
                    vb.extend(struct.pack("<4f", *v))
                av = self._acc(self._bv(bytes(vb)), 5126, len(vals), "VEC4")
            else:
                for v in vals:
                    vb.extend(struct.pack("<3f", *v))
                av = self._acc(self._bv(bytes(vb)), 5126, len(vals), "VEC3")

            si = len(samplers)
            samplers.append({"input": at, "output": av, "interpolation": "LINEAR"})
            channels.append({"sampler": si, "target": {"node": bone_node_idx[bidx], "path": prop}})
        if channels:
            self.anims.append({"name": name, "samplers": samplers, "channels": channels})

    def write(self, path):
        self._align()
        gltf = {
            "asset": {"version": "2.0", "generator": "miside-unity-to-glb"},
            "scene": 0, "scenes": [{"nodes": self.roots}],
            "nodes": self.nodes, "meshes": self.meshes, "materials": self.mats,
            "skins": self.skins, "animations": self.anims,
            "textures": self.texs, "images": self.imgs, "samplers": self.samps,
            "buffers": [{"byteLength": len(self.buf)}],
            "bufferViews": self.bvs, "accessors": self.accs,
        }
        for k in ("textures", "images", "materials", "samplers", "skins", "animations"):
            if not gltf[k]:
                del gltf[k]
        jb = json.dumps(gltf, separators=(",", ":")).encode()
        jb += b" " * ((4 - len(jb) % 4) % 4)
        total = 12 + 8 + len(jb) + 8 + len(self.buf)
        with open(path, "wb") as f:
            f.write(struct.pack("<III", 0x46546C67, 2, total))
            f.write(struct.pack("<II", len(jb), 0x4E4F534A)); f.write(jb)
            f.write(struct.pack("<II", len(self.buf), 0x004E4942)); f.write(self.buf)
        print(f"Wrote {path} ({total/1024/1024:.2f} MB, {len(self.meshes)} meshes, {len(self.skins[0]['joints'])} joints, {len(self.anims)} anims)")


def main():
    ref_md = load_mesh(os.path.join(MESH_D, "Body_7.asset"))
    skel_bones, crc_to_bone = load_scene_skeleton(ref_md["bone_hashes"], ref_md["bind_poses"])
    skel_hashes = ref_md["bone_hashes"]

    glb = GlbBuilder()
    children_map = {i: [] for i in range(len(skel_bones))}
    top_joints = []
    for i, b in enumerate(skel_bones):
        p = b["parent"]
        if p >= 0:
            children_map[p].append(i)
        else:
            top_joints.append(i)

    bone_node_idx = [len(glb.nodes) + i for i in range(len(skel_bones))]
    for i, b in enumerate(skel_bones):
        p = b["parent"]
        local_m = b["global"] if p < 0 else (np.linalg.inv(skel_bones[p]["global"]) @ b["global"])
        t = tuple(float(x) for x in local_m[:3, 3])
        r = _mat_to_quat(local_m[:3, :3])
        ch = [bone_node_idx[c] for c in children_map[i]]
        glb.node(b["name"], t=t, r=r, ch=ch if ch else None)

    arm_root = glb.node("Armature", ch=[bone_node_idx[i] for i in top_joints])
    skin_idx = glb.skin(bone_node_idx, [b["ibm"] for b in skel_bones], skel_root=arm_root)

    mesh_nodes = [arm_root]
    for mesh_stem, tex_list, col_fac in PARTS:
        mesh_path = os.path.join(MESH_D, mesh_stem + ".asset")
        if not os.path.exists(mesh_path):
            continue
        md = load_mesh(mesh_path)
        if md is None:
            continue
        bremap = build_bone_remap(md, skel_hashes, skel_bones)
        prims = []
        for si in range(len(md["subs"])):
            tex_name = tex_list[min(si, len(tex_list) - 1)]
            mat_idx = glb.mat(f"{mesh_stem}_{si}_{tex_name}", os.path.join(TEX_D, tex_name), color=col_fac)
            pos, nrm, uv, jnt, wgt, idx, targets = extract_sub(md, si, bremap)
            prims.append((pos, nrm, uv, jnt, wgt, idx, mat_idx, targets))
        mi = glb.mesh(mesh_stem, prims)
        if mi is not None:
            ni = glb.node(mesh_stem, mi=mi, skin=skin_idx)
            mesh_nodes.append(ni)
            bs_cnt = len(prims[0][7]) if prims and prims[0][7] else 0
            vc = sum(len(p[0]) for p in prims if p[0])
            print(f"  OK  {mesh_stem:<14} verts={vc:<5} blendshapes={bs_cnt}")

    glb.node("Mita", ch=mesh_nodes, root=True)

    for anim_name, anim_file in ANIM_CLIPS:
        ap = os.path.join(ANIM_D, anim_file)
        if os.path.exists(ap):
            tracks = parse_anim_clip(ap, crc_to_bone, skel_bones)
            glb.animation(anim_name, tracks, bone_node_idx)
            print(f"  ANIM {anim_name:<10} tracks={len(tracks)}")

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    glb.write(OUT)


if __name__ == "__main__":
    main()
