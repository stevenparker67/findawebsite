"""Verify the portable build's smaller non-parking tiles retain every place."""
import json
import subprocess
import sys
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]

def verify(source, dist):
    folder = Path("data/uk-amenities")
    original = json.loads((source / folder / "manifest.json").read_text())
    built = json.loads((dist / folder / "manifest.json").read_text())
    assert original["tiles"] == built["tiles"], "Legacy tile manifest changed"
    assert original["schema"] == built["schema"] == 1
    groups = built["essential_tiles"]
    full_bytes = lean_bytes = total = nonparking = 0
    for key, count in original["tiles"].items():
        raw = source / folder / (key + ".json")
        legacy = dist / folder / (key + ".json")
        assert raw.read_bytes() == legacy.read_bytes(), f"Legacy tile changed: {key}"
        places = json.loads(raw.read_text())["places"]
        expected = [row for row in places if row["category"] != "parking"]
        assert len(places) == count
        total += count; full_bytes += raw.stat().st_size
        lite = dist / folder / "essentials" / (key + ".json")
        if expected:
            assert groups[key] == len(expected)
            assert json.loads(lite.read_text())["places"] == expected, key
            nonparking += len(expected); lean_bytes += lite.stat().st_size
        else:
            assert key not in groups and not lite.exists(), key
    assert set(groups) <= set(original["tiles"])
    assert sum(groups.values()) == nonparking
    assert total == sum(built["tiles"].values())
    assert total - nonparking == original["categories"]["parking"]
    assert lean_bytes < full_bytes
    print(f"PASS: {total:,} original places unchanged; {nonparking:,} non-parking places retained exactly.")
    print(f"Original UK amenity tile bytes: {full_bytes:,}; non-parking tile bytes: {lean_bytes:,}; reduction {(1 - lean_bytes/full_bytes)*100:.1f}%.")
    print("This compares the complete tile collection; actual search savings depend on the selected area.")

def synthetic(builder):
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        def put(name, content):
            p = work / name; p.parent.mkdir(parents=True,exist_ok=True)
            p.write_text(content)
        for name in ("index","register","beta","report"):
            put(name+".html", "<script>const fixture=1;</script>")
        put("reviews.html", '<script src="listing-photo.js?v=1"></script><script>const fixture=1;</script>')
        for name in ("privacy","terms"):
            put(name+".html", "<p>fixture</p>")
        for name in ("service-areas.js","listing-photo.js","discovery.js","uk-town-centres.json","data/london-amenities.json"):
            put(name,"{}")
        rows = [
            {"category":"pharmacy","name":"Fixture pharmacy"},
            *[{"category":"parking","name":str(i)} for i in range(150)]
        ]
        old = {"schema":1,"tiles":{"205_0":len(rows),"205_1":1},"categories":{"pharmacy":1,"parking":151}}
        put("data/uk-amenities/manifest.json",json.dumps(old))
        put("data/uk-amenities/205_0.json",json.dumps({"places":rows}))
        put("data/uk-amenities/205_1.json",json.dumps({"places":[{"category":"parking"}]}))
        put("data/uk-sports/manifest.json",json.dumps({"schema":1,"tiles":{"205_0":1}}))
        put("data/uk-sports/205_0.json",json.dumps({"places":[{"category":"bowls"}]}))
        subprocess.run([sys.executable,str(builder)],cwd=work,check=True)
        verify(work,work/"dist")
        assert json.loads((work/"dist/data/uk-sports/manifest.json").read_text()) == {"schema":1,"tiles":{"205_0":1}}

if __name__ == "__main__":
    if "--full" in sys.argv:
        verify(root,root/"dist")
    else:
        synthetic(Path(sys.argv[1]).resolve() if len(sys.argv)>1 else root/"tools/build_directory.py")
