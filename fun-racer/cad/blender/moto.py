"""The prototype race bike and its rider, modelled in Blender (see meshlib.py). Same frame,
dimensions, GLB names, mesh node names and pivots as the build123d version it replaces
(cad/body/moto_body.py, which still writes the wheels).

    ~/blender_env/bin/python cad/blender/moto.py [--out DIR]
"""

from __future__ import annotations

import argparse
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from meshlib import (REPO, Material, disc, ellipsoid, export, glove, helmet, loft, mirrored,  # noqa: E402
                     prism, rbox, sheet, skin, tube)

OUT_DIR = REPO / "assets" / "car" / "moto"
GROUND_Z = -0.36
FRONT_X, REAR_X = -0.725, 0.725
FRONT_Z, REAR_Z = GROUND_Z + 0.300, GROUND_Z + 0.330
RAKE = math.radians(24.0)
FORK_LEN = 0.62
DX, DZ = math.sin(RAKE), math.cos(RAKE)
TOP = (FRONT_X + DX * FORK_LEN, 0.0, FRONT_Z + DZ * FORK_LEN)
SEAT_Z = GROUND_Z + 0.83
HIP = (0.22, 0.0, SEAT_Z + 0.08)
GRIP = (-0.40, 0.30, TOP[2] - 0.07)

M = {
    "Livery": Material("Livery", (0.08, 0.20, 0.75, 1.0), 0.05, 0.28),
    "LiveryWhite": Material("LiveryWhite", (0.90, 0.90, 0.88, 1.0), 0.05, 0.30),
    "Accent": Material("Accent", (0.98, 0.70, 0.05, 1.0), 0.10, 0.30),
    "Carbon": Material("Carbon", (0.030, 0.031, 0.034, 1.0), 0.15, 0.40),
    "Metal": Material("Metal", (0.62, 0.63, 0.66, 1.0), 0.9, 0.32),
    "Gold": Material("Gold", (0.80, 0.62, 0.22, 1.0), 1.0, 0.25),
    "Glass": Material("Glass", (0.05, 0.07, 0.09, 1.0), 0.3, 0.06),
    "Helmet": Material("Helmet", (0.95, 0.95, 0.95, 1.0), 0.05, 0.22),
    "Visor": Material("Visor", (0.02, 0.02, 0.03, 1.0), 0.6, 0.08),
    "Suit": Material("Suit", (0.045, 0.046, 0.055, 1.0), 0.0, 0.55),
}


def line_cut(p0, p1):
    """A plane that shows as the line p0-p1 (x, z) in the side view, and its signed side."""
    (x0, z0), (x1, z1) = p0, p1
    n = (-(z1 - z0), 0.0, x1 - x0)
    return ((x0, 0.0, z0), n), (lambda p: (p.x - x0) * n[0] + (p.z - z0) * n[2])


def bodywork():
    out = []
    # Upper fairing: a sharp nose, wide cheeks, open underneath for the wheel.
    upper = loft("Livery", [
        (-1.005, 0.050, 0.268, 0.318, 2.0, 2.0, 0.85),
        (-0.975, 0.150, 0.232, 0.372, 2.3, 2.3, 0.80),
        (-0.900, 0.290, 0.190, 0.440, 2.5, 2.8, 0.68),
        (-0.780, 0.400, 0.150, 0.470, 2.7, 3.0, 0.60),
        (-0.630, 0.470, 0.125, 0.470, 2.9, 3.2, 0.56),
        (-0.490, 0.470, 0.075, 0.440, 2.9, 3.2, 0.58),
        (-0.380, 0.420, 0.100, 0.390, 2.7, 3.0, 0.66),
    ], segments=48, steps=7)
    cut, side = line_cut((-1.00, 0.24), (-0.40, 0.16))
    cut2, side2 = line_cut((-1.00, 0.285), (-0.40, 0.205))
    upper.paint("Accent", lambda p: side(p) > 0 > side2(p), cuts=[cut, cut2])
    upper.paint("LiveryWhite", lambda p: p.x < -0.80 and abs(p.y) < 0.085 and p.z > 0.335,
                cuts=[((0, -0.085, 0), (0, 1, 0)), ((0, 0.085, 0), (0, 1, 0)), ((0, 0, 0.335), (0, 0, 1))])
    upper.paint("Carbon", lambda p: p.x < -0.955 and 0.262 < p.z < 0.30 and abs(p.y) < 0.05,
                cuts=[((-0.955, 0, 0), (1, 0, 0))])
    out.append(upper)
    # Side fairing and belly pan, with a swept white panel and a carbon vent.
    lower = loft("Livery", [
        (-0.430, 0.300, 0.040, 0.360, 2.6, 2.8, 0.85),
        (-0.360, 0.420, -0.130, 0.390, 2.8, 3.0, 0.82),
        (-0.220, 0.485, -0.225, 0.370, 3.0, 3.4, 0.80),
        (-0.040, 0.470, -0.250, 0.325, 3.0, 3.6, 0.80),
        (0.130, 0.400, -0.240, 0.215, 2.8, 3.4, 0.82),
        (0.250, 0.290, -0.215, 0.080, 2.6, 3.0, 0.84),
        (0.330, 0.120, -0.175, -0.080, 2.2, 2.4, 0.85),
    ], segments=48, steps=7)
    c1, s1 = line_cut((-0.42, 0.20), (0.20, -0.10))
    c2, s2 = line_cut((-0.30, 0.34), (0.30, 0.03))
    lower.paint("LiveryWhite", lambda p: s1(p) > 0 > s2(p), cuts=[c1, c2])
    c3, s3 = line_cut((-0.40, -0.13), (0.34, -0.17))
    lower.paint("Carbon", lambda p: s3(p) < 0, cuts=[c3])
    out.append(lower)
    out += mirrored(lambda s: [prism("Carbon", [(-0.385, 0.150), (-0.215, 0.075), (-0.175, -0.060), (-0.330, 0.020)],
                                     s * 0.221, s * 0.239, 0.006),
                               prism("Accent", [(-0.150, 0.040), (-0.100, 0.018), (-0.075, -0.075), (-0.125, -0.055)],
                                     s * 0.226, s * 0.238, 0.004)])
    # Screen: a curved bubble.
    out.append(sheet("Glass", [
        [(-0.690, -0.145, 0.425), (-0.800, -0.090, 0.455), (-0.835, 0.0, 0.462), (-0.800, 0.090, 0.455), (-0.690, 0.145, 0.425)],
        [(-0.610, -0.125, 0.470), (-0.680, -0.085, 0.545), (-0.705, 0.0, 0.560), (-0.680, 0.085, 0.545), (-0.610, 0.125, 0.470)],
        [(-0.540, -0.085, 0.475), (-0.560, -0.060, 0.585), (-0.570, 0.0, 0.605), (-0.560, 0.060, 0.585), (-0.540, 0.085, 0.475)],
    ], 0.005, steps=6))
    # Fuel tank with its filler hump, seat, tail.
    tank = loft("Livery", [
        (-0.430, 0.200, 0.300, 0.440, 2.4, 2.8, 0.75),
        (-0.340, 0.310, 0.280, 0.515, 2.6, 3.0, 0.68),
        (-0.220, 0.350, 0.270, 0.545, 2.7, 3.0, 0.64),
        (-0.080, 0.300, 0.280, 0.495, 2.6, 3.0, 0.66),
        (0.040, 0.230, 0.300, 0.440, 2.5, 3.0, 0.74),
        (0.110, 0.200, 0.320, 0.430, 2.4, 3.0, 0.80),
    ])
    tank.paint("Carbon", lambda p: abs(p.y) < 0.055 and p.z > 0.40, cuts=[((0, -0.055, 0), (0, 1, 0)), ((0, 0.055, 0), (0, 1, 0))])
    out.append(tank)
    out.append(ellipsoid("Metal", (-0.285, 0.0, 0.543), 0.034, 0.034, 0.008))
    out.append(loft("Carbon", [
        (0.070, 0.170, 0.385, 0.438, 3.0, 3.0, 0.85),
        (0.200, 0.230, 0.395, 0.455, 3.2, 3.0, 0.85),
        (0.350, 0.200, 0.410, 0.482, 3.0, 3.0, 0.85),
    ], segments=28))
    tail = loft("Livery", [
        (0.260, 0.260, 0.315, 0.405, 2.6, 3.0, 0.80),
        (0.360, 0.285, 0.350, 0.478, 2.8, 3.0, 0.74),
        (0.480, 0.255, 0.378, 0.565, 2.8, 3.0, 0.66),
        (0.640, 0.200, 0.435, 0.592, 2.7, 3.0, 0.62),
        (0.780, 0.120, 0.500, 0.592, 2.4, 2.6, 0.70),
        (0.870, 0.030, 0.545, 0.575, 2.0, 2.0, 0.90),
    ], segments=40, steps=7)
    t1, u1 = line_cut((0.30, 0.375), (0.88, 0.545))
    t2, u2 = line_cut((0.30, 0.410), (0.88, 0.568))
    tail.paint("Accent", lambda p: u1(p) > 0 > u2(p), cuts=[t1, t2])
    tail.paint("LiveryWhite", lambda p: 0.50 < p.x < 0.68 and u2(p) > 0 and p.z < 0.558,
               cuts=[((0.50, 0, 0), (1, 0, 0)), ((0.68, 0, 0), (1, 0, 0)), ((0, 0, 0.558), (0, 0, 1))])
    tail.paint("Carbon", lambda p: u1(p) < 0, cuts=[])
    out.append(tail)
    out.append(rbox("Accent", (0.868, 0.0, 0.548), (0.012, 0.030, 0.020), 0.004))
    # Winglets: curved double elements closed by an outer endplate.
    for s in (-1, 1):
        for k, z in enumerate((0.262, 0.335)):
            x = -0.760 + 0.035 * k
            out.append(sheet("Carbon", [
                [(x, s * 0.17, z + 0.012), (x + 0.030, s * 0.27, z), (x + 0.070, s * 0.340, z + 0.008)],
                [(x + 0.070, s * 0.17, z + 0.022), (x + 0.095, s * 0.27, z + 0.012), (x + 0.125, s * 0.340, z + 0.020)],
                [(x + 0.130, s * 0.17, z + 0.046), (x + 0.150, s * 0.27, z + 0.036), (x + 0.170, s * 0.340, z + 0.040)],
            ], 0.008, steps=4))
        out.append(prism("Accent", [(-0.700, 0.255), (-0.600, 0.250), (-0.530, 0.330), (-0.560, 0.410), (-0.660, 0.385)],
                         s * 0.337, s * 0.349, 0.004))
    return out


def mechanics():
    out = []
    for s in (-1, 1):
        out.append(tube("Metal", [(TOP[0] + 0.03, s * 0.09, TOP[2] - 0.08), (-0.20, s * 0.165, 0.29),
                                  (0.02, s * 0.17, 0.20), (0.19, s * 0.16, 0.07)], [0.038, 0.045, 0.043, 0.038], flat=0.55))
        out.append(prism("Metal", [(0.13, -0.10), (0.27, -0.07), (0.25, 0.14), (0.15, 0.15)], s * 0.150, s * 0.182, 0.010))
        # Swingarm: a deep braced beam to the rear axle.
        out.append(prism("Carbon", [(0.17, 0.055), (0.43, 0.050), (REAR_X + 0.035, REAR_Z + 0.025),
                                    (REAR_X + 0.035, REAR_Z - 0.035), (0.45, -0.075), (0.18, -0.045)],
                         s * 0.122, s * 0.160, 0.012))
        out.append(disc("Metal", (REAR_X, s * 0.164, REAR_Z), 0.026, 0.006, 0.010))
        out.append(tube("Metal", [(0.24, s * 0.16, -0.02), (0.24, s * 0.245, -0.02)], 0.012))
        out.append(prism("Metal", [(0.17, 0.02), (0.27, 0.11), (0.30, 0.09), (0.26, -0.04)], s * 0.178, s * 0.190, 0.003))
    out.append(tube("Carbon", [(0.40, -0.13, 0.00), (0.40, 0.13, 0.00)], 0.030))
    out.append(tube("Metal", [(REAR_X, -0.17, REAR_Z), (REAR_X, 0.17, REAR_Z)], 0.014))
    out.append(disc("Metal", (REAR_X, -0.112, REAR_Z), 0.112, 0.055, 0.006, holes=14))
    out.append(disc("Carbon", (REAR_X, 0.113, REAR_Z), 0.118, 0.045, 0.006, holes=8))
    out.append(disc("Metal", (0.17, 0.113, -0.01), 0.045, 0.012, 0.010))
    out.append(tube("Carbon", [(0.17, 0.113, 0.035), (REAR_X, 0.113, REAR_Z + 0.116)], 0.007, segments=8))
    out.append(tube("Carbon", [(0.17, 0.113, -0.055), (REAR_X, 0.113, REAR_Z - 0.116)], 0.007, segments=8))
    # Engine: crankcase, cylinder banks, round side covers.
    out.append(rbox("Carbon", (-0.07, 0.0, -0.09), (0.36, 0.27, 0.20), 0.05))
    out.append(rbox("Metal", (-0.19, 0.0, 0.08), (0.17, 0.30, 0.17), 0.025, tilt=-28))
    out.append(rbox("Metal", (0.01, 0.0, 0.10), (0.15, 0.28, 0.15), 0.025, tilt=25))
    for s in (-1, 1):
        out.append(tube("Metal", [(-0.04, s * 0.13, -0.08), (-0.04, s * 0.165, -0.08)], 0.085, round_ends=False))
        out.append(disc("Gold", (-0.04, s * 0.174, -0.08), 0.040, 0.015, 0.010))
    # Radiator behind the front wheel.
    out.append(rbox("Carbon", (-0.38, 0.0, 0.17), (0.035, 0.34, 0.24), 0.008, tilt=-18))
    # Exhaust: headers under the engine, up the right side to a silencer under the tail.
    out.append(tube("Metal", [(-0.31, 0.06, 0.02), (-0.30, 0.09, -0.17), (-0.12, 0.13, -0.245), (0.14, 0.17, -0.20),
                              (0.36, 0.19, -0.08), (0.52, 0.18, 0.10), (0.62, 0.165, 0.21)],
                    [0.026, 0.028, 0.032, 0.034, 0.036, 0.038, 0.040]))
    out.append(tube("Carbon", [(0.585, 0.167, 0.180), (0.70, 0.158, 0.262), (0.855, 0.145, 0.360)],
                    [0.046, 0.060, 0.056], round_ends=False))
    out.append(tube("Metal", [(0.850, 0.145, 0.357), (0.872, 0.143, 0.371)], 0.050, round_ends=False))
    out.append(tube("Carbon", [(0.866, 0.1435, 0.367), (0.878, 0.1425, 0.375)], 0.032, round_ends=False))
    # Rear shock with its spring, subframe under the seat.
    out.append(tube("Metal", [(0.30, 0.0, 0.00), (0.225, 0.0, 0.30)], 0.018))
    coil = []
    for i in range(85):
        t = i / 84.0
        a = t * 7.0 * 2.0 * math.pi
        coil.append((0.293 - 0.060 * t + 0.033 * math.cos(a), 0.033 * math.sin(a), 0.03 + 0.23 * t))
    out.append(tube("Gold", coil, 0.0065, segments=6, steps=2))
    out += mirrored(lambda s: tube("Carbon", [(0.17, s * 0.11, 0.17), (0.40, s * 0.09, 0.37)], 0.017))
    return out


def fork():
    out = []
    at = lambda t, y: (FRONT_X + DX * t, y, FRONT_Z + DZ * t)  # noqa: E731
    for s in (-1, 1):
        y = s * 0.095
        out.append(tube("Carbon", [at(-0.035, y), at(0.30, y)], 0.031, round_ends=True))
        out.append(tube("Metal", [at(0.295, y), at(0.315, y)], 0.036, round_ends=False))
        out.append(tube("Gold", [at(0.30, y), at(FORK_LEN, y)], 0.025, round_ends=False))
        out.append(tube("Metal", [at(FORK_LEN, y), at(FORK_LEN + 0.025, y)], 0.017))
        out.append(tube("Metal", [(TOP[0] + 0.005, y, GRIP[2] + 0.022), (GRIP[0] + 0.012, s * 0.18, GRIP[2] + 0.008),
                                  (GRIP[0], s * GRIP[1], GRIP[2])], 0.012, segments=10))
        out.append(tube("Carbon", [(GRIP[0], s * (GRIP[1] - 0.11), GRIP[2]), (GRIP[0], s * GRIP[1], GRIP[2])], 0.019))
        out.append(tube("Metal", [(GRIP[0] - 0.015, s * 0.19, GRIP[2] + 0.012), (GRIP[0] - 0.055, s * 0.23, GRIP[2] + 0.004),
                                  (GRIP[0] - 0.050, s * 0.31, GRIP[2] - 0.002)], 0.0065, segments=8))
        out.append(disc("Metal", (FRONT_X, s * 0.078, FRONT_Z), 0.170, 0.115, 0.006, holes=20, segments=60))
        out.append(disc("Carbon", (FRONT_X, s * 0.078, FRONT_Z), 0.118, 0.040, 0.004, holes=6))
        out.append(prism("Accent", [(FRONT_X + 0.065, FRONT_Z + 0.075), (FRONT_X + 0.125, FRONT_Z + 0.040),
                                    (FRONT_X + 0.165, FRONT_Z + 0.115), (FRONT_X + 0.100, FRONT_Z + 0.160)],
                         s * 0.062, s * 0.118, 0.014))
    out.append(tube("Metal", [(FRONT_X, -0.125, FRONT_Z), (FRONT_X, 0.125, FRONT_Z)], 0.013))
    out.append(rbox("Metal", (TOP[0], 0.0, TOP[2] - 0.010), (0.085, 0.255, 0.030), 0.012, tilt=24))
    out.append(rbox("Metal", (TOP[0] - 0.062, 0.0, TOP[2] - 0.140), (0.095, 0.255, 0.040), 0.014, tilt=24))
    out.append(rbox("Carbon", (TOP[0] - 0.005, 0.0, TOP[2] + 0.015), (0.050, 0.085, 0.025), 0.008, tilt=24))
    # Front mudguard following the tyre.
    r = 0.322
    rows = []
    for a in (38.0, 62.0, 88.0, 112.0, 138.0):
        a = math.radians(a)
        rows.append([(FRONT_X + (r + dr) * math.cos(a), y, FRONT_Z + (r + dr) * math.sin(a))
                     for y, dr in ((-0.082, -0.052), (-0.068, -0.006), (0.0, 0.014), (0.068, -0.006), (0.082, -0.052))])
    guard = sheet("Livery", rows, 0.007, steps=5)
    guard.paint("Carbon", lambda p: p.x > FRONT_X + 0.13)
    out.append(guard)
    return out


def rider_lower():
    hx, _, hz = HIP
    suit = [ellipsoid("Suit", (hx + 0.005, 0.0, hz - 0.005), 0.125, 0.150, 0.090, tilt=20)]
    extra = []
    for s in (-1, 1):
        hip = (hx - 0.005, s * 0.085, hz - 0.015)
        mid = (0.075, s * 0.195, 0.415)
        knee = (-0.085, s * 0.250, 0.300)
        shin = (0.055, s * 0.222, 0.150)
        ankle = (0.200, s * 0.190, 0.005)
        suit.append(tube("Suit", [hip, mid, knee], [0.082, 0.070, 0.056]))
        suit.append(ellipsoid("Suit", knee, 0.062, 0.056, 0.060))
        suit.append(tube("Suit", [knee, shin, ankle], [0.056, 0.055, 0.038]))
        extra.append(ellipsoid("Accent", (-0.090, s * 0.296, 0.292), 0.050, 0.018, 0.036, tilt=-30))
        boot = skin("Carbon", [
            tube("Carbon", [(0.170, s * 0.193, 0.062), (0.205, s * 0.190, -0.005)], [0.044, 0.046]),
            tube("Carbon", [(0.215, s * 0.190, -0.012), (0.300, s * 0.188, -0.040), (0.345, s * 0.188, -0.052)],
                 [0.044, 0.036, 0.027], flat=0.85),
            rbox("Carbon", (0.265, s * 0.190, -0.047), (0.19, 0.082, 0.030), 0.012, tilt=15),
        ], voxel=0.007, smooth=4, triangles=1100)
        boot.paint("Accent", lambda p, s=s: abs(p.z - 0.045) < 0.011,
                   cuts=[((0, 0, 0.034), (0, 0, 1)), ((0, 0, 0.056), (0, 0, 1))])
        extra.append(boot)
    body = skin("Suit", suit, voxel=0.0085, smooth=10, triangles=6500)
    c1, s1 = line_cut((0.22, 0.52), (-0.10, 0.31))
    body.paint("Livery", lambda p: abs(p.y) > 0.150 and s1(p) < 0 and p.x < 0.20 and p.z > 0.27
               and s1(p) > -0.020, cuts=[c1])
    body.paint("Accent", lambda p: abs(p.y) > 0.150 and -0.027 < s1(p) < -0.020
               and p.x < 0.20 and p.z > 0.27)
    return [body] + extra


def rider_upper():
    hx, _, hz = HIP
    ang = math.radians(35.0)
    L = 0.50
    sh = (hx - L * math.cos(ang), 0.0, hz + L * math.sin(ang))
    along = lambda t, up=0.0: (hx - L * t * math.cos(ang) + up * math.sin(ang), 0.0,  # noqa: E731
                               hz + L * t * math.sin(ang) + up * math.cos(ang))
    torso = [ellipsoid("Suit", along(0.08), 0.105, 0.135, 0.092, tilt=35),
             ellipsoid("Suit", along(0.36), 0.115, 0.122, 0.088, tilt=35),
             ellipsoid("Suit", along(0.64), 0.130, 0.162, 0.104, tilt=35),
             ellipsoid("Suit", along(0.88), 0.100, 0.185, 0.092, tilt=35),
             tube("Suit", [along(0.95), (sh[0] - 0.065, 0.0, sh[2] + 0.055)], [0.066, 0.052])]
    gloves = []
    for s in (-1, 1):
        shoulder = (sh[0] + 0.035, s * 0.175, sh[2] - 0.015)
        upper = (-0.230, s * 0.255, 0.695)
        elbow = (-0.305, s * 0.275, 0.590)
        wrist = (GRIP[0] + 0.062, s * (GRIP[1] - 0.034), GRIP[2] + 0.034)
        torso.append(ellipsoid("Suit", shoulder, 0.074, 0.066, 0.070))
        torso.append(tube("Suit", [shoulder, upper, elbow], [0.062, 0.050, 0.044]))
        torso.append(tube("Suit", [elbow, ((elbow[0] + wrist[0]) / 2 - 0.004, s * 0.272, (elbow[2] + wrist[2]) / 2), wrist],
                          [0.044, 0.042, 0.029]))
        gloves.append(glove((GRIP[0] + 0.004, s * (GRIP[1] - 0.045), GRIP[2] + 0.006), s))
        gloves.append(ellipsoid("Accent", (elbow[0] - 0.012, s * 0.312, elbow[2] - 0.008), 0.034, 0.012, 0.028, tilt=40))
        pad = ellipsoid("Livery", (shoulder[0] + 0.004, s * 0.205, shoulder[2] + 0.026), 0.070, 0.047, 0.045, tilt=30)
        gloves.append(pad)
    body = skin("Suit", torso, voxel=0.0085, smooth=10, triangles=7500)
    c1, s1 = line_cut(along(0.0, 0.020)[0::2], along(1.0, 0.020)[0::2])
    body.paint("Livery", lambda p: s1(p) < 0 and 0.06 < abs(p.y) < 0.19 and p.x < hx - 0.02 and p.x > sh[0] + 0.02
               and p.z > hz, cuts=[c1, ((0, -0.06, 0), (0, 1, 0)), ((0, 0.06, 0), (0, 1, 0))])
    body.paint("Accent", lambda p: s1(p) < 0 and 0.045 < abs(p.y) < 0.06 and sh[0] + 0.02 < p.x < hx - 0.02
               and p.z > hz, cuts=[((0, -0.045, 0), (0, 1, 0)), ((0, 0.045, 0), (0, 1, 0))])
    # Aero hump: a teardrop on the back, sharp at the tail.
    a0, a1, a2, a3 = along(0.86, 0.085), along(0.68, 0.118), along(0.46, 0.112), along(0.24, 0.085)
    hump = loft("Livery", [
        (a0[0], 0.070, a0[2] - 0.045, a0[2] + 0.025, 2.2, 2.2, 0.8),
        (a1[0], 0.150, a1[2] - 0.060, a1[2] + 0.045, 2.4, 2.4, 0.7),
        (a2[0], 0.130, a2[2] - 0.050, a2[2] + 0.050, 2.4, 2.4, 0.65),
        (a3[0], 0.040, a3[2] - 0.010, a3[2] + 0.030, 2.0, 2.0, 0.8),
    ], segments=24, steps=6)
    head = helmet((sh[0] - 0.105, 0.0, sh[2] + 0.118), r=0.128, pitch=-6)
    return [body, hump] + gloves + head


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--out", type=Path, default=OUT_DIR)
    out = ap.parse_args().out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    export(out / "body.glb", bodywork() + mechanics(), M, "MotoBody")
    export(out / "fork.glb", fork(), M, "MotoFork")
    export(out / "rider_lower.glb", rider_lower(), M, "RiderLower")
    export(out / "rider_upper.glb", rider_upper(), M, "RiderUpper")


if __name__ == "__main__":
    main()
