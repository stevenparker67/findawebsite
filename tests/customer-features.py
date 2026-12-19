"""Targeted browser acceptance for favourites, distance options and manual map town."""
import hashlib
import base64
import json
import os
from pathlib import Path
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright

root = Path(__file__).resolve().parents[1]
html = (root/'index.html').read_text()
areas = (root/'service-areas.js').read_bytes()
script = html.split('<script>',1)[1].split('</script>',1)[0].encode()
digest = lambda data: 'sha256-'+base64.b64encode(hashlib.sha256(data).digest()).decode()
html = html.replace('<script src="service-areas.js?v=1">',f'<script src="service-areas.js?v=1" integrity="{digest(areas)}">')
policy=f"script-src '{digest(script)}' '{digest(areas)}' https://unpkg.com/leaflet@1.9.4/dist/leaflet.js https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2; object-src 'none'; base-uri 'none'; frame-ancestors 'none'"
ids={key:f'70000000-0000-4000-8000-{i:012d}' for i,key in enumerate(('near','medium','far','online','mobile'),1)}
def row(key,name,kind,lat=None,lon=None):
    return dict(id=ids[key],business_name=name,category='Bakery',location='UK Online' if kind=='online' else 'Testville',business_type=kind,description='Synthetic example',website='https://example.org',map_latitude=lat,map_longitude=lon)
rows=[row('far','Far bakery','physical',51.55,0),row('online','Online bakery','online'),row('medium','Medium bakery','physical',51.5115,0),row('near','Near bakery','physical',51.504,0),row('mobile','Mobile bakery','mobile')]
mock = """
window.qaRows=ROWS;
window.qaHidden=[];
window.qaQueries=[];
window.qaMapCentre=null;
window.supabase={createClient:()=>({from:()=>({select:()=>{
 let chosen=null;
 const query={in:(col,values)=>{chosen=values;window.qaQueries.push(values);return query},
  eq:async()=>({data:window.qaRows.filter(r=>!window.qaHidden.includes(r.id)&&(!chosen||chosen.includes(r.id)))})};
 return query;
}})})};
window.L={
 map:()=>({setView(point){window.qaMapCentre=point;return this},fitBounds(){return this}}),
 tileLayer:()=>({addTo(){return this}}),
 layerGroup:()=>({addTo(){return this},clearLayers(){}}),
 divIcon:()=>({}),
 marker:()=>({bindPopup(){return this},addTo(){return this}})
};
""".replace('ROWS',json.dumps(rows))
def route(r):
    u=urlsplit(r.request.url)
    if u.hostname=='localhost':
        if u.path=='/index.html':
            return r.fulfill(body=html,content_type='text/html',headers={'Content-Security-Policy':policy})
        if u.path=='/service-areas.js':
            return r.fulfill(body=areas,content_type='application/javascript')
        if u.path=='/uk-town-centres.json':
            return r.fulfill(json={'towns':{'dartford':[51.447,0.214],'testville':[51.5,0]}})
        if u.path.endswith('manifest.json'):
            return r.fulfill(json={'schema':1,'tiles':{},'total':0})
    return r.abort()

with sync_playwright() as pl:
    browser=pl.chromium.launch(executable_path=os.environ.get('QA_CHROMIUM') or None,channel=None if os.environ.get('QA_CHROMIUM') else 'chrome',args=['--no-sandbox'])
    context=browser.new_context(viewport={'width':390,'height':844},geolocation={'latitude':51.5,'longitude':0},permissions=['geolocation'])
    context.add_init_script(mock)
    context.route('**/*',route)
    page=context.new_page()
    page.set_default_timeout(8000)
    errors=[]
    page.on('pageerror',lambda e:errors.append(str(e)))
    page.goto('http://localhost/index.html')
    page.click('#search-directory')
    page.get_by_role('heading',name='Near bakery').wait_for()
    def names():
        return page.locator('#results .business h3').all_text_contents()
    def save(name): return page.get_by_role('button',name='Favourite: '+name,exact=True)
    save('Near bakery').click()
    save('Online bakery').click()
    assert '2' in page.inner_text('#show-favourites')
    assert save('Near bakery').get_attribute('aria-pressed')=='true'
    assert set(page.evaluate("JSON.parse(localStorage.getItem('findukbusiness:favourites:v1'))"))=={ids['near'],ids['online']}
    page.reload()
    page.fill('#keyword','unrelated search')
    page.click('#show-favourites')
    page.get_by_role('heading',name='Near bakery').wait_for()
    assert names()==['Near bakery','Online bakery'],names()
    assert set(page.evaluate('window.qaQueries.at(-1)'))=={ids['near'],ids['online']}
    save('Near bakery').click()
    page.wait_for_function("document.querySelector('#result-count').textContent==='1 available favourite'")
    assert names()==['Online bakery'],names()
    page.evaluate("window.qaHidden=[window.qaRows.find(r=>r.business_name==='Online bakery').id]")
    page.click('#show-favourites')
    page.wait_for_function("document.querySelector('#result-count').textContent==='0 matching businesses'")
    page.click('#show-favourites')
    page.wait_for_function("document.querySelector('#result-count').textContent==='0 available favourites'")
    assert 'no longer available' in page.inner_text('#favourites-status')
    page.click('#remove-unavailable')
    page.wait_for_function("document.querySelector('#show-favourites').textContent.includes('(0)')")
    assert page.evaluate("localStorage.getItem('findukbusiness:favourites:v1')===null")
    print('PASS: favourites persist, ignore search filters, show only available listings and remove unavailable IDs')

    page.evaluate('window.qaHidden=[]')
    page.click('#reset-directory')
    page.wait_for_function("document.querySelector('#result-count').textContent==='5 matching businesses'")
    page.click('#use-location')
    page.wait_for_selector('#nearby-radius:enabled')
    page.wait_for_function("document.querySelector('#results .business h3')?.textContent==='Near bakery'")
    assert names()[:3]==['Near bakery','Medium bakery','Far bakery'],names()
    page.select_option('#nearby-radius','0.5')
    page.wait_for_function("document.querySelector('#result-count').textContent==='3 matching businesses'")
    assert names()[0]=='Near bakery' and set(names())=={'Near bakery','Online bakery','Mobile bakery'},names()
    page.select_option('#nearby-radius','1')
    page.wait_for_function("document.querySelector('#result-count').textContent==='4 matching businesses'")
    assert names()[:2]==['Near bakery','Medium bakery'],names()
    assert 'Far bakery' not in names()
    assert not page.get_by_role('heading',name='Online bakery').locator('..').get_by_text('miles away',exact=False).count()
    print('PASS: half-mile/one-mile filters, nearest physical premises first and online/mobile listings retained without misleading distances')

    page.fill('#map-town','Dartford')
    page.click('#centre-map-town')
    page.wait_for_function("window.qaMapCentre?.[0]===51.447")
    assert 'approximate town centre' in page.inner_text('#amenity-status')
    page.fill('#map-town','Unknown-place-xyz')
    page.press('#map-town','Enter')
    page.wait_for_function("document.querySelector('#amenity-status').textContent.includes('not found uniquely')")
    assert page.evaluate('window.qaMapCentre')==[51.447,0.214]
    print('PASS: manual map town centring and unavailable-town handling')

    assert page.evaluate('document.documentElement.scrollWidth<=innerWidth+1')
    page.set_viewport_size({'width':1366,'height':900})
    assert page.evaluate('document.documentElement.scrollWidth<=innerWidth+1')
    assert not errors,errors
    print('PASS: no horizontal overflow at phone and desktop widths, no JavaScript errors')
    browser.close()
