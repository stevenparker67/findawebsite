"""Focused postcode map acceptance; no actual addresses or third-party requests in CI."""
import base64, hashlib, os
from pathlib import Path
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright, expect

root=Path(__file__).resolve().parents[1]
html=(root/'index.html').read_text()
areas=(root/'service-areas.js').read_bytes()
digest=lambda data:'sha256-'+base64.b64encode(hashlib.sha256(data).digest()).decode()
inline=html.split('<script>',1)[1].split('</script>',1)[0].encode()
html=html.replace('<script src="service-areas.js?v=1">',f'<script src="service-areas.js?v=1" integrity="{digest(areas)}">')
policy=f"script-src '{digest(inline)}' '{digest(areas)}' https://unpkg.com/leaflet@1.9.4/dist/leaflet.js https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2; object-src 'none'; base-uri 'none'; frame-ancestors 'none'"
mock="""
window.qaCenter=null;
window.supabase={createClient:()=>({})};
window.L={map:()=>({setView(point){window.qaCenter=point;return this},fitBounds(){return this}}),
 tileLayer:()=>({addTo(){return this}}),layerGroup:()=>({addTo(){return this},clearLayers(){}})};
"""
requests=[]
def route(r):
    u=urlsplit(r.request.url)
    if u.hostname=='localhost':
        if u.path=='/index.html': return r.fulfill(body=html,content_type='text/html',headers={'Content-Security-Policy':policy})
        if u.path=='/service-areas.js': return r.fulfill(body=areas,content_type='application/javascript')
        if u.path=='/uk-town-centres.json': return r.fulfill(json={'towns':{'dartford':[51.447,.214],'belfast':[54.597,-5.93]}})
        if u.path.endswith('manifest.json'): return r.fulfill(json={'schema':1,'tiles':{},'total':0})
    if u.hostname=='api.postcodes.io':
        requests.append(u.path)
        headers={'Access-Control-Allow-Origin':'*'}
        if u.path.endswith('/SW1A1AA'): return r.fulfill(json={'status':200,'result':{'postcode':'SW1A 1AA','country':'England','latitude':51.501,'longitude':-.141}},headers=headers)
        if u.path.endswith('/AB123YZ'): return r.fulfill(status=404,json={'status':404,'error':'Postcode not found'},headers=headers)
        if u.path.endswith('/ZZ123ZZ'): return r.fulfill(status=503,json={'status':503},headers=headers)
        if u.path.endswith('/GIR0AA'): return r.fulfill(json={'status':200,'result':{'postcode':'GIR 0AA','country':'England','latitude':None,'longitude':None}},headers=headers)
        raise AssertionError('Unexpected lookup')
    return r.abort()

with sync_playwright() as pl:
    browser=pl.chromium.launch(executable_path=os.environ.get('QA_CHROMIUM') or None,channel=None if os.environ.get('QA_CHROMIUM') else 'chrome',args=['--no-sandbox'])
    context=browser.new_context(viewport={'width':390,'height':844})
    context.route('**/*',route)
    context.add_init_script(mock)
    p=context.new_page()
    errors=[]
    p.on('pageerror',lambda e:errors.append(str(e)))
    p.goto('http://localhost/index.html')
    field=p.locator('#map-town')
    status=p.locator('#amenity-status')
    field.fill('sw1a 1aa')
    assert requests==[],requests
    p.click('#centre-map-town')
    expect(status).to_contain_text('Centred on approximate postcode centre SW1A 1AA')
    assert p.evaluate('window.qaCenter')==[51.501,-.141]
    assert requests==['/postcodes/SW1A1AA']
    field.fill('AB12 3YZ')
    field.press('Enter')
    expect(status).to_contain_text('Postcode not found')
    field.fill('ZZ12 3ZZ')
    p.click('#centre-map-town')
    expect(status).to_contain_text('temporarily unavailable')
    field.fill('GIR 0AA')
    p.click('#centre-map-town')
    expect(status).to_contain_text('No usable Great Britain postcode centre')
    assert p.evaluate('window.qaCenter')==[51.501,-.141]
    before=len(requests)
    field.fill('BT1 1AA')
    p.click('#centre-map-town')
    expect(status).to_contain_text('Great Britain only')
    assert len(requests)==before
    field.fill('Belfast')
    p.click('#centre-map-town')
    expect(status).to_contain_text('approximate town centre for Belfast')
    assert p.evaluate('window.qaCenter')==[54.597,-5.93]
    assert len(requests)==before
    assert p.evaluate('document.documentElement.scrollWidth<=innerWidth+1')
    assert not errors,errors
    print('PASS: postcode lookup only on explicit request, normalized input, correct map centre, invalid/unavailable/unusable response handling, NI licence guard, Belfast town fallback and mobile layout.')
    browser.close()
