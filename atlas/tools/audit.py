"""基準日の収録範囲と整合性を検査する。原典との目視照合は別途必要。"""
from collections import Counter
import json
from pathlib import Path
import sqlite3

root = Path(__file__).resolve().parents[1] / 'data'


def read(name):
    return json.loads((root / (name + '.json')).read_text())


db = sqlite3.connect((root / 'saga.db').as_uri() + '?mode=ro', uri=True)
assert db.execute('pragma integrity_check').fetchone() == ('ok',)
assert not db.execute('pragma foreign_key_check').fetchall()
base = {name for name, in db.execute('select name from trip')}
trains = read('regional')['trains']
regional = {row[0] for row in trains}
assert len(regional) == len(trains)
assert base & regional == {n for n in base if n.startswith('みどり')}
assert len(base | regional) == 872
assert Counter(t[0] for t in read('additions')) == {
    '甘木鉄道': 68, '平成筑豊鉄道': 197, 'くま川鉄道': 17, '南阿蘇鉄道': 6}
assert not regional.intersection(f'甘鉄 {n}' for n in
    [50,60,64,72,76,51,63,73,77,83,174,181,186,230,193,233])
for name, dest, legs, *operator in trains:
    assert legs and all(a <= b <= c and a < c for _,a,b,c in legs), name
    assert all(a[-1] == b[1] for a,b in zip(legs,legs[1:])), name
    if operator:
        assert all(a[0].split('→')[1] == b[0].split('→')[0] for a,b in zip(legs,legs[1:])), name
timed = {(r['operator'],r['title']) for r in read('network') if r['timed']}
assert len(timed) == 21 and ('西日本鉄道','甘木線') not in timed
fleet = read('fleet')
assignments = read('assignments')
assert all(key.split('@')[0] in base | regional for key in assignments)
assert all(r[0] in fleet for r in [*assignments.values(), *read('formation').values()])
assert Counter(v[0] for k,v in assignments.items() if k.startswith('みどり') and '@' not in k) == {'783系':22,'885系':10}
print('検証完了',len(base | regional),'件',len(timed),'路線',sum('@' not in k for k in assignments),'列車別車種')
