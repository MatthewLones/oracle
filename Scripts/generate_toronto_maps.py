"""Bake the curated demo venue maps from public OpenStreetMap geometry.

The app reads these local files; it never queries a public Overpass server.
Extracted geometry is licensed under ODbL 1.0. Run intentionally to refresh it.
"""
from pathlib import Path
import datetime, json, math, re, time, urllib.parse, urllib.request
ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'MyApp/Resources/Maps'
CACHE = ROOT / 'work/toronto-osm'
POINTS = {'ago': (43.6536, -79.3925), 'balzacs': (43.6508, -79.3597),
          'brickworks': (43.6840, -79.3652), 'pai': (43.6479, -79.3887),
          'snakes': (43.6655, -79.4096), 'rom': (43.6677, -79.3948),
          'tiff': (43.6467, -79.3900), 'allan': (43.6617, -79.3748),
          'riverdale': (43.6709, -79.3542), 'drom': (43.6480, -79.4045)}
ENDPOINT = 'https://maps.vk.com/osm/tools/overpass/api/interpreter'

def number(value, fallback):
    match = re.search(r'-?\d+(?:\.\d+)?', value or '')
    return float(match[0]) if match else fallback

OUT.mkdir(parents=True, exist_ok=True); CACHE.mkdir(parents=True, exist_ok=True)
for key, (lat, lon) in POINTS.items():
    raw_path = CACHE / (key + '.json')
    if not raw_path.exists():
        clauses = ''.join(f'way(around:750,{lat},{lon}){tag};' for tag in
                          ['[building]', '["building:part"]', '[highway]', '[leisure~"park|garden"]', '[natural=water]', '[landuse~"grass|forest"]'])
        query = '[out:json][timeout:60];(' + clauses + ');out tags geom;'
        request = urllib.request.Request(ENDPOINT + '?' + urllib.parse.urlencode({'data': query}),
                                        headers={'User-Agent': 'OracleLocalDemo/1.0 (one-time Toronto map extract)'})
        for attempt in range(3):
            try:
                with urllib.request.urlopen(request, timeout=80) as response:
                    raw = response.read()
                parsed = json.loads(raw)
                break
            except (ValueError, OSError):
                if attempt == 2: raise
                time.sleep(2)

        if parsed.get('remark'): raise RuntimeError(parsed['remark'])
        raw_path.write_bytes(raw)
        time.sleep(1)
    data = json.loads(raw_path.read_text())
    features = []
    for way in data['elements']:
        tags = way.get('tags', {})
        points = [[round((p['lon']-lon)*111320*math.cos(math.radians(lat)), 1),
                   round((p['lat']-lat)*111320, 1)] for p in way.get('geometry', [])]
        if len(points) < 2: continue
        f = {'osmID': way['id'], 'points': points}
        if tags.get('building:part') not in [None, 'no'] or tags.get('building') not in [None, 'no']:
            if len(points) < 4 or points[0] != points[-1]: continue
            f.update(kind='building', height=max(2, number(tags.get('height'), number(tags.get('building:levels'), 3)*3.2)),
                     base=max(0, number(tags.get('min_height'), number(tags.get('building:min_level'), 0)*3.2)))
        elif 'highway' in tags:
            if tags.get('tunnel') == 'yes' or number(tags.get('layer'), 0) < 0: continue
            widths = {'motorway': 19, 'trunk': 17, 'primary': 15, 'secondary': 13, 'tertiary': 11, 'residential': 8, 'unclassified': 8, 'living_street': 6, 'service': 4}
            f.update(kind='road', width=widths.get(tags['highway'], 2))
            if tags.get('name') and tags['highway'] in ['primary', 'secondary', 'tertiary', 'residential']:
                f['name'] = tags['name']
        elif len(points) >= 4 and points[0] == points[-1]:
            f['kind'] = 'water' if tags.get('natural') == 'water' else 'park'
        else: continue
        features.append(f)
    result = {'id': key, 'latitude': lat, 'longitude': lon, 'radius': 750,
              'source': '© OpenStreetMap contributors', 'license': 'https://opendatacommons.org/licenses/odbl/1-0/',
              'sourceURL': 'https://www.openstreetmap.org/copyright',
              'dataDate': data['osm3s']['timestamp_osm_base'], 'features': features}
    (OUT / (key + '.json')).write_text(json.dumps(result, separators=(',', ':'), ensure_ascii=False)+'\n')
    print(key, len(features), result['dataDate'], flush=True)
