"""Procedural trees for the species the CC0 downloads do not cover (spruce, pine, cypress,
palm), modelled in Blender as thousands of small leaf and needle faces. They are not shipped
as meshes: cad/track/bake_impostors.gd renders them into the billboard impostors the game
draws. Shading is painted into the materials (dark inside the crown, light at the tips)
because the bake lights them with flat ambient light only.

    ~/blender_env/bin/python cad/blender/trees.py       # -> ~/.cache/fun-racer/cc0/models/bl_*
    tools/bin/godot --path . -s cad/track/bake_impostors.gd
"""

from __future__ import annotations

import math
import random
from pathlib import Path

import bpy  # noqa: I001
from mathutils import Matrix, Vector

CACHE = Path.home() / ".cache" / "fun-racer" / "cc0" / "models"


def srgb(c):
    return tuple(((v + 0.055) / 1.055) ** 2.4 if v > 0.04045 else v / 12.92 for v in c)


class Tree:
    def __init__(self, leaf, bark):
        self.verts, self.faces, self.mats = [], [], []
        # six leaf shades, dark to light, then bark
        self.colors = [tuple(max(0.0, min(1.0, c * k)) for c in leaf) for k in (0.45, 0.62, 0.8, 0.95, 1.1, 1.28)]
        self.colors.append(bark)

    def poly(self, pts, mat):
        base = len(self.verts)
        self.verts += [tuple(p) for p in pts]
        self.faces.append(list(range(base, base + len(pts))))
        self.mats.append(max(0, min(6, mat)))

    def limb(self, a, b, r0, r1, sides=7):
        a, b = Vector(a), Vector(b)
        d = (b - a).normalized()
        u = d.orthogonal().normalized()
        v = d.cross(u)
        for k in range(sides):
            p, q = (u * math.cos(t) + v * math.sin(t) for t in (2 * math.pi * k / sides, 2 * math.pi * (k + 1) / sides))
            self.poly([a + p * r0, a + q * r0, b + q * r1, b + p * r1], 6)

    def leaf(self, at, along, length, width, shade):
        at, along = Vector(at), Vector(along).normalized()
        side = along.orthogonal().normalized()
        side.rotate(Matrix.Rotation(random.uniform(0, 6.28), 3, along))
        self.poly([at, at + along * length * 0.45 + side * width, at + along * length,
                   at + along * length * 0.45 - side * width], shade + random.choice((-1, 0, 0, 1)))

    def clump(self, centre, radius, count, size, flat=1.0):
        """Leaves scattered in a ball; shade by height inside it and distance from its centre."""
        c = Vector(centre)
        for _ in range(count):
            while True:
                p = Vector((random.uniform(-1, 1), random.uniform(-1, 1), random.uniform(-1, 1)))
                if p.length <= 1.0:
                    break
            shade = int(round(2.3 + 2.2 * p.z + 0.9 * (p.length - 0.6)))
            self.leaf(c + Vector((p.x, p.y, p.z * flat)) * radius,
                      (p.x + random.uniform(-0.5, 0.5), p.y + random.uniform(-0.5, 0.5), random.uniform(-0.6, 0.4)),
                      size * random.uniform(0.7, 1.3), size * 0.32, shade)

    def save(self, name):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        me = bpy.data.meshes.new(name)
        me.from_pydata(self.verts, [], self.faces)
        for i, c in enumerate(self.colors):
            m = bpy.data.materials.new(f"{name}_{i}")
            m.use_nodes = True
            bsdf = m.node_tree.nodes["Principled BSDF"]
            bsdf.inputs["Base Color"].default_value = (*srgb(c), 1.0)
            bsdf.inputs["Roughness"].default_value = 1.0
            m.use_backface_culling = False
            me.materials.append(m)
        me.polygons.foreach_set("material_index", self.mats)
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        out = CACHE / name
        out.mkdir(parents=True, exist_ok=True)
        bpy.ops.export_scene.gltf(filepath=str(out / f"{name}.gltf"), export_format="GLTF_SEPARATE")
        print(name, len(self.faces), "faces")


def spruce():
    t = Tree((0.17, 0.30, 0.18), (0.27, 0.20, 0.15))
    h = 14.0
    t.limb((0, 0, 0), (0, 0, h * 0.97), 0.24, 0.03)
    z = 1.1
    while z < h - 0.35:
        f = (z - 1.1) / (h - 1.1)
        reach = 3.1 * (1.0 - f) ** 0.85 + 0.25
        base = random.uniform(0, 6.28)
        n = 7
        for k in range(n):
            a = base + 6.283 * k / n + random.uniform(-0.25, 0.25)
            ln = reach * random.uniform(0.72, 1.12)
            d = Vector((math.cos(a), math.sin(a), 0))
            tip = Vector((0, 0, z)) + d * ln + Vector((0, 0, -0.30 * ln + 0.10 * ln * f))
            t.limb((0, 0, z), tip, 0.045 * (1 - f) + 0.012, 0.008, 4)
            for _ in range(int(24 + 52 * ln / 3.1)):
                s = random.uniform(0.12, 1.02)
                p = Vector((0, 0, z)).lerp(tip, s)
                side = Vector((-d.y, d.x, 0)) * random.choice((-1, 1))
                along = side * random.uniform(0.3, 1.0) + d * 0.7 + Vector((0, 0, random.uniform(-0.55, 0.05)))
                t.leaf(p, along, 0.24 + 0.38 * (1.0 - s) * min(1.0, ln), 0.12, int(round(0.8 + 3.2 * s + 1.0 * f)))
        z += 0.30 + 0.12 * (1 - f)
    t.clump((0, 0, h - 0.4), 0.45, 120, 0.22, 1.8)
    t.save("bl_spruce")


def pine():
    """A Scots / umbrella pine: a long bare trunk under a broad, clumped crown."""
    t = Tree((0.22, 0.34, 0.17), (0.38, 0.25, 0.17))
    h = 13.0
    t.limb((0, 0, 0), (0.25, 0.1, h * 0.55), 0.28, 0.19)
    t.limb((0.25, 0.1, h * 0.55), (0.1, 0.0, h * 0.86), 0.19, 0.08)
    for _ in range(17):
        z = random.uniform(0.52, 0.88) * h
        a = random.uniform(0, 6.28)
        r = random.uniform(0.8, 3.6) * (1.15 - 0.6 * max(0.0, z / h - 0.7))
        end = Vector((math.cos(a) * r, math.sin(a) * r, z + random.uniform(0.3, 1.4)))
        t.limb((0.15, 0.05, z - 0.6), end, 0.08, 0.02, 5)
        t.clump(end, random.uniform(0.9, 1.45), 330, 0.30, 0.55)
    t.clump((0.1, 0, h * 0.93), 1.5, 450, 0.30, 0.55)
    t.save("bl_pine")


def cypress():
    t = Tree((0.14, 0.27, 0.15), (0.30, 0.23, 0.17))
    h = 12.0
    t.limb((0, 0, 0), (0, 0, h * 0.8), 0.16, 0.05)
    for i in range(46):
        f = i / 45.0
        r = 1.15 * math.sin(math.pi * (0.10 + 0.86 * f)) ** 0.8 * (1.0 - 0.35 * f)
        t.clump((random.uniform(-0.12, 0.12), random.uniform(-0.12, 0.12), 0.7 + f * (h - 1.0)),
                max(r, 0.18), int(70 + 160 * r), 0.24, 1.3)
    t.save("bl_cypress")


def palm():
    t = Tree((0.24, 0.40, 0.16), (0.45, 0.35, 0.24))
    h = 11.0
    pts = [Vector((0.9 * (i / 10.0) ** 2, 0, h * 0.85 * i / 10.0)) for i in range(11)]
    for i in range(10):
        t.limb(pts[i], pts[i + 1], 0.27 - 0.013 * i, 0.24 - 0.013 * i, 9)
        t.limb(pts[i + 1] - Vector((0, 0, 0.06)), pts[i + 1], 0.29 - 0.013 * i, 0.25 - 0.013 * i, 9)
    top = pts[-1]
    for k in range(17):
        a = 6.283 * k / 17 + random.uniform(-0.15, 0.15)
        lift = random.uniform(0.15, 1.15)
        d = Vector((math.cos(a), math.sin(a), 0))
        spine = [top + d * (3.9 * s) + Vector((0, 0, 3.4 * lift * s - 3.5 * s * s)) for s in (i / 12.0 for i in range(13))]
        for i in range(12):
            t.limb(spine[i], spine[i + 1], 0.045 * (1 - i / 13), 0.045 * (1 - (i + 1) / 13), 4)
            for j in range(5):
                p = spine[i].lerp(spine[i + 1], j / 5)
                for side in (-1, 1):
                    along = Vector((-d.y, d.x, 0)) * side + d * 0.7 + Vector((0, 0, -0.45))
                    t.leaf(p, along, 0.95 * (1.0 - 0.55 * abs(i / 12 - 0.4)), 0.075, int(round(1.5 + 3.0 * lift)))
    t.clump(top, 0.5, 160, 0.35)
    t.save("bl_palm")


if __name__ == "__main__":
    random.seed(7)
    spruce()
    pine()
    cypress()
    palm()
