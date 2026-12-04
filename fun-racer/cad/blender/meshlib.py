"""Mesh helpers for the vehicle models built with Blender (bpy), for shapes build123d only
does with hard edges: smooth lofted bodywork, bent tubes, a rider remeshed into one suit,
a helmet. Run the generators with a Python that has ``bpy``:

    ~/blender_env/bin/python cad/blender/moto.py      # -> assets/car/moto/*.glb

Everything is modelled in the CAD frame of cad/body (x = backward, y = right, z = up) and
written with cad/body/glb_writer.py, so node and material names are the same as before.
"""

from __future__ import annotations

import math
import sys
from pathlib import Path
from unittest.mock import MagicMock

import bpy  # noqa: I001  (must come first: it makes bmesh and mathutils importable)
import bmesh
import numpy as np
from mathutils import Matrix, Vector

REPO = Path(__file__).resolve().parents[2]
# glb_writer imports build123d for its tessellator, which is not needed (or installed) here.
for _name in ("build123d", "OCP", "OCP.BRep", "OCP.BRepLib", "OCP.BRepMesh", "OCP.TopAbs",
              "OCP.TopLoc", "OCP.BRepTools", "OCP.IMeshTools"):
    sys.modules.setdefault(_name, MagicMock())
sys.path.insert(0, str(REPO / "cad" / "body"))
from glb_writer import Material, MeshGroup, write_glb  # noqa: E402

CREASE = math.radians(38.0)     # edges sharper than this stay hard


class Part:
    """A bmesh plus the material name of every face."""

    def __init__(self, material: str):
        self.bm = bmesh.new()
        self.names = [material]
        self.layer = self.bm.faces.layers.int.new("mat")
        self.smooth_angle = CREASE

    def face(self, verts, mat: int = 0):
        try:
            f = self.bm.faces.new(verts)
        except ValueError:      # a repeated face of a degenerate ring
            return None
        f[self.layer] = mat
        return f

    def index(self, material: str) -> int:
        if material not in self.names:
            self.names.append(material)
        return self.names.index(material)

    def paint(self, material: str, inside, cuts=()):
        """Faces whose centre passes ``inside(Vector)`` take ``material``. ``cuts`` are
        (point, normal) planes sliced into the mesh first, so the colour edge is straight."""
        for co, no in cuts:
            geom = list(self.bm.verts) + list(self.bm.edges) + list(self.bm.faces)
            bmesh.ops.bisect_plane(self.bm, geom=geom, plane_co=co, plane_no=no, dist=1e-6)
        k = self.index(material)
        self.bm.faces.ensure_lookup_table()
        for f in self.bm.faces:
            if inside(f.calc_center_median()):
                f[self.layer] = k
        return self


# --------------------------------------------------------------------------- primitives
def catmull(rows: np.ndarray, steps: int) -> np.ndarray:
    """Catmull-Rom through ``rows`` (n, k), ``steps`` pieces per segment."""
    p = np.vstack([2 * rows[0] - rows[1], rows, 2 * rows[-1] - rows[-2]])
    out = []
    for i in range(1, len(p) - 2):
        for t in np.linspace(0.0, 1.0, steps, endpoint=False):
            t2, t3 = t * t, t * t * t
            out.append(0.5 * (2 * p[i] + (-p[i - 1] + p[i + 1]) * t
                              + (2 * p[i - 1] - 5 * p[i] + 4 * p[i + 1] - p[i + 2]) * t2
                              + (-p[i - 1] + 3 * p[i] - 3 * p[i + 1] + p[i + 2]) * t3))
    out.append(rows[-1])
    return np.array(out)


def rings_to_part(material: str, rings: list[np.ndarray], caps: bool = True, closed: bool = True) -> Part:
    part = Part(material)
    vr = [[part.bm.verts.new(Vector(p)) for p in r] for r in rings]
    n = len(vr[0])
    for a, b in zip(vr[:-1], vr[1:]):
        for k in range(n if closed else n - 1):
            j = (k + 1) % n
            part.face([a[k], a[j], b[j], b[k]])
    if caps and closed:
        part.face(list(reversed(vr[0])))
        part.face(vr[-1])
    bmesh.ops.remove_doubles(part.bm, verts=part.bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(part.bm, faces=part.bm.faces)
    return part


def loft(material: str, sections, segments: int = 36, steps: int = 5, y_center: float = 0.0) -> Part:
    """A smooth body through superellipse cross-sections
    (x, width, z_bottom, z_top, exponent_top, exponent_bottom, top_width / width)."""
    rows = catmull(np.array(sections, dtype=float), steps)
    rings = []
    for x, w, z0, z1, nt, nb, taper in rows:
        zc, h = 0.5 * (z0 + z1), max(0.5 * (z1 - z0), 1e-4)
        ring = []
        for k in range(segments):
            a = 2.0 * math.pi * k / segments
            c, s = math.cos(a), math.sin(a)
            e = nt if s >= 0 else nb
            y = math.copysign(abs(c) ** (2.0 / e), c)
            z = math.copysign(abs(s) ** (2.0 / e), s)
            squeeze = 1.0 + (taper - 1.0) * 0.5 * (z + 1.0)
            ring.append((x, y_center + 0.5 * max(w, 1e-4) * y * squeeze, zc + h * z))
        rings.append(np.array(ring))
    return rings_to_part(material, rings)


def tube(material: str, points, radii, segments: int = 14, steps: int = 6, smooth: bool = True,
         flat: float = 1.0, round_ends: bool = True) -> Part:
    """A tube along ``points`` (bent smoothly when ``smooth``), ``radii`` one value or one
    per point; ``flat`` squashes the section along its second axis."""
    pts = np.array(points, dtype=float)
    r = np.broadcast_to(np.array(radii, dtype=float), (len(pts),))
    rows = np.column_stack([pts, r])
    if smooth and len(rows) > 2:
        rows = catmull(rows, steps)
    elif len(rows) == 2:
        rows = np.array([rows[0] + (rows[1] - rows[0]) * t for t in np.linspace(0, 1, 3)])
    path, rad = rows[:, :3], rows[:, 3]
    tang = np.gradient(path, axis=0)
    tang /= np.linalg.norm(tang, axis=1)[:, None]
    ref = np.array([0.0, 1.0, 0.0]) if abs(tang[0][1]) < 0.9 else np.array([1.0, 0.0, 0.0])
    u = np.cross(tang[0], ref)
    u /= np.linalg.norm(u)
    frames = []
    for t in tang:
        u = u - t * np.dot(u, t)
        u /= np.linalg.norm(u)
        frames.append((u.copy(), np.cross(t, u)))

    def ring(i, centre, radius):
        a = np.linspace(0, 2 * math.pi, segments, endpoint=False)
        return centre + radius * (np.cos(a)[:, None] * frames[i][0] + flat * np.sin(a)[:, None] * frames[i][1])

    rings = [ring(i, path[i], rad[i]) for i in range(len(path))]
    if round_ends:
        for end, sign in ((0, -1.0), (len(path) - 1, 1.0)):
            extra = [ring(end, path[end] + sign * tang[end] * rad[end] * math.sin(a) * 0.8,
                          rad[end] * math.cos(a)) for a in (0.6, 1.1, 1.45)]
            rings = extra[::-1] + rings if end == 0 else rings + extra
    return rings_to_part(material, rings)


def ellipsoid(material: str, centre, rx, ry, rz, tilt: float = 0.0, segments: int = 24) -> Part:
    part = Part(material)
    bmesh.ops.create_uvsphere(part.bm, u_segments=segments, v_segments=max(8, segments * 2 // 3), radius=1.0)
    m = Matrix.Translation(Vector(centre)) @ Matrix.Rotation(math.radians(tilt), 4, "Y") @ \
        Matrix.Diagonal((rx, ry, rz, 1.0))
    bmesh.ops.transform(part.bm, matrix=m, verts=part.bm.verts)
    return part


def rbox(material: str, centre, size, bevel: float = 0.012, tilt: float = 0.0, segments: int = 3) -> Part:
    """A box with rounded edges."""
    part = Part(material)
    bmesh.ops.create_cube(part.bm, size=1.0)
    bmesh.ops.scale(part.bm, vec=Vector(size), verts=part.bm.verts)
    width = min(bevel, 0.45 * min(size))
    if width > 0:
        bmesh.ops.bevel(part.bm, geom=list(part.bm.edges), offset=width, segments=segments,
                        profile=0.5, affect="EDGES")
    m = Matrix.Translation(Vector(centre)) @ Matrix.Rotation(math.radians(tilt), 4, "Y")
    bmesh.ops.transform(part.bm, matrix=m, verts=part.bm.verts)
    part.smooth_angle = math.radians(50)
    return part


def prism(material: str, outline_xz, y0: float, y1: float, bevel: float = 0.006) -> Part:
    """A side-view outline (x, z) extruded from y0 to y1, edges rounded."""
    part = Part(material)
    a = [part.bm.verts.new((x, y0, z)) for x, z in outline_xz]
    b = [part.bm.verts.new((x, y1, z)) for x, z in outline_xz]
    part.face(a)
    part.face(list(reversed(b)))
    for i in range(len(a)):
        j = (i + 1) % len(a)
        part.face([a[i], b[i], b[j], a[j]])
    bmesh.ops.recalc_face_normals(part.bm, faces=part.bm.faces)
    if bevel > 0:
        bmesh.ops.bevel(part.bm, geom=list(part.bm.edges), offset=bevel, segments=2, profile=0.5,
                        affect="EDGES", clamp_overlap=True)
    return part


def disc(material: str, centre, r_out: float, r_in: float, thick: float, holes: int = 0,
         segments: int = 40) -> Part:
    """A flat ring in the x-z plane (axle along y); ``holes`` drills it like a brake disc."""
    cx, cy, cz = centre
    radii = [r_in, r_in + 0.3 * (r_out - r_in), r_in + 0.7 * (r_out - r_in), r_out]
    n = max(segments, holes * 3)
    part = Part(material)
    sides = []
    for side in (-0.5, 0.5):
        sides.append([[part.bm.verts.new((cx + r * math.cos(2 * math.pi * k / n), cy + side * thick,
                                          cz + r * math.sin(2 * math.pi * k / n))) for k in range(n)]
                      for r in radii])
    for s in sides:
        for i in range(len(radii) - 1):
            for k in range(n):
                if holes and i == 1 and k % 3 == 0:
                    continue
                j = (k + 1) % n
                part.face([s[i][k], s[i][j], s[i + 1][j], s[i + 1][k]])
    for i in (0, len(radii) - 1):
        for k in range(n):
            j = (k + 1) % n
            part.face([sides[0][i][k], sides[0][i][j], sides[1][i][j], sides[1][i][k]])
    bmesh.ops.recalc_face_normals(part.bm, faces=part.bm.faces)
    return part


def sheet(material: str, rows: list[list[tuple]], thickness: float, steps: int = 5) -> Part:
    """A thin curved panel through a grid of control points (rows x columns)."""
    grid = np.array(rows, dtype=float)
    grid = np.stack([catmull(grid[:, j], steps) for j in range(grid.shape[1])], axis=1)
    grid = np.stack([catmull(grid[i], steps) for i in range(grid.shape[0])], axis=0)
    du, dv = np.gradient(grid, axis=0), np.gradient(grid, axis=1)
    n = np.cross(du, dv)
    n /= np.maximum(np.linalg.norm(n, axis=2)[..., None], 1e-9)
    part = Part(material)
    layers = [[[part.bm.verts.new(Vector(grid[i, j] + s * thickness * n[i, j])) for j in range(grid.shape[1])]
               for i in range(grid.shape[0])] for s in (-0.5, 0.5)]
    ni, nj = grid.shape[:2]
    for layer in layers:
        for i in range(ni - 1):
            for j in range(nj - 1):
                part.face([layer[i][j], layer[i + 1][j], layer[i + 1][j + 1], layer[i][j + 1]])
    edge = [(i, 0) for i in range(ni)] + [(ni - 1, j) for j in range(1, nj)] + \
           [(i, nj - 1) for i in range(ni - 2, -1, -1)] + [(0, j) for j in range(nj - 2, 0, -1)]
    for k in range(len(edge)):
        a, b = edge[k], edge[(k + 1) % len(edge)]
        part.face([layers[0][a[0]][a[1]], layers[0][b[0]][b[1]], layers[1][b[0]][b[1]], layers[1][a[0]][a[1]]])
    bmesh.ops.recalc_face_normals(part.bm, faces=part.bm.faces)
    return part


def _object(part: Part, name: str):
    me = bpy.data.meshes.new(name)
    part.bm.to_mesh(me)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def skin(material: str, parts: list[Part], voxel: float = 0.009, smooth: int = 12,
         triangles: int = 5000) -> Part:
    """The union of overlapping closed parts remeshed into one soft surface (leathers,
    overalls, gloves, boots), thinned to about ``triangles``."""
    whole = Part(material)
    for p in parts:
        tmp = _object(p, "tmp")
        whole.bm.from_mesh(tmp.data)
        bpy.data.objects.remove(tmp)
    ob = _object(whole, "skin")
    rm = ob.modifiers.new("remesh", "REMESH")
    rm.mode, rm.voxel_size = "VOXEL", voxel
    sm = ob.modifiers.new("smooth", "SMOOTH")
    sm.iterations, sm.factor = smooth, 0.6
    dg = bpy.context.evaluated_depsgraph_get()
    count = len(ob.evaluated_get(dg).to_mesh().polygons) * 2
    dec = ob.modifiers.new("decimate", "DECIMATE")
    dec.ratio = min(1.0, triangles / max(count, 1))
    dg = bpy.context.evaluated_depsgraph_get()
    out = Part(material)
    out.bm.from_mesh(bpy.data.meshes.new_from_object(ob.evaluated_get(dg)))
    out.layer = out.bm.faces.layers.int.get("mat") or out.bm.faces.layers.int.new("mat")
    for f in out.bm.faces:
        f[out.layer] = 0
    out.smooth_angle = math.radians(75)
    bpy.data.objects.remove(ob)
    return out


def mirrored(make):
    """[make(-1), make(+1)] flattened."""
    out = []
    for s in (-1, 1):
        r = make(s)
        out += r if isinstance(r, list) else [r]
    return out


# --------------------------------------------------------------------------- export
def export(path: Path, parts: list[Part], materials: dict, root: str, order=None) -> int:
    """One mesh node per material (in ``order`` / the order of ``materials``), as before."""
    soup = {name: [] for name in materials}
    for part in parts:
        bm = part.bm
        bm.normal_update()
        for f in bm.faces:
            f.smooth = True
        for e in bm.edges:
            e.smooth = len(e.link_faces) != 2 or e.calc_face_angle(0.0) < part.smooth_angle
        me = bpy.data.meshes.new("out")
        bm.to_mesh(me)
        me.calc_loop_triangles()
        normals = np.array([c.vector[:] for c in me.corner_normals])
        coords = np.array([v.co[:] for v in me.vertices])
        mat = np.array([d.value for d in me.attributes["mat"].data])
        for lt in me.loop_triangles:
            name = part.names[mat[lt.polygon_index]]
            soup[name].append((coords[list(lt.vertices)], normals[list(lt.loops)]))
        bpy.data.meshes.remove(me)
    groups, total = [], 0
    for name in (order or materials):
        tris = soup[name]
        if not tris:
            continue
        pos = np.concatenate([t[0] for t in tris])
        nrm = np.concatenate([t[1] for t in tris])
        key = np.round(np.column_stack([pos, nrm]), 4)
        _, first, inverse = np.unique(key, axis=0, return_index=True, return_inverse=True)
        g = MeshGroup(materials[name])
        perm = [1, 2, 0]      # CAD -> Godot, as glb_writer
        g.positions.append(pos[first][:, perm])
        g.normals.append(nrm[first][:, perm])
        g.indices.append(inverse.reshape(-1, 3).astype(np.int64))
        groups.append(g)
        total += len(tris)
    write_glb(path, groups, root_name=root)
    print(f"{root}: {total} triangles -> {path}")
    return total


# --------------------------------------------------------------------------- the driver
def helmet(centre, r: float = 0.132, pitch: float = 0.0) -> list[Part]:
    """A full-face helmet facing -x: shell with chin bar and rear spoiler, visor, stripe."""
    c = Vector(centre)
    shell = Part("Helmet")
    bmesh.ops.create_uvsphere(shell.bm, u_segments=40, v_segments=28, radius=1.0)
    for v in shell.bm.verts:
        x, y, z = v.co
        front = max(0.0, -x)
        sx = 1.13 if x < 0 else 1.18
        zz = z
        if z < -0.62:                       # flat opening at the neck
            zz = -0.62 + (z + 0.62) * 0.25
        if z < 0:
            sx *= 1.0 + 0.12 * front * min(1.0, -z * 2.0)      # chin bar
        v.co = (x * sx, y * (0.98 - 0.06 * max(0.0, -z)), zz * 1.02)
    shell.bm.transform(Matrix.Diagonal((r, r, r, 1.0)))
    z0, z1 = -0.16 * r, 0.30 * r
    shell.paint("Visor", lambda p: z0 < p.z < z1 and p.x < -0.30 * r,
                cuts=[((0, 0, z0), (0, 0, 1)), ((0, 0, z1), (0, 0, 1))])
    shell.paint("Accent", lambda p: abs(p.y) < 0.17 * r and p.z > z1,
                cuts=[((0, -0.17 * r, 0), (0, 1, 0)), ((0, 0.17 * r, 0), (0, 1, 0))])
    spoiler = loft("Helmet", [(0.55 * r, 1.25 * r, 0.30 * r, 0.70 * r, 2.4, 2.4, 0.7),
                              (1.05 * r, 1.15 * r, 0.30 * r, 0.52 * r, 2.4, 2.4, 0.8),
                              (1.42 * r, 0.85 * r, 0.38 * r, 0.44 * r, 2.2, 2.2, 0.9)], segments=20, steps=4)
    vent = rbox("Carbon", (-1.20 * r, 0.0, -0.50 * r), (0.10 * r, 0.55 * r, 0.14 * r), 0.004)
    pivots = mirrored(lambda s: ellipsoid("Carbon", (-0.30 * r, s * 0.95 * r, 0.04 * r),
                                          0.12 * r, 0.05 * r, 0.12 * r, segments=14))
    parts = [shell, spoiler, vent] + pivots
    m = Matrix.Translation(c) @ Matrix.Rotation(math.radians(pitch), 4, "Y")
    for p in parts:
        bmesh.ops.transform(p.bm, matrix=m, verts=p.bm.verts)
    return parts


def glove(centre, s: int, material: str = "Carbon") -> Part:
    """A fist closed round a bar that runs along y."""
    x, y, z = centre
    blobs = [ellipsoid(material, (x + 0.012, y, z + 0.006), 0.036, 0.040, 0.030)]
    for k in range(4):
        yy = y - 0.030 + 0.020 * k
        blobs.append(tube(material, [(x + 0.005, yy, z + 0.030), (x - 0.028, yy, z + 0.012),
                                     (x - 0.018, yy, z - 0.022)], 0.0115, segments=8, steps=4))
    blobs.append(tube(material, [(x + 0.030, y - s * 0.030, z), (x - 0.005, y - s * 0.048, z - 0.018)],
                      0.013, segments=8))
    blobs.append(tube(material, [(x + 0.012, y, z + 0.004), (x + 0.065, y + s * 0.004, z + 0.016)],
                      [0.032, 0.040], segments=10))
    return skin(material, blobs, voxel=0.006, smooth=4, triangles=900)
