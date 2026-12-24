"""Le immagini delle armi, disegnate dagli stessi file che carica il gioco. Si esegue dentro Blender:

    blender -b --factory-startup -P Scripts/draw_weapons.py -- <arma|icone> <cartella modelli> [arte | vista <cartella> [vernice] | vernici <cartella> [nomi]]

`arte` scrive Resources/WeaponArt; `vista` prova l'arma in mano, di fianco e in prima persona; `vernici`
disegna l'arma con le texture composte da paint_maps.py --prova in quella cartella.
"""
import math
import struct
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[1]
WEAPONS = ROOT / "Resources" / "Weapons"
ART = ROOT / "Resources" / "WeaponArt"
ADDED = {"AddSight": "sight", "AddStock": "stock", "AddExtended": "extendedMagazine", "AddQuick": "quickMagazine"}
LONG = ("smg9", "pdw57", "ar556", "ak762", "lxc", "sg12", "gl40", "tz9", "mg5", "vx6", "sr8")
PAINTS = ("black", "sand", "forest", "snow", "blood", "ecto", "phosphor", "gold")
BACK = np.array([[1., 0, 0], [0, 0, -1], [0, 1, 0]])   # dal gioco a Blender


def simple(name, color, metal=0.0, rough=0.6, glow=0.0, alpha=1.0):
    material = bpy.data.materials.get(name)
    if material: return material
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    shader = next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Metallic"].default_value = metal
    shader.inputs["Roughness"].default_value = rough
    shader.inputs["Alpha"].default_value = alpha
    if glow:
        shader.inputs["Emission Color"].default_value = (*color, 1)
        shader.inputs["Emission Strength"].default_value = glow
    return material


def studio(samples, strength=1.0):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.render.film_transparent = True
    scene.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.new("studio")
    scene.world = world
    world.use_nodes = True
    tree = world.node_tree
    image = tree.nodes.new("ShaderNodeTexEnvironment")
    folder = Path(bpy.utils.resource_path("LOCAL")) / "datafiles" / "studiolights" / "world"
    image.image = bpy.data.images.load(str(folder / "studio.exr"))
    back = next(n for n in tree.nodes if n.type == "BACKGROUND")
    back.inputs[1].default_value = strength
    tree.links.new(image.outputs[0], back.inputs[0])
    return scene


def lamp(at, size, power, color=(1, 1, 1)):
    data = bpy.data.lights.new("lamp", "AREA")
    data.size, data.energy, data.color = size, power, color
    item = bpy.data.objects.new("lamp", data)
    item.location = at
    item.rotation_euler = (-Vector(at)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(item)


def shoot(path, size, matrix, ortho=None, fov=None):
    scene = bpy.context.scene
    data = bpy.data.cameras.new("camera")
    item = bpy.data.objects.new("camera", data)
    scene.collection.objects.link(item)
    data.clip_start = 0.005
    if ortho: data.type, data.ortho_scale = "ORTHO", ortho
    else: data.angle = fov
    item.matrix_world = matrix
    scene.camera = item
    scene.render.resolution_x, scene.render.resolution_y = size
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


def side_camera(center, side=-1, turn=0.0, lift=0.0, distance=2.0):
    """Di fianco: -1 dal lato sinistro. Angoli in gradi, distanza in metri."""
    a, b = math.radians(turn), math.radians(lift)
    away = Vector((side * math.cos(a) * math.cos(b), math.sin(a) * math.cos(b), math.sin(b)))
    matrix = away.to_track_quat("Z", "Y").to_matrix().to_4x4()
    matrix.translation = Vector(BACK @ np.array(center)) + away * distance
    return matrix


# --- Prova in prima persona ----------------------------------------------------------------------

def hand(shape, left, pose):
    raw = (WEAPONS / "hand.bin").read_bytes()
    vertices, indices, parts, shapes = struct.unpack_from("<4I", raw)
    faces = np.frombuffer(raw, "<u4", indices, 16 + parts * 8).reshape(-1, 3)
    data = np.frombuffer(raw, "<f4", vertices * 6, 16 + parts * 8 + indices * 4 + vertices * 24 * shape).reshape(-1, 6)
    points = data[:, :3].astype(float).copy()
    if left:
        points[:, 0] *= -1
        faces = faces[:, [0, 2, 1]]
    points = points @ pose[:3, :3].T + pose[:3, 3]
    mesh = bpy.data.meshes.new("hand")
    mesh.from_pydata((points @ BACK.T).tolist(), [], faces.tolist())
    mesh.polygons.foreach_set("use_smooth", np.ones(len(faces), bool))
    mesh.materials.append(simple("glove", (0.05, 0.047, 0.045), 0, 0.72))
    item = bpy.data.objects.new("hand", mesh)
    bpy.context.scene.collection.objects.link(item)


def summon(name):
    """Carica l'arma dal file del gioco: se qui si vede bene, il file e' sano."""
    before = set(bpy.data.objects)
    bpy.ops.wm.usd_import(filepath=str(WEAPONS / f"{name}.usdz"), import_textures_mode="IMPORT_PACK")
    fresh = [o for o in bpy.data.objects if o not in before]
    groups = {}
    for item in fresh:
        if item.type != "MESH": continue
        top = item
        while top.parent and top.parent.name.split(".")[0] != "Weapon": top = top.parent
        key = top.name.split(".")[0]
        if key == item.name.split(".")[0]: key = key.split("_")[0]
        groups.setdefault(key, []).append(item)
    marks = {o.name.split(".")[0]: np.linalg.inv(BACK) @ np.array(o.matrix_world.translation) for o in fresh if o.type == "EMPTY"}
    for material in bpy.data.materials:
        if material.name.startswith("AddGlass") and hasattr(material, "surface_render_method"): material.surface_render_method = "BLENDED"
    return groups, marks


def corners(items):
    return np.array([item.matrix_world @ v.co for item in items for v in item.data.vertices])


def framed(points, size, margin, **angles):
    """Inquadratura che contiene tutti i punti, qualunque sia la forma del quadro."""
    camera = side_camera((0, 0, 0), **angles)
    turn = np.array(camera.to_3x3())
    flat = points @ turn
    low, high = flat.min(0), flat.max(0)
    middle = turn @ ((low + high) / 2)
    camera.translation = Vector(middle) + camera.to_3x3() @ Vector((0, 0, 2.0))
    ortho = max(high[0] - low[0], (high[1] - low[1]) * size[0] / size[1]) * margin
    return camera, ortho


def show_only(groups, visible, ghost=()):
    for key, items in groups.items():
        for item in items:
            item.hide_render = key not in visible and key not in ghost
            item.is_holdout = key in ghost


def bench():
    """Luce da vetrina: larga dall'alto, taglio freddo da dietro, riempimento caldo."""
    scene = studio(32, 1.9)
    lamp((-1.2, 0.5, 1.4), 1.0, 46)
    lamp((-0.7, -1.3, 0.5), 0.5, 22, (1, 0.90, 0.78))
    lamp((0.9, 0.8, 0.9), 0.4, 44, (0.72, 0.86, 1))
    return scene


def dress(name, folder, paint):
    """Mette sull'arma le texture verniciate al posto delle sue."""
    for material in bpy.data.materials:
        skin = material.name.split(".")[0]
        if not (folder / f"{name}_{skin}_{paint}_base.jpg").exists(): continue
        tree = material.node_tree
        shader = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
        for key, slot in (("base", "Base Color"), ("rough", "Roughness"), ("metal", "Metallic"), ("glow", "Emission Color")):
            path, socket = folder / f"{name}_{skin}_{paint}_{key}.jpg", shader.inputs[slot]
            node = tree.nodes.get(f"paint.{key}")
            if not path.exists():
                if node: tree.nodes.remove(node); shader.inputs["Emission Strength"].default_value = 0
                continue
            if not node:
                node = tree.nodes.new("ShaderNodeTexImage")
                node.name = f"paint.{key}"
            node.image = bpy.data.images.load(str(path))
            node.image.colorspace_settings.name = "sRGB" if key in ("base", "glow") else "Non-Color"
            tree.links.new(node.outputs[0], socket)
            if key == "glow": shader.inputs["Emission Strength"].default_value = 1.4


def painted(name, folder, paints):
    groups, camera, ortho, size = showcase(name)
    show_only(groups, [k for k in groups if k not in ADDED])
    for paint in paints:
        dress(name, folder, paint)
        shoot(folder / f"{name}_{paint}.png", size, camera, ortho=ortho)


def showcase(name):
    size = (840, 420)
    groups, _ = summon(name)
    if name in ("lx1", "lxc"):
        for item in groups.pop("AddStock", []): bpy.data.objects.remove(item, do_unlink=True)
    bench()
    camera, ortho = framed(np.concatenate([corners(i) for i in groups.values()]), size, 1.05, turn=16, lift=9)
    return groups, camera, ortho, size


def art(name):
    groups, camera, ortho, size = showcase(name)
    base = [k for k in groups if k not in ADDED]
    show_only(groups, base)
    shoot(ART / f"{name}.png", size, camera, ortho=ortho)
    for node, part in ADDED.items():
        if node not in groups: continue
        show_only(groups, [node], base)
        shoot(ART / f"{name}_{part}.png", size, camera, ortho=ortho)


def icons(models):
    size = (200, 200)
    bench()
    for part, name, keys, angles in (("sight", "ar556", ["AddSight"], dict(turn=-52, lift=16)), ("stock", "ar556", ["AddStock"], dict(turn=-38, lift=14)),
                                     ("extendedMagazine", "ak762", ["Magazine", "AddExtended"], dict(turn=20, lift=10)),
                                     ("quickMagazine", "ar556", ["Magazine", "AddQuick"], dict(turn=20, lift=10))):
        groups, _ = summon(name)
        show_only(groups, keys)
        camera, ortho = framed(np.concatenate([corners(groups[k]) for k in keys]), size, 1.12, **angles)
        shoot(ART / f"part_{part}.png", size, camera, ortho=ortho)
        for items in groups.values():
            for item in items: bpy.data.objects.remove(item, do_unlink=True)
    # Le cartucce vere, dal modello della pistola calibro 45.
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(Path(models) / "colt_government_model_1911_pre-series_70.glb"))
    fresh = [o for o in bpy.data.objects if o not in before]
    rounds = [o for o in fresh if o.type == "MESH" and o.name.startswith("Object_5")]
    for item in fresh:
        if item.type == "MESH" and item not in rounds: item.hide_render = True
    points = corners(rounds)
    print("CARTUCCE", [(o.name, corners([o]).min(0).round(2), corners([o]).max(0).round(2)) for o in rounds])
    camera, ortho = framed(points, size, 1.12, turn=52, lift=24)
    camera.translation += camera.to_3x3() @ Vector((0, 0, 30))
    bpy.context.scene.world.node_tree.nodes["Background"].inputs[1].default_value = 2.2
    shoot(ART / "part_rounds.png", size, camera, ortho=ortho)


def preview(name, folder, paint=None):
    sys.path.insert(0, str(ROOT))
    from Scripts import generate_hands as hands
    long, spots = name in LONG, hands.PLACES[name]
    groups, marks = summon(name)
    if paint: dress(name, folder, paint)
    print("SEGNI", name, {k: v.round(4).tolist() for k, v in marks.items() if k in ("Sight", "RedDot", "Muzzle")})
    show_only(groups, [k for k in groups if k not in ADDED])
    hand(0, False, hands.place(False, *spots["right"]))
    if "support" in spots: hand(2, True, hands.place(True, *spots["support"]))
    studio(10, 2.2)
    wide = 0.95 if long else 0.40
    held = [o for o in bpy.data.objects if o.name.startswith("hand")]
    shoot(folder / f"{name}_1.png", (900, 480), side_camera((0, -0.03, -0.05), -1), ortho=wide)
    shoot(folder / f"{name}_2.png", (900, 480), side_camera((0, -0.03, -0.05), 1), ortho=wide)
    base = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
    def eye(index, pose): shoot(folder / f"{name}_{index}.png", (900, 415), base @ pose.inverted(), fov=math.radians(66))
    hip = (0.085, -0.080, -0.27) if name == "pdw57" else (0.084, -0.070, -0.30) if long else (0.070, -0.050, -0.33)
    if name == "vx6": hip = (0.150, -0.030, -0.47)
    turn = Matrix.Rotation(0.035 if name == "vx6" else 0.087 if long else 0.122, 4, "Y") @ Matrix.Rotation(0.14 if name == "vx6" else 0.026, 4, "X")
    far = -0.43 if long else -0.36
    eye(3, Matrix.Translation(hip) @ turn)
    eye(4, Matrix.Translation((0.100, -0.020, -0.45)) @ turn if name == "vx6" else Matrix.Translation((0, -marks["Sight"][1], far)))
    show_only(groups, list(groups))
    for item in held: item.hide_render = True
    hand(1, True, hands.place(True, *spots["magazine"]))
    shoot(folder / f"{name}_5.png", (900, 480), side_camera((0, -0.05, -0.05), -1, 25, 10), ortho=wide)
    eye(6, Matrix.Translation((0, -marks["RedDot"][1], far)))


def tidy(pattern):
    """Colore azzerato dove non c'e' niente: i file pesano un decimo."""
    for path in ART.glob(pattern):
        image = bpy.data.images.load(str(path))
        pixels = np.array(image.pixels[:]).reshape(-1, 4)
        pixels[pixels[:, 3] < 0.004] = 0
        image.pixels[:] = pixels.ravel()
        image.save()
        bpy.data.images.remove(image)


def main():
    name, models, task, *rest = sys.argv[sys.argv.index("--") + 1:]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if name == "icone":
        icons(models)
        tidy("part_*.png")
    elif task == "arte":
        art(name)
        tidy(f"{name}*.png")
    elif task == "vernici": painted(name, Path(rest[0]), rest[1:] or PAINTS)
    else: preview(name, Path(rest[0]), *rest[1:])


if __name__ == "__main__":
    main()
