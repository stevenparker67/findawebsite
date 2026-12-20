from playwright.sync_api import sync_playwright
from pathlib import Path
from urllib.parse import urlparse
with sync_playwright() as pw:
 b=pw.chromium.launch()
 p=b.new_page(viewport={'width':360,'height':800})
 p.set_default_timeout(5000)
 posts=[]; errors=[]
 p.on('pageerror',lambda e:errors.append(str(e)))
 def handle(r):
  q=r.request
  if q.method=='POST':
   posts.append(q.post_data_json)
   return r.fulfill(json='received',headers={'Access-Control-Allow-Origin':'*'})
  if q.method=='OPTIONS':return r.fulfill(headers={'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'*','Access-Control-Allow-Methods':'POST'})
  path=Path(urlparse(q.url).path.lstrip('/'))
  if path.name in {'register.html','reviews.html','discovery.js','service-areas.js','listing-photo.js'} and path.parent==Path('.'):return r.fulfill(path=path)
  r.abort()
 p.route('**/*',handle)
 for plan in ['founding','guest3','guest6']:
  p.goto('https://example.test/register.html?test='+plan+('' if plan=='founding' else '#guest='+plan[-1]+'.11111111-1111-1111-1111-111111111111'))
  print(errors)
  for v in ['corporate','check','']:
   p.select_option('#ownership',v)
   assert not p.is_visible('#business-name')
   assert p.is_visible('#eligibility-help')==bool(v)
   p.evaluate('form.dispatchEvent(new Event("submit",{cancelable:true}))')
   assert not posts
  p.select_option('#ownership','independent')
  for k,v in dict(name='Example',category='Gifts',description='Handmade greeting cards',website='example.org',email='test@example.org').items():p.fill('#business-'+k,v)
  p.select_option('#business-type','online')
  assert p.evaluate('document.documentElement.scrollWidth<=360')
  p.click('button[type=submit]')
  p.wait_for_timeout(150)
  print(plan,p.inner_text('#message'),errors)
  assert posts[-1]['p_data']['independent'] and posts.pop()['p_plan']==plan and not p.is_visible('#business-name')
 p.goto('https://example.test/register.html?test=invalid#guest=broken')
 p.wait_for_load_state();assert not p.is_visible('#ownership')
 p.goto('https://example.test/reviews.html')
 p.on('dialog',lambda d:d.accept())
 for row in [{},{'guest_months':3},{'guest_months':6},{'founding_requested':False,'payment_status':'paid'},{'blocked':'full'},{'founding_requested':False}]:
  p.evaluate('row=>{document.querySelector("main").hidden=false;application({business_name:"Example",...row})}',row)
  f=p.locator('article form').last
  if 'blocked' in row or row=={'founding_requested':False}:
   assert not f.locator('option[value=approved]').count()
   continue
  for k in ['identity','contact','listing']:f.locator('[name='+k+']').check()
  f.locator('textarea').fill('Review test')
  f.locator('select').select_option('approved')
  if 'payment_status' not in row:
   f.locator('button').click()
   assert not posts and 'Verify eligibility' in f.locator('p').inner_text()
   f.locator('[name=independent]').check()
  f.locator('button').click()
  p.wait_for_timeout(100)
  assert posts[-1]['p_independent']==('payment_status' not in row) and posts.pop()['p_decision']=='approved'
 p.evaluate('application({business_name:"Shared example"},{website:35,email:2})')
 f=p.locator('article form').last
 assert 'website (35)' in p.locator('article aside').last.inner_text()
 for k in ['identity','contact','listing','independent']:f.locator('[name='+k+']').check()
 f.locator('textarea').fill('Checked separate owners')
 f.locator('select').select_option('approved')
 f.locator('button').click()
 assert not posts and 'shared details' in f.locator('p').inner_text()
 f.locator('[name=matches]').check()
 f.locator('button').click()
 p.wait_for_timeout(100)
 assert posts.pop()['p_matches']=={'website':35,'email':2}
 panel=p.locator('#corporate-panel')
 panel.locator('summary').click()
 for k,v in [('groupName','Example Ltd'),('towns','Dartford\\nKent Town\\ndartford'.replace('\\n','\n')),('amount','25')]:
  panel.locator('[name='+k+']').fill(v)
 for k in ['owner','coverage']:panel.locator('[name='+k+']').check()
 panel.locator('button').click()
 result=panel.locator('#corporate-result').inner_text()
 assert '2 towns' in result and '£25.00 per month' in result and not posts
 panel.locator('[name=amount]').fill('-2')
 panel.locator('button').click()
 assert 'Check the business' in panel.locator('#corporate-result').inner_text()
 p.evaluate('clearSession()')
 assert not panel.locator('[name=groupName]').input_value()
 print('admin, quote and related checks OK',errors)
 assert not errors
