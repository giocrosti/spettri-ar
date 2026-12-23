#!/usr/bin/env python3
"""Generate original, meter-scale first-person props as uncompressed USDZ.

The meshes are authored directly in USDA. The archive's first and only
member is its default USD layer, with the payload aligned to 64 bytes.
No external models, trademarks, textures, or third-party libraries are used.
"""
from __future__ import annotations

import argparse
from dataclasses import dataclass, field
import math
from pathlib import Path
import random
import struct
import zipfile


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "Resources" / "Weapons"
WEAPONS = ("p9", "m45", "smg9", "pdw57", "ar556", "ak762", "lx1", "lxc")
Vector = tuple[float, float, float]
Color = tuple[float, float, float]
MATERIALS: dict[str, tuple[Color, float, float, Color]] = {
    "Polymer": ((0.046, 0.057, 0.065), 0.02, 0.65, (0, 0, 0)),
    "DarkPolymer": ((0.023, 0.026, 0.029), 0.0, 0.78, (0, 0, 0)),
    "Grip": ((0.065, 0.070, 0.075), 0.0, 0.89, (0, 0, 0)),
    "Steel": ((0.19, 0.22, 0.24), 0.88, 0.34, (0, 0, 0)),
    "BlackSteel": ((0.065, 0.075, 0.085), 0.83, 0.41, (0, 0, 0)),
    "Silver": ((0.44, 0.48, 0.51), 0.94, 0.29, (0, 0, 0)),
    "Wear": ((0.29, 0.31, 0.32), 0.77, 0.58, (0, 0, 0)),
    "FDE": ((0.32, 0.25, 0.16), 0.02, 0.78, (0, 0, 0)),
    "Wood": ((0.29, 0.126, 0.045), 0.0, 0.57, (0, 0, 0)),
    "WoodGrain": ((0.19, 0.068, 0.025), 0.0, 0.67, (0, 0, 0)),
    "Smoke": ((0.10, 0.15, 0.18), 0.1, 0.34, (0, 0, 0)),
    "Brass": ((0.54, 0.32, 0.12), 0.83, 0.38, (0, 0, 0)),
    "Cyan": ((0.14, 0.65, 0.72), 0.12, 0.27, (0.12, 0.7, 0.8)),
    "Amber": ((0.72, 0.27, 0.045), 0.12, 0.3, (0.8, 0.29, 0.035)),
    "White": ((0.75, 0.77, 0.76), 0.05, 0.32, (0.09, 0.09, 0.09)),
    "Red": ((0.75, 0.03, 0.02), 0.0, 0.3, (1.0, 0.05, 0.03)),
    "Band": ((0.42, 0.66, 0.80), 0.0, 0.45, (0.05, 0.10, 0.13)),
    "Void": ((0.004, 0.005, 0.006), 0.0, 0.94, (0, 0, 0)),
}


def xyz(values: Vector) -> str:
    return "(" + ", ".join(f"{value:.6f}" for value in values) + ")"


def subtract(a: Vector, b: Vector) -> Vector:
    return tuple(x - y for x, y in zip(a, b))


def add(a: Vector, b: Vector) -> Vector:
    return tuple(x + y for x, y in zip(a, b))


def cross(a: Vector, b: Vector) -> Vector:
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2],
            a[0] * b[1] - a[1] * b[0])


def normalized(v: Vector) -> Vector:
    length = math.sqrt(sum(x * x for x in v))
    return tuple(x / length for x in v) if length > 1e-10 else (0, 1, 0)


@dataclass
class Mesh:
    name: str
    material: str
    points: list[Vector]
    faces: list[tuple[int, ...]]

    def usda(self, offset: Vector) -> str:
        points = [subtract(p, offset) for p in self.points]
        normals = [
            normalized(cross(subtract(points[f[1]], points[f[0]]),
                             subtract(points[f[2]], points[f[0]])))
            for f in self.faces
        ]
        lower = tuple(min(p[i] for p in points) for i in range(3))
        upper = tuple(max(p[i] for p in points) for i in range(3))
        counts = ", ".join(str(len(f)) for f in self.faces)
        indices = ", ".join(str(i) for f in self.faces for i in f)
        return f'''        def Mesh "{self.name}" (
            prepend apiSchemas = ["MaterialBindingAPI"]
        )
        {{
            uniform token subdivisionScheme = "none"
            uniform token orientation = "rightHanded"
            point3f[] points = [{", ".join(map(xyz, points))}]
            int[] faceVertexCounts = [{counts}]
            int[] faceVertexIndices = [{indices}]
            normal3f[] normals = [{", ".join(map(xyz, normals))}] (
                interpolation = "uniform"
            )
            float3[] extent = [{xyz(lower)}, {xyz(upper)}]
            rel material:binding = </Weapon/Materials/{self.material}>
        }}
'''


@dataclass
class Group:
    name: str
    position: Vector = (0, 0, 0)
    meshes: list[Mesh] = field(default_factory=list)

    def usda(self) -> str:
        return f'''    def Xform "{self.name}"
    {{
        double3 xformOp:translate = {xyz(self.position)}
        uniform token[] xformOpOrder = ["xformOp:translate"]
{''.join(mesh.usda(self.position) for mesh in self.meshes)}    }}
'''


class Weapon:
    def __init__(self, name: str, muzzle: Vector, magazine: Vector, trigger: Vector,
                 action: str, ejection: Vector):
        self.name = name
        self.groups = {g.name: g for g in (
            Group("Body"), Group(action), Group("Magazine", magazine),
            Group("Trigger", trigger), Group("Muzzle", muzzle), Group("Ejection", ejection),
            # Miglioramenti del negozio: l'app tiene solo quelli comprati. I due del
            # caricatore ne condividono l'origine, perche' si muovono con lui.
            Group("AddSight"), Group("AddStock"), Group("AddExtended", magazine), Group("AddQuick", magazine)
        )}
        self.action = action
        self.serial = 0
        self.random = random.Random(name)

    def mesh(self, name: str, material: str, points: list[Vector],
             faces: list[tuple[int, ...]], group: str = "Body") -> None:
        self.serial += 1
        self.groups[group].meshes.append(Mesh(f"{name}_{self.serial}", material, points, faces))

    def prism(self, name: str, profile: list[tuple[float, float]], width: float,
              material: str, bevel: float = 0.002, group: str = "Body", x: float = 0) -> None:
        """Beveled extrusion of a convex side silhouette in the Z/Y plane."""
        area = sum(z * profile[(i + 1) % len(profile)][1] - y * profile[(i + 1) % len(profile)][0]
                   for i, (z, y) in enumerate(profile))
        if area > 0:
            profile = list(reversed(profile))
        center = tuple(sum(p[i] for p in profile) / len(profile) for i in range(2))
        span = tuple(max(p[i] for p in profile) - min(p[i] for p in profile) for i in range(2))
        amount = min(bevel, width * 0.23, min(span) * 0.23)
        inward = tuple(max(0.60, 1 - amount * 2 / max(0.001, s)) for s in span)
        points: list[Vector] = []
        n = len(profile)
        for offset, factor in ((-width / 2, inward), (-width / 2 + amount, (1, 1)),
                               (width / 2 - amount, (1, 1)), (width / 2, inward)):
            for z, y in profile:
                points.append((x + offset, center[1] + (y - center[1]) * factor[1],
                               center[0] + (z - center[0]) * factor[0]))
        faces = [tuple(reversed(range(n)))]
        for ring in range(3):
            for i in range(n):
                j = (i + 1) % n
                faces.append((ring * n + i, ring * n + j, (ring + 1) * n + j, (ring + 1) * n + i))
        faces.append(tuple(3 * n + i for i in range(n)))
        self.mesh(name, material, points, faces, group)

    def box(self, name: str, center: Vector, size: Vector, material: str,
            bevel: float = 0.002, group: str = "Body") -> None:
        x, y, z = center
        w, h, length = size
        c = min(bevel, h * 0.2, length * 0.2)
        lo, hi, bottom, top = z - length / 2, z + length / 2, y - h / 2, y + h / 2
        profile = [(lo + c, bottom), (hi - c, bottom), (hi, bottom + c), (hi, top - c),
                   (hi - c, top), (lo + c, top), (lo, top - c), (lo, bottom + c)]
        self.prism(name, profile, w, material, bevel, group, x)

    def cylinder(self, name: str, center: Vector, radius: float, length: float, material: str,
                 group: str = "Body", axis: str = "z", bore: float = 0, sides: int = 20) -> None:
        """Faceted circular barrel or ring, optionally with a real open bore."""
        rings = [(-length / 2, radius * 0.91), (-length / 2 + min(length * 0.2, radius * 0.12), radius),
                 (length / 2 - min(length * 0.2, radius * 0.12), radius), (length / 2, radius * 0.91)]
        if bore:
            rings += [(length / 2, bore), (-length / 2, bore)]
        points: list[Vector] = []
        for depth, r in rings:
            for i in range(sides):
                angle = 2 * math.pi * i / sides
                a, b = math.cos(angle) * r, math.sin(angle) * r
                point = ((a, b, depth) if axis == "z" else
                         (depth, a, b) if axis == "x" else (b, depth, a))
                points.append(add(center, point))
        faces = []
        for ring in range(len(rings) if bore else len(rings) - 1):
            nxt = (ring + 1) % len(rings)
            for i in range(sides):
                j = (i + 1) % sides
                faces.append((ring * sides + i, ring * sides + j, nxt * sides + j, nxt * sides + i))
        if not bore:
            faces += [tuple(reversed(range(sides))), tuple((len(rings)-1)*sides + i for i in range(sides))]
        self.mesh(name, material, points, faces, group)

    def rail(self, start: float, end: float, y: float, width: float = 0.029) -> None:
        self.box("Rail", (0, y, (start + end) / 2), (width, 0.005, abs(end - start)), "BlackSteel")
        for index in range(max(2, round(abs(end - start) / 0.009))):
            z = start + (end - start) * index / max(1, round(abs(end - start) / 0.009) - 1)
            self.box("RailLug", (0, y + 0.004, z), (width + 0.004, 0.005, 0.004), "Steel", 0.0007)

    def sights(self, rear: float, front: float, y: float, color: str = "White") -> None:
        for side in (-1, 1):
            self.box("RearSightEar", (side * 0.011, y + 0.006, rear), (0.009, 0.016, 0.013), "BlackSteel")
            self.box("RearSightDot", (side * 0.011, y + 0.010, rear + 0.007), (0.003, 0.003, 0.001), color, 0.0003)
        self.box("FrontSight", (0, y + 0.007, front), (0.006, 0.017, 0.013), "BlackSteel")
        self.box("FrontSightDot", (0, y + 0.013, front + 0.007), (0.003, 0.003, 0.001), color, 0.0003)

    def grip(self, top_z: float, top_y: float, length: float, width: float,
             panel: str = "Grip", back_slope: float = 0.022) -> None:
        bottom_y = top_y - length
        profile = [(top_z - 0.022, top_y), (top_z + 0.026, top_y + 0.004),
                   (top_z + 0.023 + back_slope, bottom_y + 0.006),
                   (top_z + back_slope, bottom_y - 0.005), (top_z - 0.017 + back_slope, bottom_y),
                   (top_z - 0.022, top_y - 0.020)]
        self.prism("GripFrame", profile, width, "Polymer", 0.005)
        for side in (-1, 1):
            x = side * width * 0.495
            self.prism("GripPanel", [(top_z - 0.014, top_y - 0.010),
                       (top_z + 0.020, top_y - 0.010), (top_z + 0.020 + back_slope, bottom_y + 0.009),
                       (top_z - 0.005 + back_slope, bottom_y + 0.009)], 0.004, panel, 0.0018, x=x)
            for i in range(8):
                fraction = (i + 1) / 10
                self.box("GripTexture", (x + side * 0.002, top_y - length * fraction,
                         top_z + back_slope * fraction), (0.0018, 0.0025, 0.026), "DarkPolymer", 0.0004)

    def guard(self, top_z: float, bottom_y: float, width: float = 0.012, length: float = 0.048) -> None:
        # A three-sided opening around the animated trigger.
        front = top_z - length
        self.prism("TriggerGuard", [(front - 0.004, bottom_y + 0.032), (front + 0.007, bottom_y + 0.032),
                   (front + 0.006, bottom_y + 0.005), (front - 0.003, bottom_y)], width, "Polymer", 0.0015)
        self.box("GuardFloor", (0, bottom_y, (front + top_z) / 2),
                 (width, 0.008, length + 0.006), "Polymer")
        self.prism("GuardRear", [(top_z - 0.004, bottom_y), (top_z + 0.004, bottom_y),
                   (top_z + 0.011, bottom_y + 0.032), (top_z + 0.003, bottom_y + 0.032)],
                   width, "Polymer", 0.0015)
        pivot = self.groups["Trigger"].position
        z, y = pivot[2], pivot[1]
        self.prism("Trigger", [(z-0.007, y), (z+0.002, y+0.002),
                   (z+0.009, y-0.019), (z+0.002, y-0.024), (z-0.006, y-0.015)],
                   0.007, "Steel", 0.001, "Trigger")

    def red_dot(self, z: float, y: float) -> None:
        # Finestra aperta, senza vetro: una superficie trasparente davanti all'occhio costa e vela il bersaglio.
        self.box("DotBase", (0, y + 0.005, z), (0.026, 0.010, 0.036), "BlackSteel", 0.002, "AddSight")
        for side in (-1, 1):
            self.box("DotPost", (side * 0.0155, y + 0.024, z - 0.004), (0.0035, 0.031, 0.016), "BlackSteel", 0.001, "AddSight")
        self.box("DotRoof", (0, y + 0.0405, z - 0.004), (0.0345, 0.0035, 0.018), "BlackSteel", 0.001, "AddSight")
        self.cylinder("DotKnob", (0.019, y + 0.007, z + 0.004), 0.005, 0.007, "Steel", "AddSight", axis="x", sides=14)
        self.box("Dot", (0, y + 0.024, z - 0.004), (0.0022, 0.0022, 0.0022), "Red", 0.0006, "AddSight")

    def serrations(self, z: float, y: float, width: float, group: str, count: int = 7) -> None:
        for side in (-1, 1):
            for i in range(count):
                self.box("MachinedGroove", (side * width * 0.503, y, z + i * 0.006),
                         (0.0015, 0.019, 0.0025), "DarkPolymer", 0.0004, group)

    def small_hardware(self, width: float, z_values: list[float], y: float) -> None:
        for side in (-1, 1):
            for z in z_values:
                self.cylinder("Fastener", (side * width * 0.51, y, z), 0.0032, 0.002,
                              "Steel", axis="x", sides=12)

    def wear(self, width: float, z: tuple[float, float], y: tuple[float, float],
             group: str, count: int = 10) -> None:
        for side in (-1, 1):
            for _ in range(count):
                zz, yy = self.random.uniform(*z), self.random.uniform(*y)
                self.box("EdgeWear", (side * width * 0.505, yy, zz),
                         (0.0006, self.random.uniform(0.00035, 0.0010),
                          self.random.uniform(0.002, 0.008)), "Wear", 0.00012, group)

    def usda(self) -> str:
        materials = []
        for name, (color, metallic, roughness, emission) in MATERIALS.items():
            path = f"/Weapon/Materials/{name}/Preview"
            materials.append(f'''        def Material "{name}"
        {{
            token outputs:surface.connect = <{path}.outputs:surface>
            def Shader "Preview"
            {{
                uniform token info:id = "UsdPreviewSurface"
                color3f inputs:diffuseColor = {xyz(color)}
                float inputs:metallic = {metallic}
                float inputs:roughness = {roughness}
                color3f inputs:emissiveColor = {xyz(emission)}
                token outputs:surface
            }}
        }}
''')
        return f'''#usda 1.0
(
    defaultPrim = "Weapon"
    metersPerUnit = 1
    upAxis = "Y"
)

def Xform "Weapon" (
    kind = "component"
)
{{
    custom string assetId = "{self.name}"
    def Scope "Materials"
    {{
{''.join(materials)}    }}
{''.join(group.usda() for group in self.groups.values())}}}
'''


def pistol(name: str, metal: bool) -> Weapon:
    width = 0.035 if metal else 0.033
    front, rear = (-0.155, 0.061) if metal else (-0.126, 0.053)
    mag = (0, -0.120 if metal else -0.108, 0.042)
    w = Weapon(name, (0, 0.020, front - 0.003), mag, (0, -0.023, -0.009),
               "Slide", (width / 2, 0.028, -0.008))
    frame = "Steel" if metal else "Polymer"
    slide = "Silver" if metal else "BlackSteel"
    w.prism("Frame", [(front + 0.012, -0.017), (rear + 0.002, -0.023), (rear + 0.011, 0.009),
            (front + 0.012, 0.012)], width, frame, 0.003)
    w.prism("Slide", [(front, 0.006), (rear, 0.006), (rear + 0.003, 0.031),
            (rear - 0.008, 0.041), (front + 0.010, 0.041), (front, 0.032)],
            width * 0.96, slide, 0.0035, "Slide")
    w.cylinder("Barrel", (0, 0.020, front + 0.011), 0.0088, 0.026, "Steel", bore=0.0050)
    w.cylinder("MuzzleCrown", (0, 0.020, front - 0.001), 0.009, 0.004, "Silver", bore=0.0052)
    w.grip(0.018, -0.020, 0.099 if metal else 0.088, width * 0.92, "FDE" if metal else "Grip")
    w.guard(0.009, -0.057, width=0.010, length=0.048)
    w.box("MagazineBody", (0, mag[1] + 0.041, mag[2] - 0.010),
          (width * 0.66, 0.079, 0.032), "BlackSteel", 0.003, "Magazine")
    w.box("MagazineBase", mag, (width * 0.91, 0.010, 0.040), frame, 0.002, "Magazine")
    w.serrations(rear - 0.041, 0.023, width * 0.96, "Slide")
    w.box("EjectionRecess", (width * 0.485, 0.025, -0.023),
          (0.0018, 0.016, 0.035), "Void", 0.0004, "Slide")
    w.sights(rear - 0.007, front + 0.017, 0.040)
    w.small_hardware(width, [-0.025, 0.029], -0.005)
    if metal:
        w.box("ThumbLever", (width * 0.55, -0.005, 0.048), (0.004, 0.007, 0.021), "BlackSteel")
        w.box("RearTang", (0, -0.006, rear + 0.010), (width * 0.8, 0.009, 0.032), "Steel")
    else:
        w.box("AccessoryRail", (0, -0.024, -0.077), (0.024, 0.007, 0.045), "Polymer")
    w.wear(width * 0.96, (front + 0.014, front + 0.058), (0.010, 0.035), "Slide", 7)
    w.red_dot(0.018, 0.040)
    w.box("FrameWeight", (0, -0.029, front + 0.044), (width * 0.86, 0.017, 0.070), "FDE", 0.003, "AddStock")
    w.prism("GripBeaver", [(0.045, -0.018), (0.060, -0.014), (0.076, -0.030), (0.074, -0.095), (0.062, -0.095), (0.052, -0.040)],
            width * 0.80, "FDE", 0.003, "AddStock")
    w.box("LongMagazine", (0, mag[1] - 0.019, mag[2] + 0.002), (width * 0.72, 0.034, 0.034), "BlackSteel", 0.003, "AddExtended")
    w.box("LongFoot", (0, mag[1] - 0.038, mag[2] + 0.002), (width * 0.94, 0.008, 0.041), frame, 0.002, "AddExtended")
    w.box("QuickBand", (0, mag[1], mag[2]), (width * 0.98, 0.007, 0.043), "Band", 0.002, "AddQuick")
    w.box("QuickTab", (0, mag[1] + 0.002, mag[2] - 0.028), (0.012, 0.005, 0.018), "Band", 0.002, "AddQuick")
    return w


def magazine(w: Weapon, z: float, top: float, length: float, curved: float, width: float,
             material: str = "BlackSteel") -> None:
    # A tapered, forward-curving detachable box with faceted side walls.
    bottom = top - length
    w.prism("MagazineShell", [(z - 0.021, top), (z + 0.023, top),
            (z + 0.018, top - length * 0.43), (z + 0.021 - curved, bottom + 0.006),
            (z - 0.023 - curved, bottom - 0.002), (z - 0.028 - curved * 0.55, bottom + 0.030)],
            width, material, 0.004, "Magazine")
    w.box("MagazineFoot", (0, bottom, z - curved), (width * 1.13, 0.008, 0.048),
          "BlackSteel", 0.002, "Magazine")
    for side in (-1, 1):
        for i in range(4):
            fraction = (i + 1) / 5
            w.box("MagazineRib", (side * width * 0.502, top - length * fraction,
                  z - curved * fraction * fraction), (0.002, 0.0035, 0.032), "BlackSteel", 0.0005, "Magazine")


def carbine(name: str) -> Weapon:
    smg = name == "smg9"
    wood = name == "ak762"
    width = 0.051 if smg else 0.055
    front, rear = (-0.233, 0.199) if smg else (-0.361, 0.247)
    handfront = front + (0.050 if smg else 0.082)
    mag_z = -0.042 if smg else -0.063
    w = Weapon(name, (0, 0.018, front - 0.006), (0, -0.027, mag_z),
               (0, -0.031, 0.025), "Bolt", (width / 2, 0.023, -0.025))
    w.prism("Receiver", [(-0.109, -0.029), (0.097, -0.031), (0.106, 0.027),
            (0.085, 0.043), (-0.094, 0.043), (-0.113, 0.025)], width,
            "Steel" if wood else "BlackSteel", 0.0035)
    w.box("LowerReceiver", (0, -0.031, 0.014), (width * 0.85, 0.024, 0.157),
          "BlackSteel" if wood else "Polymer", 0.004)
    w.box("BoltCover", (width * 0.485, 0.017, -0.012), (0.003, 0.021, 0.069), "Void")
    w.box("Bolt", (width * 0.512, 0.017, -0.011), (0.004, 0.015, 0.045), "Silver", 0.0016, "Bolt")
    w.cylinder("ChargingHandle", (width * 0.63, 0.025, 0.035), 0.006, 0.021, "BlackSteel", "Bolt", axis="x")
    w.grip(0.058, -0.038, 0.088, 0.030, "Wood" if wood else "Grip", back_slope=0.025)
    w.guard(0.065, -0.072, width=0.012, length=0.057)
    magazine(w, mag_z, -0.032, 0.119 if smg else 0.142, 0.029 if smg else (0.070 if wood else 0.034),
             0.029 if smg else 0.033)
    if wood:
        w.prism("WoodStock", [(0.088, -0.017), (rear - 0.005, -0.060), (rear, 0.038),
                (0.204, 0.044), (0.105, 0.018)], 0.047, "Wood", 0.006)
        w.box("StockPlate", (0, -0.012, rear), (0.048, 0.091, 0.010), "BlackSteel", 0.003)
        w.prism("WoodForegrip", [(handfront, -0.017), (-0.100, -0.028), (-0.088, 0.006),
                (-0.104, 0.036), (handfront + 0.010, 0.034)], 0.058, "Wood", 0.005)
        w.cylinder("GasCover", (0, 0.040, (handfront - 0.10) / 2), 0.013, abs(handfront + 0.10), "BlackSteel")
        for side in (-1, 1):
            for i in range(4):
                w.box("WoodGrain", (side * 0.029, -0.011 + i * 0.008, (handfront - 0.10) / 2),
                      (0.001, 0.001, abs(handfront + 0.10) * 0.64), "WoodGrain", 0.0003)
        w.sights(0.033, handfront - 0.012, 0.048)
    else:
        w.cylinder("BufferTube", (0, 0.004, (0.10 + rear) / 2), 0.014, rear - 0.10, "Steel")
        w.prism("StockFrame", [(0.122, -0.009), (rear - 0.006, -0.057), (rear - 0.005, 0.031),
                (0.130, 0.031)], 0.035, "Polymer", 0.004)
        w.box("CheekRest", (0, 0.032, (rear + 0.130) / 2), (0.039, 0.013, rear - 0.13), "Grip")
        w.box("StockPad", (0, -0.014, rear), (0.041, 0.089, 0.011), "DarkPolymer", 0.003)
        w.prism("VentedHandguard", [(handfront, -0.016), (-0.106, -0.024), (-0.099, 0.034),
                (handfront + 0.010, 0.034)], 0.052 if smg else 0.058, "Polymer", 0.0045)
        for side in (-1, 1):
            for i in range(5 if smg else 8):
                w.box("Vent", (side * (0.026 if smg else 0.029) * 1.012, 0.005,
                      handfront + 0.017 + i * 0.017), (0.0016, 0.011, 0.010), "Void", 0.0006)
        w.rail(handfront + 0.009, 0.084, 0.044)
        w.sights(0.072, handfront + 0.016, 0.051)
    w.cylinder("OuterBarrel", (0, 0.018, (handfront + front) / 2), 0.011 if smg else 0.012,
               abs(front - handfront), "BlackSteel", bore=0.0045)
    w.cylinder("MuzzleSleeve", (0, 0.018, front + 0.008), 0.017, 0.025, "Steel", bore=0.007)
    w.small_hardware(width, [-0.077, 0.021, 0.072], -0.005)
    w.wear(width, (-0.085, 0.083), (0.029, 0.035), "Body", 11)
    w.red_dot(0.004, 0.044 if wood else 0.052)
    w.box("ThickPad", (0, -0.014, rear + 0.013), (0.046, 0.112, 0.020), "FDE", 0.005, "AddStock")
    # Il calcio di legno scende verso l'arma: li' il rialzo poggia solo sulla parte alta.
    w.box("CheekRiser", (0, 0.050, 0.212 if wood else (rear + 0.130) / 2 + 0.010), (0.038, 0.020, 0.062 if wood else rear - 0.145),
          "FDE", 0.005, "AddStock")
    w.prism("StockStrut", [(rear - 0.012, -0.060), (rear + 0.004, -0.060), (0.150, -0.036), (0.140, -0.028)],
            0.018, "FDE", 0.003, "AddStock")
    foot = -0.032 - (0.119 if smg else 0.142)
    lean = mag_z - (0.029 if smg else (0.070 if wood else 0.034))
    w.prism("LongMagazine", [(lean - 0.022, foot), (lean + 0.021, foot + 0.003), (lean + 0.010, foot - 0.050), (lean - 0.034, foot - 0.046)],
            0.031 if smg else 0.035, "BlackSteel", 0.004, "AddExtended")
    w.box("LongFoot", (0, foot - 0.050, lean - 0.012), (0.038, 0.008, 0.050), "Steel", 0.002, "AddExtended")
    w.box("QuickBand", (0, foot + 0.004, lean), (0.040, 0.013, 0.053), "Band", 0.002, "AddQuick")
    w.box("QuickTab", (0, foot + 0.004, lean - 0.034), (0.014, 0.006, 0.020), "Band", 0.002, "AddQuick")
    return w


def bullpup() -> Weapon:
    # Long top-mounted cassette and compact rounded rear chassis.
    w = Weapon("pdw57", (0, 0.012, -0.260), (0, 0.048, -0.012),
               (0, -0.027, -0.094), "Bolt", (0.031, 0.006, 0.020))
    w.prism("BullpupChassis", [(-0.219, -0.024), (-0.160, -0.043), (0.146, -0.035),
            (0.176, -0.012), (0.169, 0.028), (0.143, 0.043), (-0.204, 0.038)],
            0.064, "Polymer", 0.008)
    w.prism("RearShoulder", [(0.080, -0.034), (0.171, -0.047), (0.179, 0.035),
            (0.136, 0.043), (0.097, 0.017)], 0.070, "Grip", 0.006)
    w.box("ShoulderPad", (0, -0.004, 0.181), (0.064, 0.082, 0.012), "DarkPolymer", 0.004)
    w.grip(-0.072, -0.022, 0.068, 0.034, "Grip", back_slope=0.024)
    w.guard(-0.079, -0.067, width=0.016, length=0.056)
    w.box("Cassette", (0, 0.051, -0.004), (0.054, 0.025, 0.234), "Smoke", 0.005, "Magazine")
    w.box("CassetteInset", (0, 0.066, -0.007), (0.036, 0.006, 0.198), "Steel", 0.002, "Magazine")
    for i in range(12):
        w.box("CassetteAccent", (0, 0.069, -0.094 + i * 0.016), (0.024, 0.002, 0.009),
              "Brass", 0.0005, "Magazine")
    w.box("BoltWindow", (0.032, 0.001, 0.020), (0.003, 0.018, 0.041), "Void", 0.001)
    w.box("Bolt", (0.034, 0.001, 0.025), (0.003, 0.013, 0.023), "Silver", 0.001, "Bolt")
    w.box("MagazineLatch", (0, 0.047, 0.120), (0.046, 0.012, 0.024), "DarkPolymer")
    w.cylinder("Barrel", (0, 0.012, -0.228), 0.012, 0.052, "Steel", bore=0.005)
    w.cylinder("MuzzleRing", (0, 0.012, -0.252), 0.018, 0.018, "BlackSteel", bore=0.008)
    # Il caricatore sta sopra: senza un sostegno le mire resterebbero a mezz'aria mentre si ricarica.
    w.box("RearRiser", (0, 0.055, 0.127), (0.030, 0.031, 0.013), "BlackSteel")
    w.box("FrontRiser", (0, 0.053, -0.190), (0.012, 0.036, 0.014), "BlackSteel")
    w.sights(0.125, -0.190, 0.070)
    w.box("DotRiser", (0, 0.056, 0.152), (0.028, 0.030, 0.034), "BlackSteel", 0.003, "AddSight")
    w.red_dot(0.152, 0.070)
    w.box("ThickPad", (0, -0.004, 0.194), (0.066, 0.106, 0.018), "FDE", 0.005, "AddStock")
    w.prism("BullpupStrut", [(0.060, -0.040), (0.150, -0.046), (0.186, -0.056), (0.180, -0.068), (0.076, -0.058)],
            0.030, "FDE", 0.004, "AddStock")
    w.box("TallCassette", (0, 0.074, -0.007), (0.046, 0.014, 0.206), "Smoke", 0.004, "AddExtended")
    w.box("QuickBand", (0, 0.055, -0.095), (0.058, 0.036, 0.014), "Band", 0.003, "AddQuick")
    w.box("QuickTab", (-0.034, 0.055, -0.095), (0.016, 0.006, 0.012), "Band", 0.002, "AddQuick")
    w.small_hardware(0.064, [-0.185, -0.019, 0.098], -0.004)
    w.wear(0.064, (-0.188, 0.122), (0.015, 0.028), "Body", 7)
    return w


def laser(name: str) -> Weapon:
    compact = name == "lxc"
    front, rear = (-0.151, 0.057) if compact else (-0.190, 0.071)
    width = 0.052 if compact else 0.059
    accent = "Amber" if compact else "Cyan"
    mag = (0, -0.091, 0.031)
    w = Weapon(name, (0, 0.009, front - 0.005), mag, (0, -0.027, -0.020),
               "Bolt", (0.025, 0.012, -0.013))
    w.prism("AlloyHousing", [(front + 0.007, -0.029), (rear - 0.003, -0.031),
            (rear + 0.007, 0.014), (rear - 0.011, 0.037), (front + 0.018, 0.044),
            (front + 0.003, 0.016)], width, "Silver" if compact else "Steel", 0.0055)
    w.prism("UpperSpine", [(front + 0.018, 0.030), (rear - 0.015, 0.030),
            (rear - 0.020, 0.050), (front + 0.039, 0.052)], width * 0.76, "BlackSteel", 0.003)
    w.prism("LowerSkeleton", [(front + 0.021, -0.036), (rear + 0.006, -0.040),
            (rear - 0.010, -0.020), (front + 0.013, -0.019)], width * 0.73, "Polymer", 0.004)
    w.grip(0.018, -0.030, 0.071, 0.031, "Grip", back_slope=0.019)
    w.guard(0.010, -0.068, width=0.012, length=0.050)
    w.prism("PowerCell", [(0.011, -0.098), (0.058, -0.098), (0.038, -0.042), (0.008, -0.042)],
            0.028, "BlackSteel", 0.003, "Magazine")
    w.box("CellCap", mag, (0.040, 0.011, 0.044), "Silver", 0.003, "Magazine")
    for side in (-1, 1):
        w.prism("EnergyChannel", [(front + 0.030, -0.003), (0.025, -0.002),
                (0.013, 0.016), (front + 0.021, 0.014)], 0.006, "DarkPolymer", 0.002, x=side*width*0.49)
        w.box("LightRail", (side*width*0.55, 0.006, (front + 0.057)/2),
              (0.004, 0.006, abs(front + 0.048)), accent, 0.001)
        for i in range(4 if compact else 6):
            w.box("CoolingFin", (side*width*0.51, 0.023, front + 0.039 + i*0.017),
                  (0.007, 0.012, 0.004), "BlackSteel", 0.0008)
        w.box("MovingCollector", (side*width*0.50, -0.010, -0.025), (0.005, 0.009, 0.031),
              accent, 0.001, "Bolt")
    w.cylinder("OpticalEmitter", (0, 0.009, front + 0.006), 0.022 if compact else 0.025,
               0.024, "BlackSteel", bore=0.015)
    w.cylinder("LensRing", (0, 0.009, front - 0.002), 0.017, 0.005, accent, bore=0.011)
    w.cylinder("Lens", (0, 0.009, front + 0.002), 0.010, 0.003, accent)
    w.sights(rear - 0.010, front + 0.035, 0.050, accent)
    w.small_hardware(width, [-0.063, 0.035], -0.020)
    w.wear(width, (front + 0.028, 0.035), (0.025, 0.032), "Body", 6)
    w.red_dot(0.010, 0.050)
    w.box("LongCell", (0, mag[1] - 0.017, mag[2] + 0.004), (0.034, 0.028, 0.040), "BlackSteel", 0.003, "AddExtended")
    w.box("LongCellCap", (0, mag[1] - 0.033, mag[2] + 0.004), (0.041, 0.007, 0.046), accent, 0.002, "AddExtended")
    w.box("QuickBand", mag, (0.043, 0.006, 0.047), "Band", 0.002, "AddQuick")
    w.box("QuickTab", (0, mag[1] + 0.002, mag[2] - 0.030), (0.013, 0.005, 0.018), "Band", 0.002, "AddQuick")
    return w


def models() -> list[Weapon]:
    return [pistol("p9", False), pistol("m45", True), carbine("smg9"), bullpup(),
            carbine("ar556"), carbine("ak762"), laser("lx1"), laser("lxc")]


def make_usdz(path: Path, name: str, content: str) -> None:
    member = name + ".usda"
    padding = (-30 - len(member.encode("ascii"))) % 64
    if 0 < padding < 4:
        padding += 64
    info = zipfile.ZipInfo(member, date_time=(2025, 1, 1, 0, 0, 0))
    info.compress_type = zipfile.ZIP_STORED
    if padding:
        info.extra = struct.pack("<HH", 0xFFFF, padding - 4) + bytes(padding - 4)
    with zipfile.ZipFile(path, "w", allowZip64=False) as archive:
        archive.writestr(info, content.encode("ascii"))


def validate(path: Path) -> str:
    """Check packaging and root-layer metadata without requiring an OpenUSD SDK."""
    with zipfile.ZipFile(path) as archive:
        members = archive.infolist()
        if len(members) != 1 or members[0].filename != path.stem + ".usda":
            raise ValueError(f"{path}: invalid default-layer member")
        member = members[0]
        if member.compress_type != zipfile.ZIP_STORED or member.flag_bits & 1:
            raise ValueError(f"{path}: USDZ members must be stored and unencrypted")
        if archive.testzip() is not None:
            raise ValueError(f"{path}: CRC mismatch")
        with path.open("rb") as stream:
            stream.seek(member.header_offset)
            header = stream.read(30)
        signature, *_, name_length, extra_length = struct.unpack("<4s5H3I2H", header)
        if signature != b"PK\x03\x04" or (member.header_offset + 30 + name_length + extra_length) % 64:
            raise ValueError(f"{path}: unaligned member")
        layer = archive.read(member).decode("ascii")
        for token in ('#usda 1.0', 'defaultPrim = "Weapon"', 'metersPerUnit = 1',
                      'def Xform "Body"', 'def Xform "Magazine"', 'def Xform "Trigger"',
                      'def Xform "Muzzle"', 'def Xform "Ejection"', 'UsdPreviewSurface'):
            if token not in layer:
                raise ValueError(f"{path}: missing {token}")
        return layer


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=OUTPUT)
    parser.add_argument("--validate-only", action="store_true")
    options = parser.parse_args()
    options.output.mkdir(parents=True, exist_ok=True)
    if not options.validate_only:
        for weapon in models():
            make_usdz(options.output / f"{weapon.name}.usdz", weapon.name, weapon.usda())
    for name in WEAPONS:
        path = options.output / f"{name}.usdz"
        layer = validate(path)
        print(f"{path.name}: {layer.count('def Mesh')} meshes, {path.stat().st_size:,} bytes")


if __name__ == "__main__":
    main()
