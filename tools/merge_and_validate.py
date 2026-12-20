"""Collect the five team telemetry files into telemetry/, validate Sensor Grid schema 1.0, build SensorGrid_ALL.json/csv."""
import json, csv, os, shutil
from datetime import datetime, timezone
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = {'S1': ('outputs/S1_telemetry', 'STATION_CONVENSIA'), 'S2': ('outputs/S2_telemetry', 'STATION_TECHNOPARK_ACOUSTIC'),
       'S3': ('matlab/S3/S3_output/S3_centralpark_weather', 'STATION_CENTRAL_PARK_WEATHER'),
       'S4': ('outputs/S4_telemetry', 'STATION_TECHNOPARK_AIRQUALITY'), 'S5': ('outputs/S5_telemetry', 'STATION_WATERFRONT_CANAL')}
FLAGS = {'GOOD','DROPOUT','OUT_OF_RANGE','SUSPECT_JUMP'}; KEYS = ['timestamp','channel','raw_value','filtered_value','unit','quality_flag']
import re; TS = re.compile(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d{3})?Z$')
tel = os.path.join(R, 'telemetry'); os.makedirs(tel, exist_ok=True); pk = []; rows = []; allok = True
for team, (stem, sid) in SRC.items():
    d = json.load(open(os.path.join(R, stem + '.json')))
    errs = []
    if d.get('schema_version') != '1.0': errs.append('schema_version')
    if d.get('station_id') != sid: errs.append('station_id')
    if not (-90 <= d['latitude'] <= 90 and -180 <= d['longitude'] <= 180): errs.append('lat/lon')
    if not TS.match(d['generated_at']): errs.append('generated_at')
    for i, r in enumerate(d['records']):
        if list(r.keys()) != KEYS: errs.append(f'rec{i} keys'); break
        if r['quality_flag'] not in FLAGS: errs.append(f'rec{i} flag'); break
        if not TS.match(r['timestamp']): errs.append(f'rec{i} ts'); break
        if not isinstance(r['raw_value'], (int, float)) or not isinstance(r['filtered_value'], (int, float)): errs.append(f'rec{i} value'); break
    # CSV must match JSON
    with open(os.path.join(R, stem + '.csv'), newline='', encoding='utf-8') as f: c = list(csv.DictReader(f))
    if len(c) != len(d['records']): errs.append(f'csv rows {len(c)} != json {len(d["records"])}')
    ok = not errs; allok &= ok
    chans = sorted({r['channel'] for r in d['records']}); flags = {q: sum(r['quality_flag'] == q for r in d['records']) for q in FLAGS if any(r['quality_flag'] == q for r in d['records'])}
    print(f"{team} {sid:32s} {len(d['records']):5d} records  channels={chans}  flags={flags}  {'OK' if ok else 'FAIL '+str(errs)}")
    shutil.copy(os.path.join(R, stem + '.json'), os.path.join(tel, f'{team}_telemetry.json'))
    shutil.copy(os.path.join(R, stem + '.csv'), os.path.join(tel, f'{team}_telemetry.csv'))
    pk.append(d)
    for r in d['records']: rows.append([sid] + [r[k] for k in KEYS])
gen = datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
json.dump({'schema_version': '1.0', 'generated_at': gen, 'packet_count': len(pk), 'packets': pk}, open(os.path.join(tel, 'SensorGrid_ALL.json'), 'w'), indent=1)
with open(os.path.join(tel, 'SensorGrid_ALL.csv'), 'w', newline='', encoding='utf-8') as f:
    w = csv.writer(f); w.writerow(['station_id'] + KEYS); w.writerows(rows)
print(f'Merged {len(pk)} packets, {len(rows)} records. All valid: {allok}')
