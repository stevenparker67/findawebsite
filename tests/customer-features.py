"""Targeted browser acceptance for favourites, distance options and manual map town."""
import hashlib
import base64
import json
import os
from pathlib import Path
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright, expect

root = Path(__file__).resolve().parents[1]
html = (root/'index.html').read_text()
areas = (root/'service-areas.js').read_bytes()
script = html.split('<script>',1)[1].split('</script>',1)[0].encode()
digest = lambda data: 'sha256-'+base64.b64encode(hashlib.sha256(data).digest()).decode()
html = html.replace('<script src="service-areas.js?v=1">',f'<script src="service-areas.js?v=1" integrity="{digest(areas)}">')
policy=f"script-src '{digest(script)}' '{digest(areas)}' https://unpkg.com/leaflet@1.9.4/dist/leaflet.js https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.121.0/dist/umd/supabase.js; object-src 'none'; base-uri 'none'; frame-ancestors 'none'"
ids={key:f'70000000-0000-4000-8000-{i:012d}' for i,key in enumerate(('near','medium','far','online','mobile'),1)}
def row(key,name,kind,lat=None,lon=None):
    return dict(id=ids[key],business_name=name,category='Bakery',location='UK Online' if kind=='online' else 'Testville',business_type=kind,description='Synthetic example',website='https://example.org',map_latitude=lat,map_longitude=lon)
rows=[row('far','Far bakery','physical',51.55,0),row('online','Online bakery','online'),row('medium','Medium bakery','physical',51.5115,0),row('near','Near bakery','physical',51.504,0),row('mobile','Mobile bakery','mobile')]
mock = """
window.qaRows=ROWS;
window.qaHidden=[];
window.qaQueries=[];
window.qaMapCentre=null;
window.qaBusinessMarkers=[];
window.qaBusinessPopups=[];
window.supabase={createClient:()=>({from:()=>({select:()=>{
 let chosen=null;
 const query={in:(col,values)=>{chosen=values;window.qaQueries.push(values);return query},
  eq:async()=>({data:window.qaRows.filter(r=>!window.qaHidden.includes(r.id)&&(!chosen||chosen.includes(r.id)))})};
 return query;
}})})};
function bounds(a,b){return {getSouth:()=>a[0],getNorth:()=>b[0],getWest:()=>a[1],getEast:()=>b[1],getCenter:()=>({lat:(a[0]+b[0])/2,lng:(a[1]+b[1])/2}),contains:([lat,lon])=>lat>=a[0]&&lat<=b[0]&&lon>=a[1]&&lon<=b[1]}}
let zoom=5;
window.L={
 latLngBounds:bounds,
 map:()=>({setView(point,z){window.qaMapCentre=point;zoom=z;return this},fitBounds(b){if(b.getCenter){const c=b.getCenter();window.qaMapCentre=[c.lat,c.lng]}return this},getZoom(){return zoom},getBounds(){const [lat,lon]=window.qaMapCentre;return bounds([lat-.03,lon-.05],[lat+.03,lon+.05])}}),
 tileLayer:()=>({addTo(){return this}}),
 layerGroup:()=>({addTo(){return this},clearLayers(){window.qaBusinessMarkers=[];window.qaBusinessPopups=[]}}),
 divIcon:options=>options,
 marker:(point,options)=>({bindPopup(popup){this.popup=popup;return this},addTo(){window.qaBusinessMarkers.push(options.title);window.qaBusinessPopups.push({point,title:options.title,icon:options.icon.className,text:this.popup?.textContent,links:this.popup?.querySelectorAll('a').length});return this}}),
 circleMarker:(point)=>({bindPopup(){return this},addTo(){return this},openPopup(){window.qaOpened=point;return this}})
};
""".replace('ROWS',json.dumps(rows))
amenities=[
    dict(name='Far pharmacy',category='pharmacy',lat=51.485,lon=.214),
    dict(name='Near pharmacy',category='pharmacy',lat=51.451,lon=.214),
    dict(name='Medium pharmacy',category='pharmacy',lat=51.459,lon=.214),
    dict(name='Nearest pharmacy',category='pharmacy',lat=51.449,lon=.214),
    dict(name='Outside pharmacy',category='pharmacy',lat=51.61,lon=.214)]
sports=[dict(name='Local bowls club',category='bowls',lat=51.449,lon=.214)]
def tile_data(rows):
    import math
    tiles={}
    for place in rows:
        key=f"{math.floor(place['lat']*4)}_{math.floor(place['lon']*4)}"
        tiles.setdefault(key,[]).append(place)
    return tiles
amenity_tiles=tile_data(amenities)
sport_tiles=tile_data(sports)
def route(r):
    u=urlsplit(r.request.url)
    if u.hostname=='localhost':
        if u.path=='/index.html':
            return r.fulfill(body=html,content_type='text/html',headers={'Content-Security-Policy':policy})
        if u.path=='/service-areas.js':
            return r.fulfill(body=areas,content_type='application/javascript')
        if u.path=='/uk-town-centres.json':
            return r.fulfill(json={'towns':{'dartford':[51.447,0.214],'testville':[51.5,0]}})
        if '/data/uk-' in u.path:
            tiles=sport_tiles if 'uk-sports' in u.path else amenity_tiles
            if u.path.endswith('manifest.json'):
                return r.fulfill(json={'schema':1,'tiles':{k:len(v) for k,v in tiles.items()},'total':sum(map(len,tiles.values())),'categories':{'bowls':1}})
            key=Path(u.path).stem
            return r.fulfill(json={'places':tiles.get(key,[])})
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
    assert page.evaluate("!!(document.querySelector('#search-directory').compareDocumentPosition(document.querySelector('#use-location')) & Node.DOCUMENT_POSITION_FOLLOWING)")
    expect(page.locator('#keyword')).to_have_attribute('enterkeyhint','search')
    expect(page.locator('#location')).to_have_attribute('enterkeyhint','search')
    page.fill('#keyword','Bakery')
    page.press('#keyword','Enter')
    page.get_by_role('heading',name='Near bakery').wait_for()
    expect(page.locator('#result-count')).to_be_focused()
    expect(page.locator('#result-count')).to_be_in_viewport()
    page.fill('#keyword','')
    page.click('#search-directory')
    page.get_by_role('heading',name='Near bakery').wait_for()
    expect(page.locator('#result-count')).to_be_focused()
    expect(page.locator('#result-count')).to_be_in_viewport()
    print('PASS: keyboard search and early Search button reveal and focus results at phone viewport')
    # Search map shows every matching listing, without inventing online or missing location pins.
    expect(page.locator('#map-online-list')).to_contain_text('Online bakery')
    expect(page.locator('#map-online-list a')).to_have_attribute('href','https://example.org/')
    expect(page.locator('#map-online-badge')).to_be_visible()
    expect(page.locator('#map-online-badge-link')).to_have_text('Online bakery')
    assert page.evaluate("""() => {
        const map=document.querySelector('#business-map').getBoundingClientRect(), badge=document.querySelector('#map-online-badge').getBoundingClientRect();
        return badge.width>0 && badge.left>=map.left && badge.right<=map.right && badge.top>=map.top && badge.bottom<=map.bottom && badge.left>=map.left+50;
    }"""), 'Online badge must sit on the map and leave room for the zoom buttons'
    page.wait_for_function("window.qaBusinessMarkers.length===4")
    assert not any('Online bakery' in label for label in page.evaluate('window.qaBusinessMarkers'))
    page.fill('#keyword','Online bakery')
    page.click('#search-directory')
    expect(page.locator('#map-online-results')).to_be_visible()
    expect(page.locator('#map-online-list li')).to_have_count(1)
    expect(page.locator('#map-online-badge-link')).to_have_text('Online bakery')
    page.locator('#map-online-heading').click()
    assert not page.locator('#map-online-results').evaluate('(el)=>el.open')
    page.locator('#map-online-badge-link').click()
    assert page.locator('#map-online-results').evaluate('(el)=>el.open')
    expect(page.locator('#map-status')).to_contain_text('1 UK-wide online business (no location pin)')
    assert page.evaluate('window.qaBusinessMarkers.length')==0
    page.fill('#location','Bristol')
    page.click('#search-directory')
    expect(page.locator('#results .business h3')).to_have_text('Online bakery')
    expect(page.locator('#map-online-results')).to_be_visible()
    page.fill('#keyword','no match for this search')
    page.click('#search-directory')
    expect(page.locator('#result-count')).to_have_text('0 matching businesses')
    expect(page.locator('#map-online-results')).to_be_hidden()
    expect(page.locator('#map-online-list li')).to_have_count(0)
    expect(page.locator('#map-online-badge')).to_be_hidden()
    page.evaluate("window.qaRows.push({id:'70000000-0000-4000-8000-000000000099',business_name:'Unmapped bakery',category:'Bakery',business_type:'physical',location:'Unknown-place-qa',website:'https://example.org'})")
    page.fill('#keyword','Unmapped bakery')
    page.fill('#location','')
    page.click('#search-directory')
    expect(page.locator('#map-unlocated-results')).to_be_visible()
    expect(page.locator('#map-unlocated-list')).to_contain_text('Unmapped bakery')
    assert page.evaluate('window.qaBusinessMarkers.length')==0
    expect(page.locator('#map-online-results')).to_be_hidden()
    page.evaluate("window.qaRows=window.qaRows.filter(r=>r.business_name!=='Unmapped bakery')")
    page.click('#reset-directory')
    expect(page.locator('#result-count')).to_have_text('5 matching businesses')
    expect(page.locator('#map-unlocated-results')).to_be_hidden()
    page.evaluate("window.qaRows.push({id:'70000000-0000-4000-8000-000000000098',business_name:'Another Online bakery',category:'Bakery',business_type:'online',location:'UK Online',website:'https://example.org'})")
    page.fill('#keyword','Online bakery')
    page.click('#search-directory')
    expect(page.locator('#map-online-badge-link')).to_have_text('2 online businesses')
    expect(page.locator('#map-online-list li')).to_have_count(2)
    assert page.evaluate('window.qaBusinessMarkers.length')==0
    page.evaluate("window.qaRows=window.qaRows.filter(r=>r.business_name!=='Another Online bakery')")
    page.click('#reset-directory')
    expect(page.locator('#result-count')).to_have_text('5 matching businesses')
    print('PASS: online result badge visible inside map, opens matching listings, handles multiple and stale matches, no false location pins')

    # Newly tested: physical listings with town but no verified visiting coordinates.
    page.evaluate("window.qaRows.push({id:'70000000-0000-4000-8000-000000000097',business_name:'Area bakery',category:'Bakery',business_type:'physical',location:'Testville',website:'https://example.org'})")
    page.fill('#keyword','Area bakery')
    page.click('#search-directory')
    expect(page.locator('#map-status')).to_contain_text('1 business shown by listed town (approximate only)')
    expect(page.locator('#results .business')).to_contain_text('Exact public visiting address not verified')
    assert page.evaluate("window.qaBusinessPopups.length===1 && window.qaBusinessPopups[0].icon==='business-town-area' && window.qaBusinessPopups[0].point[0]===51.5 && window.qaBusinessPopups[0].links===0")
    assert 'Not a public visiting address' in page.evaluate('window.qaBusinessPopups[0].text')
    expect(page.locator('#map-unlocated-results')).to_be_hidden()
    page.click('#reset-directory')
    expect(page.locator('#map-status')).to_contain_text('1 business shown by listed town (approximate only)')
    assert page.evaluate("window.qaBusinessPopups.filter(x=>x.icon==='business-town-area').length===1 && window.qaBusinessPopups.find(x=>x.icon==='business-town-area').text.includes('Mobile bakery')")
    page.evaluate("window.qaRows=window.qaRows.filter(r=>r.business_name!=='Area bakery')")
    page.click('#reset-directory')
    expect(page.locator('#result-count')).to_have_text('5 matching businesses')
    print('PASS: approximate town marker without directions or false premises distance, grouped mobile and unverified premises, unknown towns stay unlocated')

    def names():
        return page.locator('#results .business h3').all_text_contents()
    def save(name, saved=False): return page.get_by_role('button',name=('Remove favourite: ' if saved else 'Save favourite: ')+name,exact=True)
    save('Near bakery').click()
    save('Online bakery').click()
    assert '2' in page.inner_text('#show-favourites')
    assert save('Near bakery', saved=True).get_attribute('aria-pressed')=='true'
    assert set(page.evaluate("JSON.parse(localStorage.getItem('findukbusiness:favourites:v1'))"))=={ids['near'],ids['online']}
    page.reload()
    page.fill('#keyword','unrelated search')
    page.click('#show-favourites')
    page.get_by_role('heading',name='Near bakery').wait_for()
    assert names()==['Near bakery','Online bakery'],names()
    assert set(page.evaluate('window.qaQueries.at(-1)'))=={ids['near'],ids['online']}
    save('Near bakery', saved=True).click()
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

    page.select_option('#amenity-type','pharmacy')
    page.select_option('#amenity-radius','0.5')
    page.click('#load-amenities')
    expect(page.locator('#nearest-list li')).to_have_count(2, timeout=8000)
    names_near=page.locator('#nearest-list li span').all_text_contents()
    assert names_near[0].startswith('Nearest pharmacy') and names_near[1].startswith('Near pharmacy'),names_near
    assert 'Within 0.5 miles' in page.inner_text('#amenity-status')
    page.wait_for_timeout(3100)
    page.select_option('#amenity-radius','5')
    page.click('#load-amenities')
    expect(page.locator('#nearest-list li')).to_have_count(4, timeout=8000)
    names_near=page.locator('#nearest-list li span').all_text_contents()
    assert [x.split(' — ')[0] for x in names_near]==['Nearest pharmacy','Near pharmacy','Medium pharmacy','Far pharmacy'],names_near
    assert 'Outside pharmacy' not in page.inner_text('#nearest-list')
    page.get_by_role('button',name='View Nearest pharmacy on map').click()
    assert page.evaluate('window.qaOpened')==[51.449,.214]
    page.wait_for_timeout(3100)
    page.select_option('#amenity-type','sport-bowls')
    page.select_option('#amenity-radius','1')
    page.click('#load-amenities')
    expect(page.locator('#nearest-list li')).to_have_count(1, timeout=8000)
    assert 'Local bowls club' in page.inner_text('#nearest-list')
    assert set(page.locator('#amenity-radius option').evaluate_all('(opts)=>opts.map(o=>o.value)'))=={'','0.5','1','5','10'}
    print('PASS: exact map-centred radius filtering, distance-ranked nearest places, marker navigation and sports filtering')

    # A home visit does not make a foot-care business a home and garden trade.
    page.click('#reset-directory')
    page.evaluate("""() => {window.qaRows=[
        {id:'70000000-0000-4000-8000-000000000021',business_name:'QA Foot Care',category:'Foot care',location:'London',business_type:'mobile',description:'Home visits across London',website:'https://example.org'},
        {id:'70000000-0000-4000-8000-000000000022',business_name:'QA Home Gifts',category:'Shopping | Home & Gifts | Home & Garden | Home Accessories | Kitchen Decor',location:'UK Online',business_type:'online',description:'Gifts',website:'https://example.org'},
        {id:'70000000-0000-4000-8000-000000000023',business_name:'QA Catering',category:'Catering- EVENTS',location:'London',business_type:'mobile',description:'Home parties',website:'https://example.org'},
        {id:'70000000-0000-4000-8000-000000000024',business_name:'QA Structural Engineers',category:'Structural Engineers',location:'Bristol',business_type:'physical',description:'Residential home extension engineering',website:'https://example.org'},
        {id:'70000000-0000-4000-8000-000000000025',business_name:'QA Home Care',category:'Home care',location:'London',business_type:'mobile',description:'Care visits',website:'https://example.org'}
    ]}""")
    for category,expected in [ ('Home & Garden',{'QA Home Gifts'}),('Health',{'QA Foot Care','QA Home Care'}),('Food & Drink',{'QA Catering'}),('Professional & Finance',{'QA Structural Engineers'}),('Shopping',{'QA Home Gifts'}) ]:
        page.get_by_role('button',name=category,exact=True).click()
        expect(page.locator('#results .business h3')).to_have_count(len(expected))
        page.wait_for_function('(expected)=>JSON.stringify([...document.querySelectorAll("#results .business h3")].map(e=>e.textContent).sort())===JSON.stringify(expected.sort())',arg=list(expected))
        assert set(names())==expected,names()
    page.get_by_role('button',name='All categories',exact=True).click()
    page.fill('#keyword','home visits')
    page.click('#search-directory')
    expect(page.locator('#results .business h3')).to_have_text('QA Foot Care')
    print('PASS: category buttons use the registered trade, and free-text searches still match descriptions')

    assert page.evaluate('document.documentElement.scrollWidth<=innerWidth+1')
    page.set_viewport_size({'width':1366,'height':900})
    assert page.evaluate('document.documentElement.scrollWidth<=innerWidth+1')
    assert not errors,errors
    print('PASS: no horizontal overflow at phone and desktop widths, no JavaScript errors')
    browser.close()
