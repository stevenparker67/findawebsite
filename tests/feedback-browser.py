"""Run the staged private feedback UI against synthetic responses. No live requests."""
import json
import os
from pathlib import Path
from urllib.parse import urlsplit, parse_qs
from playwright.sync_api import sync_playwright, expect

root = Path(__file__).resolve().parents[1]
html = (root / "reviews.html").read_text().replace("https://ogjavfzcfihsmghxchxi.supabase.co", "https://fixture.invalid")
photo_js = (root / "listing-photo.js").read_text()
rows = [
    dict(id="00000000-0000-4000-8000-000000000001", town="Dartford", topic="map", outcome="suggestion", comments="<img src=x onerror=alert(1)> Please add a map tip.", created_at="2026-12-17T09:00:00Z", reviewed=False),
    dict(id="00000000-0000-4000-8000-000000000002", town="York", topic="search", outcome="problem", comments="An old report.", created_at="2026-12-18T09:00:00Z", reviewed=True),
]
requests = []
pins=[]
edits=[]
limits=[dict(kind="physical",trade="convenience store",miles=0.5,places=5),dict(kind="mobile",trade="hairdresser",miles=10,places=5)]
bakery=dict(id="00000000-0000-4000-8000-000000000007",business_name="Fixture Bakery",business_type="physical",trade="bakery",location="Example",category="Bakery",founding_requested=True,plan="founding",blocked="Confirm public premises")
fail = {"patch": False, "get": False, "empty": False}
headers = {"Access-Control-Allow-Origin":"*", "Access-Control-Allow-Methods":"GET,POST,PATCH,OPTIONS", "Access-Control-Allow-Headers":"*", "Content-Type":"application/json"}
def respond(route):
    req = route.request
    u = urlsplit(req.url)
    if u.netloc != "fixture.invalid":
        return route.abort()
    if u.path == "/reviews.html":
        return route.fulfill(status=200, content_type="text/html", body=html)
    if u.path == "/listing-photo.js":
        return route.fulfill(status=200, content_type="application/javascript", body=photo_js)
    if u.path == "/favicon.ico":
        return route.fulfill(status=204)
    if req.method == "OPTIONS":
        return route.fulfill(status=204, headers=headers)
    path=u.path
    requests.append((req.method,path))
    status, result=200,None
    if path=="/auth/v1/token":
        result={"access_token":"fixture-only-token"}
    elif path=="/auth/v1/logout":
        result={}
    elif path=="/rest/v1/rpc/advert_rules":
        if req.post_data_json:
            edits.append(req.post_data_json)
            limits[1].update(miles=8,places=6)
        result=limits
    elif path=="/rest/v1/rpc/trade_dashboard":
        result={"applications":[bakery], "limits":[]}
    elif path=="/rest/v1/rpc/confirm_local_pin":
        assert req.headers.get("authorization")=="Bearer fixture-only-token"
        pins.append(req.post_data_json)
        bakery["blocked"]=None
        result="Reserved for review"
    elif path=="/rest/v1/rpc/discovery_report":
        assert req.headers.get("authorization")=="Bearer fixture-only-token"
        result=[dict(channel="google",visits=3,applications=1),dict(channel="qr",visits=2,applications=1)]
    elif path=="/rest/v1/rpc/founding_reminders":
        result=[]
    elif path=="/rest/v1/beta_feedback":
        assert req.headers.get("authorization")=="Bearer fixture-only-token"
        q=parse_qs(u.query)
        reviewed=q["reviewed"][0]=="eq.true"
        if req.method=="GET":
            status, result=(500, {}) if fail["get"] else (200,[r.copy() for r in rows if r["reviewed"]==reviewed])
        elif req.method=="PATCH":
            assert set(req.post_data_json)=={"reviewed"}
            assert req.post_data_json["reviewed"] is not reviewed
            assert req.headers["prefer"]=="return=representation"
            if fail["patch"]:
                status,result=500,{}
            elif fail["empty"]:
                result=[]
            else:
                result=[]
                for row in rows:
                    if q["id"][0]=="eq."+row["id"] and row["reviewed"]==reviewed:
                        row["reviewed"]=not reviewed
                        result.append({"id":row["id"],"reviewed":row["reviewed"]})
    else:
        raise AssertionError("Unexpected fixture request: "+path)
    route.fulfill(status=status, headers=headers, body=json.dumps(result))

with sync_playwright() as p:
    browser=p.chromium.launch(executable_path=os.environ.get("CHROME_BIN"),args=["--no-sandbox"])
    page=browser.new_page(viewport={"width":390,"height":844})
    errors=[]
    page.on("pageerror",lambda e:errors.append(str(e)))
    page.route("**/*",respond)
    page.goto("https://fixture.invalid/reviews.html")
    expect(page.locator("main")).to_be_hidden()
    assert not requests
    page.locator("#email").fill("fixture@example.invalid")
    page.locator("#password").fill("fixture-password")
    page.get_by_role("button",name="Sign in").click()
    try:
        expect(page.locator("#reports")).to_contain_text("Dartford")
    except AssertionError:
        print("Fixture diagnostics:", errors, requests, page.locator("#status").text_content(), page.locator("#feedback-status").text_content())
        raise
    if page.locator("#discovery-panel").count():
        page.locator("#discovery-panel summary").click()
        expect(page.locator("#source-results")).to_contain_text("Google")
        expect(page.locator("#source-results")).to_contain_text("QR code")
        assert page.locator("#source-results tr").last.locator("th").all_text_contents()==["Total","5","2"]
    expect(page.locator("#rule-radius")).to_have_value("0.5")
    page.locator("#rule-name").select_option(index=1)
    expect(page.locator("#rule-radius")).to_have_value("10")
    page.locator("#rule-radius").fill("8")
    page.locator("#rule-count").fill("6")
    page.once("dialog",lambda d:d.accept())
    page.locator("#rules button").click()
    expect(page.locator("#status")).to_contain_text("Category limit saved")
    assert edits==[dict(p_trade="hairdresser",p_kind="mobile",p_miles=8,p_places=6)]
    expect(page.locator("#rule-radius")).to_have_value("8")
    pin=page.locator("#waiting fieldset")
    expect(pin).to_be_visible()
    expect(page.locator("#waiting option[value=approved]")).to_have_count(0)
    pin.locator("[name=lat]").fill("70")
    pin.locator("[name=lon]").fill("-0.1")
    expect(pin.locator("a")).to_be_hidden()
    pin.locator("[type=checkbox]").check()
    pin.locator("[name=lat]").fill("51.5")
    expect(pin.locator("[type=checkbox]")).not_to_be_checked()
    expect(pin.locator("a")).to_be_visible()
    assert not pins
    assert page.evaluate("document.documentElement.scrollWidth<=innerWidth+1")
    pin.locator("[type=checkbox]").check()
    page.once("dialog",lambda d:d.accept())
    pin.locator("button").click()
    expect(page.locator("#applications")).to_contain_text("Fixture Bakery")
    expect(page.locator("#applications option[value=approved]")).to_have_count(1)
    assert pins==[dict(p_bid=bakery["id"],p_lat=51.5,p_lon=-0.1)]
    print("PASS: admin-only synthetic pin form, bounds, fresh verification and pending review")
    expect(page.locator("#reports")).not_to_contain_text("York")
    expect(page.locator("#reports img")).to_have_count(0)
    fail["patch"]=True
    page.get_by_role("button", name="Mark reviewed").click()
    expect(page.locator("#reports")).to_contain_text("Could not confirm")
    assert not rows[0]["reviewed"]
    fail["patch"]=False
    fail["empty"]=True
    page.get_by_role("button", name="Mark reviewed").click()
    expect(page.locator("#reports")).to_contain_text("Could not confirm")
    assert not rows[0]["reviewed"]
    fail["empty"]=False
    page.get_by_role("button", name="Mark reviewed").click()
    expect(page.locator("#feedback-status")).to_contain_text("No feedback waiting")
    assert rows[0]["reviewed"]
    page.locator("#feedback-filter").select_option("reviewed")
    expect(page.locator("#reports")).to_contain_text("York")
    expect(page.locator("#reports")).to_contain_text("Dartford")
    page.locator("#reports article").filter(has_text="Dartford").get_by_role("button",name="Move back to review").click()
    expect(page.locator("#reports")).not_to_contain_text("Dartford")
    assert not rows[0]["reviewed"]
    page.locator("#feedback-filter").select_option("new")
    expect(page.locator("#reports")).to_contain_text("Dartford")
    fail["get"]=True
    page.get_by_role("button",name="Refresh reviews").click()
    expect(page.locator("#feedback-status")).to_contain_text("Feedback is unavailable")
    expect(page.locator("main")).to_be_visible()
    fail["get"]=False
    page.get_by_role("button",name="Refresh reviews").click()
    expect(page.locator("#reports")).to_contain_text("Dartford")
    page.get_by_role("button",name="Sign out").click()
    expect(page.locator("main")).to_be_hidden()
    expect(page.locator("#reports")).to_be_empty()
    if page.locator("#discovery-panel").count():
        expect(page.locator("#source-results")).to_be_empty()
    assert errors==[],errors
    browser.close()
print("PASS: private feedback read/filter, safe rendering, failed/empty write, review, reopen, refresh recovery and sign-out.")
