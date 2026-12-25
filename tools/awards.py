#!/usr/bin/env python3
"""Snapshot award winners and the Criterion Collection from Wikidata into public/lists/awards.json.

Lumen matches these TMDB ids against your provider's library to build the curated shelves
(Oscar winners, festival winners, arthouse, Emmy winners). Run it again once a year after the awards:
    python3 tools/awards.py
"""
import json, os, sys, time, urllib.parse, urllib.request

# Wikidata's own query service first; QLever (a public mirror of Wikidata) when that one is rate-limiting.
ENDPOINTS = ['https://query.wikidata.org/sparql', 'https://qlever.dev/api/wikidata']
UA = 'LumenLocal/0.1 (personal media app; awards snapshot)'
OUT = os.path.join(os.path.dirname(__file__), '..', 'public', 'lists', 'awards.json')
PREFIXES = """PREFIX wd: <http://www.wikidata.org/entity/>
PREFIX wdt: <http://www.wikidata.org/prop/direct/>
PREFIX p: <http://www.wikidata.org/prop/>
PREFIX ps: <http://www.wikidata.org/prop/statement/>
PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
"""


def sparql(q):
    err = None
    for endpoint in ENDPOINTS:
        for attempt in range(2):
            url = endpoint + '?' + urllib.parse.urlencode({'query': PREFIXES + q})
            try:
                req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept': 'application/sparql-results+json'})
                with urllib.request.urlopen(req, timeout=180) as r:
                    return json.load(r)['results']['bindings']
            except Exception as e:  # rate limits and timeouts
                err = e
                print('%s: %s' % (endpoint, e), file=sys.stderr)
                if getattr(e, 'code', 0) == 429:
                    break  # try the next endpoint rather than wait
                time.sleep(5)
    raise err


def tidy(items):
    out, seen = [], set()
    for tid, year, title in items:
        if tid in seen:
            continue
        seen.add(tid)
        out.append([tid, year, title])
    out.sort(key=lambda r: -r[1])
    return out


# One query for all four lists (the query service may allow only one request a minute).
OSCAR_LABELS = [
    'Academy Award for Best Picture', 'Academy Award for Best Director', 'Academy Award for Best Actor',
    'Academy Award for Best Actress', 'Academy Award for Best Supporting Actor', 'Academy Award for Best Supporting Actress',
    'Academy Award for Best Original Screenplay', 'Academy Award for Best Adapted Screenplay',
    'Academy Award for Best International Feature Film', 'Academy Award for Best Animated Feature',
    'Academy Award for Best Documentary Feature Film',
]
EMMY_LABELS = [
    'Primetime Emmy Award for Outstanding Drama Series', 'Primetime Emmy Award for Outstanding Comedy Series',
    'Primetime Emmy Award for Outstanding Limited or Anthology Series', 'Primetime Emmy Award for Outstanding Limited Series',
    'Primetime Emmy Award for Outstanding Miniseries',
]
lit = lambda xs: ' '.join('"%s"@en' % x for x in xs)
QUERY = """
SELECT ?list ?tmdb (MIN(?y) AS ?year) (SAMPLE(?t) AS ?title) WHERE {
  {
    # Films that won an Oscar in the categories people follow.
    VALUES ?label { %s }
    ?award rdfs:label ?label . ?w p:P166/ps:P166 ?award . ?w wdt:P4947 ?tmdb .
    OPTIONAL { ?w wdt:P577 ?d . } BIND("oscars" AS ?list)
  } UNION {
    # Top prizes at Cannes, Venice and Berlin.
    VALUES ?award { wd:Q179808 wd:Q209459 wd:Q154590 }
    ?w p:P166/ps:P166 ?award . ?w wdt:P4947 ?tmdb .
    OPTIONAL { ?w wdt:P577 ?d . } BIND("festivals" AS ?list)
  } UNION {
    # Everything with a Criterion Collection spine number.
    ?w wdt:P12279 ?spine . ?w wdt:P4947 ?tmdb .
    OPTIONAL { ?w wdt:P577 ?d . } BIND("criterion" AS ?list)
  } UNION {
    # Series that won the main Primetime Emmy series awards.
    VALUES ?label { %s }
    ?award rdfs:label ?label . ?w p:P166/ps:P166 ?award . ?w wdt:P4983 ?tmdb .
    OPTIONAL { ?w wdt:P580 ?d . } BIND("emmys" AS ?list)
  }
  BIND(YEAR(?d) AS ?y)
  OPTIONAL { ?w rdfs:label ?t . FILTER(LANG(?t) = "en") }
} GROUP BY ?list ?tmdb
""" % (lit(OSCAR_LABELS), lit(EMMY_LABELS))

lists = {'oscars': [], 'festivals': [], 'criterion': [], 'emmys': []}
for b in sparql(QUERY):
    try:
        tid = int(b['tmdb']['value'])
    except (KeyError, ValueError):
        continue
    year = int(b['year']['value']) if 'year' in b else 0
    lists[b['list']['value']].append((tid, year, b.get('title', {}).get('value', '')))
lists = {k: tidy(v) for k, v in lists.items()}

data = {'updated': time.strftime('%Y-%m-%d'), 'source': 'Wikidata', **lists}
os.makedirs(os.path.dirname(OUT), exist_ok=True)
with open(OUT, 'w') as f:
    json.dump(data, f, ensure_ascii=False, separators=(',', ':'))
print({k: len(v) for k, v in lists.items()})
