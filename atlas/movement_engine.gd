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
			var segment := maxi(0,leg.lengths.bsearch(leg.lengths.back()*t)-1)
			# 区間ごとの編成は共有データを変更せず、その時刻の表示にだけ適用する。
			if leg.has("formation"):
				entity = entity.duplicate()
				entity.vehicle = leg.formation.vehicle
				entity.model = leg.formation.title
			return {"fraction":t,"segment":leg.first+segment,"entity":entity, "point":Routes.position(leg,t), "status":leg.label+age}
	return {}
