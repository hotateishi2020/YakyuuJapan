extends RefCounted

# 表示座標だけを調整する。元の緯度経度・列車の走行距離は変更しない。
const CELL := 9.0
const STEP := 3.0
var pieces := []
var bullets := {}
var groups := {}
var grid := {}
var gap := 5.0
var transform := Transform2D.IDENTITY
var viewport := Vector2.ZERO
var offset := Vector2.ZERO

func build(routes: Array, tr: Transform2D, size: Vector2, spacing: float):
	offset = tr.origin-transform.origin
	if tr.x==transform.x and size==viewport and gap==spacing and offset.length()<56 and not pieces.is_empty():
		return
	offset = Vector2.ZERO
	transform = tr
	viewport = size
	gap = spacing
	grid.clear()
	bullets.clear()
	groups.clear()
	pieces.clear()
	var frame := Rect2(Vector2.ZERO,size).grow(90)
	for id in routes.size():
		var route: Dictionary = routes[id]
		for key in [route.get("title",""),route.get("operator",""),route.get("category","")]:
			groups.get_or_add(key,{})[id] = true
		if route.get("category","")=="新幹線":
			bullets[id] = true
		for part in routes[id].pieces:
			if not frame.intersects(tr*part.bounds):
				continue
			var path := PackedVector2Array()
			var span: Vector2i = part.get("loss",Vector2i.ZERO)
			var loss := false
			var source: PackedVector2Array = tr*part.poly
			for i in range(1,source.size()):
				var marked := i>span.x and i<=span.y
				if marked!=loss:
					add_piece(id,path,loss)
					path = PackedVector2Array()
					loss = marked
				var a := source[i-1]
				var b := source[i]
				if not frame.intersects(Rect2(a,b-a).abs(),true):
					add_piece(id,path,loss)
					path = PackedVector2Array()
					continue
				if path.is_empty():
					path.append(a)
				var start := path[-1]
				var length := start.distance_to(b)
				if length<1.25 and i!=span.x and i!=span.y and i<source.size()-1 and frame.has_point(b):
					continue
				var steps := maxi(1,ceili(length/STEP))
				for j in range(1,steps+1):
					path.append(start.lerp(b,float(j)/steps))
			add_piece(id,path,loss)
	for piece in pieces:
		separate(piece)

func add_piece(id: int,path: PackedVector2Array,loss: bool):
	if path.size()<2:
		return
	var piece := {"id":id,"base":path,"loss":loss}
	pieces.append(piece)
	for i in range(1,path.size()):
		var mid := (path[i-1]+path[i])*0.5
		var cell := Vector2i((mid/CELL).floor())
		grid.get_or_add(cell,[]).append([piece,i])

func separate(piece: Dictionary):
	var path: PackedVector2Array = piece.base
	var shifts := PackedVector2Array()
	for i in path.size():
		var p := path[i]
		var tangent := path[maxi(0,i-2)].direction_to(path[mini(i+2,path.size()-1)])
		var normal := tangent.orthogonal()
		var cell := Vector2i((p/CELL).floor())
		var nearest := {}
		var reference: int = piece.id
		var axis := normal
		for x in range(cell.x-1,cell.x+2):
			for y in range(cell.y-1,cell.y+2):
				for entry in grid.get(Vector2i(x,y),[]):
					var other: Dictionary = entry[0]
					if other.id==piece.id:
						continue
					var pts: PackedVector2Array = other.base
					var j: int = entry[1]
					var delta := p-Geometry2D.get_closest_point_to_segment(p,pts[j-1],pts[j])
					var d := delta.length()
					if d>=gap or (nearest.has(other.id) and d>=nearest[other.id].x):
						continue
					# 横断する線は動かさず、向きが逆でも平行なら分離する。
					var dir := pts[maxi(0,j-2)].direction_to(pts[mini(j+1,pts.size()-1)])
					if absf(tangent.dot(dir))<0.91:
						continue
					if other.id<reference:
						reference = other.id
						axis = dir.orthogonal()
					nearest[other.id] = Vector2(d,delta.dot(normal))
		var shift := 0.0
		for id in nearest:
			var pair: Vector2 = nearest[id]
			var side := signf(pair.y)
			if absf(pair.y)<0.08:
				side = signf(piece.id-id)*signf(axis.dot(normal))
			# 新幹線は原線を保ち、並走する在来線側で間隔を確保する。
			if bullets.has(piece.id)==bullets.has(id):
				shift += side*(gap-pair.x)*0.5
			elif bullets.has(id):
				shift += side*(gap-pair.x)
		shifts.append(normal*shift)
	var points := PackedVector2Array()
	var bounds := Rect2(path[0],Vector2.ZERO)
	for i in path.size():
		var delta := (shifts[maxi(0,i-1)]+2*shifts[i]+shifts[mini(i+1,path.size()-1)])/4
		points.append(path[i]+delta)
		bounds = bounds.expand(points[-1])
	piece.points = points
	piece.bounds = bounds.grow(7)

# 元の線形で所属区間を探し、分離後の描画線上の同じ比率に置く。
# 並走・交差時に隣の事業者や新幹線へ吸着させない。
func train_group(e: Dictionary) -> Dictionary:
	if e.has("line_id"):
		return {e.line_id:true}
	var key := "JR在来線"
	match int(e.kind):
		1: key = "西九州新幹線"
		2: key = "九州新幹線"
		3: key = "長崎線" if e.source.begins_with("鹿島市") else e.source
		5: key = "山陽新幹線"
		6:
			if e.name.begins_with("おれんじ食堂"):
				key = "肥薩おれんじ鉄道"
			elif e.name.begins_with("ななつ星"):
				return groups.get(key,{}).merged(groups.get("肥薩おれんじ鉄道",{}))
	return groups.get(key,{})

func displacement(at: Vector2, id: int) -> Vector2:
	return on_track(at,{id:true},3.0)-at

func on_track(at: Vector2, allowed: Dictionary, radius := 6.0) -> Vector2:
	var p := at-offset
	var cell := Vector2i((p/CELL).floor())
	var best := radius*radius
	var result := at
	for x in range(cell.x-1,cell.x+2):
		for y in range(cell.y-1,cell.y+2):
			var entries = grid.get(Vector2i(x,y))
			if entries==null:
				continue
			for entry in entries:
				var piece: Dictionary = entry[0]
				if not allowed.has(piece.id):
					continue
				var j: int = entry[1]
				var a: Vector2 = piece.base[j-1]
				var b: Vector2 = piece.base[j]
				var t := clampf((p-a).dot(b-a)/maxf(0.000001,a.distance_squared_to(b)),0,1)
				var d := p.distance_squared_to(a.lerp(b,t))
				if d<best:
					best = d
					result = piece.points[j-1].lerp(piece.points[j],t)+offset
					if d<0.000001:
						return result
	return result
