"""Rocks and grass tussocks for the roadside of rally stages (scripts/track/stage_roadside.gd),
modelled in Blender. Both are about 1 m across with their base at the origin; the game scales
and colours each instance. Vertex data only, no textures.

    ~/blender_env/bin/python cad/blender/stage_props.py   # -> assets/tracks/_shared/stage/*.glb
"""

from __future__ import annotations

import math
import random
from pathlib import Path

import bpy  # noqa: I001
import bmesh
from mathutils import Vector, noise

OUT = Path(__file__).resolve().parents[2] / "assets" / "tracks" / "_shared" / "stage"


def save(name, me):
    for o in list(bpy.context.scene.collection.objects):
        bpy.data.objects.remove(o)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    OUT.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(OUT / f"{name}.glb"), export_format="GLB")
    me.calc_loop_triangles()
    print(name, len(me.loop_triangles), "triangles")


def rock(name, seed, squash):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=2, radius=0.5)
    for v in bm.verts:
        n = v.co.normalized()
        k = 1.0 + 0.55 * noise.noise(n * 1.6 + Vector((seed, 0, 0))) + 0.25 * noise.noise(n * 4.0 + Vector((0, seed, 0)))
        v.co = Vector((v.co.x * k, v.co.y * k, max(v.co.z * k * squash + 0.18, -0.05)))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    save(name, me)


def tussock(name, seed, blades):
    random.seed(seed)
    verts, faces = [], []
    for _ in range(blades):
        a = random.uniform(0, 6.283)
        r = random.uniform(0.0, 0.36)
        base = Vector((math.cos(a) * r, math.sin(a) * r, 0.0))
        lean = Vector((math.cos(a), math.sin(a), 0)) * random.uniform(0.1, 0.45)
        h = random.uniform(0.55, 1.0)
        side = Vector((-math.sin(a), math.cos(a), 0)) * random.uniform(0.030, 0.055)
        mid = base + lean * 0.4 + Vector((0, 0, h * 0.65))
        tip = base + lean + Vector((0, 0, h * random.uniform(0.8, 1.0)))
        i = len(verts)
        verts += [base - side, base + side, mid + side * 0.6, mid - side * 0.6, tip]
        faces += [(i, i + 1, i + 2, i + 3), (i + 3, i + 2, i + 4)]
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], faces)
    save(name, me)


rock("rock_a", 3.0, 0.62)
rock("rock_b", 11.0, 0.85)
tussock("tussock", 5, 26)
