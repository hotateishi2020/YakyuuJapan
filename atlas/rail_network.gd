extends RefCounted
const Data = preload("res://data_manager.gd")
const Routes = preload("res://route_manager.gd")
const JR = "九州旅客鉄道"
const BULLET := Color("ff525b")
const CONVENTIONAL := Color("42de80")
const OTHER := Color("bcc3cd")
var lines := []
var runs := []
var station_count := 0

func _init():
	var finance := Data.read("res://data/rail_finance.json")
	var liveries := Data.examples
	var raw = JSON.parse_string(FileAccess.get_file_as_string("res://data/network.json"))
	for item in raw:
		var bounds := Rect2()
		var pieces := []
		var longest := 0.0
		for path in item.paths:
			var poly := PackedVector2Array()
			var length := 0.0
			for xy in path:
				var p := Vector2(xy[0],xy[1])
				if poly.size():
					length += p.distance_to(poly[-1])
				poly.append(p)
			var area := Rect2(poly[0],Vector2.ZERO)
			for p in poly:
				area = area.expand(p)
			bounds = area if not pieces else bounds.merge(area)
			pieces.append({"poly":poly,"bounds":area,"path":path,"length":length})
			longest = maxf(longest,length)
		var name: String = ("JR九州" if item.operator==JR else item.operator)+" "+item.title
		var jr: bool = item.operator in [JR,"西日本旅客鉄道"]
		var color := CONVENTIONAL if jr else OTHER
		var category := "JR在来線" if jr else "私鉄・公営等"
		if "新幹線" in item.title:
			color = BULLET
			category = "新幹線"
		var line := {"name":name,"title":item.title,"operator":item.operator,"category":category,
			"timed":item.timed,"bounds":bounds,"pieces":pieces,"stations":item.stations,"color":color}
		var report: Dictionary = finance.lines.get(item.title,{}) if item.operator==JR else {}
		line.accounts = report.get("rows",[])
		line.finance_note = report.get("note","")
		line.year = int(finance.year)
		# ranges は network.json の折れ線番号・始点・終点。連続する赤字区間はまとめる。
		if line.accounts.any(func(row):return row[3]<0):
			for span in report.ranges:
				pieces[int(span[0])].loss = Vector2i(int(span[1]),int(span[2]))
		# 路線別を優先し、同一形式を共用する路線は事業者でまとめる。
		var model_id: String = liveries.routes.get(name,liveries.routes.get(item.operator,""))
		var spec: Dictionary = liveries.models[model_id].duplicate()
		spec.nose = {"needle":0.69,"bullet":0.54,"express":0.32,"metro":0.16,"mono":0.21}.get(spec.style,0.09)
		if spec.pattern=="swallow":
			spec.nose = 0.39
		elif spec.pattern=="kamome":
			spec.nose = 0.49
		spec.spec = "参考車両  "+spec.name+"　／　"+str(int(spec.cars))+"両の例"
		spec.extra = "写真を参考にした模式図・当日の編成は未確認"
		line.example = spec.name
		lines.append(line)
		station_count += item.stations.size()
		# 短いホームや渡り線単体は走行対象にしない。短距離路線では最長区間を残す。
		for part in pieces:
			if part.length < minf(longest,0.025):
				continue
			var leg := {"mode":"line","path":part.path}
			Routes.prepare(leg)
			var km: float = leg.lengths.back()*6371
			if km<=0:
				continue
			var entity := {"kind":4,"line_id":lines.size()-1,"vehicle":spec,"model":spec.name,"name":"模擬 %03d" % (runs.size()+1),
				"shape":leg.points,"info":name,"source":"国土数値情報（加工）","certainty":"模擬運行"}
			runs.append({"entity":entity,"line":lines.size()-1,"leg":leg,"period":maxf(100,km*72.0)})

func simulate(seconds: float) -> Array:
	var result := []
	for i in runs.size():
		var run = runs[i]
		var fraction := pingpong(seconds/run.period+i*0.618,1.0)
		var leg = run.leg
		var segment := maxi(0,leg.lengths.bsearch(leg.lengths.back()*fraction)-1)
		result.append({"entity":run.entity,"segment":segment,"point":Routes.position(leg,fraction),"status":"区間内を往復（ダイヤなし）"})
	return result

# 既存の武雄温泉までの列車と佐世保線側を同じ列車として扱う。
static func scheduled(base: Array) -> Array:
	var through := {}
	for train in base:
		if train.name.begins_with("みどり"):
			through[train.name] = train
	var source := Data.read("res://data/regional.json")
	var result := []
	for trip in source.trains:
		var legs := []
		for item in trip[2]:
			var path = source.links[item[0]].duplicate()
			if item[1]<item[2]:
				legs.append({"mode":"line","path":[path[0]],"start":item[1],"end":item[2],"label":item[0].split("→")[0]+" 停車中"})
			if item[2]==item[3]:
				continue
			legs.append({"mode":"line","path":path,"start":item[2],"end":item[3],"label":item[0]+"（主要駅）"})
		if through.has(trip[0]):
			var train = through[trip[0]]
			var section: String = train.name+"@早岐佐世保"
			if Data.assignments.has(section):
				var part := Data.formation(section)
				var split_leg = legs.back() if trip[1]=="佐世保" else legs.front()
				split_leg.formation = part
			if trip[1]=="佐世保":
				assert(train.legs.back().end==legs.front().start)
				# SQLiteの代表点に揃え、停車中も位置が飛ばないようにする。
				for leg in legs:
					leg.path[0] = train.legs.back().path[-1]
					if leg.path.size()>1:
						break
				train.legs.append_array(legs)
			else:
				assert(legs.back().end==train.legs.front().start)
				for i in range(legs.size()-1,-1,-1):
					legs[i].path[-1] = train.legs.front().path[0]
					if legs[i].path.size()>1:
						break
				train.legs = legs + train.legs
			continue
		var operator: String = trip[3] if trip.size()>3 else ""
		var sanyo: bool = trip[0].begins_with("のぞみ") or trip[0].begins_with("ひかり") or trip[0].begins_with("こだま")
		var west: bool = trip[0].begins_with("かもめ")
		var label := operator if operator else ("山陽新幹線" if sanyo else ("西九州新幹線" if west else "特急"))
		var model := Data.formation(trip[0],operator)
		result.append({"kind":3 if operator else (5 if sanyo else (1 if west else 0)),"name":trip[0],"model":model.title,"vehicle":model.vehicle,"info":label+" • "+trip[1]+"まで表示","source":operator if operator else "JR九州","certainty":"推定位置","legs":legs})
	return result
