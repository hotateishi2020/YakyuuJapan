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
