"""The sprint kart and its driver, modelled in Blender (see meshlib.py). Same frame,
dimensions, GLB name, mesh node order (scenes/car/kart_body_visual.tscn overrides materials
by node index) and head position as the build123d version it replaces
(cad/body/kart_body.py, which still writes the wheels).

    ~/blender_env/bin/python cad/blender/kart.py [--out DIR]
"""

from __future__ import annotations

import argparse
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from meshlib import (REPO, Material, disc, ellipsoid, export, glove, helmet, loft, mirrored,  # noqa: E402
                     prism, rbox, sheet, skin, tube)

OUT_DIR = REPO / "assets" / "car" / "kart"
GROUND_Z = -0.36
Z = GROUND_Z + 0.05
FRONT_X, REAR_X = -0.525, 0.525
FRONT_Y, REAR_Y = 0.58, 0.62
FRONT_Z, REAR_Z = GROUND_Z + 0.127, GROUND_Z + 0.140

M = {
    "Livery": Material("Livery", (0.85, 0.10, 0.12, 1.0), 0.05, 0.35),
    "LiveryWhite": Material("LiveryWhite", (0.90, 0.90, 0.88, 1.0), 0.05, 0.35),
    "Accent": Material("Accent", (0.98, 0.78, 0.05, 1.0), 0.05, 0.35),
    "Carbon": Material("Carbon", (0.030, 0.031, 0.034, 1.0), 0.10, 0.55),
    "Metal": Material("Metal", (0.62, 0.63, 0.66, 1.0), 0.9, 0.30),
    "Helmet": Material("Helmet", (0.95, 0.95, 0.95, 1.0), 0.05, 0.22),
    "Visor": Material("Visor", (0.02, 0.02, 0.03, 1.0), 0.6, 0.08),
    "Suit": Material("Suit", (0.10, 0.12, 0.18, 1.0), 0.0, 0.75),
}


def frame():
    out = []
    t = lambda pts, r=0.015: tube("Metal", pts, r, segments=12, steps=6)  # noqa: E731
    for s in (-1, 1):
        out.append(t([(-0.80, s * 0.19, Z), (-0.66, s * 0.21, Z), (-0.47, s * 0.265, Z), (-0.15, s * 0.28, Z),
                      (0.30, s * 0.30, Z), (0.64, s * 0.30, Z)]))
        out.append(t([(FRONT_X, s * 0.26, Z), (FRONT_X, s * 0.44, FRONT_Z - 0.005)]))
        out.append(rbox("Metal", (FRONT_X, s * 0.455, FRONT_Z), (0.045, 0.035, 0.085), 0.012))
        out.append(t([(FRONT_X, s * 0.46, FRONT_Z), (FRONT_X, s * (FRONT_Y - 0.03), FRONT_Z)], 0.011))
        # Steering arm and tie rod.
        out.append(t([(FRONT_X, s * 0.45, FRONT_Z - 0.02), (-0.43, s * 0.41, Z + 0.03)], 0.007))
        out.append(t([(-0.43, s * 0.41, Z + 0.03), (-0.47, s * 0.03, Z + 0.035)], 0.007))
        # Side bar round the pod, front bumper hoop, rear bumper arms.
        out.append(t([(-0.30, s * 0.275, Z), (-0.30, s * 0.46, Z + 0.015), (-0.24, s * 0.52, Z + 0.02),
                      (0.24, s * 0.52, Z + 0.02), (0.31, s * 0.46, Z + 0.015), (0.31, s * 0.30, Z)], 0.011))
        out.append(t([(0.62, s * 0.29, Z), (0.74, s * 0.30, Z + 0.03), (0.80, s * 0.33, Z + 0.045)], 0.012))
        # Bearing carriers of the rear axle.
        out.append(rbox("Metal", (REAR_X, s * 0.30, REAR_Z - 0.035), (0.075, 0.030, 0.115), 0.012))
    out.append(t([(-0.80, -0.19, Z), (-0.855, -0.10, Z + 0.005), (-0.86, 0.0, Z + 0.005),
                  (-0.855, 0.10, Z + 0.005), (-0.80, 0.19, Z)]))
    for x, w in ((FRONT_X, 0.265), (-0.05, 0.28), (0.63, 0.30)):
        out.append(t([(x, -w, Z), (x, w, Z)]))
    out.append(tube("Metal", [(REAR_X, -(REAR_Y - 0.07), REAR_Z), (REAR_X, REAR_Y - 0.07, REAR_Z)], 0.025))
    out.append(disc("Metal", (REAR_X, -0.215, REAR_Z), 0.096, 0.035, 0.010, holes=14))
    out.append(disc("Carbon", (REAR_X, 0.404, REAR_Z), 0.110, 0.035, 0.007, holes=10))
    out.append(prism("Accent", [(REAR_X - 0.125, REAR_Z - 0.005), (REAR_X - 0.065, REAR_Z - 0.030),
                                (REAR_X - 0.045, REAR_Z + 0.050), (REAR_X - 0.105, REAR_Z + 0.065)],
                     -0.240, -0.190, 0.012))
    out.append(prism("Carbon", [(-0.60, Z - 0.017), (0.0, Z - 0.017), (0.0, Z - 0.011), (-0.60, Z - 0.011)],
                     -0.255, 0.255, 0.0))
    return out


def bodywork():
    out = []
    # Nose cone: low in the middle, rounded ends, a lip underneath.
    nose = loft("Livery", [
        (-0.995, 0.780, -0.325, -0.275, 2.2, 3.0, 0.80),
        (-0.960, 0.980, -0.335, -0.225, 2.8, 3.5, 0.82),
        (-0.870, 1.080, -0.338, -0.180, 3.4, 4.0, 0.84),
        (-0.760, 1.085, -0.338, -0.165, 3.6, 4.0, 0.82),
        (-0.690, 1.020, -0.332, -0.190, 3.0, 4.0, 0.80),
    ], segments=44, steps=6)
    nose.paint("LiveryWhite", lambda p: abs(p.y) < 0.17 and p.z > -0.235 and -0.95 < p.x < -0.73,
               cuts=[((0, -0.17, 0), (0, 1, 0)), ((0, 0.17, 0), (0, 1, 0)), ((-0.73, 0, 0), (1, 0, 0))])
    nose.paint("Accent", lambda p: p.z < -0.305, cuts=[((0, 0, -0.305), (0, 0, 1))])
    nose.paint("Carbon", lambda p: p.x < -0.93 and 0.24 < abs(p.y) < 0.40 and -0.29 < p.z < -0.25,
               cuts=[((0, y, 0), (0, 1, 0)) for y in (-0.40, -0.24, 0.24, 0.40)]
               + [((0, 0, -0.29), (0, 0, 1)), ((0, 0, -0.25), (0, 0, 1))])
    out.append(nose)
    # Front fairing (the number board ahead of the shins): a curved panel.
    rows = []
    for x, z, w in ((-0.700, -0.255, 0.130), (-0.665, -0.165, 0.185), (-0.620, -0.060, 0.200), (-0.560, 0.035, 0.145)):
        rows.append([(x + dx, f * w, z) for f, dx in ((-1.0, 0.055), (-0.62, 0.008), (0.0, -0.012), (0.62, 0.008), (1.0, 0.055))])
    panel = sheet("Livery", rows, 0.016, steps=8)
    panel.paint("LiveryWhite", lambda p: abs(p.y) < 0.115 and -0.165 < p.z < -0.015,
                cuts=[((0, -0.115, 0), (0, 1, 0)), ((0, 0.115, 0), (0, 1, 0)), ((0, 0, -0.165), (0, 0, 1)),
                      ((0, 0, -0.015), (0, 0, 1))])
    panel.paint("Accent", lambda p: p.z < -0.220, cuts=[((0, 0, -0.220), (0, 0, 1))])
    out.append(panel)
    # Side pods.
    for s in (-1, 1):
        pod = loft("Livery", [
            (-0.365, 0.070, -0.315, -0.250, 2.2, 3.0, 0.80),
            (-0.330, 0.170, -0.332, -0.205, 2.8, 3.6, 0.78),
            (-0.220, 0.225, -0.335, -0.175, 3.6, 4.0, 0.74),
            (0.020, 0.205, -0.335, -0.195, 3.4, 4.0, 0.74),
            (0.220, 0.235, -0.335, -0.165, 3.6, 4.0, 0.74),
            (0.330, 0.180, -0.330, -0.185, 3.0, 3.6, 0.78),
            (0.370, 0.080, -0.310, -0.240, 2.2, 3.0, 0.80),
        ], segments=36, steps=6, y_center=s * 0.485)
        pod.paint("LiveryWhite", lambda p, s=s: s * p.y > 0.545 and -0.275 < p.z < -0.215 and -0.20 < p.x < 0.22,
                  cuts=[((-0.20, 0, 0), (1, 0, 0)), ((0.22, 0, 0), (1, 0, 0)), ((0, 0, -0.275), (0, 0, 1)),
                        ((0, 0, -0.215), (0, 0, 1))])
        pod.paint("Accent", lambda p: -0.300 < p.z < -0.285, cuts=[((0, 0, -0.300), (0, 0, 1)), ((0, 0, -0.285), (0, 0, 1))])
        pod.paint("Carbon", lambda p: p.z < -0.315, cuts=[((0, 0, -0.315), (0, 0, 1))])
        out.append(pod)
    # Rear bumper: a moulded bar with ends that wrap behind the tyres.
    bumper = loft("Carbon", [
        (0.722, 1.270, -0.300, -0.240, 2.4, 2.6, 0.90),
        (0.765, 1.385, -0.322, -0.205, 3.4, 4.0, 0.92),
        (0.835, 1.395, -0.320, -0.200, 3.4, 4.0, 0.92),
        (0.868, 1.300, -0.300, -0.235, 2.4, 2.6, 0.90),
    ], segments=40, steps=5)
    bumper.paint("LiveryWhite", lambda p: abs(p.y) < 0.20 and p.x > 0.855,
                 cuts=[((0, -0.20, 0), (0, 1, 0)), ((0, 0.20, 0), (0, 1, 0))])
    out.append(bumper)
    return out


def mechanics():
    out = []
    # Seat: a moulded bucket shell with raised sides.
    rows = []
    for x, z, w, lift in ((-0.030, -0.272, 0.150, 0.035), (0.110, -0.300, 0.185, 0.080), (0.240, -0.275, 0.190, 0.120),
                          (0.290, -0.140, 0.180, 0.085), (0.335, -0.010, 0.180, 0.050), (0.380, 0.100, 0.140, 0.020)):
        back = z > -0.2
        rows.append([(x - (lift if back else 0.0) * abs(f) ** 2, -0.03 + f * w, z + (0.0 if back else lift) * abs(f) ** 3)
                     for f in (-1.0, -0.75, -0.35, 0.0, 0.35, 0.75, 1.0)])
    out.append(sheet("Carbon", rows, 0.016, steps=5))
    out += mirrored(lambda s: tube("Metal", [(0.34, -0.03 + s * 0.17, -0.02), (0.50, s * 0.26, REAR_Z + 0.02)], 0.008))
    # Fuel tank under the column.
    tank = loft("LiveryWhite", [(-0.470, 0.130, -0.298, -0.250, 3.0, 3.0, 0.85), (-0.430, 0.190, -0.300, -0.205, 3.5, 3.5, 0.82),
                                (-0.290, 0.180, -0.300, -0.200, 3.5, 3.5, 0.82), (-0.250, 0.120, -0.298, -0.245, 3.0, 3.0, 0.85)],
                segments=28)
    out.append(tank)
    out.append(tube("Carbon", [(-0.36, 0.0, -0.205), (-0.36, 0.0, -0.180)], 0.022))
    # Steering column and a flat-bottomed wheel.
    out.append(tube("Metal", [(-0.56, 0.0, Z + 0.01), (-0.305, 0.0, -0.005)], 0.012))
    ux, uz = -0.766, 0.643                      # "up" on the wheel face (x, z), across the column
    rim = []
    for k in range(33):
        a = 2.0 * math.pi * k / 32
        v = max(0.142 * math.sin(a), -0.085)
        rim.append((-0.296 + ux * v, 0.142 * math.cos(a), 0.006 + uz * v))
    out.append(tube("Carbon", rim, 0.0135, segments=10, steps=2, round_ends=False))
    out.append(tube("Metal", [(-0.292, -0.135, 0.010), (-0.300, 0.0, 0.000), (-0.292, 0.135, 0.010)], 0.009))
    out.append(rbox("Carbon", (-0.296, 0.0, 0.006), (0.035, 0.085, 0.060), 0.012, tilt=-40))
    # Pedals.
    out += mirrored(lambda s: [tube("Metal", [(-0.65, s * 0.15, Z), (-0.69, s * 0.15, -0.185), (-0.69, s * 0.07, -0.185)], 0.007)])
    # Engine beside the seat: crankcase, finned barrel and head, airbox, carburettor.
    out.append(rbox("Metal", (0.325, 0.385, -0.235), (0.20, 0.145, 0.125), 0.042))
    out.append(disc("Carbon", (0.325, 0.466, -0.235), 0.058, 0.012, 0.018))
    out.append(tube("Metal", [(0.315, 0.385, -0.185), (0.300, 0.385, -0.060)], 0.046, round_ends=False))
    for k in range(8):
        z = -0.172 + 0.015 * k
        x = 0.315 - 0.015 * (z + 0.185) / 0.125
        out.append(rbox("Metal", (x, 0.385, z), (0.150 - 0.002 * k, 0.140 - 0.002 * k, 0.0055), 0.0025, segments=1))
    out.append(rbox("Carbon", (0.298, 0.385, -0.047), (0.105, 0.100, 0.030), 0.012))
    out.append(tube("Accent", [(0.298, 0.385, -0.030), (0.298, 0.385, 0.002)], 0.010))
    airbox = loft("Carbon", [(-0.020, 0.120, -0.245, -0.140, 2.6, 2.6, 0.9), (0.040, 0.165, -0.265, -0.115, 3.2, 3.2, 0.9),
                             (0.140, 0.165, -0.265, -0.115, 3.2, 3.2, 0.9), (0.175, 0.120, -0.235, -0.140, 2.6, 2.6, 0.9)],
                  segments=28, y_center=0.40)
    out.append(airbox)
    out.append(tube("Carbon", [(0.16, 0.395, -0.15), (0.225, 0.39, -0.115), (0.28, 0.385, -0.12)], 0.027))
    # Exhaust: header, the fat expansion chamber across the back, silencer.
    out.append(tube("Metal", [(0.355, 0.385, -0.085), (0.44, 0.40, -0.045), (0.50, 0.36, -0.035), (0.585, 0.27, -0.050),
                              (0.635, 0.10, -0.075), (0.645, -0.05, -0.095), (0.640, -0.16, -0.105)],
                    [0.022, 0.024, 0.030, 0.050, 0.058, 0.036, 0.016], segments=18))
    out.append(tube("Carbon", [(0.645, -0.15, -0.103), (0.67, -0.27, -0.12), (0.76, -0.32, -0.135)], [0.034, 0.042, 0.040]))
    # Radiator on the left of the seat.
    out.append(rbox("Carbon", (0.20, -0.355, -0.135), (0.050, 0.200, 0.290), 0.012, tilt=14))
    for k in range(9):
        out.append(rbox("Metal", (0.165 + 0.0072 * k, -0.355, -0.255 + 0.029 * k), (0.012, 0.185, 0.006), 0.002, segments=1, tilt=14))
    out.append(tube("Carbon", [(0.24, -0.30, 0.005), (0.30, -0.10, 0.02), (0.34, 0.15, -0.01), (0.31, 0.32, -0.045)], 0.013))
    return out


def driver():
    suit = [ellipsoid("Suit", (0.155, -0.03, -0.185), 0.115, 0.145, 0.090),
            ellipsoid("Suit", (0.165, -0.03, -0.070), 0.100, 0.135, 0.110, tilt=14),
            ellipsoid("Suit", (0.190, -0.03, 0.075), 0.112, 0.162, 0.130, tilt=16),
            ellipsoid("Suit", (0.215, -0.03, 0.185), 0.088, 0.185, 0.085, tilt=14),
            tube("Suit", [(0.215, -0.03, 0.215), (0.218, -0.03, 0.315)], [0.062, 0.050])]
    extra = []
    for s in (-1, 1):
        y = -0.03 + s * 0.19
        shoulder, elbow, wrist = (0.205, y, 0.195), (0.015, -0.03 + s * 0.235, 0.015), (-0.240, s * 0.145, 0.032)
        suit.append(ellipsoid("Suit", shoulder, 0.068, 0.064, 0.066))
        suit.append(tube("Suit", [shoulder, (0.115, -0.03 + s * 0.232, 0.095), elbow], [0.056, 0.047, 0.041]))
        suit.append(tube("Suit", [elbow, (-0.115, s * 0.205, 0.010), wrist], [0.041, 0.040, 0.027]))
        hip, knee, ankle = (0.120, -0.03 + s * 0.085, -0.205), (-0.245, s * 0.150, -0.085), (-0.545, s * 0.115, -0.235)
        suit.append(tube("Suit", [hip, (-0.07, s * 0.135, -0.155), knee], [0.082, 0.066, 0.052]))
        suit.append(ellipsoid("Suit", knee, 0.058, 0.054, 0.056))
        suit.append(tube("Suit", [knee, (-0.40, s * 0.135, -0.155), ankle], [0.052, 0.050, 0.032]))
        extra.append(glove((-0.285, s * 0.138, 0.030), s))
        boot = skin("Carbon", [
            tube("Carbon", [(-0.530, s * 0.115, -0.228), (-0.575, s * 0.113, -0.258)], [0.038, 0.042]),
            tube("Carbon", [(-0.580, s * 0.113, -0.262), (-0.640, s * 0.110, -0.215), (-0.672, s * 0.108, -0.170)],
                 [0.042, 0.036, 0.026]),
        ], voxel=0.007, smooth=4, triangles=900)
        extra.append(boot)
    body = skin("Suit", suit, voxel=0.0085, smooth=9, triangles=10000)
    # Team colours: chest and shoulder yoke, a stripe down each arm.
    body.paint("Livery", lambda p: p.z > 0.115 and p.z < 0.262 and p.x > 0.06, cuts=[((0, 0, 0.115), (0, 0, 1)), ((0, 0, 0.262), (0, 0, 1))])
    body.paint("LiveryWhite", lambda p: 0.090 < p.z < 0.115 and p.x > 0.06, cuts=[((0, 0, 0.090), (0, 0, 1))])
    collar = tube("Carbon", [(0.21 + 0.085 * math.cos(a), -0.03 + 0.10 * math.sin(a), 0.292) for a in
                             [2 * math.pi * k / 16 for k in range(17)]], 0.020, segments=8, steps=3, round_ends=False)
    return [body, collar] + extra + helmet((0.215, -0.03, 0.420), r=0.122, pitch=-3)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--out", type=Path, default=OUT_DIR)
    out = ap.parse_args().out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    export(out / "body.glb", frame() + bodywork() + mechanics() + driver(), M, "KartBody")


if __name__ == "__main__":
    main()
