"""国土数値情報 N02-22_GML.zip から九州7県に関係する旅客線を抽出する。"""
import collections
import heapq
import json
import math
import pathlib
import sys
import zipfile

root = pathlib.Path(__file__).resolve().parents[1] / "data"
archive = zipfile.ZipFile(sys.argv[1])
def load(kind):
    raw = archive.read('UTF-8/N02-22_'+kind+'.geojson').decode('utf-8-sig')
    for f in json.loads(raw)['features']:
        d = f['properties']
        yield (d['N02_004'], d['N02_003']), [tuple(p) for p in f['geometry']['coordinates']], d.get('N02_005')

def region(pt):
    x,y = pt
    return 128.5 < x < 132.1 and 30.8 < y < 34.01

def length(path):
    return sum(math.hypot((b[0]-a[0])*93,(b[1]-a[1])*111) for a,b in zip(path,path[1:]))

def selected(key, path):
    # 関門区間は対岸の接続駅まで。山口県内だけの路線を除く。
    if key[0]=='西日本旅客鉄道':
        return key[1]=='博多南線' or (key[1]=='山陽新幹線' and max(p[0] for p in path)<131)
    return key in keys

def paths(parts):
    # 枝分かれや離れた区間も捨てず、重複のない折れ線に分割。
    adj = collections.defaultdict(list)
    for j,p in enumerate(parts):
        adj[p[0]].append(j)
        adj[p[-1]].append(j)
    used = set()
    for a in sorted(adj,key=lambda p:len(adj[p])==2):
        for j in adj[a]:
            if j in used:
                continue
            line = [a]
            while j not in used:
                used.add(j)
                p = parts[j]
                line.extend((p if p[0]==line[-1] else p[::-1])[1:])
                nxt = adj[line[-1]]
                if len(nxt)!=2:
                    break
                j = nxt[0] if nxt[1]==j else nxt[1]
            yield line
    assert len(used)==len(parts)

sections = list(load("RailroadSection"))
keys = {k for k,p,_ in sections if any(map(region,p))}
groups = collections.defaultdict(list)
stops = collections.defaultdict(list)
for k,p,_ in sections:
    if selected(k,p):
        groups[k].append(p)
for k,p,n in load('Station'):
    if selected(k,p):
        stops[k].append((n,p))
network = []
nodes = {}
private = json.loads((root/'additions.json').read_text())
operators = {t[0] for t in private}
graphs = collections.defaultdict(lambda: collections.defaultdict(list))
for k,parts in sorted(groups.items()):
    op,title = k
    graph = graphs[op if op in operators else "JR"]
    ends = {pt for p in parts for pt in (p[0],p[-1])}
    split = []
    for part in parts:
        start = 0
        for i in range(1,len(part)):
            if part[i] in ends:
                split.append(part[start:i+1])
                start=i
    parts = split
    ss = []
    for n,p in stops[k]:
        mid = tuple((a+b)*0.5 for a,b in zip(p[0],p[-1]))
        ss.append([n,*mid])
        nodes[(k if op in operators else title),n] = mid
        if op in operators or op=='九州旅客鉄道' or title=='山陽新幹線':
            for pt in (p[0],p[-1]):
                graph[mid].append((pt,[mid,pt]))
                graph[pt].append((mid,[pt,mid]))
    for p in parts:
        if op in operators or (op=='九州旅客鉄道' and title!='九州新幹線') or title=='山陽新幹線':
            graph[p[0]].append((p[-1],p))
            graph[p[-1]].append((p[0],p[::-1]))
    assert ss,k
    network.append(dict(operator=op,title=title,stations=ss,paths=list(paths(parts))))
assert len(network)==62
print(len(network),sum(len(x['stations']) for x in network),sum(len(x['paths']) for x in network))
def save(name,obj):
    (root/name).write_text(json.dumps(obj,ensure_ascii=False,separators=(',',':'))+'\n')
graph = graphs['JR']

# 同名乗換駅では事業者データの線区ごとに座標が異なる。
def connect(a,b):
    graph[a].append((b,[a,b]))
    graph[b].append((a,[b,a]))
connect(nodes['日豊線','小倉'],nodes['鹿児島線','小倉'])

def shortest(a,b,edges=None):
    if edges is None:
        edges=graph
    queue = [(0,a)]
    prev = {}
    dist = {a:0}
    while queue:
        cost,pt=heapq.heappop(queue)
        if pt==b:
            path=[pt]
            while pt!=a:
                pt,edge=prev[pt]
                path.extend(edge[::-1][1:])
            return path[::-1]
        if cost>dist[pt]:
            continue
        for dest,edge in edges[pt]:
            d=cost+length(edge)
            if d<dist.get(dest,math.inf):
                dist[dest]=d
                prev[dest]=(pt,edge)
                heapq.heappush(queue,(d,dest))
    raise ValueError((a,b))

def seconds(t):
    raw=int(t)
    assert 0<=raw<2500 and raw%100<60,t
    return (raw//100-6)*3600+raw%100*60

trains=[]
links={}
for row in (root/'regional.txt').read_text().splitlines():
    if not row or row.startswith('#'):
        continue
    if row.startswith('@'):
        names=row[1:].split()
        continue
    name,*times=row.split()
    assert len(times)==len(names),row
    calls=[]
    for station,t in zip(names,times):
        if t=='-':
            continue
        route,_,n=station.partition(':')
        if not n:
            n,route=route,'日豊線'
        a,_,b=t.partition('/')
        calls.append([n,nodes[route,n],seconds(a),seconds(b or a)])
    legs=[]
    for (a,pt,arrival,dep),(b,to,end,_) in zip(calls,calls[1:]):
        key=a+'→'+b
        if key not in links:
            links[key]=shortest(pt,to)
        assert arrival<=dep<end and length(links[key])/(end-dep)*3600<(310 if '新幹線' in names[0] else 160),(row,key,length(links[key]))
        legs.append([key,arrival,dep,end])
    if calls[-1][2]<calls[-1][3]:
        legs.append([calls[-1][0]+'→停車',calls[-1][2],calls[-1][3],calls[-1][3]])
        links[legs[-1][0]] = [calls[-1][1]]
    trains.append([name if name.startswith(('ふたつ星','36ぷらす','あそぼーい','かわせみ')) else name+'号',calls[-1][0],legs])
# 私鉄は事業者ごとに独立した経路で探索する。同名駅・同名路線の混同を防ぐ。
seen = set()
for op,title,name,rows in private:
    graph = graphs[op]
    legs = []
    for (a,t),(b,u) in zip(rows,rows[1:]):
        signature = (op,title,a,b,t,u)
        assert signature not in seen,signature
        seen.add(signature)
        key = a+'→'+b
        start,end = seconds(t),seconds(u)
        path = shortest(nodes[(op,title),a],nodes[(op,title),b])
        previous = links.setdefault(key,path)
        assert previous==path,(op,key)
        assert start<end and 0<length(path)*3600/(end-start)<135,(name,key,start,end,length(path))
        legs.append([key,start,start,end])
    trains.append([name,rows[-1][0],legs,op])
graph = graphs['JR']
assert len(set(t[0] for t in trains))==len(trains)
print(len(trains),'列車',len(links),'区間')
save('regional.json',dict(trains=trains,links=links))
# 既存の簡易線形も同じデータに合わせる
route = [('鹿児島線',n) for n in ['博多','二日市','鳥栖']]+[('長崎線',n) for n in ['新鳥栖','佐賀','江北']]+[('佐世保線','武雄温泉')]+[('西九州新幹線',n) for n in ['嬉野温泉','新大村','諫早','長崎']]
fixed={}
for i in [0,1,2,5,6,7,8,9]:
    a = nodes['西九州新幹線','武雄温泉'] if i==6 else nodes[route[i]]
    fixed[i]=shortest(a,nodes[route[i+1]])
    print(i,round(length(fixed[i])))
save('connections.json',fixed)
# 実際に採用した公表時刻の対象線区。起終点だけを共用する路線は含めない。
timed = {'指宿枕崎線','大村線','三角線','九州新幹線','佐世保線','宮崎空港線','日南線','日豊線','筑豊線','篠栗線','西九州新幹線','豊肥線','長崎線','鹿児島線','山陽新幹線'}
report = ['# 九州7県 路線別の収録状況','',
          '国土交通省「国土数値情報（鉄道データ）2022年度」を加工。駅は路線別の延べ数。関門区間は下関・新下関まで含む。公表時刻ありは一部の列車または一部区間のみ。模擬運行は全線で利用可能。','',
          '| 事業者 | 路線 | 駅・停留場 | 公表時刻 |','|---|---|---:|---|']
private_lines = {(op,title) for op,title,_,_ in private}
for line in network:
    line['timed']=line['title'] in timed or (line['operator'],line['title']) in private_lines
    status='あり（一部）' if line['timed'] else '未収録'
    report.append(f"| {line['operator']} | {line['title']} | {len(line['stations'])} | {status} |")
save('network.json',network)
(root.parent/'ROUTES.md').write_text('\n'.join(report)+'\n')

# 別年代の再生専用。線区ごとのグラフで新幹線への近道を防ぐ。
def journey_section(route, start, end):
    key = ('肥薩おれんじ鉄道' if route=='肥薩おれんじ鉄道線' else '九州旅客鉄道', route)
    local = collections.defaultdict(list)
    def edge(p):
        local[p[0]].append((p[-1],p))
        local[p[-1]].append((p[0],p[::-1]))
    for p in groups[key]:
        edge(p)
    stations = {}
    for name,p in stops[key]:
        mid = tuple((a+b)/2 for a,b in zip(p[0],p[-1]))
        stations[name] = mid
        edge([p[0],mid,p[-1]])
        edge([p[0],mid])
        edge([mid,p[-1]])
    return shortest(stations[start],stations[end],local)

journey_paths = {}
for route,seq in [
    ('鹿児島線','門司 小倉 博多 久留米 熊本 新八代 八代'),
    ('肥薩おれんじ鉄道線','八代 日奈久温泉 佐敷 津奈木 新水俣 水俣 出水 阿久根 牛ノ浜 薩摩高城 川内'),
    ('鹿児島線','川内 鹿児島中央 鹿児島'),
    ('日豊線','鹿児島 宮崎 延岡 佐伯 大分 小倉'),
    ('久大線','大分 由布院 久留米')]:
    names=seq.split()
    for a,b in zip(names,names[1:]):
        if (a,b)==("大分","小倉"):
            journey_paths[a,b]=shortest(nodes[route,a],nodes[route,b])
        else:
            journey_paths[a,b]=journey_section(route,a,b)

order='門司 小倉 博多 久留米 熊本 新八代 八代 日奈久温泉 佐敷 津奈木 新水俣 水俣 出水 阿久根 牛ノ浜 薩摩高城 川内 鹿児島中央 鹿児島 宮崎 延岡 佐伯 大分 由布院'.split()
paths_out={}
for series in json.loads((root/'journeys.json').read_text()):
    for service in series['trains']:
        for field in ('calls','down','up'):
            calls=service.get(field,[])
            for (a,*t),(b,u,*_) in zip(calls,calls[1:]):
                i,j=order.index(a),order.index(b)
                seq=order[min(i,j):max(i,j)+1]
                if {a,b}=={'大分','小倉'}:
                    seq=['小倉','大分']
                if a=='由布院':
                    seq=['由布院','久留米','博多']
                if seq[0]!=a:
                    seq.reverse()
                path=[]
                for m,n in zip(seq,seq[1:]):
                    part=journey_paths[m,n] if (m,n) in journey_paths else journey_paths[n,m][::-1]
                    path.extend(part)
                def minutes(v):
                    assert v%100<60
                    return v//100*60+v%100
                dt=minutes(u)-minutes(t[-1])
                assert dt>0 and 0<length(path)*60/dt<140,(a,b,dt,length(path))
                paths_out[a+'→'+b]=path
save('journey_paths.json',paths_out)
