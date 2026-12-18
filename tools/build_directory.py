"""Stage only the directory's public web files. Run from the repository root."""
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

for name in ["beta.html","privacy.html","terms.html","report.html","service-areas.js","listing-photo.js","index.html","register.html","reviews.html","uk-town-centres.json","data/london-amenities.json"]:
    copy(name)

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
    for key, count in index['tiles'].items():
        if not re.fullmatch(r'-?\d+_-?\d+', key):
            raise ValueError(f'Invalid tile: {key}')
        tile = folder / (key + '.json')
        copy(tile)
        places = json.loads((out / tile).read_bytes())['places']
        if not isinstance(places, list) or len(places) != count:
            raise ValueError(f'Count mismatch: {tile}')
        total += count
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
