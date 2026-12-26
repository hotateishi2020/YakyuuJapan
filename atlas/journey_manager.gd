extends RefCounted
const Entities = preload("res://entity_manager.gd")
const Data = preload("res://data_manager.gd")
var catalog: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/journeys.json"))
var paths := {}
var cache := {}

# 翌日を24時以上で表記し、通常ダイヤと同じく6時を原点にする。
static func seconds(value: int) -> int:
	return (value/100-6)*3600+value%100*60

func build(service: Dictionary, field: String) -> Dictionary:
	var calls: Array = service[field]
	var legs := []
	for i in range(calls.size()-1):
		var here: Array = calls[i]
		var there: Array = calls[i+1]
		var key: String = here[0]+"→"+there[0]
		var path: Array = paths[key]
		var arrival := seconds(here[1])
		var departure := seconds(here[-1])
		if departure>arrival:
			legs.append({"path":[path[0]],"mode":"line","start":arrival,"end":departure,"label":here[0]+" 停車中"})
		legs.append({"path":path,"mode":"line","start":departure,"end":seconds(there[1]),"label":key+" 走行中"})
	var v: Dictionary = service.duplicate()
	v.nose = 0.10
	var title: String = service.name
	var info: String = service.get("info",calls[0][0]+" → "+calls[-1][0]+"（九州区間）")
	if field!="calls":
		title += " 下り" if field=="down" else " 上り"
	if v.has("loco"):
		v.engine = {"pattern":v.pattern,"body":v.loco,"stripe":v.stripe,"accent":v.loco,"nose":0.12,"cars":v.cars,"style":"engine"}
	return {"name":title,"vehicle":v,"model":service.model,"info":info,"source":service.source,"kind":6,
		"certainty":"推定位置","legs":legs}

func get_program(index: int) -> Dictionary:
	if not cache.has(index):
		if paths.is_empty():
			paths = Data.read("res://data/journey_paths.json")
		var plan: Dictionary = catalog[index]
		var trains := []
		var first := 999999
		var last := 0
		for service in plan.trains:
			for field in ["calls","down","up"]:
				if service.has(field):
					var train := build(service,field)
					first = mini(first,train.legs.front().start)
					last = maxi(last,train.legs.back().end)
					trains.append(train)
		cache[index] = {"manager":Entities.new(trains),"trains":trains,"first":first,"last":last,
			"epoch":Time.get_unix_time_from_datetime_string(plan.date+"T06:00:00")-32400}
	return cache[index]
