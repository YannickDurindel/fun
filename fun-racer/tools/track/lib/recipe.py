"""Per-track build recipe: everything the pipeline cannot derive from open data.

A recipe is a TOML file, tools/track/tracks/<id>.toml (see tools/track/README.md for the full
reference). Every key is optional except the OSM source and the official length, and those
too can come from the command line / assets/tracks/calendar.json:

    name = "Red Bull Ring"            # default: calendar.json entry for the id
    length_m = 4318                   # official lap length
    turns = 10                        # official turn count

    [osm]
    relation = 5309181                # or: ways = [..ordered loop..]  /  bbox = [w, s, e, n]
    exclude_ways = [123]

    [layout]
    direction = "clockwise"
    finish = [47.2203, 14.7667]       # lat, lon of the finish line
    sectors = [2352.2, 3219.5]

    [[turn]]                          # names only, or pinned apex positions with `s`
    id = "T3"
    name = "Remus"

    [road]
    base_width = 13.0
    [[road.override]]
    s = [1200, 1400]
    width = 15.0
"""
import json
import os
import re
import tomllib
from dataclasses import dataclass, field

from .net import BuildError

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
CALENDAR = os.path.join(ROOT, "assets", "tracks", "calendar.json")
# Other series keep their circuits in a calendar of their own (the entry carries no "series").
SERIES_CALENDARS = {
    s: os.path.join(ROOT, "assets", "tracks", f"calendar_{s}.json")
    for s in ("endurance", "junior", "formula_e", "indycar", "super_formula", "moto", "gt", "super_gt", "touring",
              "german_touring", "aus_touring", "nascar", "rally", "rallycross", "rally_raid", "hill_climb", "drift",
              "karting")
}
# "circuit": a circuit built only for other series' events (their calendar entry links it with
# "track"); no series lists it on its own, so it is not in the F1 list either.
SERIES = {"f1", "circuit"} | set(SERIES_CALENDARS)
RECIPE_DIR = os.path.join(ROOT, "tools", "track", "tracks")

TOP_KEYS = {"id", "series", "name", "full_name", "grand_prix", "country", "country_code", "city", "length_m",
            "turns", "osm", "layout", "elevation", "turn", "road", "terrain", "surroundings"}
SECTION_KEYS = {
    "surroundings": {"margin_m", "far_margin_m", "default_levels", "level_height_m", "tree_density",
                     "tree_species", "building", "exclude", "add", "roof"},
    "osm": {"relation", "ways", "bbox", "exclude_ways", "extra_ways", "avoid_nodes", "avoid_names",
            "ignore_oneway", "length_tolerance", "round", "open", "from", "to", "trace"},
    "layout": {"direction", "finish", "start", "start_offset_m", "sectors", "spline", "plan_sigma_m", "shift"},
    "elevation": {"dataset", "smooth_sigma_m", "override", "key", "key_join_m", "smooth"},
    "road": {"base_width", "grid_width", "crossfall", "camber_gain", "bank_keys", "width_keys",
             "override", "track_json_widths", "retaining_walls", "pair", "max_bank", "shoulder",
             "sections", "widths_from"},
    "terrain": {"near", "far", "smooth_sigma_m"},
}
TURN_KEYS = {"id", "name", "direction", "s"}
OVERRIDE_KEYS = {"s", "width", "bank", "blend", "note"}
ELEV_OVERRIDE_KEYS = {"s", "offset", "straighten", "blend", "note"}
ELEV_KEY_KEYS = {"s", "y", "abs", "blend", "join", "note"}
ELEV_SMOOTH_KEYS = {"s", "sigma_m", "blend", "note"}
SHIFT_KEYS = {"s", "lateral_m", "blend", "note"}
PAIR_KEYS = {"a", "b", "separation", "gap", "blend", "note"}
KEY_JOIN = 250.0      # m: [[elevation.key]] entries closer than this follow one curve
PAIR_GAP = 1.5        # m between the tarmac edges of a [[road.pair]]: the room of one wall
ROUND_KEYS = {"node", "to_node", "reach_m", "note"}
DIRECTIONS = {"clockwise", "anticlockwise"}
AUTO_BANK = 0.03      # rad: cad/track/banking.py MAX_BANK, the limit without road.max_bank
BANK_CEILING = 0.56   # rad: cad/track/banking.py BANK_CEILING


@dataclass
class Recipe:
    id: str
    series: str = "f1"
    name: str = ""
    full_name: str = ""
    grand_prix: str = ""
    country: str = ""
    country_code: str = ""
    city: str = ""
    length_m: float = 0.0
    turns: int | None = None
    # [osm]
    osm_relation: int | None = None
    osm_ways: list = field(default_factory=list)
    osm_bbox: list | None = None
    exclude_ways: list = field(default_factory=list)
    extra_ways: list = field(default_factory=list)   # ways the relation / box lacks
    avoid_nodes: list = field(default_factory=list)  # nodes the lap must not pass through
    avoid_names: list = field(default_factory=list)
    ignore_oneway: bool = False
    osm_trace: str = ""         # a hand-made outline (JSON file next to the recipes)
    osm_open: bool = False      # a point-to-point route (lib/route.py), not a lap
    osm_from: int | None = None # its two ends: OSM node ids on the ways
    osm_to: int | None = None
    length_tolerance: float = 0.03
    osm_round: list = field(default_factory=list)   # [[osm.round]]: {node, reach_m, to_node, note}
    # [layout]
    direction: str | None = None
    finish: list | None = None
    start: list | None = None
    start_offset_m: float | None = None
    sectors: list | None = None
    spline: str = "centripetal"
    plan_sigma_m: float | None = None   # [layout] plan_sigma_m: plan-view smoothing (default centreline.PLAN_SIGMA)
    # [elevation]
    dem_dataset: str | None = None
    elev_sigma_m: float = 45.0
    elev_overrides: list = field(default_factory=list)   # [[elevation.override]], see centreline.py
    elev_keys: list = field(default_factory=list)        # [[elevation.key]], sorted by s
    elev_key_join_m: float = KEY_JOIN
    elev_smooth: list = field(default_factory=list)      # [[elevation.smooth]]
    shifts: list = field(default_factory=list)           # [[layout.shift]]
    # [[turn]]
    turn_table: list = field(default_factory=list)
    # [road], [terrain]: plain dicts, read by cad/track/banking.py and lib/terrain.py
    road: dict = field(default_factory=dict)
    terrain: dict = field(default_factory=dict)
    surroundings: dict = field(default_factory=dict)   # [surroundings], read by lib/surroundings.py
    source: str = ""
    widths_info: dict | None = None   # [road] widths_from: what lib/ortho.road_width_keys did

    @property
    def turns_pinned(self):
        return bool(self.turn_table) and all("s" in t for t in self.turn_table)


def _entry_in(calendar_path, track_id):
    try:
        with open(calendar_path, encoding="utf-8") as f:
            cal = json.load(f)
    except OSError:
        return {}
    return next((t for t in cal.get("tracks", []) if t.get("id") == track_id), {})


def calendar_entry(track_id, calendar_path=CALENDAR):
    """The calendar entry of a circuit: from `calendar_path`, else from a series calendar
    (then with its "series")."""
    entry = _entry_in(calendar_path, track_id)
    if entry or calendar_path != CALENDAR:
        return entry
    for series, path in SERIES_CALENDARS.items():
        entry = _entry_in(path, track_id)
        if entry:
            return {**entry, "series": series}
    return {}


def _check_keys(where, d, allowed):
    unknown = sorted(set(d) - allowed)
    if unknown:
        raise BuildError(f"recipe: unknown key(s) {', '.join(unknown)} in {where} "
                         f"(allowed: {', '.join(sorted(allowed))})")


def _latlon(where, v):
    if v is None:
        return None
    if (not isinstance(v, list) or len(v) != 2 or not all(isinstance(x, (int, float)) for x in v)
            or not -90.0 <= v[0] <= 90.0 or not -180.0 <= v[1] <= 180.0):
        raise BuildError(f"recipe: {where} must be [lat, lon] in degrees")
    return [float(v[0]), float(v[1])]


def _tables(where, v):
    if not isinstance(v, list) or not all(isinstance(o, dict) for o in v):
        raise BuildError(f"recipe: {where} must be written as [[{where}]] tables")
    return [dict(o) for o in v]


def _num(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def _stretch(v, length):
    """True for [from, to]: two different distances inside the lap (the stretch may wrap)."""
    return (isinstance(v, list) and len(v) == 2 and all(_num(x) for x in v)
            and all(0.0 <= x < length for x in v) and v[0] != v[1])


def sets_widths(road):
    """True when the [road] table states a width anywhere: the road is then not the nominal
    13 m, and the drivers (who read track.json) have to know."""
    return (any(k in road for k in ("base_width", "grid_width", "width_keys"))
            or any("width" in o for o in road.get("override", [])))


def track_json_widths(road):
    """Whether track.json carries the built widths: ``[road] track_json_widths`` when it is
    written, otherwise on as soon as the table sets a width (see lib/info.py)."""
    v = road.get("track_json_widths")
    return sets_widths(road) if v is None else bool(v)


def from_dict(track_id, data, overrides=None, calendar_path=CALENDAR, source=""):
    """Recipe from parsed TOML ``data``, filled in from calendar.json and then from
    ``overrides`` (command-line values; None entries are ignored)."""
    if not re.fullmatch(r"[a-z0-9][a-z0-9_]*", track_id or ""):
        raise BuildError(f"track id '{track_id}' must be lower-case letters, digits and underscores")
    data = dict(data)
    _check_keys("the recipe", data, TOP_KEYS)
    if data.get("id", track_id) != track_id:
        raise BuildError(f"recipe id '{data['id']}' does not match the requested track '{track_id}'")
    for sec, allowed in SECTION_KEYS.items():
        if not isinstance(data.get(sec, {}), dict):
            raise BuildError(f"recipe: [{sec}] must be a table")
        _check_keys(f"[{sec}]", data.get(sec, {}), allowed)
    cal = calendar_entry(track_id, calendar_path)
    osm, lay, elev = data.get("osm", {}), data.get("layout", {}), data.get("elevation", {})

    def meta(key, default=""):
        return data.get(key, cal.get(key, default))

    r = Recipe(
        id=track_id, series=meta("series", "f1"), name=meta("name", track_id.replace("_", " ").title()),
        grand_prix=meta("grand_prix"), country=meta("country"),
        country_code=meta("country_code"), city=meta("city"),
        length_m=float(meta("length_m", 0.0)), turns=meta("turns", None),
        osm_relation=osm.get("relation"), osm_ways=list(osm.get("ways", [])),
        osm_bbox=osm.get("bbox"), exclude_ways=list(osm.get("exclude_ways", [])),
        extra_ways=list(osm.get("extra_ways", [])),
        avoid_nodes=list(osm.get("avoid_nodes", [])),
        avoid_names=list(osm.get("avoid_names", [])),
        ignore_oneway=bool(osm.get("ignore_oneway", False)),
        osm_trace=str(osm.get("trace", "")), osm_open=bool(osm.get("open", False)), osm_from=osm.get("from"), osm_to=osm.get("to"),
        length_tolerance=float(osm.get("length_tolerance", 0.03)),
        osm_round=osm.get("round", []),
        direction=lay.get("direction"), finish=_latlon("layout.finish", lay.get("finish")),
        start=_latlon("layout.start", lay.get("start")),
        start_offset_m=lay.get("start_offset_m"), sectors=lay.get("sectors"),
        spline=lay.get("spline", "centripetal"),
        plan_sigma_m=lay.get("plan_sigma_m"),
        dem_dataset=elev.get("dataset"), elev_sigma_m=float(elev.get("smooth_sigma_m", 45.0)),
        elev_overrides=[dict(o) for o in elev.get("override", [])],
        elev_keys=_tables("elevation.key", elev.get("key", [])),
        elev_key_join_m=elev.get("key_join_m", KEY_JOIN),
        elev_smooth=_tables("elevation.smooth", elev.get("smooth", [])),
        shifts=_tables("layout.shift", lay.get("shift", [])),
        turn_table=[dict(t) for t in data.get("turn", [])],
        road=dict(data.get("road", {})), terrain=dict(data.get("terrain", {})),
        surroundings=dict(data.get("surroundings", {})), source=source)
    for k, v in (overrides or {}).items():
        if v is not None:
            setattr(r, k, v)
    r.full_name = data.get("full_name") or f"{r.name} (Grand Prix circuit)"
    validate(r)
    _widths_from(r)
    return r


def _widths_from(r):
    """``[road] widths_from = "ortho_edges.json"``: the road widths traced from the orthophotos
    (lib/ortho.py, a product in assets/tracks/<id>/) replace ``width_keys``, which stay the
    estimate on the stretches where the trace is uncertain (ortho.road_width_keys)."""
    name = r.road.get("widths_from")
    if name is None:
        return
    if not isinstance(name, str) or os.path.basename(name) != name:
        raise BuildError("recipe: road.widths_from must be a file name in assets/tracks/<id>/")
    path = os.path.join(ROOT, "assets", "tracks", r.id, name)
    if not os.path.exists(path):
        raise BuildError(f"recipe: road.widths_from: {path} does not exist (python -m lib.ortho {r.id})")
    n = None
    tj = os.path.join(ROOT, "assets", "tracks", r.id, "track.json")
    if os.path.exists(tj):
        with open(tj, encoding="utf-8") as f:
            n = len(json.load(f)["points"])
    from . import ortho
    try:
        keys, info = ortho.road_width_keys(path, r.length_m, r.road.get("width_keys"), n)
    except ValueError as e:
        raise BuildError(f"recipe: road.widths_from: {e}") from e
    r.road["width_keys"] = keys
    r.widths_info = dict(info, source=name)


SURR_BUILDING_KEYS = {"osm", "height", "levels", "type", "remove", "note"}
SURR_EXCLUDE_KEYS = {"osm", "polygon", "note"}
SURR_ADD_KEYS = {"polygon", "height", "min_height", "kind", "note"}
SURR_ROOF_KEYS = {"s", "clear_height", "kind", "note"}
SURR_ADD_KINDS = {"building", "glass", "grandstand", "concrete", "metal", "screen", "light",   # solids
                  "grass", "forest", "water", "sand", "paved", "farmland", "rock", "gravel",   # ground
                  "scrub", "beach"}
SURR_ROOF_KINDS = {"tunnel", "overpass", "gallery_left", "gallery_right"}
SURR_TREE_SPECIES = {"mixed", "broadleaved", "needleleaved", "palm"}


def _number(v, lo, hi):
    return isinstance(v, (int, float)) and not isinstance(v, bool) and lo <= v <= hi


def _osm_ref(v):
    """An OSM object of the surroundings: a bare id (way or relation) or "way/123"."""
    return (isinstance(v, int) and not isinstance(v, bool) and v > 0) or (
        isinstance(v, str) and re.fullmatch(r"(node|way|relation)/[1-9][0-9]*", v) is not None)


def _latlon_ring(v):
    return (isinstance(v, list) and len(v) >= 3
            and all(isinstance(p, list) and len(p) == 2 and _number(p[0], -90.0, 90.0)
                    and _number(p[1], -180.0, 180.0) for p in v))


def validate_surroundings(r):
    """[surroundings]: see lib/surroundings.py for what the keys do."""
    sur = r.surroundings
    for key, lo, hi in (("margin_m", 50.0, 2000.0), ("far_margin_m", 0.0, 6000.0),
                        ("default_levels", 1, 60), ("level_height_m", 2.0, 6.0),
                        ("tree_density", 0.0, 1000.0)):
        if key in sur and not _number(sur[key], lo, hi):
            raise BuildError(f"recipe: surroundings.{key} must be a number between {lo} and {hi}")
    def one_of(v, allowed):
        return isinstance(v, str) and v in allowed

    if not one_of(sur.get("tree_species", "mixed"), SURR_TREE_SPECIES):
        raise BuildError("recipe: surroundings.tree_species must be one of "
                         + ", ".join(sorted(SURR_TREE_SPECIES)))
    tables = {}
    for key, allowed in (("building", SURR_BUILDING_KEYS), ("exclude", SURR_EXCLUDE_KEYS),
                         ("add", SURR_ADD_KEYS), ("roof", SURR_ROOF_KEYS)):
        tables[key] = sur.get(key, [])
        if not isinstance(tables[key], list) or not all(isinstance(o, dict) for o in tables[key]):
            raise BuildError(f"recipe: surroundings.{key} must be written as [[surroundings.{key}]] tables")
        for o in tables[key]:
            _check_keys(f"[[surroundings.{key}]]", o, allowed)
    for o in tables["building"]:
        if not _osm_ref(o.get("osm")) or not ({"height", "levels", "type", "remove"} & set(o)):
            raise BuildError("recipe: [[surroundings.building]] needs osm = <way or relation id> and "
                             "a height, levels, type and/or remove = true")
        if (("height" in o and not _number(o["height"], 0.5, 1000.0))
                or ("levels" in o and not _number(o["levels"], 1, 250))
                or ("type" in o and not isinstance(o["type"], str))
                or not isinstance(o.get("remove", False), bool)):
            raise BuildError("recipe: [[surroundings.building]] height is metres, levels a count, "
                             "type a building=* value, remove true / false")
    for o in tables["exclude"]:
        if ("osm" in o) == ("polygon" in o) or ("osm" in o and not _osm_ref(o["osm"])) or (
                "polygon" in o and not _latlon_ring(o["polygon"])):
            raise BuildError("recipe: [[surroundings.exclude]] needs either osm = <id> or "
                             "polygon = [[lat, lon], ...] (3 points or more)")
    for o in tables["add"]:
        if not _latlon_ring(o.get("polygon")) or not one_of(o.get("kind", "building"), SURR_ADD_KINDS):
            raise BuildError("recipe: [[surroundings.add]] needs polygon = [[lat, lon], ...] and a "
                             "kind out of " + ", ".join(sorted(SURR_ADD_KINDS)))
        if (("height" in o and not _number(o["height"], 0.2, 1000.0))
                or ("min_height" in o and not _number(o["min_height"], 0.0, 1000.0))):
            raise BuildError("recipe: [[surroundings.add]] height and min_height are metres")
        if "height" in o and o.get("min_height", 0.0) >= o["height"]:
            raise BuildError("recipe: [[surroundings.add]] min_height must be below height (both "
                             "are measured from the ground)")
    for o in tables["roof"]:
        s = o.get("s")
        if (not isinstance(s, list) or len(s) != 2 or not all(_number(x, 0.0, r.length_m) for x in s)
                or s[0] == s[1] or s[0] >= r.length_m or s[1] >= r.length_m):
            raise BuildError("recipe: [[surroundings.roof]] needs s = [from, to] inside the lap")
        if "clear_height" in o and not _number(o["clear_height"], 2.5, 40.0):
            raise BuildError("recipe: [[surroundings.roof]] clear_height is metres (2.5 to 40)")
        if not one_of(o.get("kind", "tunnel"), SURR_ROOF_KINDS):
            raise BuildError("recipe: [[surroundings.roof]] kind must be one of "
                             + ", ".join(sorted(SURR_ROOF_KINDS)))


def validate(r):
    if r.series not in SERIES:
        raise BuildError(f"recipe: series must be one of {', '.join(sorted(SERIES))}, "
                         f"not '{r.series}'")
    if r.length_m <= 0.0:
        raise BuildError(f"no official lap length for '{r.id}': it is not in assets/tracks/"
                         "calendar.json or a series calendar, so give length_m in the recipe or --length")
    if not 500.0 <= r.length_m <= 30000.0:
        raise BuildError(f"length_m = {r.length_m} m is not a plausible lap length")
    validate_surroundings(r)
    if r.turns is not None and (not isinstance(r.turns, int) or r.turns < 1):
        raise BuildError("recipe: turns must be a positive integer")
    if sum(bool(x) for x in (r.osm_relation, r.osm_ways, r.osm_bbox, r.osm_trace)) == 0:
        raise BuildError(f"no OSM source for '{r.id}': give --osm-relation N, or [osm] relation / "
                         "ways / bbox in the recipe (see tools/track/README.md)")
    if r.osm_open and not (r.osm_ways and isinstance(r.osm_from, int) and isinstance(r.osm_to, int)):
        raise BuildError("recipe: osm.open needs osm.ways and the node ids osm.from and osm.to")
    if r.osm_bbox is not None:
        b = r.osm_bbox
        if (not isinstance(b, list) or len(b) != 4 or not all(isinstance(x, (int, float)) for x in b)
                or not (b[0] < b[2] and b[1] < b[3])):
            raise BuildError("recipe: osm.bbox must be [west, south, east, north] in degrees")
    for name in ("osm_ways", "exclude_ways", "extra_ways", "avoid_nodes"):
        if not all(isinstance(w, int) and not isinstance(w, bool) for w in getattr(r, name)):
            raise BuildError(f"recipe: osm {name.replace('osm_', '')} must be a list of "
                             f"{'node' if name == 'avoid_nodes' else 'way'} ids")
    if r.osm_ways and (r.extra_ways or r.avoid_nodes):
        raise BuildError("recipe: osm.extra_ways / avoid_nodes steer the loop search and have no "
                         "effect on an explicit osm.ways list; remove one or the other")
    if r.road.get("sections", "analytic") not in ("analytic", "lidar"):
        raise BuildError('recipe: road.sections must be "analytic" (the default) or "lidar" (measured '
                         "cross-sections from lidar_road.json, cad/track/road_sections.py)")
    if r.road.get("sections") == "lidar" and "max_bank" in r.road:
        raise BuildError('recipe: road.sections = "lidar" measures the camber: drop road.max_bank')
    if not isinstance(r.road.get("retaining_walls", False), bool):
        raise BuildError("recipe: road.retaining_walls must be true or false")
    if r.direction is not None and r.direction not in DIRECTIONS:
        raise BuildError("recipe: layout.direction must be 'clockwise' or 'anticlockwise'")
    if r.spline not in ("centripetal", "uniform"):
        raise BuildError("recipe: layout.spline must be 'centripetal' or 'uniform'")
    if r.plan_sigma_m is not None and (not isinstance(r.plan_sigma_m, (int, float))
                                       or isinstance(r.plan_sigma_m, bool) or not 0.0 < r.plan_sigma_m <= 60.0):
        raise BuildError("recipe: layout.plan_sigma_m must be a distance in metres (above 0, at most 60)")
    if not isinstance(r.osm_round, list) or not all(isinstance(o, dict) for o in r.osm_round):
        raise BuildError("recipe: osm.round must be written as [[osm.round]] tables")
    for o in r.osm_round:
        _check_keys("[[osm.round]]", o, ROUND_KEYS)
        node, reach = o.get("node"), o.get("reach_m")
        if (not isinstance(node, int) or isinstance(node, bool) or isinstance(reach, bool)
                or not isinstance(reach, (int, float)) or not 1.0 <= reach <= 500.0):
            raise BuildError("recipe: [[osm.round]] needs node = <OSM node id> and reach_m = "
                             "<metres, 1 to 500>")
        to_node = o.get("to_node")
        if to_node is not None and (not isinstance(to_node, int) or isinstance(to_node, bool)
                                    or to_node == node):
            raise BuildError("recipe: [[osm.round]] to_node must be another OSM node id")
    if not 0.0 < r.length_tolerance < 0.5:
        raise BuildError("recipe: osm.length_tolerance is a fraction, e.g. 0.03")
    if r.sectors is not None:
        s = r.sectors
        if len(s) == 3 and s[0] == 0:
            s = s[1:]
        if (len(s) != 2 or not all(isinstance(x, (int, float)) for x in s)
                or not 0.0 < s[0] < s[1] < r.length_m):
            raise BuildError("recipe: layout.sectors must be [s1, s2], the distances in metres "
                             "where sectors 2 and 3 begin")
        r.sectors = [float(s[0]), float(s[1])]
    ids = set()
    for t in r.turn_table:
        _check_keys("[[turn]]", t, TURN_KEYS)
        if "id" not in t or not re.fullmatch(r"T[1-9][0-9]*", str(t["id"])):
            raise BuildError("recipe: every [[turn]] needs an id like \"T3\"")
        if t["id"] in ids:
            raise BuildError(f"recipe: turn {t['id']} is listed twice")
        ids.add(t["id"])
        if "direction" in t and t["direction"] not in ("left", "right"):
            raise BuildError(f"recipe: turn {t['id']} direction must be 'left' or 'right'")
        if "s" in t and not 0.0 <= float(t["s"]) < r.length_m:
            raise BuildError(f"recipe: turn {t['id']} s is outside the lap")
    pinned = [t for t in r.turn_table if "s" in t]
    if pinned and len(pinned) != len(r.turn_table):
        raise BuildError("recipe: either every [[turn]] has an `s` (the table then replaces the "
                         "automatic detection) or none has (names only)")
    if pinned:
        order = [float(t["s"]) for t in r.turn_table]
        if order != sorted(order) or [t["id"] for t in r.turn_table] != [f"T{i + 1}" for i in range(len(pinned))]:
            raise BuildError("recipe: pinned [[turn]] entries must be T1..Tn in lap order")
        if any("direction" not in t for t in r.turn_table):
            raise BuildError("recipe: pinned [[turn]] entries need a direction")
    for key in ("bank_keys", "width_keys"):
        keys = r.road.get(key)
        if keys is None:
            continue
        ok = isinstance(keys, list) and len(keys) >= 2 and all(
            isinstance(k, list) and len(k) in (2, 3) and all(isinstance(x, (int, float)) for x in k[:2])
            for k in keys)
        if not ok or [k[0] for k in keys] != sorted({k[0] for k in keys}) or keys[-1][0] >= r.length_m or keys[0][0] < 0:
            raise BuildError(f"recipe: road.{key} must be [[s, value, \"note\"], ...] with s "
                             "ascending inside the lap")
    for key, lo, hi in (("crossfall", 0.0, 0.03), ("camber_gain", 0.0, 10.0), ("base_width", 6.0, 30.0),
                        ("grid_width", 6.0, 30.0), ("max_bank", AUTO_BANK, BANK_CEILING),
                        ("shoulder", 0.0, 10.0)):
        v = r.road.get(key)
        if v is not None and (isinstance(v, bool) or not isinstance(v, (int, float)) or not lo <= v <= hi):
            raise BuildError(f"recipe: road.{key} must be a number between {lo} and {hi}"
                             + (" (radians; 0.015 = 1.5 %)" if key == "crossfall" else "")
                             + (" (radians; 0.314 = 18 degrees)" if key == "max_bank" else ""))
    # Banking steeper than the automatic camber has to be declared (cad/track/banking.py).
    bank_limit = float(r.road.get("max_bank", AUTO_BANK))
    declared = [k[1] for k in r.road.get("bank_keys") or []]
    declared += [o["bank"] for o in r.road.get("override", [])
                 if isinstance(o, dict) and isinstance(o.get("bank"), (int, float))]
    if any(abs(b) > bank_limit + 1e-9 for b in declared):
        raise BuildError(f"recipe: a bank of {max(declared, key=abs):+g} rad exceeds the track's limit of "
                         f"{bank_limit:g} rad. Real banking is declared with road.max_bank (radians, "
                         f"up to {BANK_CEILING}; 18 degrees = 0.314), see tools/track/README.md")
    if not isinstance(r.road.get("track_json_widths", False), bool):
        raise BuildError("recipe: road.track_json_widths must be true or false")
    if not isinstance(r.road.get("override", []), list):
        raise BuildError("recipe: road.override must be written as [[road.override]] tables")
    for o in r.road.get("override", []):
        _check_keys("[[road.override]]", o, OVERRIDE_KEYS)
        s = o.get("s")
        if (not isinstance(s, list) or len(s) != 2 or not all(isinstance(x, (int, float)) for x in s)
                or "width" not in o and "bank" not in o):
            raise BuildError("recipe: [[road.override]] needs s = [from, to] and a width and/or bank")
    for o in r.elev_overrides:
        _check_keys("[[elevation.override]]", o, ELEV_OVERRIDE_KEYS)
        s = o.get("s")
        if (not isinstance(s, list) or len(s) != 2 or not all(isinstance(x, (int, float)) for x in s)
                or not all(0.0 <= x < r.length_m for x in s) or s[0] == s[1]
                or not (o.get("straighten") or o.get("offset"))):
            raise BuildError("recipe: [[elevation.override]] needs s = [from, to] inside the lap and "
                             "an offset (metres) and/or straighten = true")
        if (not isinstance(o.get("offset", 0.0), (int, float)) or not isinstance(o.get("straighten", False), bool)
                or not isinstance(o.get("blend", 0.0), (int, float)) or o.get("blend", 0.0) < 0.0):
            raise BuildError("recipe: [[elevation.override]] offset and blend are metres (blend >= 0), "
                             "straighten is true / false")
    _validate_size_tools(r)
    for key in ("near", "far"):
        b = r.terrain.get(key)
        if b is not None and (not isinstance(b, list) or len(b) != 4 or not (b[0] < b[1] and b[2] < b[3])):
            raise BuildError(f"recipe: terrain.{key} must be [x0, x1, z0, z1] in metres")
    sigma = r.terrain.get("smooth_sigma_m")
    if sigma is not None and (isinstance(sigma, bool) or not isinstance(sigma, (int, float)) or sigma < 0):
        raise BuildError("recipe: terrain.smooth_sigma_m must be a distance in metres (0 or more)")


def _validate_size_tools(r):
    """[[elevation.key]], [[elevation.smooth]], [[layout.shift]] and [[road.pair]]."""
    if not _num(r.elev_key_join_m) or r.elev_key_join_m < 0.0:
        raise BuildError("recipe: elevation.key_join_m is a distance in metres (0 or more)")
    seen = set()
    for o in r.elev_keys:
        _check_keys("[[elevation.key]]", o, ELEV_KEY_KEYS)
        s = o.get("s")
        if (not _num(s) or not 0.0 <= s < r.length_m or ("y" in o) == ("abs" in o)
                or not _num(o.get("y", o.get("abs")))):
            raise BuildError("recipe: [[elevation.key]] needs s (metres, inside the lap) and either "
                             "y (metres above the finish line) or abs (metres above sea level)")
        if (not _num(o.get("blend", 1.0)) or o.get("blend", 1.0) <= 0.0
                or not isinstance(o.get("join", False), bool)):
            raise BuildError("recipe: [[elevation.key]] blend is metres (> 0), join is true / false")
        if s in seen:
            raise BuildError(f"recipe: two [[elevation.key]] entries at s = {s:g}")
        seen.add(s)
        if s == 0.0 and o.get("y", 0.0) != 0.0:
            raise BuildError("recipe: an [[elevation.key]] at s = 0 is the finish line itself: its y "
                             "is 0 by definition (use abs to pin its height above sea level)")
    r.elev_keys.sort(key=lambda o: o["s"])
    for o in r.elev_smooth:
        _check_keys("[[elevation.smooth]]", o, ELEV_SMOOTH_KEYS)
        sigma = o.get("sigma_m")
        if (not _stretch(o.get("s"), r.length_m) or not _num(sigma) or not 0.0 <= sigma <= 500.0
                or not _num(o.get("blend", 0.0)) or o.get("blend", 0.0) < 0.0):
            raise BuildError("recipe: [[elevation.smooth]] needs s = [from, to] inside the lap and "
                             "sigma_m (metres, 0 to 500); blend is metres (0 or more)")
    for o in r.shifts:
        _check_keys("[[layout.shift]]", o, SHIFT_KEYS)
        lat = o.get("lateral_m")
        if (not _stretch(o.get("s"), r.length_m) or not _num(lat) or not 0.0 < abs(lat) <= 30.0
                or not _num(o.get("blend", 1.0)) or o.get("blend", 1.0) <= 0.0):
            raise BuildError("recipe: [[layout.shift]] needs s = [from, to] inside the lap and "
                             "lateral_m (metres, + = to the right, at most 30); blend is metres (> 0)")
    pairs = r.road.get("pair", [])
    if not isinstance(pairs, list) or not all(isinstance(o, dict) for o in pairs):
        raise BuildError("recipe: road.pair must be written as [[road.pair]] tables")
    for o in pairs:
        _check_keys("[[road.pair]]", o, PAIR_KEYS)
        if not _stretch(o.get("a"), r.length_m) or not _stretch(o.get("b"), r.length_m):
            raise BuildError("recipe: [[road.pair]] needs a = [from, to] and b = [from, to], the two "
                             "stretches that run side by side (metres, inside the lap)")
        (a0, a1), (b0, b1) = o["a"], o["b"]
        span = (a1 - a0) % r.length_m
        if ((b0 - a0) % r.length_m <= span or (b1 - a0) % r.length_m <= span
                or (a0 - b0) % r.length_m <= (b1 - b0) % r.length_m):
            raise BuildError("recipe: the stretches a and b of a [[road.pair]] must not overlap")
        sep, gap = o.get("separation"), o.get("gap", PAIR_GAP)
        if sep is not None and (not _num(sep) or not 6.0 <= sep <= 60.0):
            raise BuildError("recipe: [[road.pair]] separation is the distance between the two "
                             "centrelines, 6 to 60 m")
        if (not _num(gap) or not 0.5 <= gap <= 30.0 or not _num(o.get("blend", 1.0))
                or o.get("blend", 1.0) <= 0.0):
            raise BuildError("recipe: [[road.pair]] gap is the room between the two tarmac edges "
                             "(0.5 to 30 m: a wall stands in it); blend is metres (> 0)")


def load(track_id, path=None, overrides=None, calendar_path=CALENDAR):
    """Recipe for ``track_id`` from ``path`` (default tools/track/tracks/<id>.toml; a missing
    default file just means "no overrides")."""
    data, source = {}, ""
    default = os.path.join(RECIPE_DIR, f"{track_id}.toml")
    if path is None and os.path.exists(default):
        path = default
    if path is not None:
        try:
            with open(path, "rb") as f:
                data = tomllib.load(f)
        except OSError as e:
            raise BuildError(f"cannot read recipe {path}: {e}") from e
        except tomllib.TOMLDecodeError as e:
            raise BuildError(f"recipe {path} is not valid TOML: {e}") from e
        source = os.path.relpath(path, ROOT) if os.path.abspath(path).startswith(ROOT) else str(path)
    return from_dict(track_id, data, overrides, calendar_path, source)
