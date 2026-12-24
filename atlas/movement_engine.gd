extends RefCounted
const Routes = preload("res://route_manager.gd")

static func sample(entity: Dictionary, seconds: float, date: String) -> Dictionary:
	var age := ""
	if entity.has("birth"):
		if date < entity.birth or date >= entity.death:
			return {}
		var years := int(date.left(4)) - int(entity.birth.left(4))
		age = " • %d歳" % (years - int(date.substr(5) < entity.birth.substr(5)))
	for leg in entity.legs:
		if seconds >= leg.start and seconds < leg.end:
			var t: float = (seconds-leg.start)/(leg.end-leg.start)
			return {"entity":entity, "point":Routes.position(leg,t), "status":leg.label+age}
	return {}
