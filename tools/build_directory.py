"""Stage only the directory's public web files. Run from the repository root."""
import base64
import hashlib
import json
import re
import shutil
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

# Always stage a fresh allowlist. A failed build must leave the last site intact.
target = Path('dist')
if target.is_symlink() or (target.exists() and not target.is_dir()):
    raise ValueError('Expected dist to be a real directory')
if target.exists() and any(target.iterdir()) and not (target / 'index.html').is_file():
    raise ValueError('Refusing to replace an unrecognised dist directory')
stage = tempfile.TemporaryDirectory(prefix='.directory-build-', dir='.')
out = Path(stage.name) / 'public'
out.mkdir()

def copy(name):
    src = Path(name)
    if src.resolve() != Path.cwd() / src or not src.is_file():
        raise ValueError(f'Missing or unsafe file: {name}')
    dest = out / src
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(src, dest)

for name in ["beta.html","privacy.html","terms.html","report.html","service-areas.js","discovery.js","listing-photo.js","index.html","register.html","reviews.html","uk-town-centres.json","data/london-amenities.json"]:
    copy(name)

# Only the reviewed page scripts may run on pages that handle private data.
def script_digest(data):
    return 'sha256-' + base64.b64encode(hashlib.sha256(data).digest()).decode('ascii')

# Carry all response headers in the publish folder, including for a ZIP upload.
# Keep the beta out of search until Steven authorises the launch.
headers = ['/*',
           '  X-Content-Type-Options: nosniff',
           '  X-Frame-Options: DENY',
           '  Referrer-Policy: strict-origin-when-cross-origin',
           '  X-Robots-Tag: noindex, nofollow']
for page in ('reviews.html', 'report.html'):
    file = out / page
    html = file.read_text(encoding='utf-8')
    inline = re.findall(r'<script>(.*?)</script>', html, re.S)
    if len(inline) != 1:
        raise ValueError(f'Expected one inline script in {page}')
    hashes = [script_digest(inline[0].encode('utf-8'))]
    if page == 'reviews.html':
        photo = '<script src="listing-photo.js?v=1">'
        if html.count(photo) != 1:
            raise ValueError('Check the listing photo script before publishing')
        digest = script_digest((out / 'listing-photo.js').read_bytes())
        hashes.append(digest)
        html = html.replace(photo, f'<script src="listing-photo.js?v=1" integrity="{digest}">')
        file.write_text(html, encoding='utf-8')
    scripts = ' '.join(f"'{value}'" for value in hashes)
    policy = (
        f"default-src 'none'; script-src {scripts}; style-src 'unsafe-inline'; "
        "img-src data: blob:; connect-src https://ogjavfzcfihsmghxchxi.supabase.co; "
        "base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
    )
    headers.extend([f'/{page}', f'  Content-Security-Policy: {policy}',
                    '  Cache-Control: private, no-store'])
# Restrict scripts on public pages while preserving map tiles and photos.
for page in ('index.html', 'register.html', 'beta.html', 'privacy.html', 'terms.html'):
    html = (out / page).read_text(encoding='utf-8')
    inline = re.findall(r'<script>(.*?)</script>', html, re.S)
    if len(inline) != (0 if page in ('privacy.html', 'terms.html') else 1):
        raise ValueError(f'Review inline scripts in {page}')
    sources = [f"'{script_digest(code.encode())}'" for code in inline]
    # Only allow the specific local scripts shipped in this build.
    for asset in re.findall(r'<script src="([a-z0-9-]+\.js)\?v=1">', html):
        if asset not in ('service-areas.js', 'listing-photo.js', 'discovery.js'):
            raise ValueError(f'Unexpected script {asset} on {page}')
        digest = script_digest((out / asset).read_bytes())
        sources.append(f"'{digest}'")
        tag = f'<script src="{asset}?v=1"'
        html = html.replace(tag + '>', tag + f' integrity="{digest}">')
    (out / page).write_text(html, encoding='utf-8')
    if page == 'index.html':
        sources.extend(['https://unpkg.com/leaflet@1.9.4/dist/leaflet.js',
                        'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2'])
    scripts = ' '.join(sources) or "'none'"
    policy = f"script-src {scripts}; object-src 'none'; base-uri 'none'; frame-ancestors 'none'"
    for path in (['/', '/index.html'] if page == 'index.html' else ['/' + page]):
        headers.extend([path, f'  Content-Security-Policy: {policy}'])

(out / '_headers').write_text('\n'.join(headers) + '\n', encoding='utf-8')

# The repository's sitemap is for GitHub Pages. Build a separate one for Netlify.
# Keep review, admin and private reporting pages out of this list.
sitemap = ET.Element('urlset', xmlns='http://www.sitemaps.org/schemas/sitemap/0.9')
for page in ('index.html', 'register.html', 'beta.html', 'privacy.html', 'terms.html'):
    if not (out / page).is_file():
        raise ValueError(f'Missing sitemap page: {page}')
    path = '' if page == 'index.html' else page
    ET.SubElement(ET.SubElement(sitemap, 'url'), 'loc').text = 'https://findukbusiness.co.uk/' + path
ET.ElementTree(sitemap).write(out / 'sitemap.xml', encoding='utf-8', xml_declaration=True)

for kind in ('amenities', 'sports'):
    folder = Path('data') / ('uk-' + kind)
    manifest = folder / 'manifest.json'
    copy(manifest)
    index = json.loads((out / manifest).read_bytes())
    if index['schema'] != 1 or not index['tiles']:
        raise ValueError(f'Invalid manifest: {manifest}')
    total = 0
    essential_tiles = {}
    essential_count = 0
    full_bytes = 0
    essential_bytes = 0
    for key, count in index['tiles'].items():
        if not re.fullmatch(r'-?\d+_-?\d+', key):
            raise ValueError(f'Invalid tile: {key}')
        tile = folder / (key + '.json')
        copy(tile)
        places = json.loads((out / tile).read_bytes())['places']
        if not isinstance(places, list) or len(places) != count:
            raise ValueError(f'Count mismatch: {tile}')
        total += count
        full_bytes += (out / tile).stat().st_size
        if kind == 'amenities':
            # Most UK records are parking. A pharmacy, hospital, station etc.
            # does not need to download them. Preserve every original tile so
            # open tabs and legacy schema-1 clients continue to work.
            essentials = [row for row in places if row.get('category') != 'parking']
            if essentials:
                dest = out / folder / 'essentials' / (key + '.json')
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_text(json.dumps({'places': essentials}, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
                essential_tiles[key] = len(essentials)
                essential_count += len(essentials)
                essential_bytes += dest.stat().st_size
    if kind == 'amenities':
        expected = index.get('categories', {}).get('parking')
        if expected is not None and essential_count + expected != total:
            raise ValueError('Essential-place partition must retain every non-parking record')
        index['essential_tiles'] = essential_tiles
        (out / manifest).write_text(json.dumps(index, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
        print('Non-parking map tiles:', len(essential_tiles), 'tiles,', essential_count, 'places,',
              essential_bytes, 'bytes compared with', full_bytes, 'bytes for original tiles')
    print(kind, len(index['tiles']), 'tiles,', total, 'places')

print('Public files:', sum(p.is_file() for p in out.rglob('*')))

previous = Path(stage.name) / 'previous'
if target.exists():
    target.rename(previous)
try:
    out.rename(target)
except OSError:
    if previous.exists():
        previous.rename(target)
    raise
stage.cleanup()


