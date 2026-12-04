#!/usr/bin/env python3
"""Splits the full web export into a first download and one pack per track.

    split_pack.py FULL.pck PROJECT_DIR WORK_DIR

Every file of the full export is verified against the checksum stored in it and ends up in
exactly one pack. Writes WORK_DIR/files/... , WORK_DIR/plan.json (for make_packs.gd).
"""
import hashlib
import json
import re
import struct
import sys
from pathlib import Path

BASE_TRACK_FILES = {"track_info.json"}                 # the menus read it for every track
THIN = 8   # the first download carries every 8th centreline point, enough for the menu maps
LIMIT = 100_000_000                                    # GitHub rejects larger files
RAW = ("landcover.png", "landcover_far.png")           # read as raw PNG by terrain.gd


def read_pck(path):
    with open(path, "rb") as f:
        magic, version = struct.unpack("<4sI", f.read(8))
        if magic != b"GDPC" or version not in (2, 3, 4):
            sys.exit(f"unsupported pack: {magic} v{version}")
        f.read(12)
        flags, file_base = struct.unpack("<IQ", f.read(12))
        dir_offset = struct.unpack("<Q", f.read(8))[0] if version >= 3 else None
        f.read(64)
        if dir_offset is not None:
            f.seek(dir_offset)
        entries = []
        for _ in range(struct.unpack("<I", f.read(4))[0]):
            n = struct.unpack("<I", f.read(4))[0]
            name = f.read(n).rstrip(b"\0").decode()
            offset, size = struct.unpack("<QQ", f.read(16))
            md5 = f.read(16)
            f.read(4)
            entries.append((name.removeprefix("res://"), offset + (file_base if flags & 2 else 0), size, md5))
        for name, offset, size, md5 in entries:
            f.seek(offset)
            data = f.read(size)
            if hashlib.md5(data).digest() != md5:
                sys.exit(f"checksum mismatch: {name}")
            yield name, data


def main(full, project, work):
    project, work = Path(project), Path(work)
    files = dict(read_pck(full))
    for d in sorted((project / "assets/tracks").iterdir()):
        for name in RAW:
            if (d / name).is_file():
                files[f"assets/tracks/{d.name}/{name}"] = (d / name).read_bytes()

    tracks = sorted(d.name for d in (project / "assets/tracks").iterdir()
                    if d.is_dir() and d.name != "_shared" and (d / "track_info.json").is_file())
    owner = {}
    for name, data in files.items():
        m = re.match(r"assets/tracks/([^/]+)/(.+)", name)
        if not m or m[1] not in tracks or m[2] in BASE_TRACK_FILES:
            continue
        owner[name] = m[1]
        if name.endswith((".import", ".remap")):
            for dest in re.findall(rb'res://(\.godot/(?:imported|exported)/[^"\]]+)', data):
                dest = dest.decode()
                if dest in files:
                    owner[dest] = m[1]

    # Nothing the project imports for a track may be missing from the export.
    missing = []
    for t in tracks:
        for src in (project / "assets/tracks" / t).rglob("*"):
            rel = src.relative_to(project).as_posix()
            if "/raw/" in rel or not src.is_file() or src.suffix in (".uid", ".import", ".md"):
                continue
            if rel not in files and rel + ".import" not in files and rel + ".remap" not in files:
                missing.append(rel)
    if missing:
        sys.exit("missing from the export:\n  " + "\n  ".join(missing[:40]) + f"\n  ({len(missing)} files)")

    packs = {"base": []}
    deps = {t: set() for t in tracks}
    for name, data in files.items():
        out = work / "files" / name
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_bytes(data)
        who = owner.get(name, "base")
        packs.setdefault(who, []).append(name)
        if who != "base":
            for other in re.findall(rb"assets/tracks/([A-Za-z0-9_]+)/", data):
                other = other.decode()
                if other != who and other in tracks:
                    deps[who].add(other)
    for t in tracks:                       # a survey build borrows its circuit's dressing
        if t.endswith("_survey") and t[:-7] in tracks:
            deps[t].add(t[:-7])
    assert sum(map(len, packs.values())) == len(files)
    # The menus draw every track's map: a thinned centreline goes in the first download, and
    # the track's pack replaces it with the full one.
    thinned = {}
    for t in tracks:
        name = f"assets/tracks/{t}/track.json"
        if name not in files:
            continue
        d = json.loads(files[name])
        d["step"] *= THIN
        d["points"] = [{"p": [round(v, 1) for v in p["p"]]} for p in d["points"][::THIN]]
        out = work / "thin" / name
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(json.dumps(d, separators=(",", ":")))
        thinned[name] = str(out.resolve())
    plan = {"files_dir": str((work / "files").resolve()),
            "packs": packs, "thinned": thinned, "deps": {t: sorted(v) for t, v in deps.items() if t in packs}}
    (work / "plan.json").write_text(json.dumps(plan))
    print(f"{len(files)} files verified: {len(packs['base'])} in the first download, {len(packs) - 1} track packs")
    base = sum(len(files[n]) for n in packs["base"]) + sum(Path(p).stat().st_size for p in thinned.values())
    print(f"first download about {base / 1e6:.0f} MB")
    if base > LIMIT:
        sys.exit("the first download is too large to host")
    print("tracks borrowing from others:", {t: v for t, v in plan["deps"].items() if v})


if __name__ == "__main__":
    main(*sys.argv[1:])
