extends RefCounted

static func read(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))

static func land(path := "res://data/land.json") -> Array:
	var polygons := []
	for feature in read(path).features:
		var geometry = feature.geometry
		var parts = [geometry.coordinates] if geometry.type == "Polygon" else geometry.coordinates
		for part in parts:
			var ring := PackedVector2Array()
			for p in part[0]:
				ring.append(Vector2(p[0],-p[1]))
			polygons.append(ring)
	return polygons

# macOS の SQLite CLI から起動時に一括取得する。
static func saga() -> Dictionary:
	var output := []
	var path := ProjectSettings.globalize_path("res://data/saga.db")
	var sql := "SELECT t.*,s.name AS station_name,s.id AS sid,s.lon,s.lat,arrival,departure FROM station s LEFT JOIN stop ON station=s.id LEFT JOIN trip t ON trip=t.id ORDER BY t.id,coalesce(arrival,departure)"
	if OS.execute("/usr/bin/sqlite3",["-readonly","-json",path,sql],output) != 0:
		return {}
	var rows = JSON.parse_string(output[0])
	if not rows is Array or rows.is_empty():
		return {}
	var stations := {}
	var trips := {}
	for row in rows:
		stations[int(row.sid)] = {"name":row.station_name,"xy":[row.lon,row.lat]}
		if row.id == null:
			continue
		trips.get_or_add(row.id,[]).append(row)
	var track := read("res://data/shinkansen.json")
	var local := read("res://data/local.json")
	var connections := read("res://data/connections.json")
	for key in connections:
		var i := int(key)
		connections[key][0] = stations[i].xy
		connections[key][-1] = stations[i+1].xy
	var entities := []
	var earliest := 0

	var duration := 0
	for stops in trips.values():
		var first = stops[0]
		var line: String = ["在来線特急","西九州新幹線","九州新幹線","長崎本線 普通"][int(first.category)]
		var legs := []
		var prev = null
		for stop in stops:
			if prev:
				var path_points := []
				if first.category == 3:
					local_legs(legs,local,stations,prev,stop)
					prev = stop
					continue
				if first.category == 2:
					path_points = section(track,prev.sid,stop.sid)
				elif int(prev.sid) in [3,4,5] and int(stop.sid) in [3,4,5]:
					path_points = section(local,prev.sid,stop.sid)
				else:
					var step := signi(int(stop.sid-prev.sid))
					for i in range(int(prev.sid),int(stop.sid),step):
						var index := mini(i,i+step)
						var part: Array
						if index in [3,4]:
							part = section(local,index,index+1)
						else:
							part = connections[str(index)].duplicate()
						if step<0:
							part.reverse()
						path_points.append_array(part.slice(1) if path_points else part)
				var end_time = stop.arrival if stop.arrival else stop.departure
				var label := "%s %s発 → %s %s%s" % [prev.station_name,prev.departure,stop.station_name,end_time,"着" if stop.arrival else "発"]
				legs.append(leg(prev.departure,end_time,path_points,label))
			if stop.arrival and stop.departure and stop.arrival < stop.departure:
				legs.append(leg(stop.arrival,stop.departure,[[stop.lon,stop.lat]],stop.station_name+" 停車中 • "+stop.departure+"発"))
			prev = stop
		var model := formation(first.name,"長崎本線" if first.category==3 else "")
		duration = maxi(duration,legs.back().end)
		earliest = mini(earliest,legs.front().start)
		var info: String = line+" • "+first.destination+"行"
		var source := "JR九州 計画"
		if first.category == 3:
			info = "表示区間 "+first.station_name+" → "+first.destination
			source = "鹿島市 2022年9月"
		entities.append({"model":model.title,"vehicle":model.vehicle,"kind":int(first.category),"name":first.name,"info":info,"certainty":"推定位置","source":source,"legs":legs})
	return {"connections":connections,"earliest":earliest,"local":local.points,"duration":duration,"track":track.points,"stations":stations,"entities":entities}

static func seconds(value: String) -> int:
	return (int(value.left(2))-6)*3600+int(value.right(2))*60

static func leg(a,b,points,label) -> Dictionary:
	return {"start":seconds(a),"end":seconds(b),"path":points,"mode":"line","label":label}

static var fleet := read("res://data/fleet.json")
static var assignments := read("res://data/assignments.json")
static var examples := read("res://data/mock_fleet.json")
static var rules := read("res://data/formation.json")

# 計画編成・候補・不明を区別し、列車番号から車種を推測しない。
static func formation(train: String, operator := "") -> Dictionary:
	var rule := ["不明","列車別の充当資料なし",true]
	for key in rules:
		if train.begins_with(key) or operator == key:
			rule = rules[key]
			break
	if operator=="長崎本線" and train.begins_with("普通"):
		rule = ["817系","参考例・当日編成未確認",true]
	if assignments.has(train):
		rule = assignments[train]
	var vehicle: Dictionary = fleet[rule[0]].duplicate()
	if rule[0]=="783系" and "分割" in rule[1]:
		vehicle.orange_first = int(train.trim_prefix("みどり").trim_suffix("号"))%2==1
	if rule[0]=="不明" and operator in ["甘木鉄道","平成筑豊鉄道","くま川鉄道"]:
		vehicle = examples.models[examples.routes[operator]].duplicate()
		vehicle.nose = 0.09
		vehicle.spec = "外観の参考例・当日の形式と両数は未確認"
		vehicle.extra = rule[1]
		return {"title":"例 "+vehicle.name+" 1両","vehicle":vehicle}
	var title := "編成不明"
	if rule[0] != "不明":
		var series: String = rule[0] if rule[0].ends_with("系") or rule[0]=="N700S" else ""
		series = vehicle.get("series",series)
		title = ("例 " if rule.size()>2 else "")+series+" "+str(int(vehicle.cars))+"両"
	vehicle.extra = rule[1]+"\n"+vehicle.extra
	return {"title":title,"vehicle":vehicle}

static func section(track: Dictionary, start, finish) -> Array:
	var a := int(track.indices[str(int(start))])
	var b := int(track.indices[str(int(finish))])
	var path: Array = track.points.slice(mini(a,b),maxi(a,b)+1)
	if a > b:
		path.reverse()
	return path

# 市の主要駅時刻を固定し、途中駅の停車を30秒と仮定して残りを距離で配分。
static func local_legs(legs: Array, track: Dictionary, stations: Dictionary, prev, stop):
	var ids := [3,21,22,23,24,25,4,26,27,28,5,29,30,31,32]
	var a := ids.find(int(prev.sid))
	var b := ids.find(int(stop.sid))
	var start := seconds(prev.departure)
	var end := seconds(stop.arrival if stop.arrival else stop.departure)
	var step := signi(b-a)
	var paths := []
	var total := 0.0
	var lengths := []
	for i in range(a,b,step):
		var path := section(track,ids[i],ids[i+step])
		for j in range(1,path.size()):
			var dx: float = (path[j][0]-path[j-1][0])*0.84
			total += Vector2(dx,path[j][1]-path[j-1][1]).length()
		paths.append(path)
		lengths.append(total)
	var moving := end-start-30*(paths.size()-1)
	var t := start
	for i in paths.size():
		var id = ids[a+(i+1)*step]
		var station = stations[id]
		var last := i==paths.size()-1
		var arrival := end if last else start+roundi(moving*lengths[i]/total)+30*i
		var at := (arrival+21600)/60
		var label := "次は%s  %02d:%02d%s" % [station.name,(at/60)%24,at%60," 時刻表" if last else " 推定着"]
		legs.append({"start":t,"end":arrival,"mode":"line","path":paths[i],"label":label})
		if not last:
			t = arrival+30
			legs.append({"start":arrival,"end":t,"mode":"line","path":[station.xy],"label":station.name+" 停車中（推定）"})
