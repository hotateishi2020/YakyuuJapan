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
import heapq
import math

# 地図上の海岸から余白を取り、折れ点候補を海側に置く。
shore=land.buffer(.001)
s.prepare(land)
s.prepare(shore)
nodes=s.get_coordinates(land.buffer(.004).simplify(.0015)).tolist()

def offshore(xy):
    p=s.Point(xy)
    if shore.contains(p):
        return nearest_points(p,shore.boundary)[1].coords[0]
    return tuple(xy)

def bypass(a,b):
    if not land.intersects(s.LineString([a,b])):
        return [b]
    for margin in [.035,.13,.4]:
        points=[tuple(p) for p in nodes if all(min(a[i],b[i])-margin<p[i]<max(a[i],b[i])+margin for i in (0,1))]
        todo=[(0,0,a,[])]
        best={a:0}
        while todo:
            _,cost,p,path=heapq.heappop(todo)
            if cost>best[p]:
                continue
            if not land.intersects(s.LineString([p,b])):
                return path+[b]
            for q in points:
                dist=cost+math.dist(p,q)
                if dist<best.get(q,math.inf) and not land.intersects(s.LineString([p,q])):
                    best[q]=dist
                    heapq.heappush(todo,(dist+math.dist(q,b),dist,q,path+[q]))
    raise ValueError((a,b))

def curve(points):
    line=[offshore(points[0])]
    for p in points[1:]:
        line.extend(bypass(line[-1],offshore(p)))
    # 沖合の直線に小さな弧を加え、角を切る際にも海岸を確認。
    out=[line[0]]
    for a,b in zip(line,line[1:]):
        dx,dy=b[0]-a[0],b[1]-a[1]
        for factor in [.055,-.055,.022,-.022]:
            mid=((a[0]+b[0])/2-dy*factor,(a[1]+b[1])/2+dx*factor)
            if not land.intersects(s.LineString([a,mid,b])):
                out.append(mid)
                break
        out.append(b)
    for _ in range(3):
        line=out
        out=[line[0]]
        for a,b,c in zip(line,line[1:],line[2:]):
            for ratio in [.32,.16,.06,.02]:
                edge=[tuple(x+(y-x)*ratio for x,y in zip(b,p)) for p in [a,c]]
                if not land.intersects(s.LineString(edge)):
                    out.extend(edge)
                    break
            else:
                out.append(b)
        out.append(line[-1])
    result=[[round(v,7) for v in p] for p in out]
    assert not land.intersects(s.LineString(result))
    assert s.LineString(result).is_simple,points
    return result

paths={}
for row in islands['routes']:
    names=row[2].split()
    for a,b in zip(names,names[1:]):
        if b+a in paths or a+b in paths:
            continue
        via=islands['via'].get(a+b,islands['via'].get(b+a,[])[::-1])
        paths[a+b]=curve([ports[a]]+islands['exit'].get(a,[])+via+islands['exit'].get(b,[])[::-1]+[ports[b]])
for row in traffic['routes']:
    if traffic['fleet'][row['id']]['kind']==8:
        a,b=row['from'],row['to']
        paths[a+b]=curve([traffic['points'][a]]+row['via']+[traffic['points'][b]])
print(len(paths),'区間 陸地交差なし')
with open('data/sea_paths.json','w') as f:
    json.dump(paths,f,ensure_ascii=False)
