"""Extract public OSM amenity points from a regional Geofabrik PBF.
Install: pip install osmium
Run: python scripts/extract_amenities.py input.osm.pbf output.json
Node-only pilot; buildings and relations are not yet included.
"""
import argparse
import json
from pathlib import Path
import osmium

CATEGORIES = {"police","hospital","doctors","pharmacy","toilets","parking","library","atm"}

class Extractor(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.rows = []
    def node(self, node):
        kind = node.tags.get("amenity")
        if node.tags.get("railway") == "station":
            kind = "station"
        if kind not in CATEGORIES and kind != "station":
            return
        if node.location.valid():
            self.rows.append({"id": node.id, "category": kind,
                "lat": round(node.location.lat, 6),
                "lon": round(node.location.lon, 6),
                "name": node.tags.get("name", "")})

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("input")
    parser.add_argument("output")
    args = parser.parse_args()
    handler = Extractor()
    handler.apply_file(args.input)
    if not handler.rows:
        raise RuntimeError("No matching amenities; refusing empty export")
    payload = {"attribution": "© OpenStreetMap contributors",
        "license": "https://opendatacommons.org/licenses/odbl/1-0/",
        "source": "Geofabrik / OpenStreetMap", "coverage": "nodes only",
        "places": handler.rows}
    Path(args.output).write_text(json.dumps(payload, ensure_ascii=False, separators=(",",":")), encoding="utf-8")
    print(f"Exported {len(handler.rows)} places")

if __name__ == "__main__":
    main()
