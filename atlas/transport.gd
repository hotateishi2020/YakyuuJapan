extends RefCounted

const Routes = preload("res://route_manager.gd")
const TimeTable = preload("res://journey_manager.gd")
var data := preload("res://data_manager.gd").read("res://data/transport.json")
var sea_paths := preload("res://data_manager.gd").read("res://data/sea_paths.json")
var routes := []
var trips := []
var plan := {}

func _init():
	# 外洋側の航路端と地図の岸を短い接岸区間でつなぐ。元の時刻表は変更しない。
	var docks := {}
	for row in preload("res://data_manager.gd").read("res://data/harbors.json").docks:
		docks[Vector2(row[0],row[1])] = [row[2],row[3]]
	for line in sea_paths.values():
		for end in [0,-1]:
			var xy = line[end]
			var key := Vector2(xy[0],xy[1])
			var dock = docks.get(key,xy)
			if key.distance_to(Vector2(dock[0],dock[1])) > 0.00002:
				if end==0:
					line.push_front(dock)
				else:
					line.append(dock)
	var extra := preload("res://data_manager.gd").read("res://data/intercity.json")
	data.points.merge(extra.points)
	for v in extra.fleet.values():
		if v.kind==8:
			v.merge({"body":"fafcff","spec":"フェリーの模式図・配船未確認","extra":"基本ダイヤ・航跡は推定"})
	data.fleet.merge(extra.fleet)
	data.routes.append_array(extra.routes)
	for row in data.routes:
		var v: Dictionary = data.fleet[row.id]
		v.id = row.id
		var path := [data.points[row.from]]
		for entry in row.get("via",[]):
			path.append(data.points[entry] if entry is String else entry)
		path.append(data.points[row.to])
		if v.kind==8:
			path = sea_paths[row.from+row.to]
		var route := {"operator":v.operator,"kind":int(v.kind),"path":path,"from":row.from,"to":row.to,"id":row.id,
			"title":row.from+(" → " if row.back.is_empty() else " ⇄ ")+row.to+"　"+v.operator,"trips":[],"poly":PackedVector2Array()}
		if v.kind==7:
			for j in 65:
				route.poly.append(Routes.position({"mode":"air","path":path},j/64.0))
		else:
			for xy in path:
				route.poly.append(Vector2(xy[0],xy[1]))
		routes.append(route)
		for reverse in [false,true]:
			var points := path.duplicate()
			if reverse:
				points.reverse()
			for run in (row.back if reverse else row.out):
				add_trip(row,route,v,points,reverse,run)
	preload("res://island_routes.gd").new().append(self)
	for route in routes:
		var bounds := Rect2(route.poly[0],Vector2.ZERO)
		for point in route.poly:
			bounds = bounds.expand(point)
		route.bounds = bounds
	preload("res://sea_lanes.gd").prepare(routes)
	trips.sort_custom(func(a,b): return a.legs[0].start<b.legs[0].start)
	plan = {"manager":preload("res://entity_manager.gd").new(trips),"first":trips.front().legs[0].start,
		"last":trips.map(func(e):return e.legs.back().end).max(),"offset":TimeTable.seconds(915),
		"epoch":Time.get_unix_time_from_datetime_string(data.date+"T06:00:00")-32400}

func stamp(sec: int) -> String:
	return ("翌々" if sec>=151200 else ("翌" if sec>=64800 else ""))+"%02d:%02d" % [((21600+sec)/3600)%24,((21600+sec)/60)%60]

func add_trip(row: Dictionary,route: Dictionary,v: Dictionary,path: Array,reverse: bool,run):
	var start := TimeTable.seconds(int(run[0] if run is Array else run))
	var end := TimeTable.seconds(int(run[1])) if run is Array else start+int(row.minutes)*60
	var dep: String = row.to if reverse else row.from
	var dest: String = row.from if reverse else row.to
	var title: String = run[2] if v.kind==7 else dep+" "+stamp(start)+("発バス" if v.kind==9 else "出航")
	var info := dep+" "+stamp(start)+" → "+dest+" "+stamp(end)+("頃" if row.id in ["arrow","sakura"] or (row.id=="port" and run[0]==810) else "")
	var leg := {"start":start,"end":end,"path":path,"mode":"air" if v.kind==7 else "line","label":info}
	var legs := [leg]
	# 本渡側は市役所前の通過時刻も利用。
	if row.id=="sanko":
		var i := path.size()-2 if reverse else 1
		var split := end-120 if reverse else start+60
		legs = [leg.merged({"end":split,"path":path.slice(0,i+1)},true),leg.merged({"start":split,"path":path.slice(i)},true)]
	var entity := {"origin":dep,"destination":dest,"approx":info.ends_with("頃"),"name":title,"info":v.operator,"model":v.model,"kind":int(v.kind),"vehicle":v,
		"source":"平日参考ダイヤ","certainty":"推定位置","legs":legs}
	trips.append(entity)
	route.trips.append(entity)
