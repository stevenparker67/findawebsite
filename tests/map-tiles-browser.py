"""Exercise the real map search against a blocked-network browser fixture."""
import hashlib
import base64
from pathlib import Path
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright, expect

root = Path(__file__).resolve().parents[1]
html = (root/"index.html").read_text()
areas = (root/"service-areas.js").read_bytes()
digest = lambda data:"sha256-"+base64.b64encode(hashlib.sha256(data).digest()).decode()
script = html.split("<script>",1)[1].split("</script>",1)[0].encode()
html = html.replace('<script src="service-areas.js?v=1">',f'<script src="service-areas.js?v=1" integrity="{digest(areas)}">')
policy = f"script-src '{digest(script)}' '{digest(areas)}' https://unpkg.com/leaflet@1.9.4/dist/leaflet.js https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2; object-src 'none'; base-uri 'none'; frame-ancestors 'none'"
mock = """
window.supabase={createClient:()=>({})};
let center=[54.5,-3], zoom=5;
function bounds(a,b){return {getSouth:()=>a[0],getNorth:()=>b[0],getWest:()=>a[1],getEast:()=>b[1],getCenter:()=>({lat:(a[0]+b[0])/2,lng:(a[1]+b[1])/2}),contains:([lat,lon])=>lat>=a[0]&&lat<=b[0]&&lon>=a[1]&&lon<=b[1]}}
window.L={
 latLngBounds:bounds,map:()=>({setView(point,z){center=point;zoom=z;return this},fitBounds(){return this},getZoom(){return zoom},getBounds(){return bounds([center[0]-.03,center[1]-.05],[center[0]+.03,center[1]+.05])}}),
 tileLayer:()=>({addTo(){return this}}),layerGroup:()=>({addTo(){return this},clearLayers(){}}),
 circleMarker:()=>({bindPopup(){return this},addTo(){return this},openPopup(){return this}})
};
"""
pharmacies=[dict(name="Closest pharmacy",category="pharmacy",lat=51.449,lon=.214),dict(name="Second pharmacy",category="pharmacy",lat=51.451,lon=.214)]
parking=[dict(name="Closest parking",category="parking",lat=51.449,lon=.214)]+[dict(name="Other parking "+str(i),category="parking",lat=51.49,lon=.214) for i in range(100)]
raw=pharmacies+parking
key="205_0"
folder="/data/uk-amenities/"
with sync_playwright() as pl:
    browser=pl.chromium.launch(channel="chrome",args=["--no-sandbox"])
    for mode in ("lean", "legacy", "parking", "bad_count", "empty"):
        requests=[];errors=[]
        def route(r):
            u=urlsplit(r.request.url)
            if u.hostname!="localhost":return r.abort()
            if u.path=="/index.html":return r.fulfill(body=html,content_type="text/html",headers={"Content-Security-Policy":policy})
            if u.path=="/service-areas.js":return r.fulfill(body=areas,content_type="application/javascript")
            if u.path=="/uk-town-centres.json":return r.fulfill(json={"towns":{"dartford":[51.447,.214]}})
            if u.path=="/data/uk-sports/manifest.json":return r.fulfill(json={"schema":1,"tiles":{},"total":0})
            if u.path.startswith(folder):
                requests.append(u.path)
                if u.path==folder+"manifest.json":
                    manifest={"schema":1,"tiles":{key:len(raw)}}
                    if mode!="legacy":
                        manifest["essential_tiles"]={} if mode=="empty" else {key:len(pharmacies)+(1 if mode=="bad_count" else 0)}
                    return r.fulfill(json=manifest)
                if u.path==folder+"essentials/"+key+".json":
                    return r.fulfill(json={"places":pharmacies})
                if u.path==folder+key+".json":
                    return r.fulfill(json={"places":raw})
                raise AssertionError("Unexpected tile "+u.path)
            return r.abort()
        context=browser.new_context(viewport={"width":390,"height":844})
        context.add_init_script(mock);context.route("**/*",route)
        page=context.new_page()
        page.on("pageerror",lambda e:errors.append(str(e)))
        page.goto("http://localhost/index.html")
        page.fill("#map-town","Dartford");page.click("#centre-map-town")
        expect(page.locator("#amenity-status")).to_contain_text("approximate town centre")
        page.select_option("#amenity-type","parking" if mode=="parking" else "pharmacy")
        page.select_option("#amenity-radius","0.5")
        page.click("#load-amenities")
        if mode=="bad_count":
            expect(page.locator("#amenity-status")).to_contain_text("Invalid local dataset")
            expect(page.locator("#nearest-list li")).to_have_count(0)
        elif mode=="empty":
            expect(page.locator("#amenity-status")).to_contain_text("No mapped places found")
            assert requests==[folder+"manifest.json"],requests
        else:
            expect(page.locator("#nearest-list li")).to_have_count(1 if mode=="parking" else 2)
            assert "Closest "+("parking" if mode=="parking" else "pharmacy") in page.inner_text("#nearest-list")
            expected=folder+(("essentials/" if mode=="lean" else "")+key+".json")
            assert requests==[folder+"manifest.json",expected],requests
        assert not errors,errors
        context.close()
    browser.close()
print("PASS: lighter non-parking search, legacy fallback, parking search, empty lean tile index, mismatched-count rejection.")
