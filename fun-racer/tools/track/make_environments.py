#!/usr/bin/env python3
"""Writes a default environment.json (the "detailed" look) for every built track that has
none, picked from a climate table. Hand-written files are never touched; files written here
carry the same keys, so they can be edited by hand afterwards (delete one to regenerate it).

  python3 tools/track/make_environments.py [--dry-run] [id ...]
"""
import json, pathlib, sys, tomllib, zlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
CLEAR = CLOUDY = "kloofendal_48d_partly_cloudy_puresky"

def pal(**kw):
    return {k: [list(v[0]), list(v[1])] for k, v in kw.items()}

CLIMATES = {
    "temperate": dict(sky=CLOUDY, grass=(.16, .30, .09), dry=(.32, .34, .15), trees=None,
        palette=pal(grass=((.16, .28, .09), (.24, .36, .13)))),
    "nordic": dict(sky=CLOUDY, grass=(.14, .26, .10), dry=(.28, .30, .15),
        trees={"conifer": 5, "broadleaf": 1},
        palette=pal(grass=((.14, .26, .10), (.22, .32, .13)), forest=((.05, .12, .06), (.09, .18, .08)))),
    "mediterranean": dict(sky=CLEAR, grass=(.30, .33, .13), dry=(.52, .43, .22),
        trees={"broadleaf": 2, "cypress": 1, "bush": 3, "conifer": 1},
        palette=pal(grass=((.40, .38, .18), (.55, .46, .25)), farmland=((.52, .44, .22), (.66, .54, .30)),
                    scrub=((.29, .32, .15), (.45, .40, .22)), gravel=((.60, .50, .36), (.70, .60, .45)))),
    "savanna": dict(sky=CLEAR, grass=(.42, .38, .17), dry=(.62, .47, .26), trees={"bush": 5, "broadleaf": 1},
        palette=pal(grass=((.52, .43, .20), (.66, .52, .28)), scrub=((.34, .33, .15), (.50, .40, .22)),
                    gravel=((.60, .40, .24), (.70, .50, .32)), sand=((.70, .48, .28), (.78, .58, .36)))),
    "tropical": dict(sky=CLOUDY, grass=(.14, .31, .08), dry=(.28, .37, .12),
        trees={"palm": 3, "broadleaf": 3, "bush": 2},
        palette=pal(grass=((.14, .30, .08), (.24, .40, .12)), sand=((.62, .34, .20), (.72, .44, .28)))),
    "desert": dict(preset="desert", sky=CLEAR, grass=(.70, .56, .36), dry=(.80, .67, .45),
        trees={"bush": 4, "palm": 1}, density=.25, palette={}),
    "rocky_desert": dict(preset="desert", sky=CLEAR, grass=(.55, .43, .30), dry=(.66, .52, .37),
        trees={"bush": 5}, density=.3,
        palette=pal(grass=((.54, .43, .30), (.68, .55, .39)), sand=((.66, .50, .34), (.76, .61, .43)),
                    rock=((.42, .31, .23), (.60, .45, .32)))),
    "alpine": dict(sky=CLEAR, grass=(.25, .30, .12), dry=(.45, .38, .22), trees={"conifer": 5, "bush": 2},
        palette=pal(grass=((.27, .31, .13), (.45, .38, .22)), rock=((.44, .31, .25), (.60, .46, .37)),
                    gravel=((.52, .38, .30), (.64, .50, .40)))),
    "snow": dict(sky=CLOUDY, grass=(.82, .85, .89), dry=(.90, .92, .95), trees={"conifer": 6, "broadleaf": 1},
        stripes=False,
        palette={k: [[.80, .83, .88], [.92, .94, .97]] for k in
                 ("grass", "farmland", "scrub", "gravel", "sand", "rock", "beach", "urban")}
                | pal(forest=((.55, .60, .64), (.72, .76, .80)))),
}
BY_ID = {
    "raid_liwa": "desert", "raid_erfoud": "desert", "raid_yanbu": "rocky_desert", "raid_zonda": "rocky_desert",
    "raid_alentejo": "mediterranean", "rally_al_hada": "rocky_desert", "rally_naivasha": "savanna",
    "rally_vasterbotten": "snow", "rally_turini": "alpine", "pikes_peak": "alpine",
    "utah_motorsports": "rocky_desert", "rally_itapua": "tropical", "rally_lamia": "mediterranean",
    "rally_monte_lerno": "mediterranean", "rally_gran_canaria": "mediterranean", "aragon": "mediterranean",
    "valencia": "mediterranean", "jarama": "mediterranean", "madring": "mediterranean",
    "wanneroo": "mediterranean", "the_bend": "mediterranean", "coronado": "mediterranean",
    "hidden_valley": "savanna", "irwindale": "mediterranean",
}
BY_COUNTRY = {
    "nordic": "SE NO FI EE LV", "mediterranean": "ES PT GR", "tropical": "TH ID MY BR PY MX IN SG",
    "desert": "SA AE QA BH MA", "savanna": "KE ZA", 
}
SOUTHERN = {"AU", "NZ", "AR", "BR", "PY", "CL", "ZA"}

def climate_of(tid, cc):
    if tid in BY_ID:
        return BY_ID[tid]
    for name, codes in BY_COUNTRY.items():
        if cc in codes.split():
            return name
    return "temperate"

SURFACES = {s: ids.split() for s, ids in {
    "gravel": "rally_fafe rally_biobio rally_lamia rally_monte_lerno rally_otepaa rally_ouninpohja raid_alentejo raid_zonda",
    "red_gravel": "rally_itapua rally_naivasha",
    "sand": "raid_liwa raid_erfoud raid_yanbu rally_al_hada",
    "snow": "rally_vasterbotten",
}.items()}
PUBLIC_ROADS = ("rally_turini rally_platak rally_toyota rally_gran_canaria ecce_homo falperra les_rangiers "
                "osnabrueck pikes_peak rechberg shelsley_walsh trento_bondone goodwood_hill").split()

def build(tid, cc):
    c = CLIMATES[climate_of(tid, cc)]
    h = zlib.crc32(tid.encode())          # a stable, different sun for each venue
    south = cc in SOUTHERN
    elevation = (32 if c["sky"] == CLEAR else 46) + h % 9
    azimuth = ((340 if south else 160) + (h >> 8) % 60) % 360
    if tid == "rally_vasterbotten":
        elevation = 16
    env = {"preset": c.get("preset", "temperate_day"), "look": "detailed",
           "sun": {"azimuth_deg": azimuth, "elevation_deg": elevation, "color": [1.0, 0.95, 0.87], "energy": 1.55},
           "realistic": {"sky": {"hdri": c["sky"], "hdri_energy": 1.0},
                         "verge": {"grass_color": list(c["grass"]), "dry_color": list(c["dry"])}},
           "verge": {"grass_color": list(c["grass"]), "dry_color": list(c["dry"])}}
    if c["palette"]:
        env["terrain_palette"] = c["palette"]
        env["realistic"]["terrain_palette"] = c["palette"]
    if c["trees"]:
        env["trees"] = {"mix": c["trees"], "density": c.get("density", 1.0)}
    if c.get("stripes") is False or c.get("preset") == "desert" or climate_of(tid, cc) in ("savanna", "alpine"):
        env["mowing_stripes"] = False
    for surface, ids in SURFACES.items():
        if tid in ids:
            env["surface"], env["roadside"] = surface, "stage"
    if tid in PUBLIC_ROADS:
        env["roadside"] = "road"
    if env.get("roadside"):
        env["mowing_stripes"] = False
    return env

def main():
    args = [a for a in sys.argv[1:] if not a.startswith("-")]
    n = 0
    for d in sorted((ROOT / "assets/tracks").iterdir()):
        tid = d.name
        out = d / "environment.json"
        if not (d / "track.json").exists() or out.exists() or (args and tid not in args):
            continue
        recipe = ROOT / "tools/track/tracks" / f"{tid}.toml"
        info = d / "track_info.json"
        cc = ""
        if info.exists():
            cc = json.loads(info.read_text()).get("country_code", "")
        if not cc and recipe.exists():
            cc = tomllib.loads(recipe.read_text()).get("country_code", "")
        n += 1
        if "--dry-run" in sys.argv:
            print(tid, cc, climate_of(tid, cc))
        else:
            out.write_text(json.dumps(build(tid, cc), indent=1) + "\n")
    print(n, "environment files")

if __name__ == "__main__":
    main()
