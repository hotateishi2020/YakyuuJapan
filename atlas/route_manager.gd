extends RefCounted

static func globe(p: Array) -> Vector3:
	var lon := deg_to_rad(p[0])
	var lat := deg_to_rad(p[1])
	return Vector3(cos(lat)*cos(lon), sin(lat), cos(lat)*sin(lon))

static func prepare(leg: Dictionary):
	var lengths := [0.0]
	var points := PackedVector2Array()
	var previous: Vector3
	for p in leg.path:
		var v := globe(p)
		if points.size():
			lengths.append(lengths.back() + previous.angle_to(v))
		points.append(Vector2(p[0], p[1]))
		previous = v
	leg.lengths = lengths
	leg.points = points

static func position(leg: Dictionary, fraction: float) -> Vector2:
	if leg.mode == "air":
		var v := globe(leg.path[0]).slerp(globe(leg.path[1]), fraction)
		return Vector2(rad_to_deg(atan2(v.z,v.x)), rad_to_deg(asin(clampf(v.y,-1,1))))
	var distance: float = leg.lengths.back() * fraction
	for i in range(maxi(1,leg.lengths.bsearch(distance)),leg.points.size()):
		if distance <= leg.lengths[i]:
			var t := inverse_lerp(leg.lengths[i-1],leg.lengths[i],distance)
			return leg.points[i-1].lerp(leg.points[i],t)
	return leg.points[-1]
