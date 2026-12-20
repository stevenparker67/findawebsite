"""Test the actual private report and admin pages against synthetic responses."""
import base64,hashlib,json,re
from pathlib import Path
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright,expect

root=Path(__file__).resolve().parents[1]
photo=(root/"listing-photo.js").read_bytes()
digest=lambda b:"sha256-"+base64.b64encode(hashlib.sha256(b).digest()).decode()
pages={}
for name in ("reviews.html","report.html"):
    html=(root/name).read_text().replace("https://ogjavfzcfihsmghxchxi.supabase.co","https://fixture.invalid")
    script=html.split("<script>",1)[1].split("</script>",1)[0]
    hashes=[digest(script.encode())]
    if name=="reviews.html":
        h=digest(photo)
        html=html.replace('<script src="listing-photo.js?v=1">',f'<script src="listing-photo.js?v=1" integrity="{h}">')
        assert "integrity=" in html
        hashes.append(h)
    csp="default-src 'none'; script-src "+" ".join("'"+h+"'" for h in hashes)+"; style-src 'unsafe-inline'; img-src data: blob:; connect-src https://fixture.invalid; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
    pages["/"+name]=(html,csp)
fixture_code="a"*64
old_code="b"*64
business="11111111-1111-4111-8111-111111111111"
access={"valid":True,"failed":False}
read_calls=[];issue_calls=[];page_requests=[]
stats={
 "as_of":"2026-12-19","recent":23,"previous":11,"year_total":34,"total":45,
 "activity":{"views":{"recent":50,"previous":0,"year_total":50,"total":50},
 "phone":{"recent":8,"previous":0,"year_total":8,"total":8},
 "directions":{"recent":4,"previous":0,"year_total":4,"total":4}}
}
def route(r):
    u=urlsplit(r.request.url);req=r.request
    assert u.hostname=="fixture.invalid",f"Unexpected request: {u.hostname}"
    if u.path in pages:
        html,csp=pages[u.path]
        page_requests.append(u)
        assert fixture_code not in u.path and fixture_code not in u.query
        return r.fulfill(body=html,content_type="text/html",headers={"Content-Security-Policy":csp,"Cache-Control":"private, no-store","Referrer-Policy":"no-referrer"})
    if u.path=="/listing-photo.js":return r.fulfill(body=photo,content_type="application/javascript")
    if u.path=="/favicon.ico":return r.fulfill(status=204)
    assert fixture_code not in u.path and fixture_code not in u.query
    assert fixture_code not in req.headers.get("referer","")
    if u.path=="/auth/v1/token":return r.fulfill(json={"access_token":"fixture-only-admin"})
    if u.path=="/auth/v1/logout":return r.fulfill(json={})
    if u.path=="/rest/v1/rpc/read_listing_report":
        code=req.post_data_json["p_code"]
        read_calls.append(code)
        assert "authorization" not in req.headers
        if access["failed"]:
            access["failed"]=False
            return r.fulfill(status=503,json={})
        return r.fulfill(body=json.dumps({"name":"Fixture Bakery","stats":stats} if (code==fixture_code and access["valid"]) or code==old_code else None),content_type="application/json")
    assert req.headers.get("authorization")=="Bearer fixture-only-admin"
    if u.path=="/rest/v1/rpc/trade_dashboard":return r.fulfill(json={"applications":[],"limits":[]})
    if u.path in ("/rest/v1/rpc/advert_rules","/rest/v1/rpc/founding_reminders","/rest/v1/rpc/discovery_report","/rest/v1/beta_feedback"):return r.fulfill(json=[])
    if u.path=="/rest/v1/rpc/manage_listings":
        return r.fulfill(json=[{"id":business,"business_name":"Fixture Bakery","location":"Fixture Town","category":"Bakery","recent":23,"clicks":45}])
    if u.path=="/rest/v1/rpc/issue_listing_report":
        data=req.post_data_json;issue_calls.append(data)
        assert data["p_bid"]==business
        access["valid"]=not data["p_revoke"]
        return r.fulfill(json={"code":fixture_code,"expires":"2026-12-26T15:00:00Z"} if access["valid"] else {})
    raise AssertionError("unexpected endpoint "+u.path)

with sync_playwright() as pl:
    browser=pl.chromium.launch(channel="chrome",args=["--no-sandbox"])
    ctx=browser.new_context(viewport={"width":390,"height":844})
    ctx.route("**/*",route)
    ctx.add_init_script("""window.qaClipboard=[];Object.defineProperty(navigator,'clipboard',{value:{writeText:async s=>window.qaClipboard.push(s)}});""")
    admin=ctx.new_page();errors=[]
    admin.on("pageerror",lambda e:errors.append(str(e)))
    admin.on("dialog",lambda d:d.accept())
    admin.goto("https://fixture.invalid/reviews.html")
    admin.fill("#email","fixture@example.invalid");admin.fill("#password","fixture-password")
    admin.get_by_role("button",name="Sign in").click()
    expect(admin.locator("main")).to_be_visible()
    admin.locator("#management > summary").click()
    expect(admin.locator("#listings")).to_contain_text("Fixture Bakery")
    panel=admin.locator("#listings details")
    panel.locator("summary").click()
    panel.get_by_role("button",name="Create 7-day link").click()
    output=panel.locator('textarea[aria-label="Private report instructions"]')
    expect(output).to_be_visible()
    message=output.input_value()
    link=re.search(r"https://fixture\.invalid/report\.html#report=[a-f0-9]{64}",message).group()
    assert link.endswith(fixture_code) and "Valid until" in message
    assert admin.evaluate("window.qaClipboard.length")==0
    panel.get_by_role("button",name="Copy private message").click()
    expect(panel.locator("[role=status]")).to_contain_text("Private message copied")
    assert admin.evaluate("window.qaClipboard[0]")==message

    owner=ctx.new_page();owner.on("pageerror",lambda e:errors.append(str(e)))
    access["failed"]=True
    owner.goto(link)
    expect(owner.locator("#status")).to_contain_text("Your code is still here")
    assert owner.url=="https://fixture.invalid/report.html"
    expect(owner.locator("#code")).to_have_value(fixture_code)
    owner.get_by_role("button",name="View my report").click()
    expect(owner.locator("#report")).to_be_visible()
    expect(owner.locator("#business")).to_have_text("Fixture Bakery")
    expect(owner.locator("#web")).to_have_text("23")
    expect(owner.locator("#code")).to_have_value("")
    assert read_calls==[fixture_code,fixture_code]
    owner.locator("#period").select_option("previous")
    expect(owner.locator("#web")).to_have_text("11")
    owner.get_by_role("button",name="Close report").click()
    expect(owner.locator("#report")).to_be_hidden()
    expect(owner.locator("#business")).to_have_text("")
    expect(owner.locator("#code")).to_have_value("")

    # Existing printable codes still work.
    owner.fill("#code",old_code);owner.get_by_role("button",name="View my report").click()
    expect(owner.locator("#report")).to_be_visible()
    owner.get_by_role("button",name="Close report").click()
    # Invalid links do not contact the report endpoint.
    before=len(read_calls)
    owner.goto("https://fixture.invalid/report.html#report=not-a-full-code")
    expect(owner.locator("#status")).to_contain_text("incomplete")
    assert owner.url=="https://fixture.invalid/report.html" and len(read_calls)==before
    # Revoking old access clears the private message; link now fails.
    panel.get_by_role("button",name="Revoke access").click()
    expect(panel.locator("[role=status]")).to_contain_text("revoked")
    expect(output).to_be_hidden();expect(output).to_have_value("")
    expect(panel.get_by_role("button",name="Copy private message")).to_be_hidden()
    owner.goto(link)
    expect(owner.locator("#status")).to_contain_text("invalid or has expired")
    expect(owner.locator("#code")).to_have_value("")
    assert owner.url=="https://fixture.invalid/report.html"
    assert owner.evaluate("localStorage.length===0 && sessionStorage.length===0")
    assert admin.evaluate("localStorage.length===0 && sessionStorage.length===0")
    assert len(issue_calls)==2 and issue_calls[0]["p_revoke"] is False and issue_calls[1]["p_revoke"] is True
    assert not errors,errors
    assert owner.evaluate("document.documentElement.scrollWidth<=innerWidth+1")
    admin.get_by_role("button",name="Sign out").click()
    expect(admin.locator("main")).to_be_hidden()
    expect(admin.locator("#listings")).to_be_empty()
    browser.close()
print("PASS: admin creates/copies one private link, direct owner access, URL scrub, no stored code, transient retry, manual codes, close and revoke.")
