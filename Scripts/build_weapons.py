"""Dai modelli scaricati alle armi del gioco. Si esegue dentro Blender:

    blender -b --factory-startup -P Scripts/build_weapons.py -- <arma> <cartella modelli>

Ogni modello viene girato (muso verso -Z, metri), diviso nelle parti che si muovono e completato
coi pezzi montabili. Poi `pack_weapons.py` toglie i marchi e scrive i file del gioco, e
`draw_weapons.py` le immagini del negozio.
"""
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np



# Nelle regole i pezzi si scelgono per numero (dal piu' grande) o per nome dell'oggetto; le misure
# sono millimetri: x a destra, y in avanti, z in alto, prima dello spostamento `grip`.
def p9(c):
    if c.rank == 9: return "Trigger"
    if c.rank in (2, 3, 4, 5): return "Magazine"
    if c.rank not in (6, 14) and c.mid[2] > 112: return "Slide"
    return "Body"


def m45(c):
    if c.rank == 18: return "Trigger"
    if c.rank in (1, 32): return "Magazine"
    if c.rank in (8, 33, 34, 36): return "Slide"
    return "Body"


def pdw57(c):
    return {5: "Trigger", 2: "Magazine", 6: "Magazine", 8: "Bolt", 9: "Bolt", 7: None, 11: None, 18: None, 19: None,
            21: None, 22: None}.get(c.rank, "Body")


def lx1(c):
    if c.material.startswith("Mag_"): return "Magazine"
    if c.material in ("Slide", "FrontSight", "FrontSightB", "RearSight"): return "Slide"
    return "Trigger" if c.material == "Trigger" else "Body"


def lxc(c):
    if c.rank in (11, 16, 17, 35, 41, 42, 43, 44) or (c.mid[2] > 95): return None
    return {39: "Trigger", 19: "Bolt", 21: "Magazine", 22: "Magazine", 23: "Magazine"}.get(c.rank, "Body")


def sg12(c):
    # Una cartuccia, spostata nel serbatoio, fa da caricatore: e' quella che la mano infila.
    if c.name == "Object_2": return "Magazine"
    if c.high[0] < 3 and -137 < c.low[1] < -130 and c.high[1] < -115 and c.low[0] > -3: return "Trigger"
    return "Slide" if c.low[1] > 137 and c.high[1] < 343 else "Body"


def gl40(c):
    if c.name.startswith(("Obj_6_", "Obj_7_", "Obj_8_", "Obj_9_")): return None   # impugnatura verticale: la mano sta sotto la canna
    if c.name.startswith("Obj_3_"): return "Trigger"
    return "Bolt" if c.name.startswith("Obj_20_") else "Body"


def tz9(c):
    if c.rank == 7: return "Trigger"
    if c.rank in (12, 13, 16, 17): return "Magazine"
    return "Bolt" if c.rank in (18, 19) else "Body"


def mg5(c):
    if c.name.startswith(("mag", "bullet")): return "Magazine"
    if c.name.startswith("trigger"): return "Trigger"
    if c.name.startswith("bolt_"): return "Bolt"
    # La tacca posteriore cadrebbe davanti al punto rosso.
    return "Irons" if c.name.startswith("cover") and c.low[2] > 117 else "Body"


def vx6(c):
    if c.name.startswith(("stvol", "kozhuh", "block")): return "Bolt"
    return "Trigger" if c.name.startswith("kurok") else "Body"


def sr8(c):
    if c.name.startswith(("middleRound", "cilindMid", "middle3", "middle2", "middle_", "body4")): return "Magazine"
    if c.name.startswith("trigger"): return "Trigger"
    return "Bolt" if c.name.startswith("trigo") else "Body"


def named(**table):
    def rule(c):
        for key, part in table.items():
            if c.name.startswith(key): return part
        return "Body"
    return rule


SPEC = {
    "p9": dict(file="beretta_m9", forward="-x", scale=.0653, skip=["Gun001"], rule=p9, grip=(0, -60, 62), at=(0, -.064, .028)),
    "m45": dict(file="colt_government_model_1911_pre-series_70", forward="-y", scale=.02356, skip=["Object_2", "Object_5", "Object_6"],
                rule=m45, cut=("Body", "Slide", lambda p: (p[:, 2] > 40.5) | (p[:, 1] > 77.5)), grip=(-71.5, -58, 5), at=(0, -.064, .028)),
    "smg9": dict(file="mp5_submachine_gun", forward="-y", scale=1, skip=[], rule=named(Trigger="Trigger", Mag="Magazine", CH="Bolt"),
                 grip=(0, -44, -32), at=(0, -.074, .070)),
    "pdw57": dict(file="p90", forward="+y", scale=.02874, skip=[], rule=pdw57, grip=(0, 20, -62), at=(0, -.070, -.060)),
    "ar556": dict(file="ar-15_style_rifle", forward="+y", scale=.118, skip=["acog", "gps", "belt"],
                  rule=named(**{"trigger": "Trigger", "magazine": "Magazine", "bullets": "Magazine", "bolt": "Bolt"}),
                  grip=(0, -40, -110), at=(0, -.074, .070)),
    "ak762": dict(file="akm__free_lowpoly", forward="+y", scale=.0658, skip=["Bend"],
                  rule=named(trigger="Trigger", mag_AK="Magazine", bolt="Bolt"), grip=(0, -150, -20), at=(0, -.074, .070)),
    "lx1": dict(file="pistol", forward="-y", scale=1, skip=[], rule=lx1, grip=(0, -62, 60), at=(0, -.068, .030)),
    "lxc": dict(file="sci-fi_rifle_m13-gaus", forward="-y", scale=.0050, skip=["Icosphere"], rule=lxc, grip=(0, -180, -40),
                at=(0, -.074, .070)),
    "sg12": dict(file="remington_870_police_magnum_12_gauge_shotgun", forward="+y", scale=.100, skip=["Object_3"], rule=sg12,
                 move=("Object_2", (0, .014, .031)), grip=(0, -165, -35), at=(0, -.074, .070)),
    # Questo modello e' in posa: la matrice lo raddrizza.
    "gl40": dict(file="game_ready_pbr_grenade_launcher_gl-06", forward=((-.93521, .05516, -.34976), (-.12493, -.97567, .18016), (-.33143, .21219, .91931)),
                 scale=.00026, skip=["Scope"], rule=gl40, grip=(-17, -12, -42), at=(0, -.074, .070)),
    "tz9": dict(file="tesla_rifle", forward="-x", scale=.085, skip=[], rule=tz9, grip=(2, -278, 120), at=(0, -.074, .070)),
    "mg5": dict(file="lmg", forward="-y", scale=1, skip=[], rule=mg5, grip=(0, -40, -18), at=(0, -.074, .070)),
    # La maniglia ad arco davanti starebbe in mezzo alla vista: la mano prende il cerchio di lato.
    "vx6": dict(file="m134_handheld_minigun", forward="-y", scale=.001, skip=["rama_grip"], rule=vx6, grip=(3, -326, 171), at=(0, -.074, .070)),
    "sr8": dict(file="sci-fi_sniper_rifle", forward="-x", scale=.00105, skip=[], rule=sr8, grip=(108.5, -281, -55), at=(0, -.074, .070)),
}


class Piece:
    pass


def turned(forward):
    if not isinstance(forward, str): return np.array(forward)
    return {"+y": np.eye(3), "-y": np.diag([-1., -1, 1]), "-x": np.array([[0, 1., 0], [-1, 0, 0], [0, 0, 1]])}[forward]


def islands(points):
    """Etichetta ogni triangolo col pezzo connesso a cui appartiene."""
    keys, inverse = np.unique(np.round(points.reshape(-1, 3) / 2e-5).astype(np.int64), axis=0, return_inverse=True)
    corners = inverse.ravel().reshape(-1, 3)
    label = np.arange(len(keys))
    while True:
        low = label[corners].min(1)
        fresh = label.copy()
        for c in range(3):
            np.minimum.at(fresh, corners[:, c], low)
        fresh = fresh[fresh]
        if (fresh == label).all(): return label[corners[:, 0]]
        label = fresh


def load(name, models):
    """Triangoli divisi per parte: punti e normali nel sistema dell'arma, uv, materiale."""
    spec = SPEC[name]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(Path(models) / (spec["file"] + ".glb")))
    graph = bpy.context.evaluated_depsgraph_get()
    turn = turned(spec["forward"])
    P, N, UV, M, O = [], [], [], [], []
    materials, names = [], []
    for item in list(bpy.context.scene.objects):
        if item.type != "MESH" or any(item.name.startswith(s) for s in spec["skip"]): continue
        mesh = item.evaluated_get(graph).to_mesh()
        mesh.calc_loop_triangles()
        world = np.array(item.matrix_world)
        points = np.array([v.co for v in mesh.vertices]) @ world[:3, :3].T + world[:3, 3]
        rotation = np.linalg.inv(world[:3, :3])          # normali: trasposta dell'inversa
        corner = np.array([n.vector for n in mesh.corner_normals]) @ rotation
        uv = np.array([u.uv for u in mesh.uv_layers.active.data])
        tri = np.array([t.vertices for t in mesh.loop_triangles])
        loops = np.array([t.loops for t in mesh.loop_triangles])
        slot = np.array([t.material_index for t in mesh.loop_triangles])
        table = []
        for s in item.material_slots:
            if s.material not in materials: materials.append(s.material)
            table.append(materials.index(s.material))
        placed = points[tri] @ turn.T * spec["scale"]
        if "move" in spec and item.name.startswith(spec["move"][0]): placed = placed + np.array(spec["move"][1])
        P.append(placed)
        n = corner[loops] @ turn.T
        N.append(n / np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-9))
        UV.append(uv[loops]); M.append(np.array(table)[slot]); O.append(np.full(len(tri), len(names)))
        names.append(item.name)
    P, N, UV, M, O = map(np.concatenate, (P, N, UV, M, O))
    label = islands(P)
    ids, counts = np.unique(label, return_counts=True)
    part = np.array(["Body"] * len(P), dtype=object)
    for rank, index in enumerate(np.argsort(-counts)):
        mine = label == ids[index]
        c = Piece()
        c.rank, c.name, c.material = rank, names[O[mine][0]], materials[M[mine][0]].name
        q = P[mine].reshape(-1, 3) * 1000
        c.low, c.high = q.min(0), q.max(0)
        c.mid = (c.low + c.high) / 2
        part[mine] = spec["rule"](c)
    if "cut" in spec:
        source, target, test = spec["cut"]
        mine = (part == source) & (label == ids[np.argmax(counts)])
        part[mine & test(P.mean(1) * 1000)] = target
    P -= np.array(spec["grip"]) / 1000
    # Dal sistema di Blender (y avanti, z alto) a quello del gioco (y alto, -z avanti).
    swap = np.array([[1., 0, 0], [0, 0, 1], [0, -1, 0]])
    P = P @ swap.T + np.array(spec["at"])
    N = N @ swap.T
    parts = {key: (P[part == key], N[part == key], UV[part == key], M[part == key])
             for key in ("Body", "Magazine", "Trigger", "Slide", "Bolt", "Irons") if (part == key).any()}
    # Gli originali hanno finito: restassero in scena coprirebbero tutto.
    for item in list(bpy.context.scene.objects):
        bpy.data.objects.remove(item, do_unlink=True)
    return parts, materials



# Materiali dei pezzi costruiti qui: colore, metallo, ruvidita', luce, opacita'.
PLAIN = {
    "AddMetal": ((0.030, 0.032, 0.036), 0.85, 0.42, 0.0, 1.0),
    "AddPolymer": ((0.022, 0.023, 0.025), 0.0, 0.62, 0.0, 1.0),
    "AddRubber": ((0.012, 0.012, 0.013), 0.0, 0.88, 0.0, 1.0),
    "AddTan": ((0.235, 0.150, 0.075), 0.0, 0.70, 0.0, 1.0),
    "AddScrew": ((0.36, 0.36, 0.37), 0.95, 0.32, 0.0, 1.0),
    "AddGlass": ((0.35, 0.55, 0.62), 0.0, 0.05, 0.0, 0.16),
    "AddDot": ((1.0, 0.04, 0.02), 0.0, 0.4, 3.0, 1.0),
}
LONG = ("smg9", "pdw57", "ar556", "ak762", "lxc", "sg12", "gl40", "tz9", "mg5", "vx6", "sr8")
# Chi non ha il punto rosso o il calcio fra i pezzi in vendita.
NO_SIGHT, NO_STOCK = ("gl40", "vx6", "sr8"), ("lxc", "gl40", "tz9", "vx6")
# Posto del punto rosso e dei pezzi, in metri nel sistema dell'arma.
FITTINGS = {
    "p9": dict(dot=0.000, weight=((0, -0.036, -0.100), (0.025, 0.018, 0.058)), longer=0.026),
    "m45": dict(dot=-0.004, weight=((0, -0.039, -0.086), (0.022, 0.017, 0.046)), longer=0.026),
    "smg9": dict(dot=-0.020, longer=0.030),
    "pdw57": dict(dot=-0.150, posts=(-0.245, -0.098)),
    "ar556": dict(dot=0.020, longer=0.032, rear=(0.094, 0.097)),
    "ak762": dict(dot=0.030, longer=0.034, down=(0, -0.92, -0.39)),
    "lx1": dict(dot=0.004, longer=0.024),
    "lxc": dict(dot=-0.010, posts=(-0.070, 0.036)),
    # `eye` e' l'altezza dell'occhio mirando, dove non si ricava dalla forma.
    "sg12": dict(dot=-0.110, eye=0.044),
    "gl40": dict(eye=0.100),
    "tz9": dict(dot=-0.100, eye=0.080),
    "mg5": dict(dot=-0.040, longer=0.030, eye=0.082),
    "vx6": dict(eye=0.100),
    "sr8": dict(eye=0.112),
}


class Shop:
    """Piccola officina: pezzi con gli spigoli smussati, raccolti per nodo del modello."""

    def __init__(self):
        self.found = {}

    def take(self, node, material, points, faces, bevel):
        mesh = bpy.data.meshes.new("piece")
        mesh.from_pydata([tuple(p) for p in points], [], faces)
        mesh.validate()
        item = bpy.data.objects.new("piece", mesh)
        bpy.context.scene.collection.objects.link(item)
        if bevel:
            edge = item.modifiers.new("bevel", "BEVEL")
            edge.width, edge.segments, edge.limit_method, edge.angle_limit = bevel, 2, "ANGLE", 0.6
            edge.harden_normals = True
        mesh.polygons.foreach_set("use_smooth", np.ones(len(mesh.polygons), bool))
        if not bevel: mesh.set_sharp_from_angle(angle=0.6)
        bpy.context.view_layer.update()
        done = item.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
        done.calc_loop_triangles()
        at = np.array([v.co for v in done.vertices])
        normal = np.array([n.vector for n in done.corner_normals])
        tri = np.array([t.vertices for t in done.loop_triangles])
        loops = np.array([t.loops for t in done.loop_triangles])
        self.found.setdefault(node, []).append((at[tri], normal[loops], np.zeros((len(tri), 3, 2)),
                                                np.array([material] * len(tri), dtype=object)))
        bpy.data.objects.remove(item, do_unlink=True)

    def ring(self, node, material, outer, inner, depth, center, bevel=0.0006):
        """Profilo nel piano xy, con un eventuale foro, allungato in z."""
        outer = np.asarray(outer, float); n = len(outer); c = np.asarray(center, float)
        def level(shape, z): return [np.array([x, y, z]) + c for x, y in shape]
        z0, z1 = -depth / 2, depth / 2
        points = level(outer, z0) + level(outer, z1)
        faces = [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)]
        if inner is None:
            faces += [tuple(range(n))[::-1], tuple(range(n, 2 * n))]
        else:
            points += level(inner, z0) + level(inner, z1)
            a, b = 2 * n, 3 * n
            for i in range(n):
                j = (i + 1) % n
                faces += [(a + j, a + i, b + i, b + j), (j, i, a + i, a + j), (n + i, n + j, b + j, b + i)]
        self.take(node, material, points, faces, bevel)

    def box(self, node, material, size, center, bevel=0.0012, pitch=0.0):
        w, h, d = np.array(size) / 2
        points = np.array([(x, y, z) for z in (-d, d) for x, y in ((-w, -h), (w, -h), (w, h), (-w, h))])
        c, s = math.cos(pitch), math.sin(pitch)
        points = points @ np.array([[1, 0, 0], [0, c, s], [0, -s, c]]) + np.array(center)
        faces = [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
        self.take(node, material, points, faces, bevel)

    def cylinder(self, node, material, radius, length, center, axis="x", sides=20, bevel=0.0004):
        turn = np.arange(sides) / sides * 2 * math.pi
        flat = np.stack([np.cos(turn) * radius, np.sin(turn) * radius], 1)
        lay = {"x": lambda u, v, t: (t, u, v), "y": lambda u, v, t: (v, t, u), "z": lambda u, v, t: (u, v, t)}[axis]
        points = [np.array(lay(u, v, t)) + np.array(center) for t in (-length / 2, length / 2) for u, v in flat]
        faces = [(i, (i + 1) % sides, (i + 1) % sides + sides, i + sides) for i in range(sides)]
        faces += [tuple(range(sides))[::-1], tuple(range(sides, 2 * sides))]
        self.take(node, material, points, faces, bevel)

    def loop(self, node, material, center, half, drop, radius, down=(0, -1, 0)):
        """Cordino piegato a U sotto il caricatore, per sfilarlo in fretta."""
        down = np.array(down, float); across = np.array([0, down[2], -down[1]])
        path = []
        for k in range(13):
            a = math.pi * k / 12
            path.append(np.array(center) + across * (-half * math.cos(a)) + down * (drop * math.sin(a) ** 0.7))
        points, faces, m = [], [], 8
        for k, p in enumerate(path):
            along = path[min(k + 1, 12)] - path[max(k - 1, 0)]
            along /= np.linalg.norm(along)
            side = np.array([1.0, 0, 0]); up = np.cross(along, side)
            for q in range(m):
                a = 2 * math.pi * q / m
                points.append(p + side * math.cos(a) * radius * 2.4 + up * math.sin(a) * radius)
        for k in range(12):
            for q in range(m):
                faces.append((k * m + q, k * m + (q + 1) % m, (k + 1) * m + (q + 1) % m, (k + 1) * m + q))
        self.take(node, material, points, faces, 0)


def rounded(w, h, r, y=0.0, steps=5):
    """Rettangolo arrotondato in senso antiorario, centrato in x."""
    points = []
    for cx, cy, start in ((w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 90), (-w / 2 + r, -h / 2 + r, 180), (w / 2 - r, -h / 2 + r, 270)):
        for k in range(steps + 1):
            a = math.radians(start + 90 * k / steps)
            points.append((cx + r * math.cos(a), cy + r * math.sin(a) + y))
    return points


def top_at(parts, z, reach=0.014, side=0.009):
    best = -9.0
    for key in ("Body", "Slide", "Bolt"):
        if key not in parts: continue
        q = parts[key][0].reshape(-1, 3)
        near = (abs(q[:, 2] - z) < reach) & (abs(q[:, 0]) < side)
        if near.any(): best = max(best, q[near][:, 1].max())
    if best == -9:   # nessun vertice proprio li': si prende il piu' vicino
        return top_at(parts, z, reach * 1.6, side * 1.4)
    return best


def clipped(data, point, normal):
    """Tiene la parte dei triangoli dal lato di `normal`, tagliando quelli a cavallo."""
    P, N, UV, M = data
    side = (P - point) @ normal
    rows = [], [], [], []
    for t in range(len(P)):
        s = side[t]
        if (s <= 0).all(): continue
        ring = []
        for k in range(3):
            j = (k + 1) % 3
            if s[k] > 0: ring.append((P[t, k], N[t, k], UV[t, k]))
            if (s[k] > 0) != (s[j] > 0):
                u = s[k] / (s[k] - s[j])
                ring.append(tuple(a[t, k] + (a[t, j] - a[t, k]) * u for a in (P, N, UV)))
        for k in range(1, len(ring) - 1):
            for row, slot in zip(rows, range(3)): row.append([ring[0][slot], ring[k][slot], ring[k + 1][slot]])
            rows[3].append(M[t])
    return tuple(np.array(r, dtype=object if i == 3 else float) for i, r in enumerate(rows))


def furnish(name, parts):
    """Aggiunge i pezzi comprabili; restituisce anche i segnaposto."""
    fit, shop = FITTINGS[name], Shop()
    long = name in LONG
    body = parts["Body"][0].reshape(-1, 3)
    everything = np.concatenate([d[0].reshape(-1, 3) for d in parts.values()])

    # Punto rosso: basetta avvitata, telaio con la finestra, vetro.
    z = fit.get("dot", 0); y = top_at(parts, z)
    k = 1.12 if long else 0.92
    base = 0.010 if long else 0.007
    shop.box("AddSight", "AddMetal", (0.027 * k, base, 0.044 * k), (0, y + base / 2 - 0.001, z))
    for side in (-1, 1):
        shop.cylinder("AddSight", "AddScrew", 0.0021, 0.0012, (side * 0.0085 * k, y + base - 0.0008, z + 0.017 * k), "y")
    if long:
        shop.cylinder("AddSight", "AddScrew", 0.0042, 0.008, (0.0165 * k, y + base * 0.45, z), "x", 6)
    w, h, t = 0.029 * k, 0.026 * k, 0.0021
    middle = y + base + h / 2 - 0.0035
    outer, inner = rounded(w, h, 0.0052), rounded(w - 2 * t, h - 2 * t, 0.0036)
    shop.ring("AddSight", "AddMetal", outer, inner, 0.0085, (0, middle, z - 0.008))
    shop.ring("AddSight", "AddMetal", rounded(w * 0.98, 0.0068, 0.0015), None, 0.026, (0, y + base + 0.0022, z + 0.006))
    shop.ring("AddSight", "AddGlass", inner, None, 0.0008, (0, middle, z - 0.0085), 0)
    shop.cylinder("AddSight", "AddRubber", 0.0042, 0.0022, (-w * 0.49, y + base + 0.0025, z + 0.008), "x")
    shop.cylinder("AddSight", "AddScrew", 0.0030, 0.0018, (w * 0.49, middle, z - 0.008), "x")
    eye = middle + 0.0014
    shop.cylinder("AddSight", "AddDot", 0.00062 if long else 0.00055, 0.0002, (0, eye, z - 0.0078), "z", 16, 0)

    if name in NO_SIGHT: shop.found.clear()

    # Tacche di mira dove l'originale non le ha: in un nodo loro, che col punto rosso sparisce.
    sight = None
    if "posts" in fit:
        front, rear = fit["posts"]
        a, b = top_at(parts, front, 0.02), top_at(parts, rear, 0.02)
        sight = max(a, b) + 0.0125
        for at, level in ((front, a), (rear, b)):
            shop.box("Irons", "AddMetal", (0.022, 0.007, 0.014), (0, level + 0.0025, at))
        shop.box("Irons", "AddMetal", (0.0022, sight - a, 0.004), (0, (sight + a) / 2, front), 0.0004)
        for side in (-1, 1):
            shop.box("Irons", "AddMetal", (0.0028, sight - a + 0.001, 0.010), (side * 0.0088, (sight + a) / 2, front), 0.0006)
            shop.box("Irons", "AddMetal", (0.0062, sight - b, 0.005), (side * 0.0058, (sight + b) / 2, rear), 0.0006)
        shop.box("Irons", "AddMetal", (0.012, sight - b - 0.005, 0.005), (0, (sight - 0.005 + b) / 2, rear), 0.0004)
    if "rear" in fit:
        at, sight = fit["rear"]
        level = top_at(parts, at)
        shop.box("Irons", "AddMetal", (0.026, 0.009, 0.020), (0, level + 0.0025, at))
        shop.box("Irons", "AddMetal", (0.011, sight - level - 0.004, 0.006), (0, (sight - 0.006 + level) / 2, at), 0.0008)
        turn = [2 * math.pi * i / 24 for i in range(24)]
        shop.ring("Irons", "AddMetal", [(0.0085 * math.cos(a), 0.0085 * math.sin(a)) for a in turn],
                  [(0.0045 * math.cos(a), 0.0045 * math.sin(a)) for a in turn], 0.005, (0, sight, at), 0.0005)

    # Calcio: contrappeso sotto la canna per le pistole, calciolo di gomma per le armi lunghe.
    if "weight" in fit:
        c, size = np.array(fit["weight"][0]), np.array(fit["weight"][1])
        shop.box("AddStock", "AddMetal", size, c, 0.0022)
        shop.box("AddStock", "AddTan", size * [1.03, 0.42, 0.62], c - [0, size[1] * 0.10, 0], 0.0010)
        for i in range(4):
            shop.box("AddStock", "AddRubber", (size[0] * 1.045, size[1] * 0.40, 0.0022), c + [0, -size[1] * 0.10, (i - 1.5) * size[2] * 0.14], 0.0004)
        for side in (-1, 1): shop.cylinder("AddStock", "AddScrew", 0.0024, 0.0016, c + [side * size[0] / 2, size[1] * 0.22, size[2] * 0.40], "x")
    elif long and name not in NO_STOCK:
        rear = body[:, 2].max()
        end = body[body[:, 2] > rear - 0.010]
        low, high = end.min(0), end.max(0)
        w, h = high[0] - low[0], high[1] - low[1]
        c = np.array([(high[0] + low[0]) / 2, (high[1] + low[1]) / 2, rear + 0.008])
        shop.ring("AddStock", "AddRubber", rounded(w + 0.004, h + 0.004, min(w, h) * 0.35), None, 0.022, c, 0.003)
        shop.ring("AddStock", "AddTan", rounded(w + 0.006, h + 0.006, min(w, h) * 0.35), None, 0.004, c - [0, 0, 0.007], 0.001)
        for i in range(5):
            shop.box("AddStock", "AddRubber", (w * 0.9, 0.003, 0.004), c + [0, (i - 2) * h * 0.17, 0.011], 0.001)

    # Caricatori: quello lungo e' il fondo vero ripetuto piu' in basso.
    if name in EXTRA: EXTRA[name](shop, parts)
    magazine = parts.get("Magazine")
    q = magazine[0].reshape(-1, 3) if magazine else None
    if name in EXTRA: pass
    elif name == "pdw57":
        shop.box("AddExtended", "AddPolymer", (0.050, 0.013, 0.118), (0, q[:, 1].max() + 0.0045, 0.022), 0.003)
        for i in range(6):
            shop.box("AddExtended", "AddRubber", (0.0512, 0.0075, 0.003), (0, q[:, 1].max() + 0.005, -0.022 + i * 0.017), 0.0006)
        shop.box("AddQuick", "AddTan", (0.0605, 0.012, 0.016), (0, q[:, 1].max() - 0.003, 0.074), 0.002)
        shop.loop("AddQuick", "AddTan", (0, q[:, 1].max(), 0.074), 0.013, 0.018, 0.0018, (0, 1, 0))
    elif name == "lxc":
        step = np.array([0, 0.004, -0.0555])
        parts["AddExtended"] = (magazine[0] + step, *magazine[1:])
        c = (q.min(0) + q.max(0)) / 2
        shop.box("AddQuick", "AddTan", (0.020, 0.010, 0.070), (c[0], q[:, 1].min() + 0.014, c[2] + 0.004), 0.002, 0.16)
        shop.loop("AddQuick", "AddTan", (c[0], q[:, 1].min() + 0.010, c[2]), 0.016, 0.026, 0.0020)
    else:
        def slab(a, b):
            # Si affetta la superficie: i vertici da soli possono mancare proprio a quell'altezza.
            floor = q[:, 1].min()
            cut = clipped(solid, np.array([0, floor + b, 0]), np.array([0, -1.0, 0]))
            if a > 0: cut = clipped(cut, np.array([0, floor + a, 0]), np.array([0, 1.0, 0]))
            level = cut[0].reshape(-1, 3)
            return (level.min(0) + level.max(0)) / 2, level.max(0) - level.min(0)
        solid = clipped(magazine, np.array([0, q[:, 1].min() + 0.075, 0]), np.array([0, -1.0, 0]))
        q = solid[0].reshape(-1, 3)
        low, _ = slab(-1, 0.022)
        up, _ = slab(0.020, 0.055)
        down = np.array(fit["down"]) if "down" in fit else low - up   # molto curvo: l'asse non si ricava
        down[0] = 0; down /= np.linalg.norm(down)
        along = q @ down
        foot = along.max()
        grow = fit["longer"]
        piece = clipped(solid, down * (foot - grow - 0.012), down)
        parts["AddExtended"] = (piece[0] + down * grow, *piece[1:])
        band = q[along > foot - 0.016]
        wide = band[:, 0].max() - band[:, 0].min()
        cross = np.array([0, down[2], -down[1]])
        span = band @ cross
        c = down * (foot - 0.008) + cross * (span.max() + span.min()) / 2
        # Il fondo delle pistole e' piatto anche se il caricatore pende.
        pitch = math.atan2(down[2], -down[1]) if long else 0.0
        shop.box("AddQuick", "AddTan", (wide + 0.0035, 0.013, span.max() - span.min() + 0.0035), c, 0.0018, -pitch)
        half = (span.max() - span.min()) * 0.30
        shop.loop("AddQuick", "AddTan", c + down * 0.006, half, 0.020, 0.0019, down)

    for node, pieces in shop.found.items():
        joined = [np.concatenate([p[i] for p in pieces]) for i in range(4)]
        if node in parts: joined = [np.concatenate([a, b]) for a, b in zip(parts[node], joined)]
        parts[node] = tuple(joined)

    front = everything[everything[:, 2] < everything[:, 2].min() + 0.004]
    marks = {"Muzzle": [0, (front[:, 1].max() + front[:, 1].min()) / 2, front[:, 2].min()], "RedDot": [0, eye, z]}
    if "eye" in fit: sight = fit["eye"]
    if name in NO_SIGHT: marks["RedDot"] = [0, sight, 0]
    if name == "tz9": marks["Muzzle"] = [0, -0.050, -0.300]
    if name == "vx6": marks["Muzzle"][1] = -0.169
    if sight is None:
        sight = max(top_at(parts, everything[:, 2].min() + d, 0.02) for d in ((0.03, 0.06) if not long else (0.03, 0.06, 0.09)))
    marks["Sight"] = [0, sight, 0]
    marks["Ejection"] = EJECT[name]
    return marks


def shell_rack(shop, parts):
    """Fucile a pompa: serbatoio piu' lungo e cartucce di riserva sul fianco. Restano fermi sull'arma."""
    front = parts["Body"][0].reshape(-1, 3)[:, 2].min()
    shop.cylinder("AddExtended", "AddMetal", 0.0135, 0.075, (0, -0.008, front - 0.028), "z", 24, 0.0012)
    shop.cylinder("AddExtended", "AddRubber", 0.0142, 0.012, (0, -0.008, front - 0.060), "z", 24, 0.0012)
    shop.cylinder("AddExtended", "AddScrew", 0.0040, 0.0040, (0, -0.008, front - 0.067), "z", 6)
    shop.box("AddQuick", "AddPolymer", (0.006, 0.030, 0.108), (-0.0195, 0.006, -0.095), 0.0015)
    for i in range(4):
        z = -0.137 + i * 0.028
        shop.cylinder("AddQuick", "AddTan", 0.0098, 0.046, (-0.0300, 0.006, z), "y", 18, 0.0008)
        shop.cylinder("AddQuick", "AddScrew", 0.0102, 0.012, (-0.0300, -0.021, z), "y", 18, 0.0008)


def grenades(shop, parts):
    """La granata in canna fa da caricatore; quelle di scorta stanno sul fianco."""
    def round(node, center):
        x, y, z = center
        shop.cylinder(node, "AddMetal", 0.0195, 0.046, (x, y, z + 0.024), "z", 24, 0.0010)
        shop.cylinder(node, "AddTan", 0.0188, 0.040, (x, y, z - 0.018), "z", 24, 0.0060)
        shop.cylinder(node, "AddScrew", 0.0202, 0.006, (x, y, z + 0.044), "z", 24, 0.0008)
    round("Magazine", (0, 0.048, -0.020))
    shop.box("AddExtended", "AddPolymer", (0.008, 0.090, 0.046), (-0.0335, 0.028, -0.150), 0.0020)
    for y in (0.006, 0.050): round("AddExtended", (-0.0570, y, -0.150))
    shop.cylinder("AddQuick", "AddTan", 0.0206, 0.010, (0, 0.048, 0.012), "z", 24, 0.0010)
    shop.loop("AddQuick", "AddTan", (-0.004, 0.034, 0.024), 0.014, 0.024, 0.0020)


def canister(shop, parts):
    q = parts["Magazine"][0].reshape(-1, 3)
    c, size = (q.min(0) + q.max(0)) / 2, q.max(0) - q.min(0)
    parts["AddExtended"] = (parts["Magazine"][0] + np.array([0, 0, -0.052]), *parts["Magazine"][1:])
    for z in (-0.012, 0.014): shop.box("AddQuick", "AddTan", (size[0] + 0.004, size[1] + 0.004, 0.007), c + [0, 0, z], 0.0016)
    shop.loop("AddQuick", "AddTan", c - [0, size[1] / 2, 0], 0.014, 0.024, 0.0020)


def ammo_box(shop, parts):
    """Il modello non ha una cassa di munizioni: sta appesa sotto le canne, col nastro che sale."""
    top, z = -0.236, -0.110
    shop.box("Magazine", "AddPolymer", (0.092, 0.084, 0.170), (0, top - 0.044, z), 0.0040)
    shop.box("Magazine", "AddMetal", (0.097, 0.010, 0.175), (0, top - 0.004, z), 0.0015)
    for side in (-1, 1):
        for k in (-1, 1): shop.box("Magazine", "AddMetal", (0.004, 0.030, 0.012), (side * 0.0475, top - 0.018, z + k * 0.052), 0.0010)
    for i in range(4): shop.box("Magazine", "AddRubber", (0.0935, 0.004, 0.150), (0, top - 0.034 - i * 0.012, z), 0.0010)
    for i in range(9):
        a = math.pi * 0.5 * i / 8
        at = (-0.052 - 0.018 * math.sin(a * 2), top - 0.004 + i * 0.0125, z - 0.050)
        shop.cylinder("Magazine", "AddTan", 0.0052, 0.050, at, "z", 12)
        shop.cylinder("Magazine", "AddScrew", 0.0030, 0.066, at, "z", 10)
    shop.box("AddExtended", "AddPolymer", (0.092, 0.050, 0.170), (0, top - 0.113, z), 0.0040)
    for i in range(2): shop.box("AddExtended", "AddTan", (0.0945, 0.006, 0.171), (0, top - 0.100 - i * 0.022, z), 0.0012)
    shop.box("AddQuick", "AddTan", (0.0945, 0.014, 0.171), (0, top - 0.078, z), 0.0016)
    shop.loop("AddQuick", "AddTan", (-0.050, top - 0.060, z), 0.030, 0.026, 0.0026)


def precision_box(shop, parts):
    shop.box("AddExtended", "AddPolymer", (0.024, 0.056, 0.078), (0, -0.088, -0.112), 0.0025)
    shop.box("AddExtended", "AddMetal", (0.027, 0.008, 0.082), (0, -0.114, -0.112), 0.0020)
    for i in range(4): shop.box("AddExtended", "AddRubber", (0.0252, 0.034, 0.003), (0, -0.088, -0.138 + i * 0.017), 0.0008)
    q = parts["Magazine"][0].reshape(-1, 3)
    c, size = (q.min(0) + q.max(0)) / 2, q.max(0) - q.min(0)
    shop.box("AddQuick", "AddTan", (size[0] + 0.004, 0.012, size[2] * 0.86), c, 0.0012)
    shop.box("AddQuick", "AddTan", (0.010, 0.022, 0.026), c - [size[0] / 2 + 0.006, 0, 0], 0.0024)


EXTRA = {"sg12": shell_rack, "gl40": grenades, "tz9": canister, "vx6": ammo_box, "sr8": precision_box}

EJECT = {"p9": [0.012, 0.012, -0.05], "m45": [0.012, 0.004, -0.04], "smg9": [0.022, 0.030, -0.03], "pdw57": [0, -0.05, 0.04],
         "ar556": [0.022, 0.040, -0.05], "ak762": [0.022, 0.028, -0.06], "lx1": [0.02, 0.012, -0.013], "lxc": [0.03, 0, -0.03],
         "sg12": [0.020, 0.024, -0.060], "gl40": [0.03, 0.05, 0], "tz9": [0.04, 0, -0.10], "mg5": [0.034, 0.012, -0.060],
         "vx6": [0.060, -0.200, -0.060], "sr8": [0.026, 0.030, -0.080]}


def main():
    name, models, *tasks = sys.argv[sys.argv.index("--") + 1:]
    parts, materials = load(name, models)
    parts = {key: (*data[:3], np.array([materials[m].name for m in data[3]], dtype=object)) for key, data in parts.items()}
    marks = furnish(name, parts)
    for key, data in parts.items():
        q = data[0].reshape(-1, 3) * 1000
        print("PARTE", name, key, len(data[0]), "tri", q.min(0).round(), q.max(0).round())
    print("SEGNI", name, {k: [round(float(x), 4) for x in v] for k, v in marks.items()})
    out = Path(models) / "pezzi"
    out.mkdir(exist_ok=True)
    flat = {}
    for key, (P, N, UV, M) in parts.items():
        names, which = np.unique(M.astype(str), return_inverse=True)
        flat |= {f"{key}.P": P.astype("f4"), f"{key}.N": N.astype("f4"), f"{key}.UV": UV.astype("f4"),
                 f"{key}.M": which.astype("i4"), f"{key}.names": names}
    np.savez(out / f"{name}.npz", marks=json.dumps({k: [float(x) for x in v] for k, v in marks.items()}),
             plain=json.dumps(PLAIN), model=SPEC[name]["file"], **flat)


if __name__ == "__main__":
    main()
