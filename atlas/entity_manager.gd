extends RefCounted
const EngineModel = preload("res://movement_engine.gd")
const Routes = preload("res://route_manager.gd")
var enabled := [true,true,true,true,false,true,true,true,true,true]
var buckets := {}

func _init(rows: Array):
	for entity in rows:
		var shape := PackedVector2Array()
		for leg in entity.legs:
			Routes.prepare(leg)
			leg.first = maxi(0,shape.size()-1)
			if shape.is_empty():
				shape.append(leg.points[0])
			shape.append_array(leg.points.slice(1))
			for hour in range(floori(leg.start/3600.0),ceili(leg.end/3600.0)):
				var group: Array = buckets.get_or_add(Vector2i(entity.kind,hour),[])
				if group.is_empty() or group.back().name != entity.name:
					group.append(entity)

		entity.shape = shape

func active(seconds: float, date: String) -> Array:
	var result := []
	for k in enabled.size():
		if enabled[k]:
			for entity in buckets.get(Vector2i(k,floori(seconds/3600)),[]):
				var state := EngineModel.sample(entity,seconds,date)
				if state:
					result.append(state)
	return result
