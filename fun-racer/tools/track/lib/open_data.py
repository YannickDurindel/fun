"""Surroundings sources used when the public Overpass servers cannot answer:

* nearby features from the main OpenStreetMap API (/map, tiled), rewritten into the cache
  file the surroundings step reads, filtered like ``surroundings.near_query``;
* ground cover and woods from ESA WorldCover 2021 v200 (10 m satellite classification,
  (c) ESA WorldCover project, CC BY 4.0), cached as raw/worldcover.npz and laid under the
  OpenStreetMap shapes. It also replaces the "far" Overpass query.

``build_track.py <id> --steps surroundings --offline`` then needs no network.
"""
import copy, http.client, io, math, os, socket, time, urllib.error, urllib.parse, urllib.request
import xml.etree.ElementTree as ET

import numpy as np

from . import surroundings as sur

_getaddrinfo = socket.getaddrinfo
socket.getaddrinfo = lambda host, port, family=0, *a, **k: _getaddrinfo(host, port, socket.AF_INET, *a, **k)

FILE = "worldcover.npz"
ATTRIBUTION = " Ground cover (c) ESA WorldCover 2021 (CC BY 4.0), contains modified Copernicus Sentinel data."
WC_URL = ("https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021/map/"
          "ESA_WorldCover_10m_2021_v200_{tile}_Map.tif")
OSM_MAP = "https://api.openstreetmap.org/api/0.6/map?bbox={:.6f},{:.6f},{:.6f},{:.6f}"
UA = {"User-Agent": "fun-racer/0.1 (track builder)"}

NATURAL = ("wood water bay scrub heath grassland fell wetland sand dune desert beach shoal bare_rock "
           "scree rock shingle mud tree_row").split()
LEISURE = "bleachers park garden pitch golf_course playground common swimming_pool".split()
MAN_MADE = ("pier breakwater groyne tower communications_tower mast chimney water_tower lighthouse "
            "silo storage_tank flagpole crane").split()


def _wanted(kind, t):
    if kind == "node":
        return (t.get("natural") == "tree" or t.get("highway") == "street_lamp"
                or t.get("man_made") in MAN_MADE or t.get("power") == "tower")
    if any(k in t for k in ("building", "building:part", "landuse", "golf")):
        return True
    if t.get("leisure") in LEISURE or t.get("natural") in NATURAL or t.get("man_made") in MAN_MADE:
        return True
    if t.get("amenity") == "parking" or t.get("place") == "square":
        return True
    if t.get("waterway") in ("river", "canal", "stream", "riverbank", "dock"):
        return True
    if kind == "way":
        return ("highway" in t or t.get("railway") in ("rail", "light_rail", "narrow_gauge")
                or t.get("aeroway") in ("runway", "taxiway", "apron"))
    return t.get("aeroway") in ("runway", "taxiway", "apron")


def _map_xml(box, log, depth=0):
    """The /map answers covering box (s, w, n, e); a box the server refuses is quartered."""
    s, w, n, e = box
    url = OSM_MAP.format(w, s, e, n)
    for attempt in range(5):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=180) as r:
                body = r.read()
            time.sleep(1.5)
            return [body]
        except urllib.error.HTTPError as err:
            if err.code == 400 and depth < 4:
                return [b for q in sur.quarters(box) for b in _map_xml(q, log, depth + 1)]
            if err.code not in (429, 500, 502, 503, 504, 509):
                raise
            log(f"  /map HTTP {err.code}, waiting")
        except OSError as err:
            log(f"  /map {err}, waiting")
        time.sleep(30 * (attempt + 1))
    raise RuntimeError("the OpenStreetMap /map request kept failing")


def overpass_like(box, log=print):
    nodes, ways, rels, ntags = {}, {}, {}, {}
    for body in _map_xml(box, log):
        root = ET.fromstring(body)
        for el in root:
            if el.tag not in ("node", "way", "relation"):
                continue
            i = int(el.get("id"))
            tags = {c.get("k"): c.get("v") for c in el.findall("tag")}
            if el.tag == "node":
                nodes[i] = (float(el.get("lat")), float(el.get("lon")))
                if tags:
                    ntags[i] = tags
            elif el.tag == "way":
                ways[i] = ([int(c.get("ref")) for c in el.findall("nd")], tags)
            else:
                rels[i] = ([(c.get("type"), int(c.get("ref")), c.get("role")) for c in el.findall("member")], tags)

    def geometry(i):
        return [{"lat": nodes[k][0], "lon": nodes[k][1]} for k in ways[i][0] if k in nodes]

    out = [{"type": "node", "id": i, "lat": nodes[i][0], "lon": nodes[i][1], "tags": t}
           for i, t in ntags.items() if _wanted("node", t)]
    for i, (_, t) in ways.items():
        g = geometry(i)
        if t and len(g) >= 2 and _wanted("way", t):
            out.append({"type": "way", "id": i, "tags": t, "geometry": g})
    for i, (members, t) in rels.items():
        if t.get("type") != "multipolygon" or not _wanted("relation", t):
            continue
        m = [{"type": "way", "ref": r, "role": role, "geometry": geometry(r)}
             for k, r, role in members if k == "way" and r in ways]
        if m:
            out.append({"type": "relation", "id": i, "tags": t, "members": m})
    return {"elements": out, "osm3s": {"timestamp_osm_base": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}}


class _HttpFile(io.RawIOBase):
    """A remote file read by range requests over IPv4 (GDAL's own HTTP fails where the
    machine has an IPv6 address but no IPv6 route). Blocks of 256 kB are kept."""
    BLOCK = 1 << 18

    def __copy__(self):
        g = io.RawIOBase.__new__(type(self))
        g.__dict__.update(self.__dict__)
        return g

    _conns = {}

    def __init__(self, url):
        self.url, self.pos, self.blocks = url, 0, {}
        self.blocks[0], self.size = self._get(0)

    def _get(self, k):
        """(bytes of block k, size of the file); one connection per server is kept open."""
        u = urllib.parse.urlsplit(self.url)
        rng = f"bytes={k * self.BLOCK}-{(k + 1) * self.BLOCK - 1}"
        for attempt in range(10):
            try:
                c = self._conns.get(u.netloc)
                if c is None:
                    c = self._conns[u.netloc] = http.client.HTTPSConnection(u.netloc, timeout=40)
                c.request("GET", u.path, headers=dict(UA, Range=rng))
                r = c.getresponse()
                body = r.read()
                if r.status in (200, 206):
                    return body, int(r.headers["Content-Range"].split("/")[1])
                if r.status in (403, 404):
                    raise FileNotFoundError(self.url)
                raise OSError(f"HTTP {r.status}")
            except FileNotFoundError:
                raise
            except (OSError, http.client.HTTPException):
                self._conns.pop(u.netloc, None)
                if attempt == 9:
                    raise
                time.sleep(2 * (attempt + 1))

    def close(self):
        pass        # the blocks stay for the next window of the same tile

    def readable(self): return True
    def seekable(self): return True
    def tell(self): return self.pos

    def seek(self, off, whence=0):
        self.pos = off + (0, self.pos, self.size)[whence]
        return self.pos

    def read(self, n=-1):
        end = self.size if n is None or n < 0 else min(self.size, self.pos + n)
        out = []
        while self.pos < end:
            k = self.pos // self.BLOCK
            if k not in self.blocks:
                self.blocks[k] = self._get(k)[0]
            a = self.pos - k * self.BLOCK
            piece = self.blocks[k][a:a + end - self.pos]
            if not piece:
                break
            out.append(piece)
            self.pos += len(piece)
        return b"".join(out)


_tiles = {}


def _opener(path, mode="rb"):
    """The cached remote tile, rewound; GDAL's side files do not exist."""
    f = _tiles.get(path)
    if f is None:
        raise FileNotFoundError(path)
    g = copy.copy(f)        # a new reader sharing the blocks (GDAL tracks each object)
    g.pos = 0
    return g


def _wc_window(box, res):
    """WorldCover classes over (s, w, n, e) on a grid of ``res`` degrees, row 0 = north."""
    import rasterio
    from rasterio.enums import Resampling
    from rasterio.windows import from_bounds
    s, w, n, e = box
    ny, nx = int(math.ceil((n - s) / res)), int(math.ceil((e - w) / res))
    out = np.full((ny, nx), 255, dtype=np.uint8)
    for la in range(int(math.floor(s / 3)) * 3, int(math.floor(n / 3)) * 3 + 1, 3):
        for lo in range(int(math.floor(w / 3)) * 3, int(math.floor(e / 3)) * 3 + 1, 3):
            cs, cn, cw, ce = max(s, la), min(n, la + 3), max(w, lo), min(e, lo + 3)
            j0, j1 = int(round((n - cn) / res)), min(ny, int(round((n - cs) / res)))
            i0, i1 = int(round((cw - w) / res)), min(nx, int(round((ce - w) / res)))
            if j1 <= j0 or i1 <= i0:
                continue
            tile = f"{'N' if la >= 0 else 'S'}{abs(la):02d}{'E' if lo >= 0 else 'W'}{abs(lo):03d}"
            url = WC_URL.format(tile=tile)
            try:
                if url not in _tiles:
                    _tiles[url] = _HttpFile(url)
                with rasterio.open(url, opener=_opener) as src:
                    out[j0:j1, i0:i1] = src.read(1, window=from_bounds(cw, cs, ce, cn, src.transform),
                                                 out_shape=(j1 - j0, i1 - i0), resampling=Resampling.nearest,
                                                 boundless=True, fill_value=0)
            except FileNotFoundError:
                out[j0:j1, i0:i1] = 80          # no tile = open ocean
    return out


def prefetch(recipe, out_dir, fetcher, log=print):
    cfg = sur.settings(recipe)
    _, proj, ground = sur._context(recipe, out_dir)
    q = sur.queries(proj, ground.near_rect, ground.far_rect, cfg["far_margin_m"])
    os.makedirs(fetcher.path(""), exist_ok=True)
    near_q, nb, near_name = q["near"][:3]
    if not fetcher.cached(near_name):
        res = overpass_like(nb, log)
        fetcher.write(near_name, sur.reduce_overpass(res, nb, tol=0.4, building_tol=0.1, query="OSM API /map"))
        log(f"  near: {len(res['elements'])} features from the OpenStreetMap API")
    far_q, fb, far_name = q["far"][:3]
    if not fetcher.cached(far_name):
        fetcher.write(far_name, sur.reduce_overpass({"elements": [], "osm3s": {}}, fb, tol=10.0,
                                                    query="replaced by ESA WorldCover"))
    path = fetcher.path(FILE)
    if not os.path.exists(path):
        near_res, far_res = 1.0 / 12000.0, 1.0 / 3000.0
        np.savez_compressed(path, near=_wc_window(nb, near_res), near_box=nb, near_res=near_res,
                            far=_wc_window(fb, far_res), far_box=fb, far_res=far_res)
    gd = fetcher.path(".gdignore")
    if not os.path.exists(gd):
        fetcher.write(".gdignore", b"")


# ---------------------------------------------------------------------- used by the build

def paint_worldcover(raster, proj, path, name):
    """Lays the satellite classes under whatever the map paints afterwards."""
    d = np.load(path)
    wc, box, res = d[name], d[name + "_box"], float(d[name + "_res"])
    s, w, n, e = box
    # The projection is linear in latitude and longitude over one track.
    x0, z0 = proj.to_xz(np.array([s]), np.array([w]))
    x1, z1 = proj.to_xz(np.array([n]), np.array([e]))
    xs = raster.x0 + (np.arange(raster.nx) + 0.5) * raster.step
    zs = raster.z0 + (np.arange(raster.nz) + 0.5) * raster.step
    gx, gz = np.meshgrid(xs, zs)
    # A few metres of seeded jitter breaks up the 10 m squares at the edges of woods.
    rng = np.random.default_rng(7)
    from scipy.ndimage import gaussian_filter
    def wobble():
        a = gaussian_filter(rng.standard_normal(gx.shape), 3.0)
        return a / max(a.std(), 1e-9) * 4.0
    lon = w + (gx + wobble() - x0[0]) / (x1[0] - x0[0]) * (e - w)
    lat = s + (gz + wobble() - z0[0]) / (z1[0] - z0[0]) * (n - s)
    i = np.clip(((lon - w) / res).astype(np.int64), 0, wc.shape[1] - 1)
    j = np.clip(((n - lat) / res).astype(np.int64), 0, wc.shape[0] - 1)
    v = wc[j, i]
    desert = np.mean(v == 60) > 0.5
    table = {10: (sur.FOREST, sur.T_MIXED), 20: (sur.SCRUB, sur.T_SCRUB), 30: (sur.GRASS, sur.T_NONE),
             40: (sur.FARMLAND, sur.T_NONE), 50: (sur.PAVED if name == "far" else sur.GRASS, sur.T_NONE),
             60: (sur.SAND if desert else sur.GRAVEL, sur.T_NONE), 70: (sur.ROCK, sur.T_NONE),
             80: (sur.WATER, sur.T_NONE), 90: (sur.GRASS, sur.T_NONE), 95: (sur.FOREST, sur.T_MIXED),
             100: (sur.ROCK, sur.T_NONE), 0: (sur.WATER, sur.T_NONE)}
    for code, (cls, trees) in table.items():
        m = v == code
        raster.cls[m] = cls
        raster.trees[m] = trees


def grandstands(corridor, log=print):
    """Footprints of up to three stands along the start straight, for a circuit whose map has
    none: [(n, 2) rings]. A place is skipped where any part of the lap comes too close."""
    n, step = corridor.n, corridor.step
    rings = []
    for s0 in (-190.0, -75.0, 45.0, 170.0):
        for side in (1.0, -1.0):
            idx = (np.arange(0, int(90.0 / step)) + int(round(s0 / step))) % n
            if np.abs(corridor.turn[idx]).max() > 1.0 / 400.0:
                continue
            back, front = [], []
            for k in idx[::max(1, int(10.0 / step))]:
                off = corridor.half[k] + 17.0
                front.append(corridor.xz[k] + side * corridor.right[k] * off)
                back.append(corridor.xz[k] + side * corridor.right[k] * (off + 13.0))
            pts = np.array(front + back)
            clear = corridor.tree.query(pts)[0].min()
            if clear < corridor.half.max() + 8.0:
                continue
            rings.append(np.array(front + back[::-1]))
            break
        if len(rings) == 3:
            break
    return rings
