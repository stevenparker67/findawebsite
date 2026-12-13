"""Extract OSM amenity nodes and assembled polygon areas."""
import argparse
import json
from pathlib import Path
import osmium
from shapely import wkb
from shapely.geometry import Point

CATEGORIES = {"police","hospital","doctors","pharmacy","toilets","parking","library","atm","station"}

def category(tags):
    return "station" if tags.get("railway") == "station" else tags.get("amenity")

class Extractor(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.rows = []
        self.areas = []
        self.factory = osmium.geom.WKBFactory()

    def node(self, node):
        kind = category(node.tags)
        if kind in CATEGORIES and node.location.valid():
            self.rows.append({"id":node.id,"osm_type":"node","category":kind,
                "lat":round(node.location.lat,6),"lon":round(node.location.lon,6),
                "name":node.tags.get("name","")})

    def area(self, area):
        kind = category(area.tags)
        if kind not in CATEGORIES:
            return
        try:
            shape = wkb.loads(self.factory.create_multipolygon(area), hex=True)
            if shape.is_empty or not shape.is_valid:
                return
            point = shape.representative_point()
        except (RuntimeError, ValueError):
            return
        row = {"id":area.orig_id(),"osm_type":"way" if area.from_way() else "relation",
               "category":kind,"lat":round(point.y,6),"lon":round(point.x,6),
               "name":area.tags.get("name","")}
        self.areas.append((row,shape))

    def finish(self):
        # Suppress an area only if a same-category, same nonempty name
        # point lies inside it. Never merge distinct unnamed businesses.
        from shapely.strtree import STRtree
        points = [Point(r["lon"],r["lat"]) for r in self.rows]
        tree = STRtree(points)
        seen = {(r["osm_type"],r["id"]) for r in self.rows}
        for row, shape in self.areas:
            key = (row["osm_type"],row["id"])
            if key in seen:
                continue
            name = row["name"].strip().casefold()
            if name and any(self.rows[int(i)]["category"] == row["category"] and
                self.rows[int(i)]["name"].strip().casefold() == name
                for i in tree.query(shape, predicate="covers")):
                continue
            seen.add(key)
            self.rows.append(row)

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("input")
    parser.add_argument("output")
    args = parser.parse_args()
    handler = Extractor()
    handler.apply_file(args.input, locations=True, idx="flex_mem")
    handler.finish()
    if not handler.rows:
        raise RuntimeError("No matching amenities; refusing empty export")
    payload = {"attribution":"© OpenStreetMap contributors",
        "license":"https://opendatacommons.org/licenses/odbl/1-0/",
        "source":"BBBike London / OpenStreetMap",
        "coverage":"nodes and assembled polygon areas; incomplete",
        "places":handler.rows}
    Path(args.output).write_text(json.dumps(payload,ensure_ascii=False,separators=(",",":")),encoding="utf-8")
    print(f"Exported {len(handler.rows)} places")

if __name__ == "__main__":
    main()
