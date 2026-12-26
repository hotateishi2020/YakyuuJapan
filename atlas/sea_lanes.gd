extends RefCounted

# 逆方向も同じ線分にまとめ、航路の登録順に左右のレーンを割り当てる。
static func prepare(routes):
	var users := {}
	for index in routes.size():
		var r = routes[index]
		if r.kind in [7,8]:
			var ends := [r.from,r.to]
			ends.sort()
			r.connection = [r.kind,ends[0],ends[1]]
		if r.kind != 8:
			continue
		for trip in r.trips:
			trip.sea_index = index
		r.edges = []
		r.draw_edges = PackedByteArray()
		for i in range(1,r.poly.size()):
			var a: Vector2 = r.poly[i-1]
			var b: Vector2 = r.poly[i]
			var key := [a,b] if a<b else [b,a]
			# 同じ発着港の他社便・復路は同じレーンを使い、寄港地の違う枝だけ描き足す。
			var group: Dictionary = users.get_or_add(key,{"start":a,"slots":{}})
			r.draw_edges.append(int(not group.slots.has(r.connection)))
			var slot: int = group.slots.get_or_add(r.connection,group.slots.size())
			r.edges.append([group,slot])
	for r in routes:
		if r.kind != 8:
			continue
		r.lanes = PackedVector2Array()
		r.port_distance = PackedFloat32Array()
		var previous := Vector2.ZERO
		var ports = r.get("stops",{}).values()
		var last_port := 0
		var run := 0.0

		for j in r.edges.size():
			var group = r.edges[j]
			var a: Vector2 = r.poly[j]
			var b: Vector2 = r.poly[j+1]
			var sign_dir := 1.0 if a==group[0].start else -1.0
			var shift: Vector2 = a.direction_to(b).orthogonal()*sign_dir*3.2*(float(group[1])-(group[0].slots.size()-1)*0.5)
			r.lanes.append(Vector2.ZERO if j==0 or a in ports else (previous+shift)*0.5)
			previous = shift
			run += a.distance_to(b)
			if b in ports or j==r.edges.size()-1:
				# ごく短い区間や接岸直前に横へ急に飛び出すのを抑える。
				var distance := 0.0
				for k in range(last_port,j+1):
					r.port_distance.append(minf(distance,run-distance))
					distance += r.poly[k].distance_to(r.poly[k+1])
				last_port = j+1
				run = 0.0
		r.lanes.append(Vector2.ZERO)
		r.port_distance.append(0.0)
		r.erase("edges")
		for trip in r.trips:
			trip.sea_reverse = trip.origin != r.from

static func layout(r, scale: float):
	if r.get("lane_scale",0.0)==scale:
		return
	r.lane_scale = scale
	r.display = r.poly.duplicate()
	for j in r.poly.size():
		r.display[j] += r.lanes[j]/scale * smoothstep(0.0,7.0,r.port_distance[j]*scale)
	r.display_bounds = r.bounds
	for p in r.display:
		r.display_bounds = r.display_bounds.expand(p)

static func marker(r, state) -> Vector2:
	var i: int = state.segment
	if state.entity.sea_reverse:
		i = r.poly.size()-2-i
	i = clampi(i,0,r.poly.size()-2)
	var length: float = r.poly[i].distance_to(r.poly[i+1])
	var t := clampf(r.poly[i].distance_to(state.point)/maxf(length,0.0000001),0,1)
	return r.display[i].lerp(r.display[i+1],t)
