"""Test application retries with a simulated backend, no real registrations."""
from pathlib import Path
import base64,hashlib,json,os
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright,expect
root=Path(__file__).resolve().parents[1]
html=(root/"register.html").read_text()
scripts={name:(root/name).read_bytes() for name in ("listing-photo.js","service-areas.js","discovery.js")}
digest=lambda b:"sha256-"+base64.b64encode(hashlib.sha256(b).digest()).decode()
inline=html.split("<script>",1)[1].split("</script>",1)[0].encode()
hashes=[digest(inline)]
for name,body in scripts.items():
    h=digest(body)
    hashes.append(h)
    html=html.replace(f'<script src="{name}?v=1">',f'<script src="{name}?v=1" integrity="{h}">')
csp="script-src "+" ".join("'"+h+"'" for h in hashes)+"; connect-src https://ogjavfzcfihsmghxchxi.supabase.co; object-src 'none'; base-uri 'none'"
cors={"access-control-allow-origin":"*","access-control-allow-methods":"POST,OPTIONS","access-control-allow-headers":"apikey,content-type,accept"}
calls=[];saved={};visits=[];mode="lost"
def route(r):
    u=urlsplit(r.request.url)
    if u.hostname=="localhost":
        if u.path=="/register.html":return r.fulfill(body=html,content_type="text/html",headers={"Content-Security-Policy":csp})
        if u.path.lstrip("/") in scripts:return r.fulfill(body=scripts[u.path.lstrip("/")],content_type="application/javascript")
    if u.hostname=="ogjavfzcfihsmghxchxi.supabase.co" and u.path=="/rest/v1/rpc/discovery_visit":
        if r.request.method=="OPTIONS":return r.fulfill(status=204,headers=cors)
        visits.append(json.loads(r.request.post_data))
        return r.fulfill(status=204,headers=cors)
    if u.hostname=="ogjavfzcfihsmghxchxi.supabase.co" and u.path=="/rest/v1/rpc/apply_listing":
        if r.request.method=="OPTIONS":return r.fulfill(status=204,headers=cors)
        raw=r.request.post_data; obj=json.loads(raw);calls.append(raw)
        i=obj["p_data"]["id"]
        if mode=="throttle":return r.fulfill(status=429,json={"code":"PT429","message":"Too many similar applications"},headers=cors)
        if mode=="reject":return r.fulfill(status=400,json={"code":"P0001","message":"Check the application details"},headers=cors)
        if i in saved:
            assert saved[i]==raw
            return r.fulfill(json="waiting" if mode=="guest" else "received",headers=cors)
        saved[i]=raw
        if mode=="lost" or mode=="guest":return r.abort("failed")
        return r.fulfill(json="received",headers=cors)
    return r.abort()
with sync_playwright() as pl:
    browser=pl.chromium.launch(executable_path=os.environ.get("QA_CHROMIUM") or None,channel=None if os.environ.get("QA_CHROMIUM") else "chrome",args=["--no-sandbox"])
    ctx=browser.new_context(viewport={"width":390,"height":844})
    ctx.route("**/*",route)
    p=ctx.new_page();errs=[];p.on("pageerror",lambda e:errs.append(str(e)))
    def fill():
        p.fill("#business-name","Synthetic Bakery")
        p.fill("#business-website","example.org")
        p.fill("#business-email","fixture@example.org")
        p.fill("#business-category","Bakery")
        p.select_option("#business-type","physical")
        p.fill("#business-location","Fixture Town")
        p.fill("#business-description","Synthetic test only")
    submit=p.locator("button[type=submit]");msg=p.locator("#message")
    p.goto("http://localhost/register.html?utm_source=google")
    p.get_by_role("button",name="Allow",exact=True).click()
    fill();submit.click()
    expect(msg).to_contain_text("couldn’t confirm")
    expect(submit).to_have_text("Retry same application")
    expect(p.locator("#business-name")).to_be_disabled()
    expect(p.locator("#business-email")).to_be_disabled()
    assert p.evaluate("localStorage.length===0 && sessionStorage.length===1 && sessionStorage.getItem('fuk.discovery.v1')==='google'")
    assert json.loads(calls[0])["p_data"]["discovery_source"]=="google"
    submit.click();expect(msg).to_contain_text("has been received")
    assert len(calls)==2 and calls[0]==calls[1] and len(saved)==1
    assert visits==[{"src":"google"}]
    expect(p.locator("#business-name")).to_have_value("")
    expect(p.locator("#business-name")).to_be_enabled()
    expect(submit).to_have_text("Apply for a free listing")
    # Throttle is a definitive rejection; it releases the form and preserves guidance.
    mode="throttle";fill();submit.click()
    expect(msg).to_contain_text("Wait 10 minutes")
    expect(p.locator("#business-name")).to_be_enabled()
    p.get_by_role("button",name="Visit statistics settings").click()
    p.get_by_role("button",name="No thanks").click()
    # Definitive rejection permits correction and uses a new ID.
    mode="reject";fill();submit.click()
    expect(msg).to_contain_text("Registration wasn’t saved")
    expect(p.locator("#business-name")).to_be_enabled()
    prior=json.loads(calls[-1])["p_data"]["id"]
    mode="ok";p.fill("#business-description","Corrected synthetic content")
    submit.click();expect(msg).to_contain_text("has been received")
    assert json.loads(calls[-1])["p_data"]["id"]!=prior
    assert "discovery_source" not in json.loads(calls[-1])["p_data"]
    # A consumed guest invitation can still receive its original waiting receipt.
    mode="guest"
    p.goto("http://localhost/register.html#guest=3.10000000-0000-4000-8000-000000000009")
    expect(submit).to_have_text("Apply for 3 months free")
    fill();submit.click();expect(msg).to_contain_text("couldn’t confirm")
    submit.click();expect(msg).to_contain_text("free waiting list")
    expect(msg).to_contain_text("location or availability checks")
    expect(msg).to_contain_text("No payment has been taken")
    assert calls[-1]==calls[-2] and json.loads(calls[-1])["p_plan"]=="guest3"
    assert len(saved)==3
    assert not errs,errs
    assert p.evaluate("document.documentElement.scrollWidth<=innerWidth+1")
    browser.close()
print("PASS: lost response preserved exact registration ID/body, form locked on uncertainty, confirmed rejection editable, guest waiting retry, consent preserved on identical retry, throttle guidance, opt-out respected, no application data in browser storage.")
