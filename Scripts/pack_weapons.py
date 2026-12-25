"""Dai pezzi estratti con build_weapons.py ai file del gioco:

    python Scripts/pack_weapons.py <arma> <cartella modelli>

Toglie i marchi dalle texture, le rimpicciolisce, e scrive Resources/Weapons/<arma>.usdz piu' una
sagoma leggera per il simulatore. Le texture pulite restano in <cartella modelli>/pezzi, dove le
ritrova chi disegna le immagini del negozio.
"""
from __future__ import annotations

import io
import json
import re
import struct
import sys
import zipfile
from pathlib import Path

try:
    import numpy as np
    from PIL import Image
    from scipy.ndimage import binary_dilation, find_objects, label, median_filter
except ImportError:
    pass   # chi controlla soltanto i file (i test) non ne ha bisogno

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "Resources" / "Weapons"
ORDER = ("Body", "Slide", "Bolt", "Magazine", "Trigger", "Irons", "AddSight", "AddStock", "AddExtended", "AddQuick")
# Riquadri coi marchi incisi, nel sistema dell'arma: lato (0 = entrambi), z, y, in millimetri.
# I medaglioni sono tondi: un riquadro cancellerebbe anche la zigrinatura attorno.
BRANDS = {
    "p9": [(0, (-117, -49), (-15, 1)), (0, (13.5, 32.5), (-71, -52), True)],
    "m45": [(0, (-98, -22), (-17, -1)), (0, (7.7, 21.3), (-66.8, -53.2), True)],
    "pdw57": [(-1, (-247, -217), (26, 42)), (0, (-114, -72), (3, 34)), (0, (-110, 70), (-16, -2))],
    "sg12": [(-1, (-128, 33), (-11, 2)), (-1, (-299, -224), (22, 32)), (1, (-376, -309), (22, 35))],
    "gl40": [(-1, (-5, 19), (38, 63))],
}
WORK = 2048


def model(path):
    raw = path.read_bytes()
    size = struct.unpack("<I", raw[12:16])[0]
    return json.loads(raw[20:20 + size]), raw[28 + size:]


def picture(gltf, blob, texture):
    if texture is None: return None
    view = gltf["bufferViews"][gltf["images"][gltf["textures"][texture["index"]]["source"]]["bufferView"]]
    start = view.get("byteOffset", 0)
    image = Image.open(io.BytesIO(blob[start:start + view["byteLength"]])).convert("RGB")
    return np.asarray(image.resize((min(WORK, image.width),) * 2, Image.LANCZOS))


def maps(gltf, blob, material):
    """Colore, normali, ruvidita', metallo, luce: con i fattori gia' moltiplicati dentro."""
    pbr = material.get("pbrMetallicRoughness", {})
    factor = np.array(pbr.get("baseColorFactor", [1, 1, 1, 1])[:3])
    base = picture(gltf, blob, pbr.get("baseColorTexture"))
    if base is None: base = np.full((8, 8, 3), 255, np.uint8)
    # Il fattore e' lineare, la texture sRGB.
    base = np.clip(255 * ((base / 255.0) ** 2.2 * factor) ** (1 / 2.2), 0, 255)
    mr = picture(gltf, blob, pbr.get("metallicRoughnessTexture"))
    if mr is None: mr = np.full((8, 8, 3), 255, np.uint8)
    rough = mr[..., 1] * pbr.get("roughnessFactor", 1.0)
    metal = mr[..., 2] * pbr.get("metallicFactor", 1.0)
    if "occlusionTexture" in material and mr.shape == base.shape:
        base = base * (0.45 + 0.55 * mr[..., :1] / 255.0)
    result = {"base": base.astype(np.uint8), "rough": rough.astype(np.uint8), "metal": metal.astype(np.uint8)}
    normal = picture(gltf, blob, material.get("normalTexture"))
    if normal is not None: result["normal"] = normal
    glow = picture(gltf, blob, material.get("emissiveTexture"))
    strength = np.array(material.get("emissiveFactor", [0, 0, 0]))
    if glow is not None: glow = (glow * strength).astype(np.uint8)
    elif strength.any(): glow = np.full((8, 8, 3), strength * 255).astype(np.uint8)
    if glow is not None and glow.max() > 40: result["glow"] = glow
    return result


def branded(name, P, UV, size, marks=None):
    """Dove cadono i marchi nella texture."""
    mask = np.zeros((size, size), bool)
    normal = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0])
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-12)
    for side, (z0, z1), (y0, y1), *disc in marks or BRANDS.get(name, []):
        q = P * 1000
        hit = (abs(normal[:, 0]) > 0.6) & (q[..., 2].min(1) < z1) & (q[..., 2].max(1) > z0) & (q[..., 1].min(1) < y1) & (q[..., 1].max(1) > y0)
        if side: hit &= normal[:, 0] * side > 0
        for t in np.flatnonzero(hit):
            uv = UV[t] % 1.0 if (UV[t].min() < 0 or UV[t].max() > 1) else UV[t]
            uv = np.stack([uv[:, 0], 1 - uv[:, 1]], 1) * size
            low, high = np.floor(uv.min(0)).astype(int), np.ceil(uv.max(0)).astype(int)
            x, y = np.meshgrid(np.arange(max(0, low[0]), min(size, high[0] + 1)), np.arange(max(0, low[1]), min(size, high[1] + 1)))
            (a, b), (c, d) = uv[1] - uv[0], uv[2] - uv[0]
            area = a * d - b * c
            if abs(area) < 1e-9 or x.size == 0: continue
            u = ((x - uv[0, 0]) * d - (y - uv[0, 1]) * c) / area
            v = ((y - uv[0, 1]) * a - (x - uv[0, 0]) * b) / area
            inside = (u > -0.02) & (v > -0.02) & (u + v < 1.02)
            at = q[t, 0] + u[..., None] * (q[t, 1] - q[t, 0]) + v[..., None] * (q[t, 2] - q[t, 0])
            inside &= (at[..., 2] > z0) & (at[..., 2] < z1) & (at[..., 1] > y0) & (at[..., 1] < y1)
            if disc: inside &= ((at[..., 2] - (z0 + z1) / 2) / (z1 - z0)) ** 2 + ((at[..., 1] - (y0 + y1) / 2) / (y1 - y0)) ** 2 < 0.25
            mask[y[inside], x[inside]] = True
    return binary_dilation(mask, iterations=2) if mask.any() else mask


def scrub(image, mask, reach=41):
    """Una mediana larga cancella le lettere sottili e lascia i volumi; sopra torna un velo di grana.
    Si calcola a un quarto della grandezza: a grandezza piena costerebbe minuti per arma."""
    result = image.copy()
    noise = np.random.default_rng(4).normal(0, 1.2, mask.shape)
    tag, _ = label(binary_dilation(mask, iterations=4))
    for ys, xs in find_objects(tag):
        box = (slice(max(0, ys.start - reach), ys.stop + reach), slice(max(0, xs.start - reach), xs.stop + reach))
        m = mask[box]
        area = image[box] if image.ndim == 3 else image[box][..., None]
        for c in range(area.shape[2]):
            plane = Image.fromarray(area[..., c])
            small = plane.resize((max(1, plane.width // 4), max(1, plane.height // 4)), Image.BOX)
            smooth = Image.fromarray(median_filter(np.asarray(small), size=reach // 4 + 1)).resize(plane.size, Image.BICUBIC)
            target = result[box] if image.ndim == 2 else result[box][..., c]
            target[m] = np.clip(np.asarray(smooth)[m] + noise[box][m], 0, 255)
    return result


def encode(image, size, quality):
    picture = Image.fromarray(image)
    if picture.width > size: picture = picture.resize((size, size), Image.LANCZOS)
    stream = io.BytesIO()
    picture.save(stream, "JPEG", quality=quality, subsampling=0)
    return stream.getvalue()


def shader(name, key, kind, inputs, output):
    lines = "".join(f"                {line}\n" for line in inputs)
    return (f'            def Shader "{key}"\n            {{\n                uniform token info:id = "{kind}"\n{lines}'
            f"                {output}\n            }}\n")


def usd_material(name, files, plain):
    root = f"/Weapon/Materials/{name}"
    body = f'        def Material "{name}"\n        {{\n            token outputs:surface.connect = <{root}/Preview.outputs:surface>\n'
    if plain:
        color, metal, rough, glow, alpha = plain
        c = "({:.4f}, {:.4f}, {:.4f})"
        inputs = [f"color3f inputs:diffuseColor = {c.format(*color)}", f"float inputs:metallic = {metal}", f"float inputs:roughness = {rough}",
                  f"color3f inputs:emissiveColor = {c.format(*(x * min(glow, 1) for x in color))}", f"float inputs:opacity = {alpha}"]
        return body + shader(name, "Preview", "UsdPreviewSurface", inputs, "token outputs:surface") + "        }\n"
    links = {"base": ("color3f inputs:diffuseColor", "rgb"), "normal": ("normal3f inputs:normal", "rgb"), "rough": ("float inputs:roughness", "r"),
             "metal": ("float inputs:metallic", "r"), "glow": ("color3f inputs:emissiveColor", "rgb")}
    inputs, extra = [], shader(name, "Coordinates", "UsdPrimvarReader_float2", ['string inputs:varname = "st"'], "float2 outputs:result")
    for key, path in files.items():
        slot, channel = links[key]
        kind = "float3" if channel == "rgb" else "float"
        inputs.append(f"{slot}.connect = <{root}/{key.title()}.outputs:{channel}>")
        space = "sRGB" if key in ("base", "glow") else "raw"
        lines = [f"asset inputs:file = @{path}@", f'token inputs:sourceColorSpace = "{space}"', 'token inputs:wrapS = "repeat"', 'token inputs:wrapT = "repeat"',
                 f"float2 inputs:st.connect = <{root}/Coordinates.outputs:result>"]
        if key == "normal": lines += ["float4 inputs:scale = (2, 2, 2, 1)", "float4 inputs:bias = (-1, -1, -1, 0)"]
        extra += shader(name, key.title(), "UsdUVTexture", lines, f"{kind} outputs:{channel}")
    return body + shader(name, "Preview", "UsdPreviewSurface", inputs, "token outputs:surface") + extra + "        }\n"


def usd_mesh(name, material, P, N, UV):
    rows = np.concatenate([P.reshape(-1, 3).round(5), N.reshape(-1, 3).round(2), UV.reshape(-1, 2).round(5)], 1) + 0.0
    _, first, index = np.unique(rows, axis=0, return_index=True, return_inverse=True)
    faces = index.ravel().reshape(-1, 3)
    faces = faces[(faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 0] != faces[:, 2])]
    p, n, uv = P.reshape(-1, 3)[first], N.reshape(-1, 3)[first], UV.reshape(-1, 2)[first]
    def tuples(a, form): return ", ".join("(" + ", ".join(form % x for x in row) + ")" for row in a.tolist())
    pad = " " * 12
    return (f'        def Mesh "{name}" (\n            prepend apiSchemas = ["MaterialBindingAPI"]\n        )\n        {{\n'
            f'{pad}uniform token subdivisionScheme = "none"\n{pad}uniform token orientation = "rightHanded"\n'
            f"{pad}float3[] extent = [{tuples(np.array([p.min(0), p.max(0)]), '%.5f')}]\n"
            f"{pad}point3f[] points = [{tuples(p, '%.5f')}]\n"
            f'{pad}normal3f[] normals = [{tuples(n, "%.3f")}] (\n                interpolation = "vertex"\n            )\n'
            f'{pad}texCoord2f[] primvars:st = [{tuples(uv, "%.5f")}] (\n                interpolation = "vertex"\n            )\n'
            f"{pad}int[] faceVertexCounts = [{', '.join(['3'] * len(faces))}]\n"
            f"{pad}int[] faceVertexIndices = [{', '.join(map(str, faces.ravel().tolist()))}]\n"
            f"{pad}rel material:binding = </Weapon/Materials/{material}>\n        }}\n")


def archive(path, members):
    """USDZ: niente compressione, ogni file allineato a 64 byte."""
    offset = 0
    with zipfile.ZipFile(path, "w", allowZip64=False) as target:
        for name, data in members:
            info = zipfile.ZipInfo(name, date_time=(2025, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_STORED
            offset = target.fp.tell()
            padding = (-offset - 30 - len(name.encode("ascii"))) % 64
            if 0 < padding < 4: padding += 64
            if padding: info.extra = struct.pack("<HH", 0xFFFF, padding - 4) + bytes(padding - 4)
            target.writestr(info, data)


def validate(path):
    """Controlla confezione e contenuto senza bisogno delle librerie OpenUSD."""
    with zipfile.ZipFile(path) as source:
        members = source.infolist()
        if members[0].filename != path.stem + ".usda": raise ValueError(f"{path}: il primo file deve essere la scena")
        if source.testzip() is not None: raise ValueError(f"{path}: archivio rovinato")
        with path.open("rb") as stream:
            for member in members:
                if member.compress_type != zipfile.ZIP_STORED: raise ValueError(f"{path}: {member.filename} e' compresso")
                stream.seek(member.header_offset)
                header = stream.read(30)
                name_length, extra_length = struct.unpack("<2H", header[26:30])
                if (member.header_offset + 30 + name_length + extra_length) % 64: raise ValueError(f"{path}: {member.filename} non allineato")
        layer = source.read(members[0]).decode("ascii")
        for asset in set(re.findall(r"@([^@]+)@", layer)):
            if asset not in source.namelist(): raise ValueError(f"{path}: manca {asset}")
    for token in ('defaultPrim = "Weapon"', "metersPerUnit = 1", *(f'def Xform "{n}"' for n in ("Body", "Magazine", "Trigger", "Muzzle", "Ejection", "Sight", "RedDot"))):
        if token not in layer: raise ValueError(f"{path}: manca {token}")
    return layer


def silhouette(parts, colors, pivots):
    """Per il simulatore: vertici raggruppati in celle, un colore per faccia."""
    data = b""
    for key in ORDER:
        if key not in parts: continue
        P, N, UV, M = parts[key]
        small = key in ("AddSight", "Trigger", "AddQuick", "Irons")
        flat = P.reshape(-1, 3); cell = 0.0012 if small else 0.0045
        _, index = np.unique(np.round(flat / cell).astype(int), axis=0, return_inverse=True)
        index = index.ravel()
        count = np.bincount(index)
        center = np.stack([np.bincount(index, flat[:, i]) / count for i in range(3)], 1)
        faces = index.reshape(-1, 3)
        keep = (faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 0] != faces[:, 2]) & np.array([m != "AddGlass" for m in M])
        faces, tone = faces[keep], colors(key)[keep]
        _, once = np.unique(np.sort(faces, 1), axis=0, return_index=True)
        faces, tone = faces[once], tone[once]
        tag = key.encode().ljust(16, b"\0")
        block = np.concatenate([(center[faces] - pivots[key]).reshape(-1, 9), tone], 1).astype("<f4")
        data += tag + struct.pack("<I", len(block)) + block.tobytes()
    return data


def main():
    name, folder = sys.argv[1], Path(sys.argv[2])
    out = folder / "pezzi"
    source = np.load(out / f"{name}.npz")
    marks, plain = json.loads(str(source["marks"])), json.loads(str(source["plain"]))
    gltf, blob = model(folder / (str(source["model"]) + ".glb"))
    table = {m["name"]: m for m in gltf["materials"]}
    parts = {}
    for key in ORDER:
        if f"{key}.P" not in source: continue
        parts[key] = [source[f"{key}.{x}"].astype(float) for x in ("P", "N", "UV")] + [source[f"{key}.names"][source[f"{key}.M"]]]

    # Materiali con le stesse texture e gli stessi fattori diventano uno solo.
    alias, kept = {}, {}
    for used in sorted({m for d in parts.values() for m in np.unique(d[3])}):
        if used in plain: alias[used] = used; continue
        if used in ("Reticle", "Glass"): alias[used] = "AddGlass"; continue
        entry = {k: v for k, v in table[used].items() if k not in ("name", "doubleSided", "alphaMode", "extensions", "extras")}
        same = json.dumps(entry, sort_keys=True)
        alias[used] = kept.setdefault(same, f"Skin{len(kept)}")
        table[alias[used]] = table[used]
    members, files, tones = [], {}, {}
    sizes = {k: sum((d[3] == u).sum() for d in parts.values() for u in alias if alias[u] == k) for k in kept.values()}
    for skin in kept.values():
        images = maps(gltf, blob, table[skin])
        size = images["base"].shape[0]
        which = np.concatenate([np.isin(d[3], [u for u in alias if alias[u] == skin]) for d in parts.values()])
        P, UV = (np.concatenate([d[i] for d in parts.values()])[which] for i in (0, 2))
        mask = branded(name, P, UV, size)
        if mask.any():
            print("MARCHI", name, skin, int(mask.sum()), "pixel")
            for key in images:
                if images[key].shape[0] == size: images[key] = scrub(images[key], mask)
        main_skin = sizes[skin] >= 0.25 * sum(sizes.values())
        files[skin] = {}
        for key, image in images.items():
            limit = {"base": 2048, "normal": 1024, "rough": 1024, "metal": 512, "glow": 512}[key]
            data = encode(image, limit if main_skin or key == "glow" else limit // 2, 88 if key in ("base", "normal") else 82)
            path = f"textures/{skin}_{key}.jpg"
            files[skin][key] = path
            members.append((path, data))
            (out / f"{name}_{skin}_{key}.jpg").write_bytes(data)
        tones[skin] = images["base"]

    for d in parts.values(): d[3] = np.array([alias[m] for m in d[3]])
    trigger = parts["Trigger"][0].reshape(-1, 3)
    top = trigger[trigger[:, 1] > trigger[:, 1].max() - 0.004]
    pivots = {key: np.zeros(3) for key in ORDER} | {"Trigger": (top.min(0) + top.max(0)) / 2}
    if name == "vx6":
        # Le canne girano: il nodo sta sul loro asse.
        barrels = parts["Bolt"][0].reshape(-1, 3)
        pivots["Bolt"] = (barrels.min(0) + barrels.max(0)) / 2 * [1, 1, 0]
    text = ['#usda 1.0\n(\n    defaultPrim = "Weapon"\n    metersPerUnit = 1\n    upAxis = "Y"\n)\n\ndef Xform "Weapon" (\n    kind = "component"\n)\n{\n'
            f'    custom string assetId = "{name}"\n    def Scope "Materials"\n    {{\n']
    used = sorted({m for d in parts.values() for m in np.unique(d[3])})
    for m in used: text.append(usd_material(m, files.get(m), plain.get(m)))
    text.append("    }\n")
    def place(p): return ("        double3 xformOp:translate = (%.6f, %.6f, %.6f)\n" % tuple(p)) + '        uniform token[] xformOpOrder = ["xformOp:translate"]\n'
    for key in ORDER:
        text.append(f'    def Xform "{key}"\n    {{\n{place(pivots[key])}')
        if key in parts:
            P, N, UV, M = parts[key]
            for m in np.unique(M):
                k = M == m
                text.append(usd_mesh(f"{key}_{m}", m, P[k] - pivots[key], N[k], UV[k]))
        text.append("    }\n")
        if key == "Slide" and key not in parts or key == "Bolt" and key not in parts: text.pop(); text.pop()
    for key, at in marks.items(): text.append(f'    def Xform "{key}"\n    {{\n{place(at)}    }}\n')
    text.append("}\n")
    archive(OUTPUT / f"{name}.usdz", [(f"{name}.usda", "".join(text).encode("ascii"))] + members)

    def colors(key):
        P, N, UV, M = parts[key]
        result = np.zeros((len(P), 3))
        for m in np.unique(M):
            k = M == m
            if m in plain: result[k] = np.array(plain[m][0]) ** (1 / 2.2)
            else:
                image = tones[m]; s = image.shape[0]
                uv = UV[k].mean(1) % 1.0
                result[k] = image[np.clip(((1 - uv[:, 1]) * s).astype(int), 0, s - 1), np.clip((uv[:, 0] * s).astype(int), 0, s - 1)] / 255
        face = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0]); face /= np.maximum(np.linalg.norm(face, axis=1, keepdims=True), 1e-12)
        light = 0.75 + 0.55 * face[:, 1] - 0.25 * face[:, 0]
        return np.clip(result * light[:, None] * 1.25 + 0.03, 0, 1)
    validate(OUTPUT / f"{name}.usdz")
    shape = silhouette(parts, colors, pivots)
    (OUTPUT / f"{name}_simulator.bin").write_bytes(shape)
    (out / f"{name}.json").write_text(json.dumps({"alias": alias, "files": {k: {x: f"{name}_{k}_{x}.jpg" for x in v} for k, v in files.items()}, "marks": marks}))
    print("ARMA", name, f"{(OUTPUT / f'{name}.usdz').stat().st_size / 1e6:.1f} MB", len(used), "materiali", sum(len(d[0]) for d in parts.values()), "triangoli",
          f"sagoma {len(shape) // 1000} kB", {k: [round(x, 3) for x in v] for k, v in marks.items()})


if __name__ == "__main__":
    main()
