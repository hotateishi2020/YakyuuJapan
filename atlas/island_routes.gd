extends RefCounted

const Timetable = preload("res://journey_manager.gd")
var data := preload("res://data_manager.gd").read("res://data/islands.json")

var paths: Dictionary

func segment(a,b) -> Array:
	if paths.has(a+b):
		return paths[a+b]
	var copy: Array = paths[b+a].duplicate()
	copy.reverse()
	return copy

func append(host):
	paths = host.sea_paths
	var extra := preload("res://data_manager.gd").read("res://data/ferries.json")
	for row in data.routes + extra.routes:
		var ports = Array(row[2].split(" "))
		var outline = row.size()>5 and row[5] is String and row[5]=="時刻未収録"
		var title = ports[0]+(" 〜 " if outline else (" ⇄ " if row[4] else " → "))+ports[-1]+"　"+row[1]
		if ports.size()>2:
			title += "（"+"・".join(ports.slice(1,-1))+"経由）"
		var route := {"operator":row[0],"outline":outline,"kind":8,"from":ports[0],"to":ports[-1],"title":title,"trips":[],"poly":PackedVector2Array(),"stops":{}}
		for j in ports.size():
			var xy = segment(ports[0],ports[1])[0] if not j else segment(ports[j-1],ports[j])[-1]
			route.stops[ports[j]] = Vector2(xy[0],xy[1])
			if not j:
				route.poly.append(route.stops[ports[j]])
			else:
				for p in segment(ports[j-1],ports[j]).slice(1):
					route.poly.append(Vector2(p[0],p[1]))
		host.routes.append(route)
		for direction in [3,4]:
			for i in row[direction].size():
				var model = row[1]
				if row.size()>6:
					model += " "+row[6][direction-3][i]
				add_run(host,route,row,ports,row[direction][i],model)
			ports.reverse()

func add_run(host,route,row,ports,run,model):
	var times := []
	if run is Array:
		for hhmm in run:
			times.append(Timetable.seconds(int(hhmm)))
	else:
		times.append(Timetable.seconds(int(run)))
		times.append(times[0]+int(row[5])*60)
	var legs := []
	for j in range(ports.size()-1):
		var a = ports[j]
		var b = ports[j+1]
		var start = times[2*j]
		var end = times[2*j+1]
		if j and start>times[2*j-1]:
			legs.append({"mode":"line","start":times[2*j-1],"end":start,"path":[segment(a,b)[0]],"label":a+" 停泊中・"+host.stamp(start)+"発"})
		legs.append({"mode":"line","start":start,"end":end,"path":segment(a,b),"label":a+" "+host.stamp(start)+" → "+b+" "+host.stamp(end)+("" if run is Array else "頃")})
	var summary = ports[0]+" "+host.stamp(times[0])+" → "+ports[-1]+" "+host.stamp(times[-1])+("" if run is Array else "頃")
	var fast = row[1].begins_with("高速船") or row[1] in ["ベイ・シャトル","天草宝島ライン"] or row[1] in ["ヴィーナス系","トッピー＆ロケット","ジェットフォイル","高速船","鷹巢・俊寛","旅客船"]
	var night = times[-1]>=64800 or row[1] in ["太古","クイーンコーラルクロス"]
	var note = row[5] if row.size()>5 and row[5] is String else ("到着は所要時間から推定" if not run is Array else "参考ダイヤ")
	var v := {"id":"island","kind":8,"body":"f3f8ff","trim":"eb693b" if fast else ("284584" if night else "168594"),
		"fast":fast,"night":night,"model":model,"operator":row[0],"spec":"・".join(ports),"extra":note}
	var trip := {"origin":ports[0],"destination":ports[-1],"approx":not run is Array or note.contains("到着は推定"),
		"name":model+" "+host.stamp(times[0])+" "+ports[0]+"発","summary":summary,"info":row[0],"model":model,
		"kind":8,"vehicle":v,"source":note,"certainty":"推定位置","legs":legs}
	host.trips.append(trip)
	route.trips.append(trip)
