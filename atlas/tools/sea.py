"""表示用の海岸線から航路を作成。atlas で Python + Shapely 2 を使用。"""
import json
import shapely as s
from shapely.ops import nearest_points

def read(name):
    with open('data/'+name+'.json') as f:
        return json.load(f)

islands=read('islands')
traffic=read('transport')
ports=islands['ports']
coast=[s.geometry.shape(f['geometry']) for f in read('kyushu')['features']]
land=s.union_all([p.buffer(0) for p in coast]+[s.Polygon(p) for p in read('south_land')])
