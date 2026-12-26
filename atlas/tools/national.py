"""N02-25_GML.zip と Natural Earth 10m Land の加工。Python 3 + Shapely 2。"""
import json, zipfile, sys, math, heapq
from collections import defaultdict
from pathlib import Path
import shapely as s
from shapely.geometry import shape
root=Path(__file__).resolve().parents[1]/'data'
archive=zipfile.ZipFile(sys.argv[1])
def features(kind):
    path=next(p for p in archive.namelist() if p.endswith('UTF-8/N02-25_'+kind+'.geojson'))
    for f in json.loads(archive.read(path).decode('utf-8-sig'))['features']:
        d=f['properties']
        op=d['N02_004']
        if op=='三国芦原線' and d['N02_003']=='えちぜん鉄道':
            op,d['N02_003']=d['N02_003'],op
        if op.endswith('旅客鉄道'):
            op='JR'+op[:-4]
        yield (op,d['N02_003']),list(map(tuple,f['geometry']['coordinates'])),d.get('N02_005')
tracks=defaultdict(list)
stations=defaultdict(dict)
for k,p,_ in features('RailroadSection'):
    tracks[k].append(p)
for k,p,name in features('Station'):
    stations[k][name]=tuple((a+b)/2 for a,b in zip(p[0],p[-1]))
accounts=json.loads((root/'national_accounts.json').read_text())
for name,d in json.loads((root/'rail_finance.json').read_text())['lines'].items():
    for row in d.get('rows',[]):
        accounts.append(['九州',name,*row,0])

def km(a,b):
    return math.hypot((a[0]-b[0])*111.32*math.cos(math.radians(a[1])),(a[1]-b[1])*111)
def section(k,a,b):
    graph=defaultdict(dict)
    for p in tracks[k]:
        for u,v in zip(p,p[1:]):
            graph[u][v]=graph[v][u]=km(u,v)
    def near(n):
        xy=stations[k][n]
        return min(graph,key=lambda p:km(xy,p))
    start,end=near(a),near(b)
    prev={start:None}
    costs={start:0}
    queue=[(0,start)]
    while queue:
        cost,u=heapq.heappop(queue)
        if cost>costs[u]:continue
        if u==end:
            path=[]
            while u:
                path.append(u)
                u=prev[u]
            return path[::-1],cost
        for v,d in graph[u].items():
            if cost+d<costs.get(v,math.inf):
                costs[v]=cost+d
                prev[v]=u
                heapq.heappush(queue,(cost+d,v))
    raise ValueError('disconnected')

for title,rev,exp,profit in [
    ('1号線浅草線',36066433,26146459,9919974),('6号線三田線',36001803,28848815,7152988),
    ('10号線新宿線',40480851,33680410,6800441),('12号線大江戸線',56481118,60479948,-3998830)]:
    accounts.append(['東京都',title,'全線',rev/1000,exp/1000,profit/1000,0])

# 名古屋市は営業係数・経常収支・営業収支。名城・名港は合算のみ。
for name,ratio,ordinary,operating in [
    ('1号線東山線',62.9,11538389,10958147),('名城・名港線',105.6,867634,-1267689),
    ('3号線鶴舞線',98.4,499200,269022),('6号線桜通線',121.9,-836076,-2938670),
    ('上飯田線',393.5,-975789,-964568)]:
    accounts.append(['名古屋市',name,'全線',ratio,ordinary/1000,operating/1000,0])

# 営業区間が地図の路線境界と一致しない箇所。駅間の経路を明示する。
special={
 '長門市～小串':['山陰線 長門市 小串','山陰線 長門市 仙崎'],
 '小野田～居能':['小野田線 小野田 居能','小野田線 雀田 長門本山'],
 '松山～宇和島':['予讃線 松山 内子','内子線 内子 新谷','予讃線 新谷 宇和島'],
 '南千歳～帯広':['石勝線 南千歳 新得','根室線 新得 帯広'],
 '函館～長万部':['函館線 函館 新函館北斗 大沼公園 長万部','函館線 七飯 大沼','函館線 大沼 渡島砂原 森'],
 '唐津～伊万里':['唐津線 唐津 山本','筑肥線 山本 伊万里'],
 '札幌圏4区間合計':['札沼線 桑園 北海道医療大学','函館線 小樽 札幌 岩見沢','千歳線 白石 沼ノ端','室蘭線 沼ノ端 苫小牧'],
 '水上～越後湯沢':['上越線 水上 土合 越後湯沢','上越線 水上 湯檜曽 越後湯沢']
}
extra={'小野田～居能':'小野田～居能ほか','長門市～小串':'長門市～小串・仙崎','松山～宇和島':'松山～宇和島（内子経由）'}
edges=defaultdict(dict)
refs=defaultdict(set)
for i,(op,title,label,income,expense,balance,distance) in enumerate(accounts):
    operator=op if op in ('東京都','名古屋市') else 'JR'+op
    key=(operator,title)

    accounts[i][2]=extra.get(label,label)
    if label=='全線':
        names=['2号線名城線','2号線名港線','4号線名城線'] if title=='名城・名港線' else [title]
        for n in names:
            k=(op,n)
            refs[k].add(i)
            for p in tracks[k]:
                for u,v in zip(p,p[1:]):edges[k][u,v]=edges[k][v,u]=i
        continue
    actual=0
    for spec in special.get(label,[title+' '+label.replace('～',' ').replace('櫛ケ浜','櫛ヶ浜')]):
        name,*names=spec.split()
        k=(operator,name)
        refs[k].add(i)
        for a,b in zip(names,names[1:]):
            path,d=section(k,a,b)
            actual+=d
            for u,v in zip(path,path[1:]):
                edges[k][u,v]=edges[k][v,u]=i
    # 営業キロと線形長の差を監査。上下別線・支線やトンネルで差が生じる。
    if distance and abs(actual-distance)>max(.9,.035*distance):
        assert label in {'水上～越後湯沢','長万部～東室蘭','函館～長万部'},(label,distance,actual)
print(len(tracks),len(stations),len(accounts))

def points(line):
    return [[round(x,5),round(y,5)] for x,y in line.coords]

lines=[]
covered=set()
for key,parts in sorted(tracks.items()):
    grouped=defaultdict(list)
    for p in parts:
        j=0
        for ix in range(1,len(p)):
            code=edges[key].get((p[ix-1],p[ix]),-1)
            if ix>1 and code!=previous:
                grouped[previous].append(p[j:ix])
                j=ix-1
            previous=code
        grouped[previous].append(p[j:])
    segments=[]
    for code,pieces in grouped.items():
        covered.add(code)
        for line in s.get_parts(s.line_merge(s.MultiLineString(pieces))):
            segments.append([code,points(line.simplify(.00009))])
    lines.append([*key,[[n,*xy] for n,xy in stations[key].items()],segments,sorted(refs[key])])
assert covered==set(range(-1,len(accounts)))
assert len(lines)==596 and all(row[2] and row[3] for row in lines)
assert all(i<0 or i in row[4] for row in lines for i,_ in row[3])
for op,_,label,rev,cost,net,_ in accounts:
    if op=='西日本':
        assert net.endswith('%') and (float(net[:-1])<100)==(rev<cost)
    elif op!='名古屋市':
        assert abs(rev-cost-net)<1.01, label
land=[]
box=s.box(108,16,162,57)
for f in json.loads(Path(sys.argv[2]).read_text())['features']:
    for poly in s.get_parts(shape(f['geometry']).intersection(box)):
        if poly.area>.0004:
            land.append(points(poly.simplify(.003).exterior)[:-1])
data={'lines':lines,'accounts':accounts,'land':land}
(root/'national.json').write_text(json.dumps(data,ensure_ascii=False,separators=(',',':')))
print('駅',sum(len(t[2]) for t in lines),'折れ線',sum(len(t[3]) for t in lines),'島',len(land))
