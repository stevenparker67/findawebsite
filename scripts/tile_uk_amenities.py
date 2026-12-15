"""Validate and partition the UK OSM essential-place extract into local tiles."""
import collections
import json
import math
import sys
from pathlib import Path

CATEGORIES = {"police","hospital","doctors","pharmacy","toilets","parking","library","atm","station"}
REGIONS = {"London":(51.28,-0.6,51.71,0.43),"Manchester":(53.25,-2.65,53.7,-1.9),"Cardiff":(51.35,-3.45,51.65,-2.9),"Edinburgh":(55.8,-3.5,56.1,-2.9),"Belfast":(54.45,-6.1,54.75,-5.7)}
def tile_key(lat,lon):
    return f"{math.floor(lat*4)}_{math.floor(lon*4)}"
def build(source,output):
    rows=json.loads(Path(source).read_text(encoding="utf-8"))["places"]
    assert len(rows)>=33787, "UK extract too small"
    seen=set()
    tiles=collections.defaultdict(list)
    categories=collections.Counter()
    regions={name:collections.Counter() for name in REGIONS}
    for row in rows:
        key=(row["osm_type"],row["id"])
        assert key not in seen and row["category"] in CATEGORIES
        seen.add(key)
        lat,lon=row["lat"],row["lon"]
        assert math.isfinite(lat) and math.isfinite(lon) and 48<=lat<=62 and -11<=lon<=4, row
        tiles[tile_key(lat,lon)].append(row)
        categories[row["category"]]+=1
        for name,(s,w,n,e) in REGIONS.items():
            if s<=lat<=n and w<=lon<=e:
                regions[name][row["category"]]+=1
    assert set(categories)==CATEGORIES
    for name,counts in regions.items():
        assert set(counts)==CATEGORIES, f"{name} missing {CATEGORIES-set(counts)}"
    out=Path(output)
    out.mkdir(parents=True,exist_ok=False)
    manifest={"schema":1,"source":"Geofabrik United Kingdom / OpenStreetMap","attribution":"© OpenStreetMap contributors","license":"https://opendatacommons.org/licenses/odbl/1-0/","coverage":"Incomplete mapped points and polygon areas; not a verified directory","total":len(rows),"categories":dict(categories),"coverage_samples":regions,"tiles":{}}
    for key,places in sorted(tiles.items()):
        places.sort(key=lambda r:(r["category"],r["osm_type"],r["id"]))
        path=out/(key+".json")
        path.write_text(json.dumps({"places":places},ensure_ascii=False,separators=(",",":")),encoding="utf-8")
        assert path.stat().st_size<=8*1024*1024, f"Tile too large: {key}"
        manifest["tiles"][key]=len(places)
    assert sum(manifest["tiles"].values())==len(rows)
    (out/"manifest.json").write_text(json.dumps(manifest,ensure_ascii=False,separators=(",",":")),encoding="utf-8")
    print(json.dumps({k:v for k,v in manifest.items() if k!="tiles"},indent=2))
    print("Tiles:",len(tiles))
if __name__=="__main__":
    build(sys.argv[1],sys.argv[2])
