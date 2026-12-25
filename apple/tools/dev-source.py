"""Writes LumenTV/DevSource.json from the desktop app's data/lumen.json (sources, TMDB key, profiles,
My List, covers, favorites, playlists), so a private install opens as the laptop does, like the Android
'personal' flavor. The file is gitignored and only ever goes onto your own Apple TV; it is never part of
anything uploaded. The TV copies it once, on first launch; after that the TV keeps its own."""
import json, os, sys

root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
out = os.path.join(root, 'apple', 'LumenTV', 'DevSource.json')
try:
    db = json.load(open(os.path.join(root, 'data', 'lumen.json')))
except Exception:
    db = None
data = {}
if db and (db.get('house') or {}).get('sources'):
    h = db['house']
    data = {
        'v': 1,
        'house': {k: h[k] for k in ('sources', 'active', 'tmdbKey', 'intros') if k in h},
        'profiles': db.get('profiles') or [],
        'data': db.get('data') or {},
    }
# The OpenSubtitles key from lumen.config.json, like the Android 'personal' flavor bakes it. Read on every launch.
try:
    os_key = (json.load(open(os.path.join(root, 'lumen.config.json'))).get('openSubtitlesKey') or '').strip()
except Exception:
    os_key = ''
if os_key:
    data['openSubtitlesKey'] = os_key
with open(out, 'w') as f:
    json.dump(data, f)
os.chmod(out, 0o600)
print('dev source:', '%d source(s), %d profile(s)' % (len(data['house']['sources']), len(data['profiles'])) if data else 'none (the app will ask you to sign in)', file=sys.stderr)
