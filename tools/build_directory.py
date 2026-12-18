"""Stage only the directory's public web files. Run from the repository root."""
import json
import re
import shutil
from pathlib import Path

out = Path('dist')
out.mkdir(exist_ok=False)

def copy(name):
    src = Path(name)
    if src.resolve() != Path.cwd() / src or not src.is_file():
        raise ValueError(f'Missing or unsafe file: {name}')
    dest = out / src
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(src, dest)

for name in ["beta.html","privacy.html","terms.html","report.html","service-areas.js","listing-photo.js","index.html","register.html","reviews.html","uk-town-centres.json","data/london-amenities.json"]:
    copy(name)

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
