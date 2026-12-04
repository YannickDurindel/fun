#!/usr/bin/env python3
"""prefetch_open.py <id> ... : fills a track's surroundings cache from the OpenStreetMap API
and ESA WorldCover (see lib/open_data.py), so the surroundings step can run offline."""
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from lib import net, open_data, recipe as rc

ROOT = pathlib.Path(__file__).resolve().parents[2]
for tid in sys.argv[1:]:
    out = ROOT / "assets" / "tracks" / tid
    rec = rc.load(tid)
    open_data.prefetch(rec, str(out), net.Fetcher(str(out / "raw")))
    print("prefetched", tid)
