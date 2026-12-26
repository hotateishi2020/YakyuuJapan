"""国土数値情報 N03-2025 の都県別 ZIP から小島と表示用接岸点を抽出。Shapely 2 使用。"""
import json
import sys
from pathlib import Path
from zipfile import ZipFile
import shapely as s
from shapely.ops import nearest_points

def read(name):
    return json.loads(Path('data',name+'.json').read_text())

paths = read('sea_paths')
ends = sorted({tuple(line[i]) for line in paths.values() for i in (0,-1)})
base = s.union_all([s.Polygon(p).buffer(0) for p in read('national')['land']])
water = s.union_all([s.LineString(p).buffer(width) for width,p in read('inlets').values()])
base = base.difference(water)
# 既存線形を水面として残し、航路沿いで背景から抜けた小島を補う。
sea = s.MultiLineString(list(paths.values())).buffer(.00018)
area = s.MultiPoint(ends).buffer(.020)
s.prepare(area)
# 大きな陸地は港周辺だけ切り出す。既存海岸から離れた地点に限定。
missing = s.MultiPoint([p for p in ends if base.distance(s.Point(p))>.003]).buffer(.035)
isles = []
for filename in sorted(sys.argv[1:]):
    with ZipFile(filename) as z:
        raw = z.read(next(n for n in z.namelist() if n.endswith('.geojson')))
    for feature in json.loads(raw)['features']:
        shape = feature['geometry']
        parts = shape['coordinates'] if shape['type']=='MultiPolygon' else [shape['coordinates']]
        for part in parts:
            if len(part[0])<5:
                continue
            poly = s.Polygon(part[0])
            if .000001 < poly.area < .05 and area.intersects(poly):
                isles.append(poly.buffer(0).simplify(.00032))
            elif poly.area>=.05 and missing.intersects(poly):
                isles.append(poly.buffer(0).intersection(missing).simplify(.00032))
extra = s.union_all(isles).difference(base).difference(water).difference(sea)
rings = []
# 穴のある陸地は内周を横切る位置で分割し、単一外周の描画に合わせる。
pending = list(s.get_parts(extra))
while pending:
    p = pending.pop()
    if p.area < .000001:
        continue
    if p.interiors:
        x0,y0,x1,y1 = p.bounds
        x = s.Polygon(p.interiors[0]).representative_point().x
        for l,r in [(x0,x),(x,x1)]:
            pending.extend(q for q in s.get_parts(p.intersection(s.box(l,y0,r,y1))) if q.area>0)
        continue
    ring = s.set_precision(p.simplify(.000045),.00005)
    for piece in s.get_parts(ring):
        if piece.area>.000001 and not piece.interiors:
            rings.append([[round(v,5) for v in xy] for xy in piece.exterior.coords])
coast = s.union_all([base]+[s.Polygon(r) for r in rings]).boundary
docks = []
for xy in ends:
    point = s.Point(xy)
    dock = nearest_points(point,coast)[1]
    if point.distance(dock)>.01:
        print(xy,round(point.distance(dock),4))
    docks.append([*xy,round(dock.x,7),round(dock.y,7)])
print(len(rings),'陸地',len(docks),'港位置')
Path('data/harbors.json').write_text(json.dumps(dict(land=rings,docks=docks),separators=(',',':')))
