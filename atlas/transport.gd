extends RefCounted

const Routes = preload("res://route_manager.gd")
const TimeTable = preload("res://journey_manager.gd")
var data := preload("res://data_manager.gd").read("res://data/transport.json")
var routes := []
var trips := []
var plan := {}

func _init():
	for row in data.routes:
		var v: Dictionary = data.fleet[row.id]
		v.id = row.id
		var path := [data.points[row.from]]
		for entry in row.get("via",[]):
			path.append(data.points[entry] if entry is String else entry)
		path.append(data.points[row.to])
		var route := {"kind":int(v.kind),"path":path,"from":row.from,"to":row.to,"id":row.id,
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
	trips.sort_custom(func(a,b): return a.legs[0].start<b.legs[0].start)
	plan = {"manager":preload("res://entity_manager.gd").new(trips),"first":trips.front().legs[0].start,
		"last":trips.map(func(e):return e.legs.back().end).max(),"offset":TimeTable.seconds(915),
		"epoch":Time.get_unix_time_from_datetime_string(data.date+"T06:00:00")-32400}

func stamp(sec: int) -> String:
	return ("翌" if sec>=64800 else "")+"%02d:%02d" % [((21600+sec)/3600)%24,((21600+sec)/60)%60]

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
	var entity := {"name":title,"info":v.operator,"model":v.model,"kind":int(v.kind),"vehicle":v,
		"source":"平日参考ダイヤ","certainty":"推定位置","legs":legs}
	trips.append(entity)
	route.trips.append(entity)

# 粗い海岸線を港で折る表示用の補正。元の地図や航路座標は書き換えない。
func coastal_map(original: Array) -> Array:
	var result := original.duplicate()
	for name in ["鹿児島港","桜島港","島原港","熊本港"]:
		var xy: Array = data.points[name]
		var point := Vector2(xy[0],-xy[1])
		var best := 0.012
		var polygon := -1
		var index := -1
		for k in result.size():
			var ring: PackedVector2Array = result[k]
			for j in range(1,ring.size()):
				var d := point.distance_to(Geometry2D.get_closest_point_to_segment(point,ring[j-1],ring[j]))
				if d<best:
					best = d
					polygon = k
					index = j
		if polygon>=0 and best>0.00001:
			var outline: PackedVector2Array = result[polygon].duplicate()
			outline.insert(index,point)
			result[polygon] = outline
	for polygon in JSON.parse_string(FileAccess.get_file_as_string("res://data/south_land.json")):
		var island := PackedVector2Array()
		for xy in polygon:
			island.append(Vector2(xy[0],-xy[1]))
		result.append(island)
	return result
