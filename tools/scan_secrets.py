"""Scan an APK, a .app or any folder for your own logins and keys (lumen.config.json, data/lumen.json).
Prints only which secret NAMES were found, never values. Exits 1 when anything was found."""
import json, os, sys, zipfile

home = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
secrets = {}


def add(name, v):
    if isinstance(v, str) and len(v.strip()) >= 5:
        secrets[name] = v.strip()


try:
    cfg = json.load(open(os.path.join(home, 'lumen.config.json')))
    for k in ('server', 'username', 'password', 'tmdbKey', 'openSubtitlesKey', 'playlist'):
        add('config.' + k, cfg.get(k))
except Exception as e:
    print('config unreadable:', type(e).__name__)
try:
    st = json.load(open(os.path.join(home, 'data', 'lumen.json')))
    house = st.get('house') or {}
    add('state.tmdbKey', house.get('tmdbKey'))
    for i, s in enumerate(house.get('sources') or []):
        for k in ('server', 'username', 'password', 'url'):
            add(f'state.source{i}.{k}', s.get(k))
except Exception as e:
    print('state unreadable:', type(e).__name__)
# The provider's host name on its own, too.
for name, v in list(secrets.items()):
    if name.endswith('.server'):
        host = v.split('://')[-1].split('/')[0].split(':')[0]
        add(name + '.host', host)

# The guide cache file is named by the SHA-1 of the guide's address, and that address carries the login.
from urllib.parse import quote
import hashlib
for name in [n for n in list(secrets) if n.endswith('.server')]:
    base = name[:-len('.server')]
    u, p = secrets.get(base + '.username'), secrets.get(base + '.password')
    if u and p:
        url = f"{secrets[name].rstrip('/')}/xmltv.php?username={quote(u, safe='')}&password={quote(p, safe='')}"
        add(base + '.guideHash', hashlib.sha1(url.encode()).hexdigest())

print('checking', len(secrets), 'secret values:', sorted(secrets))
needles = {n: [v.encode(), v.encode('utf-16-le')] for n, v in secrets.items()}
hits = {}


def scan(label, data):
    for n, forms in needles.items():
        if any(f in data for f in forms):
            hits.setdefault(n, []).append(label)


target = sys.argv[1]
if zipfile.is_zipfile(target):
    with zipfile.ZipFile(target) as z:
        for info in z.infolist():
            scan(info.filename, z.read(info))
else:
    for root, _, files in os.walk(target):
        for f in files:
            p = os.path.join(root, f)
            try:
                scan(os.path.relpath(p, target), open(p, 'rb').read())
            except Exception:
                pass
if hits:
    for n, where in sorted(hits.items()):
        print('FOUND', n, 'in', where[:5])
    sys.exit(1)
else:
    print('clean: none of the secrets appear in', os.path.basename(target))
