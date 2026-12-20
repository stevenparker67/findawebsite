"""Check the final deployable directory, without touching any live service."""
import base64
import hashlib
import json
import re
import xml.etree.ElementTree as ET
from pathlib import Path

root=Path("dist")
pages={"index.html","register.html","beta.html","privacy.html","terms.html","report.html","reviews.html"}
expected=pages|{"_headers","sitemap.xml","service-areas.js","discovery.js","listing-photo.js","uk-town-centres.json","data/london-amenities.json"}
for kind in ("amenities","sports"):
    folder=f"data/uk-{kind}"
    manifest=f"{folder}/manifest.json"
    expected.add(manifest)
    data=json.loads((root/manifest).read_text())
    expected.update(f"{folder}/{name}.json" for name in data["tiles"])
    expected.update(f"{folder}/essentials/{name}.json" for name in data.get("essential_tiles",{}))
files={p.relative_to(root).as_posix():p for p in root.rglob("*") if p.is_file()}
assert set(files)==expected, f"Package contents differ: extra={set(files)-expected}, missing={expected-set(files)}"
assert all(not p.is_symlink() for p in files.values())
# Read exactly the rules that accompany the downloadable folder.
rules={}
section=None
for line in (root/"_headers").read_text().splitlines():
    if not line.strip():continue
    if not line.startswith((" ","\t")):
        section=line.strip()
        assert section not in rules
        rules[section]={}
    else:
        name,value=line.strip().split(":",1)
        assert section is not None and name not in rules[section]
        rules[section][name]=value.strip()
assert rules["/*"]=={
    "X-Content-Type-Options":"nosniff",
    "X-Frame-Options":"DENY",
    "Referrer-Policy":"strict-origin-when-cross-origin",
    "X-Robots-Tag":"noindex, nofollow"
}
def digest(content):
    return "sha256-"+base64.b64encode(hashlib.sha256(content).digest()).decode("ascii")
local_scripts={
    "index.html":{"service-areas.js","discovery.js"},
    "register.html":{"service-areas.js","listing-photo.js","discovery.js"},
    "beta.html":{"discovery.js"},
    "reviews.html":{"listing-photo.js"},
    "terms.html":set(),"privacy.html":set(),"report.html":set(),
}
for page in sorted(pages):
    html=(root/page).read_text()
    headers=rules["/"+page]
    csp=headers["Content-Security-Policy"]
    for script in re.findall(r"<script>(.*?)</script>",html,re.S):
        assert digest(script.encode()) in csp,page
    actual=set(re.findall(r'<script src="([a-z0-9-]+\.js)\?v=1"',html))
    assert actual==local_scripts[page], (page,actual,local_scripts[page])
    verified=set()
    for js,integrity in re.findall(r'<script src="([a-z0-9-]+\.js)\?v=1" integrity="([^"]+)">',html):
        assert digest((root/js).read_bytes())==integrity and integrity in csp,page
        assert js not in verified, (page,js)
        verified.add(js)
    assert verified==actual, (page,"Missing local script integrity")
    if page in ("reviews.html","report.html"):
        assert headers["Cache-Control"]=="private, no-store"
        assert "default-src 'none'" in csp and "form-action 'none'" in csp
        assert 'content="noindex,nofollow"' in html and 'content="no-referrer"' in html
assert rules["/"]==rules["/index.html"]
urls={node.text for node in ET.parse(root/"sitemap.xml").iter() if node.tag.endswith("}loc")}
assert urls=={"https://findukbusiness.co.uk/"+("" if p=="index.html" else p) for p in pages-{"report.html","reviews.html"}}
# A deterministic package fingerprint for identifying the exact built content.
content_hash=hashlib.sha256()
total=0
for name,p in sorted(files.items()):
    data=p.read_bytes()
    total+=len(data)
    content_hash.update((hashlib.sha256(data).hexdigest()+"  "+name+"\n").encode())
print(f"PASS: {len(files)} public-site files ({total:,} bytes), intact private-page headers and script integrity, no staging SQL/test files, public sitemap only.")
print("Combined package SHA-256:",content_hash.hexdigest())
