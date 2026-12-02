"""Centreline step of a point-to-point route ([osm] open = true): a hill climb or a stage.

The recipe names the roads (``ways``, in any order) and the two ends of the timed run
(``from`` / ``to``, OSM node ids); the route is the shortest path between them over those
ways. track.json has "closed": false and nothing joins its two ends: s = 0 is the start of a
short straight behind the start line (``start_s``), and the road runs on past the finish
line (``finish_s``) so the car has room to stop. The plan view is not scaled.

The loop build (lib/centreline.py) is not touched by any of this.
"""
import heapq
import math

from . import centreline as cl, geom, net, turns as turns_mod
from .net import BuildError

LEAD = 60.0      # m of road behind the start line (the grid)
RUNOFF = 250.0   # m of road past the finish line
STEP = cl.STEP


def padded(values, radius):
    """``values`` extended by ``radius`` samples at both ends, point-reflected about the end
    values, so that smoothing keeps the ends and their slope instead of wrapping around."""
    n = len(values)
    r = min(radius, n - 1)
    head = [2 * values[0] - values[i] for i in range(r, 0, -1)]
    tail = [2 * values[-1] - values[n - 1 - i] for i in range(1, r + 1)]
    return head + list(values) + tail, r


def gauss_open(values, sigma):
    ext, r = padded(values, int(3 * sigma) + 2)
    return geom.gauss_periodic(ext, sigma)[r:r + len(values)]


def shortest_path(ways, start, goal, xy):
    """Node ids from ``start`` to ``goal`` along ``ways``, and the way of each node."""
    graph = {}
    for w in ways:
        for a, b in zip(w.nodes, w.nodes[1:]):
            d = math.dist(xy(a), xy(b))
            graph.setdefault(a, []).append((b, d, w.id))
            graph.setdefault(b, []).append((a, d, w.id))
    for node in (start, goal):
        if node not in graph:
            raise BuildError(f"route: node {node} is not on any of the recipe's ways")
    best, back, queue = {start: 0.0}, {}, [(0.0, start)]
    while queue:
        d, a = heapq.heappop(queue)
        if a == goal:
            break
        if d > best[a]:
            continue
        for b, step, way in graph[a]:
            if d + step < best.get(b, math.inf):
                best[b], back[b] = d + step, (a, way)
                heapq.heappush(queue, (d + step, b))
    if goal not in back:
        raise BuildError(f"route: the recipe's ways do not connect node {start} to node {goal}")
    nodes, way_of = [goal], [back[goal][1]]
    while nodes[-1] != start:
        a, way = back[nodes[-1]]
        nodes.append(a)
        way_of.append(way)
    return nodes[::-1], way_of[::-1]


def extend(pts, lead, runoff):
    """The polyline with a straight of ``lead`` m before it and ``runoff`` m after it, each
    continuing the direction of its end."""
    def beyond(end, inner, dist):
        l = math.dist(end, inner) or 1.0
        return (end[0] + (end[0] - inner[0]) / l * dist, end[1] + (end[1] - inner[1]) / l * dist)

    def inner(seq):
        return next((p for p in seq[1:] if math.dist(p, seq[0]) >= 8.0), seq[-1])

    return [beyond(pts[0], inner(pts), lead)] + list(pts) + [beyond(pts[-1], inner(pts[::-1]), runoff)]


def resample(pts, step):
    """Even samples of an open centripetal Catmull-Rom curve, both ends included."""
    ghost = lambda a, b: (2 * a[0] - b[0], 2 * a[1] - b[1])
    full = [ghost(pts[0], pts[1])] + list(pts) + [ghost(pts[-1], pts[-2])]
    cum = [0.0]
    for a, b in zip(pts, pts[1:]):
        cum.append(cum[-1] + math.dist(a, b))
    count = max(2, int(round(cum[-1] / step)))
    out, j = [], 0
    for k in range(count + 1):
        s = cum[-1] * k / count
        while j + 2 < len(cum) and cum[j + 1] < s:
            j += 1
        t = (s - cum[j]) / max(1e-9, cum[j + 1] - cum[j])
        out.append(geom.catmull_centripetal(full[j], full[j + 1], full[j + 2], full[j + 3], t))
    return out


def respace(pts, step):
    """Re-spaces an open polyline evenly. Returns (points, step, length); length = (n-1) step."""
    cum = [0.0]
    for a, b in zip(pts, pts[1:]):
        cum.append(cum[-1] + math.dist(a, b))
    count = int(round(cum[-1] / step))
    out, j, actual = [], 0, cum[-1] / count
    for k in range(count + 1):
        s = k * actual
        while j + 2 < len(cum) and cum[j + 1] < s:
            j += 1
        t = (s - cum[j]) / max(1e-9, cum[j + 1] - cum[j])
        a, b = pts[j], pts[j + 1]
        out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
    return out, actual, cum[-1]


def build(recipe, data, fetcher, log=print):
    """Returns (track dict for track.json, build info dict) of an open route."""
    from . import osm
    warnings = []
    ways = [data.ways[w] for w in recipe.osm_ways if w in data.ways]
    missing = [w for w in recipe.osm_ways if w not in data.ways]
    if missing:
        raise BuildError(f"route: ways {missing} were not found in the OSM data")
    proj = osm._Proj(data, ways)
    nodes, node_ways = shortest_path(ways, str(recipe.osm_from), str(recipe.osm_to), proj.xy)

    lat0, lon0 = data.nodes[nodes[0]]
    pr = geom.Projection(lat0, lon0)
    pts = [pr.to_xz(*data.nodes[i]) for i in nodes]
    pts = [p for k, p in enumerate(pts) if k == 0 or math.dist(p, pts[k - 1]) > 0.05]
    run = sum(math.dist(a, b) for a, b in zip(pts, pts[1:]))
    samples = resample(extend(pts, LEAD, RUNOFF), STEP)
    sigma = (recipe.plan_sigma_m or cl.PLAN_SIGMA) / STEP
    samples = list(zip(gauss_open([p[0] for p in samples], sigma), gauss_open([p[1] for p in samples], sigma)))
    samples, step, length = respace(samples, STEP)
    n = len(samples)
    start_s = LEAD
    finish_s = length - RUNOFF

    every = max(1, int(cl.DEM_STEP / step))
    idx = sorted(set(list(range(0, n, every)) + [n - 1]))
    latlon = [pr.to_latlon(*samples[i]) for i in idx]
    elev, dataset = cl._elevations(fetcher, latlon, recipe, log, warnings)
    raw, j = [], 0
    for k in range(n):
        while j + 2 < len(idx) and idx[j + 1] < k:
            j += 1
        t = (k - idx[j]) / max(1, idx[j + 1] - idx[j])
        raw.append(elev[j] + (elev[j + 1] - elev[j]) * t)
    y = gauss_open(raw, recipe.elev_sigma_m / step)
    base = y[int(round(start_s / step))]
    y = [v - base for v in y]

    # Curvature of the open line: that of the reflected extension, cut back.
    ext_x, r = padded([p[0] for p in samples], 20)
    ext_z, _ = padded([p[1] for p in samples], 20)
    curv = geom.curvature(list(zip(ext_x, ext_z)), step)[r:r + n]
    curv = gauss_open(curv, cl.CURV_SIGMA / step)
    for k in range(n):            # the straights added at both ends are straight
        if k * step < LEAD * 0.5 or k * step > finish_s + RUNOFF * 0.5:
            curv[k] = 0.0
    names = [""] * n
    auto = turns_mod.detect(curv, step, names, recipe.turns)
    turn_list = [t for t in turns_mod.apply_names(auto["turns"], recipe.turn_table, warnings)
                 if start_s < t["s_apex"] < finish_s]
    third = (finish_s - start_s) / 3.0
    sectors = [round(start_s + third, 1), round(start_s + 2 * third, 1)]

    curv_out = [round(c, 5) for c in curv]
    widths = cl.info_mod.track_json_widths(recipe, n, step, length, start_s, curv_out)
    pts_out = []
    for k in range(n):
        a, b = max(k - 1, 0), min(k + 1, n - 1)
        pts_out.append({"s": round(k * step, 3),
                        "p": [round(samples[k][0], 3), round(y[k], 3), round(samples[k][1], 3)],
                        "width": widths[k], "bank": 0.0,
                        "grade": round((y[b] - y[a]) / ((b - a) * step), 4), "curvature": curv_out[k]})
    climb = y[int(round(finish_s / step))] - y[int(round(start_s / step))]
    track = {
        "name": recipe.full_name, "length": round(length, 3), "official_length": round(run, 1),
        "closed": False, "direction": "point to point", "frame": cl.FRAME,
        "origin_latlon": [lat0, lon0], "origin_elevation_m": round(base, 2),
        "step": step, "start_s": round(start_s, 3), "finish_s": round(finish_s, 3),
        "sectors": sectors, "turns": turn_list, "elevation_range": round(max(y) - min(y), 2),
        "points": pts_out,
        "attribution": "Centreline (c) OpenStreetMap contributors (ODbL 1.0), ways "
                       + ", ".join(str(w) for w in recipe.osm_ways[:4])
                       + (" ..." if len(recipe.osm_ways) > 4 else "") + ". " + net.attribution(dataset),
    }
    recipe.length_m = round(finish_s - start_s)
    loop_ways = list(dict.fromkeys(node_ways))
    info = {
        "id": recipe.id, "recipe": recipe.source or None,
        "osm": {"relation": None, "loop_ways": loop_ways, "raw_length_m": round(run, 1),
                # terrain.plan_scale = track length / this: 1, the route is not scaled.
                "length_m": track["length"], "official_length_m": track["length"], "length_error": 0.0,
                "candidates": []},
        "start_finish_source": "recipe from / to nodes", "dem_dataset": dataset,
        "elevation": {"range_m": track["elevation_range"], "max_grade": max(p["grade"] for p in pts_out),
                      "min_grade": min(p["grade"] for p in pts_out), "origin_m": track["origin_elevation_m"]},
        "turns": {"official": recipe.turns, "mode": "auto", "auto": auto["turns"],
                  "auto_candidates": auto["candidates"]},
        "warnings": warnings,
    }
    log(f"route: {finish_s - start_s:.0f} m from start to finish ({len(loop_ways)} ways), "
        f"{n} points, climb {climb:+.0f} m ({dataset})")
    return track, info
