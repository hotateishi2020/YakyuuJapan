extends RefCounted

const Timetable = preload("res://journey_manager.gd")
var data := preload("res://data_manager.gd").read("res://data/islands.json")

# 港の出入りと沖合の補助点を往復で共有する。
func segment(a,b) -> Array:
	var path := [data.ports[a]]
	path.append_array(data.exit.get(a,[]))
	if data.via.has(a+b):
		path.append_array(data.via[a+b])
	else:
		path.append_array(reversed_points(data.via.get(b+a,[])))
	path.append_array(reversed_points(data.exit.get(b,[])))
	path.append(data.ports[b])
	return path

func reversed_points(points: Array) -> Array:
	var copy := points.duplicate()
	copy.reverse()
	return copy

func append(host):
	for row in data.routes:
		var ports = Array(row[2].split(" "))
		var title = ports[0]+(" ⇄ " if row[4] else " → ")+ports[-1]+"　"+row[1]
		if ports.size()>2:
			title += "（"+ports[1]+"経由）"
		var route := {"kind":8,"from":ports[0],"to":ports[-1],"title":title,"trips":[],"poly":PackedVector2Array(),"stops":{}}
		for j in ports.size():
			var xy = data.ports[ports[j]]
			route.stops[ports[j]] = Vector2(xy[0],xy[1])
			if not j:
				route.poly.append(route.stops[ports[j]])
			else:
				for p in segment(ports[j-1],ports[j]).slice(1):
					route.poly.append(Vector2(p[0],p[1]))
		host.routes.append(route)
		for direction in [3,4]:
			for run in row[direction]:
				add_run(host,route,row,ports,run)
			ports.reverse()

func add_run(host,route,row,ports,run):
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
			legs.append({"mode":"line","start":times[2*j-1],"end":start,"path":[data.ports[a]],"label":a+" 停泊中・"+host.stamp(start)+"発"})
		legs.append({"mode":"line","start":start,"end":end,"path":segment(a,b),"label":a+" "+host.stamp(start)+" → "+b+" "+host.stamp(end)+("" if run is Array else "頃")})
	var summary = ports[0]+" "+host.stamp(times[0])+" → "+ports[-1]+" "+host.stamp(times[-1])+("" if run is Array else "頃")
	var fast = row[1] in ["ヴィーナス系","トッピー＆ロケット","ジェットフォイル","高速船","鷹巢・俊寛","旅客船"]
	var night = row[1] in ["太古","クイーンコーラルクロス"]
	var note = row[5] if row.size()>5 and row[5] is String else "参考ダイヤ"
	var v := {"id":"island","kind":8,"body":"f3f8ff","trim":"eb693b" if fast else ("284584" if night else "168594"),
		"fast":fast,"night":night,"model":row[1],"operator":row[0],"spec":"・".join(ports),"extra":note}
	var trip := {"name":row[1]+" "+host.stamp(times[0])+" "+ports[0]+"発","summary":summary,"info":row[0],"model":row[1],
		"kind":8,"vehicle":v,"source":note,"certainty":"推定位置","legs":legs}
	host.trips.append(trip)
	route.trips.append(trip)
