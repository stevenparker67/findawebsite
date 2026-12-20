"""Test explicit location controls without using real location data or networks."""
import base64
import hashlib
import shutil
from pathlib import Path
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright, expect

root=Path(__file__).resolve().parents[1]
html=(root/"index.html").read_text()
areas=(root/"service-areas.js").read_bytes()
digest=lambda b:"sha256-"+base64.b64encode(hashlib.sha256(b).digest()).decode()
inline=html.split("<script>",1)[1].split("</script>",1)[0].encode()
html=html.replace('<script src="service-areas.js?v=1">',f'<script src="service-areas.js?v=1" integrity="{digest(areas)}">')
csp=f"script-src '{digest(inline)}' '{digest(areas)}' https://unpkg.com/leaflet@1.9.4/dist/leaflet.js https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2; object-src 'none'; base-uri 'none'; frame-ancestors 'none'"
mock="""
window.qaGeo=[];
Object.defineProperty(navigator,'geolocation',{value:{
 getCurrentPosition:(ok,fail)=>window.qaGeo.push({ok,fail})
}});
window.qaRespond=(i,latitude,longitude)=>window.qaGeo[i].ok({coords:{latitude,longitude,accuracy:1}});
window.qaReject=i=>window.qaGeo[i].fail({code:1});
window.qaQueries=0;
const qaRows=[
 {id:'70000000-0000-4000-8000-000000000001',business_name:'Far Bakery',website:'https://example.org',category:'Bakery',location:'Fixture Town',description:'Fixture',business_type:'physical',map_latitude:51.55,map_longitude:0},
 {id:'70000000-0000-4000-8000-000000000002',business_name:'Near Bakery',website:'https://example.org',category:'Bakery',location:'Fixture Town',description:'Fixture',business_type:'physical',map_latitude:51.504,map_longitude:0},
 {id:'70000000-0000-4000-8000-000000000003',business_name:'Online Bakery',website:'https://example.org',category:'Bakery',location:'UK Online',description:'Fixture',business_type:'online'}
];
window.supabase={createClient:()=>({from:()=>({select:()=>{
 const q={eq:()=>q,order:()=>q,limit:()=>q,in:()=>q,gt:()=>q,then:r=>{window.qaQueries++;return Promise.resolve({data:qaRows,count:qaRows.length}).then(r)}};
 return q;
}})})};
"""
with sync_playwright() as pl:
    browser=pl.chromium.launch(executable_path=shutil.which("google-chrome") or shutil.which("chromium"),args=["--no-sandbox"]) if shutil.which("chromium") else pl.chromium.launch(channel="chrome",args=["--no-sandbox"])
    context=browser.new_context(viewport={"width":390,"height":844})
    context.add_init_script(mock)
    requests=[]
    def route(r):
        u=urlsplit(r.request.url)
        if u.hostname=="localhost":
            if u.path=="/index.html":return r.fulfill(body=html,content_type="text/html",headers={"Content-Security-Policy":csp})
            if u.path=="/service-areas.js":return r.fulfill(body=areas,content_type="application/javascript")
            if u.path=="/data/uk-sports/manifest.json":return r.fulfill(json={"schema":1,"tiles":{}})
        requests.append(u.hostname)
        return r.abort()
    context.route("**/*",route)
    p=context.new_page();errors=[]
    p.on("pageerror",lambda e:errors.append(str(e)))
    p.goto("http://localhost/index.html")
    use=p.locator("#use-location");clear=p.locator("#clear-location")
    radius=p.locator("#nearby-radius");status=p.locator("#distance-status")
    count=p.locator("#result-count")
    expect(clear).to_be_hidden();expect(radius).to_be_disabled()
    # Cancel a delayed browser permission response.
    use.click();expect(clear).to_be_visible()
    clear.click();p.evaluate("window.qaRespond(0,51.5,0)")
    expect(status).to_contain_text("Location cleared")
    expect(radius).to_be_disabled();expect(clear).to_be_hidden()
    expect(count).to_have_text("3 matching businesses")
    # Actually request location, then test that a radius and distances work.
    use.click();p.evaluate("window.qaRespond(1,51.5,0)")
    expect(radius).to_be_enabled()
    expect(p.locator("#results .business h3").first).to_have_text("Near Bakery")
    radius.select_option("0.5");expect(count).to_have_text("2 matching businesses")
    expect(p.locator("#results")).not_to_contain_text("Far Bakery")
    radius.select_option("nearby")
    expect(p.locator("#nearby-note")).to_contain_text("within 1 mile")
    expect(count).to_have_text("2 matching businesses")
    p.fill("#location","Another Town")
    p.fill("#keyword","Far Bakery")
    p.click("#search-directory")
    expect(p.locator("#nearby-note")).to_contain_text("Widened to 5 miles")
    expect(p.locator("#results .business h3").first).to_have_text("Far Bakery")
    assert p.evaluate("document.documentElement.scrollWidth<=innerWidth+1")
    p.fill("#location","")
    p.fill("#keyword","")
    clear.click()
    expect(p.locator("#nearby-note")).to_be_hidden()
    expect(radius).to_be_disabled();expect(radius).to_have_value("")
    expect(count).to_have_text("3 matching businesses")
    expect(p.locator("#results")).not_to_contain_text("miles away")
    assert p.evaluate("localStorage.length===0 && sessionStorage.length===0")
    # Clear search while a permission prompt is outstanding.
    use.click();p.click("#reset-directory");p.evaluate("window.qaRespond(2,51.5,0)")
    expect(radius).to_be_disabled();expect(clear).to_be_hidden()
    expect(status).to_have_text("")
    # Reject an invalid coordinate and a browser denial gracefully.
    use.click();p.evaluate("window.qaRespond(3,91,0)")
    expect(status).to_contain_text("Location unavailable")
    expect(radius).to_be_disabled()
    use.click();p.evaluate("window.qaReject(4)")
    expect(status).to_contain_text("Location unavailable")
    expect(radius).to_be_disabled();expect(clear).to_be_hidden()
    assert p.evaluate("document.documentElement.scrollWidth<=innerWidth+1")
    assert not errors,errors
    browser.close()
print("PASS: permission-callback cancellation, distance filtering, clearing and resetting location, denial and invalid coordinates; no location stored in browser storage.")
