extends Control
const Livery = preload("res://livery.gd")
signal selected(name: String)
const COLORS = [Color("50e5c1"),Color("ffc56c"),Color("ee9fcf"),Color("65caff"),Color("ffbc53"),Color("ffd5ad"),Color("f6cf7d"),Color("ffcc64"),Color("55e1fd"),Color("f689bc")]
# 九州全域とその周辺まで編成を表示。画面解像度に依存しない地図倍率で判定する。
const TRAIN_DETAIL_ZOOM := 0.17
var label_candidates := []
var label_boxes: Array[Rect2] = []
var transport
var national
var marine
var shared
var extra_states := []
var visible_modes := []
var route_visible := {7:false, 8:true}
var transport_art := preload("res://transport_art.gd").new()
var portrait := preload("res://train_portrait.gd").new()
var illustration := SubViewport.new()
var artwork := Node2D.new()
var illustration_key := []
var illustration_state := {}
var show_sim_dots := false
var zoom := 1.0
const HOME = Vector2(130.19,-33.17)
var center := HOME
var stations := {}
var local_track := PackedVector2Array()
var track := PackedVector2Array()
const MIN_ZOOM = 0.24
var network
var connections := {}
var highlight := -1
var route_id := -1
var layout_tracks := preload("res://track_layout.gd").new()
var nearby := ""
var route_click := Vector2.INF
var candidates := []
var loss_layer := Node2D.new()
var rails := Node2D.new()
const AREAS = {
	"福岡":[130.65,33.59,1.12,0.94],"佐賀":[130.14,33.3,1.05,0.84],
	"長崎":[129.94,33.03,1.35,1.58],"熊本":[130.79,32.59,1.33,1.62],
	"大分":[131.4,33.23,1.46,1.42],"宮崎":[131.26,32.12,1.48,2.0],
	"鹿児島":[130.59,31.66,1.56,1.52]
}

func frame_area(point: Vector2, span: Vector2):
	if size.x<=0 or size.y<=0:
		return
	center = Vector2(point.x,-point.y)
	zoom = clampf(minf(size.x/span.x,size.y/span.y)/minf(size.x/1.15,size.y/1.02),0.025,64)
	refresh_map()

func show_prefecture(key: String):
	schedule.hide()
	var a = AREAS[key]
	route_id = -1
	highlight = -1
	frame_area(Vector2(a[0],a[1]),Vector2(a[2],a[3]))

func show_line(index: int):
	schedule.hide()
	route_id = -1
	highlight = index
	if index<0:
		refresh_map()
		return
	var box: Rect2 = network.lines[index].bounds
	frame_area(box.get_center(),(box.size*1.18).max(Vector2(0.015,0.015)))


func overview():
	schedule.hide()
	route_id = -1
	highlight = -1
	if transport:
		frame_area(Vector2(130.15,30.86),Vector2(5.4,8.25))
		return
	frame_area(Vector2(130.78,32.56),Vector2(3.65,3.45))

func local_view():
	schedule.hide()
	route_id = -1
	highlight = -1
	center = Vector2(130.29,-33.23)
	zoom = minf(size.x/0.49,size.y/0.335)/minf(size.x/1.15,size.y/1.02)
	refresh_map()

func reset_view():
	schedule.hide()
	route_id = -1
	highlight = -1
	zoom = 1
	center = HOME
	refresh_map()

var background := Node2D.new()
var polygons := []
var states := []
var hits := []
var focus := ""
var down := Vector2.ZERO
var dragging := false
var panel_rect := Rect2()
var panel_pos := Vector2(-1,-1)
var panel_drag := false
var panel_grab := Vector2.ZERO
var schedule := preload("res://route_schedule.gd").new()
var panel_name := ""

func keep_inside(pos: Vector2, box: Vector2) -> Vector2:
	return pos.clamp(Vector2(4,4),size-box-Vector2(4,4))

func _ready():
	clip_contents = true
	# 挿絵だけを高解像度で描き、編成・風景が変わった時に更新する。
	illustration.size = Vector2i(1600,672)
	illustration.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(illustration)
	illustration.canvas_transform = Transform2D.IDENTITY.scaled(Vector2(4,4))
	illustration.add_child(artwork)
	artwork.draw.connect(func():
		if illustration_state:
			if illustration_state.entity.kind>=7:
				transport_art.portrait(artwork,illustration_state.entity.vehicle)
			else:
				portrait.paint(artwork,Vector2.ZERO,illustration_state))
	add_child(schedule)
	background.show_behind_parent = true
	add_child(background)
	background.draw.connect(draw_land)
	rails.show_behind_parent = true
	add_child(rails)
	rails.draw.connect(draw_tracks)
	# 独立した描画層の透明度だけを変え、停止中にも実時間で明滅させる。
	rails.add_child(loss_layer)
	loss_layer.hide()
	loss_layer.draw.connect(draw_losses)
	loss_layer.visibility_changed.connect(loss_layer.queue_redraw)
	var pulse := create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	pulse.tween_property(loss_layer,"modulate:a",0.0,0.7)
	pulse.tween_property(loss_layer,"modulate:a",1.0,0.7)
	resized.connect(refresh_map)
	refresh_map()

func unit() -> float:
	return minf(size.x/1.15,size.y/1.02)*zoom

func project(point: Vector2) -> Vector2:
	return (Vector2(point.x,-point.y)-center)*unit()+size/2

func refresh_map():
	if not is_node_ready() or unit() <= 0:
		return
	var limit := Vector2(20,15)
	center = center.clamp(HOME-limit,HOME+limit)
	background.position = size/2-center*unit()
	background.scale = Vector2.ONE*unit()
	rails.queue_redraw()
	queue_redraw()

var inlets := preload("res://data_manager.gd").read("res://data/inlets.json")

func draw_land():
	var step := 1
	for x in range(122,150,step):
		background.draw_line(Vector2(x,-90),Vector2(x,90),Color("183044"),-1)
	for y in range(-47,-23,step):
		background.draw_line(Vector2(-180,y),Vector2(180,y),Color("183044"),-1)
	# 小島の三角形分割で座標の桁落ちを避ける。
	for ring in polygons:
		var origin: Vector2 = ring[0]
		background.draw_set_transform(origin,0,Vector2.ONE/1000)
		ring = Transform2D(0,-origin).scaled(Vector2.ONE*1000) * ring
		if ring[0] == ring[-1]:
			ring.resize(ring.size()-1)
		background.draw_colored_polygon(ring,Color("245062"))
		background.draw_polyline(ring,Color("387184"),-1)

	background.draw_set_transform(HOME,0,Vector2.ONE/1000)
	# 簡略海岸線で途切れる水路を航路生成と同じ形で補う。
	for inlet in inlets.values():
		var water := PackedVector2Array()
		for xy in inlet[1]:
			var pos = (Vector2(xy[0],-xy[1])-HOME)*1000
			water.append(pos)
			background.draw_circle(pos,inlet[0]*1000,Color("091524"))
		background.draw_polyline(water,Color("091524"),inlet[0]*2000)

func _gui_input(event):
	if panel_drag:
		if event is InputEventMouseMotion:
			panel_pos = keep_inside(event.position-panel_grab,panel_rect.size)
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			panel_drag = false
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and panel_rect.has_point(event.position):
				if route_id>=0 and event.position.x>panel_rect.end.x-38 and event.position.y<panel_rect.position.y+40:
					route_id = -1
					rails.queue_redraw()
					panel_rect = Rect2()
					return
				panel_drag = true
				panel_grab = event.position-panel_rect.position
				if route_id>=0:
					return
				focus = panel_name
				selected.emit(focus)
				return
			if event.pressed:
				down = event.position
				dragging = true
			elif dragging:
				dragging = false
				if down.distance_to(event.position)<5:
					schedule.hide()
					var hit := pick(event.position)
					focus = hit.name if hit else ""
					if hit:
						if national:
							national.clear_selection()
						route_id = -1
					else:
						select_route(event.position,true)
					rails.queue_redraw()
					selected.emit(focus)
					queue_redraw()
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			var cursor: Vector2 = event.position-size/2
			var anchor := center+cursor/unit()
			zoom = clampf(zoom*(1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8),0.025,64)
			center = anchor-cursor/unit()
			refresh_map()
	elif event is InputEventMouseMotion and dragging:
		center -= event.relative/unit()
		refresh_map()
	elif event is InputEventPanGesture:
		center += event.delta*12/unit()
		refresh_map()
	elif event is InputEventMagnifyGesture:
		zoom = clampf(zoom*event.factor,0.025,64)
		refresh_map()

# 画面上の距離で間隔を揃え、折れ点で点線を再開しない。
func draw_dots(points: PackedVector2Array, color: Color, faint := false, edges := PackedByteArray()):
	if faint:
		color.a *= 0.52
	var gap := 0.0
	var view := Rect2(Vector2.ZERO,size).grow(2)
	var dots := PackedVector2Array()
	for i in range(1,points.size()):
		var a := points[i-1]
		var b := points[i]
		var distance := a.distance_to(b)
		if (not edges.is_empty() and not edges[i-1]) or not Rect2(a,Vector2.ZERO).expand(b).grow(1).intersects(view):
			gap = fposmod(gap-distance,5.0)
			continue
		var direction := a.direction_to(b)
		while gap<distance:
			var p := a+gap*direction
			if view.has_point(p):
				dots.append(p)
				dots.append(p+direction*1.8)
			gap += 5.0
		gap -= distance
	if dots.size():
		rails.draw_multiline(dots,color,0.65 if faint else 1.0,true)

func draw_transport():
	var stops := {}
	var seen := {}
	if visible_modes[8] and marine:
		marine.draw_sites(self)
	for route in shared.routes:
		if not visible_modes[route.kind]:
			continue
		if route.kind!=8:
			var key = route.connection if route.kind==7 else hash(route.poly)
			if seen.has(key):
				continue
			seen[key] = true
		var pts := PackedVector2Array()
		if route.kind==8:
			preload("res://sea_lanes.gd").layout(route,unit())
		for xy in route.get("display",route.poly):
			pts.append(project(xy))
		var color: Color = COLORS[route.kind]
		if route_visible.get(route.kind,true):
			draw_dots(pts,Color("668ba2") if route.get("outline",false) else Color("8899aa") if route.trips.is_empty() else color,route.kind in [7,8],route.get("draw_edges",PackedByteArray()))
		for port in route.get("stops",{}):
			stops[port] = [project(route.stops[port]),route.kind]
		stops[route.from] = [pts[0],route.kind]
		stops[route.to] = [pts[-1],route.kind]
	# 同じ海域に他社の便が重なっても選択航路を追えるようにする。
	if marine and marine.highlighted and visible_modes[8] and route_visible[8]:
		var selected_route = shared.routes[marine.highlighted-1]
		var path := PackedVector2Array()
		for xy in selected_route.display:
			path.append(project(xy))
		rails.draw_polyline(path,Color("49edff66"),3.5,true)
		draw_dots(path,Color.WHITE)
		add_label(selected_route.from,path[0],0)
		add_label(selected_route.to,path[-1],0)
	for name in stops:
		var p: Vector2 = stops[name][0]
		var marker_scale := 0.5 if stops[name][1]==8 else 1.0
		if not Rect2(Vector2.ZERO,size).grow(80).has_point(p) or unit()<66:
			continue
		rails.draw_circle(p,5*marker_scale,Color("091929"),true,-1,true)
		rails.draw_circle(p,3*marker_scale,Color.WHITE,true,-1,true)
		if unit()<115 and name not in ["博多","厳原","福江","鹿児島本港","名瀬","亀徳","与論","西之表","姫島","長崎"]:
			continue
		add_label(name,p)

# 地名・選択中の駅、主要駅、施設、一般駅の順で同じ空き領域を使う。
func add_label(title: String, pos: Vector2, priority := 2):
	if Rect2(Vector2.ZERO,size).has_point(pos):
		label_candidates[priority].append([title,pos])

func draw_labels():
	var font := ThemeDB.fallback_font
	# 日本語の字形と縁取りを一緒に縮小し、重なり判定も表示寸法に合わせる。
	const LABEL_SCALE := 0.75
	var px := 11 if unit()<120 else (12 if unit()<320 else 14)
	rails.draw_set_transform(Vector2.ZERO,0,Vector2.ONE*LABEL_SCALE)
	var frame := Rect2(Vector2.ZERO,size)
	var named := {}
	label_boxes.clear()
	for group in label_candidates:
		for item in group:
			var title: String = item[0]
			if named.has(title):
				continue
			var extent := (font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,px)*LABEL_SCALE).ceil()
			var p: Vector2 = item[1]
			for offset in [Vector2(8,-extent.y/2),Vector2(-8-extent.x,-extent.y/2),Vector2(-extent.x/2,-extent.y-8),Vector2(-extent.x/2,8)]:
				var top: Vector2 = (p+offset).round()
				var box := Rect2(top,extent).grow(4)
				if not frame.encloses(box) or label_boxes.any(func(other):return other.intersects(box)):
					continue
				label_boxes.append(box)
				named[title] = true
				var at := top/LABEL_SCALE+Vector2(0,font.get_ascent(px))
				rails.draw_string_outline(font,at,title,HORIZONTAL_ALIGNMENT_LEFT,-1,px,3,Color("061426"))
				rails.draw_string(font,at,title,HORIZONTAL_ALIGNMENT_LEFT,-1,px,Color.WHITE)
				break
	rails.draw_set_transform(Vector2.ZERO)

func draw_losses():
	if not network:
		return
	loss_layer.draw_set_transform(layout_tracks.offset)
	for piece in layout_tracks.pieces:
		if piece.loss:
			loss_layer.draw_polyline(piece.points,Color("ff514962"),7.0,true)
			loss_layer.draw_polyline(piece.points,Color("ff453a"),3.2,true)

func draw_tracks():
	label_candidates = [[],[],[],[]]
	draw_geometry()
	draw_labels()

func draw_geometry():
	if unit()<=0 or not is_finite(unit()):
		return
	var tr := Transform2D(Vector2(unit(),0),Vector2(0,-unit()),project(Vector2.ZERO))
	var area := Rect2(center*Vector2(1,-1)-size/2/unit(),size/unit())
	if national:
		national.draw_map(tr,area)
	if shared:
		draw_transport()
	# 描画とクリック判定に同じ折れ線を使う。駅間補間用の別データは重ねない。
	var active := route_id if route_id>=0 else highlight
	if network:
		layout_tracks.build(network.lines,tr,size,4.0 if zoom<1 else 5.6)
		loss_layer.queue_redraw()
		rails.draw_set_transform(layout_tracks.offset)
		for bullet in [false,true]:
			for selected in [false,true]:
				for piece in layout_tracks.pieces:
					if layout_tracks.bullets.has(piece.id)==bullet and (piece.id==active)==selected:
						draw_rail(piece,3.6 if selected else (1.7 if zoom<1 else 2.6))
		rails.draw_set_transform(Vector2.ZERO)
	if unit()<120:
		return
	for i in stations:
		if i>=21 and unit()<1450 and i!=32:
			continue
		if zoom < 0.75 and i not in [0,3,4,6,10,15,16,17,18,19,20]:
			continue
		var a = stations[i].xy
		var p := project(Vector2(a[0],a[1]))
		rails.draw_circle(p,6,Color("0b1c30"))
		rails.draw_circle(p,3.5,Color.WHITE)
		add_label(stations[i].name,p,1)

	if not network:
		return
	var major := ["小倉","大分","別府","宮崎","延岡","都城","佐世保","唐津","八代","川内","阿蘇","久留米","日田","中津","枕崎","志布志","人吉","島原","諫早"]
	for pass_id in 2:
		for j in network.lines.size():
			var line = network.lines[j]
			if not area.intersects(line.bounds):
				continue
			for st in line.stations:
				var priority: bool = j==active or st[0] in major
				if priority != (pass_id==0) or (not priority and zoom<1.35):
					continue
				var p := tr*Vector2(st[1],st[2])
				if not Rect2(Vector2.ZERO,size).grow(20).has_point(p):
					continue
				p += layout_tracks.displacement(p,j)
				if not Rect2(Vector2.ZERO,size).has_point(p):
					continue
				rails.draw_circle(p,3 if priority else 2,Color("f8fcff"))
				add_label(st[0],p,0 if j==active else (1 if priority else 3))

# 交差部では細い縁を付けて、同色でも手前の線をたどれるようにする。
func draw_rail(piece: Dictionary,width: float):
	rails.draw_polyline(piece.points,Color("0a2032"),width+1.65,true)
	rails.draw_polyline(piece.points,network.lines[piece.id].color,width,true)

# 重なる線は最短距離を優先し、同じ場所の再クリックで切り替える。
func select_route(at: Vector2, check_transport := false):
	var distances := {}
	var local := at-layout_tracks.offset
	for piece in layout_tracks.pieces:
		if not piece.bounds.has_point(local):
			continue
		var points: PackedVector2Array = piece.points
		for i in range(1,points.size()):
			var d := local.distance_squared_to(Geometry2D.get_closest_point_to_segment(local,points[i-1],points[i]))
			if d<=49 and d<distances.get(piece.id,INF):
				distances[piece.id] = d
	if check_transport:
		var matches = schedule.candidates(at)
		if matches and (distances.is_empty() or matches[0].distance**2 < distances.values().min()):
			national.clear_selection()
			route_id = -1
			candidates.clear()
			schedule.open(matches)
			return
	if distances.is_empty():
		route_id = -1
		candidates.clear()
		if national:
			national.pick(at)
		return
	if national:
		national.clear_selection()
	if route_id>=0 and at.distance_to(route_click)<2 and candidates.size()==distances.size() and candidates.all(func(id): return distances.has(id)):
		route_id = candidates[(candidates.find(route_id)+1)%candidates.size()]
	else:
		candidates = distances.keys()
		candidates.sort_custom(func(a,b): return distances[a]<distances[b])
		route_id = candidates[0]
	route_click = at
	var best := INF
	for st in network.lines[route_id].stations:
		var d := project(Vector2(st[1],st[2])).distance_squared_to(at)
		if d<best:
			best = d
			nearby = st[0]

func route_popup():
	var route = network.lines[route_id]
	var rows := [
		["事業者",route.operator],["区分",route.category],
		["収録駅数","%d 駅・停留場" % route.stations.size()],
		["クリック地点の最寄り",nearby],["参考車両",route.example],
		["公表時刻","一部収録" if route.timed else "未収録（模擬のみ）"]]
	var count: int = route.accounts.size()
	var footer := 268 + (22*(count+1) if count else 0) + (22 if count and route.finance_note else 0)
	var box := Vector2(374,footer+17)
	var origin := Vector2(size.x-box.x-14,14) if panel_pos.x<0 else keep_inside(panel_pos,box)
	panel_rect = Rect2(origin,box)
	panel_name = ""
	var font := ThemeDB.fallback_font
	draw_rect(panel_rect,Color("071827fa"))
	draw_rect(panel_rect,route.color,false,1.5)
	draw_rect(Rect2(origin+Vector2(15,15),Vector2(5,22)),route.color)
	draw_string(font,origin+Vector2(30,33),route.title,HORIZONTAL_ALIGNMENT_LEFT,296,20,route.color)
	for sign_y in [-1,1]:
		draw_line(origin+Vector2(346,24-6*sign_y),origin+Vector2(358,24+6*sign_y),Color.WHITE,1.6,true)
	for i in rows.size():
		var pos := origin+Vector2(16,67+i*26)
		draw_string(font,pos,rows[i][0],HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("9bb7cc"))
		draw_string(font,pos+Vector2(150,0),rows[i][1],HORIZONTAL_ALIGNMENT_LEFT,-1,15)
	draw_line(origin+Vector2(16,212),origin+Vector2(358,212),Color("345165"))
	var muted := Color("9bb7cc")
	var heading := "JR九州　%d年度 線区別収支（百万円）" % route.year if count or route.finance_note else "路線別収支"
	draw_string(font,origin+Vector2(16,234),heading,HORIZONTAL_ALIGNMENT_LEFT,-1,15)
	if count:
		var table := [["公表区間","営業収益","営業費","営業損益"]]
		table.append_array(route.accounts)
		for i in table.size():
			var y := 256+i*22
			draw_string(font,origin+Vector2(16,y),table[i][0],HORIZONTAL_ALIGNMENT_LEFT,132,14,muted if not i else Color.WHITE)
			for j in range(1,4):
				var value = table[i][j]
				var red: bool = i>0 and j==3 and value<0
				var label := str(value) if not i else ("▲%d" % absf(value) if red else "%d" % value)
				draw_string(font,origin+Vector2(146+70*(j-1),y),label,HORIZONTAL_ALIGNMENT_RIGHT,70,14,Color("ff8479") if red else (muted if not i else Color.WHITE))
	if not count or route.finance_note:
		var status: String = route.finance_note if route.finance_note else "データ未収録（黒字・赤字は不明）"
		draw_string(font,origin+Vector2(16,footer-20),status,HORIZONTAL_ALIGNMENT_LEFT,-1,14,muted)
	var note := "2022年度の路線データ　／　国土数値情報（加工）"
	if candidates.size()>1:
		note = "%d / %d　同じ地点を再クリックで路線切替" % [candidates.find(route_id)+1,candidates.size()]
	draw_string(font,origin+Vector2(16,footer),note,HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color("b3cddd"))

func pick(at: Vector2) -> Dictionary:
	var best := 11.0
	var result := {}
	for hit in hits:
		for car in hit.cars:
			var d := at.distance_to(car)
			if d < best or (d==best and hit.name==focus):
				best = d
				result = hit
	return result

# 編成中心から線形上を前後にたどる。始終端では接線方向へ延長する。
func along(state: Dictionary, distance: float) -> Vector2:
	var shape: PackedVector2Array = state.entity.shape
	var p := project(state.point)
	var step := 1 if distance >= 0 else -1
	var index: int = state.segment + int(step > 0)
	var left := absf(distance)
	while index >= 0 and index < shape.size():
		var q := project(shape[index])
		var length := p.distance_to(q)
		if length > left:
			return p.move_toward(q,left)
		left -= length
		p = q
		index += step
	return p + project(shape[index-2*step]).direction_to(p)*left

# 上面から見えるよう、側面の帯を屋根の縁に寄せた模式図。
func paint_reference(spec: Dictionary, cab: bool, active: bool):
	var style: String = spec.get("style","bullet" if spec.nose>=0.39 else "local")
	var body := Color(spec.body)
	var stripe := Color(spec.stripe)
	var accent := Color(spec.get("accent",spec.stripe))
	var glass := Color("102738")
	var dual: bool = spec.cars==1
	var taper := clampf(spec.nose*16,1.25,11.2) if cab else 0.45
	var w := 4.2 if style=="needle" else 4.9
	var rear := taper if dual else 0.45
	# 両端を同一の楕円弧から生成し、連結面だけは小さな丸みにする。
	var hull := PackedVector2Array()
	for end in [1,-1]:
		var radius := taper if end==1 else rear
		var inset := minf(w,radius*0.95)
		for side in [-1,1]:
			for j in 6:
				var theta := PI*0.5*(j if side==-1 else 5-j)/5
				var pt := Vector2(end*(9-radius+radius*sin(theta)),end*side*(w-inset+inset*cos(theta)))
				if hull.is_empty() or not hull[-1].is_equal_approx(pt):
					hull.append(pt)
	hull.append(hull[0])
	draw_polyline(hull,Color("ffcf67") if active else Color("071722"),2.1,true)
	draw_colored_polygon(hull,body)
	for side in [-1,1]:
		var y: float = side*(w-1.05)
		draw_line(Vector2(-9+rear,y),Vector2(9-taper,y),stripe,1.95,true)
		draw_line(Vector2(-9+rear,y-side*1.2),Vector2(9-taper,y-side*1.2),accent,0.65,true)
	var pattern: String = spec.get("pattern","")
	for side in [-1,1]:
		if pattern=="doors":
			for x in [-6,0,6]:
				draw_rect(Rect2(x-1,side*3.6-1.1,2,2.2),stripe)
		if pattern in ["flowers","sunset","river","chevron","citrus"]:
			draw_line(Vector2(-8,side*4.6),Vector2(8,side*4.6),accent,1.1,true)
		if pattern=="wood":
			for x in range(-7,8,2):
				draw_line(Vector2(x,side*2),Vector2(x,side*4),Color("91562e"),0.8)
	if style=="cable" or (style=="trolley" and not cab):
		for x in [-5,-2,1,4]:
			draw_rect(Rect2(x,-3,2,6),glass)
			draw_rect(Rect2(x,-3,0.6,6),Color("a3d5eb"))
	else:
		var unit := -2.5 if not cab or taper<4 else -7.4
		draw_rect(Rect2(unit,-1.9,4.8,3.8),body.darkened(0.24))
		for i in 3:
			draw_rect(Rect2(unit+0.8+i*1.3,-1.6,0.55,3.2),Color("d2dce2"))
		if style=="tram" or (not cab and style=="metro"):
			var x := -4.5 if style=="metro" else 3.6
			draw_polyline(PackedVector2Array([Vector2(x-1.6,0),Vector2(x,-2.3),Vector2(x+1.6,0),Vector2(x,2.3),Vector2(x-1.6,0)]),glass,0.75,true)
			draw_line(Vector2(x,-3.3),Vector2(x,3.3),glass,0.7,true)
	if cab:
		if not dual and style in ["needle","bullet","express"]:
			var x := 9.0-taper
			var depth := minf(taper*0.48,3.6)
			var glass_shape := PackedVector2Array()
			for j in 9:
				var f := (j-4)/4.0
				glass_shape.append(Vector2(x+depth*(1-f*f*0.55),f*2.75))
			glass_shape.append(Vector2(x-0.55,2.45))
			glass_shape.append(Vector2(x-0.55,-2.45))
			draw_colored_polygon(glass_shape,glass)
			draw_line(Vector2(x,-1.9),Vector2(x+depth*0.72,-1.2),Color("7393a5"),0.7,true)
		else:
			for end in ([1,-1] if dual else [1]):
				draw_rect(Rect2(end*6.8-1,-3,2,6),glass)
				draw_rect(Rect2(end*8.2-0.4,-2.4,0.8,4.8),accent)
				draw_line(Vector2(end*5.8,0),Vector2(end*7.8,0),body,0.5,true)

func paint_car(pos: Vector2, angle: float, pitch: float, spec: Dictionary, cab: bool, active: bool):
	draw_set_transform(pos,angle,Vector2(pitch/20,pitch/20 if spec.cars==1 else pitch/16))
	var pattern: String = spec.get("pattern","")
	if spec.get("style","")=="yusuge" or pattern=="harbour":
		var wine := Color("19426b" if pattern=="harbour" else "842735")
		var trim := Color(spec.stripe)
		draw_rect(Rect2(-9,-5,18,10),Color("ffcf67") if active else Color("071722"))
		if cab:
			draw_rect(Rect2(-8,-4,9,8),wine)
			draw_rect(Rect2(-2,-3,10,6),wine.lightened(0.16))
			draw_rect(Rect2(-3,-3.5,1.6,7),Color("172633"))
			for x in [5,7]:
				draw_rect(Rect2(x,-2.8,0.8,5.6),trim)
			draw_circle(Vector2(-1,0),1,Color.WHITE)
		else:
			draw_rect(Rect2(-8.6,-4.3,17.2,8.6),Color(spec.body))
			draw_rect(Rect2(-8,-2.6,16,5.2),Color("8fa7bc"))
			for side in [-1,1]:
				draw_line(Vector2(-8,side*3.5),Vector2(8,side*3.5),trim,1)
		draw_set_transform(Vector2.ZERO)
		return
	if pattern=="split":
		draw_rect(Rect2(-10,-6,20,12),Color("ffd164") if active else Color("647480"))
		draw_rect(Rect2(-9,-5,18,5),Color(spec.body))
		draw_rect(Rect2(-9,0,18,5),Color(spec.stripe))
		if cab:
			draw_rect(Rect2(5,-4,2,8),Color("46637b"))
		draw_set_transform(Vector2.ZERO)
		return
	paint_reference(spec,cab,active)
	draw_set_transform(Vector2.ZERO)

func popup(hit: Dictionary):
	var e = hit.state.entity
	var v = e.vehicle
	var lines := PackedStringArray([e.name+"　"+(e.model+" "+str(int(v.cars))+"両" if e.kind==4 else e.model),e.info,hit.state.status,v.spec])
	if v.get("id","")=="island":
		lines[0] = e.name
	else:
		lines.append_array(v.extra.split("\n"))
	if e.kind>=6:
		lines.append(e.source+"  /  位置は推定")
	else:
		lines.append("模擬運行  /  公表時刻なし" if e.kind==4 else "位置は推定  /  2022年計画・実績未確認")
	var box := Vector2(424,lines.size()*23+204)
	var origin := Vector2(size.x-box.x-14,14) if panel_pos.x < 0 else keep_inside(panel_pos,box)
	panel_rect = Rect2(origin,box)
	panel_name = hit.name
	draw_rect(Rect2(origin,box),Color("071827f9"))
	draw_rect(Rect2(origin,box),COLORS[e.kind],false,1.5)
	for y in [14,19,24]:
		draw_line(origin+Vector2(box.x-30,y),origin+Vector2(box.x-14,y),Color("94b5cc"),2)
	var key := [v,"" if e.kind>=7 else portrait.scenery(hit.state),portrait.night]
	if illustration_key!=key:
		illustration_state = hit.state
		illustration_key = key
		artwork.queue_redraw()
		illustration.render_target_update_mode = SubViewport.UPDATE_ONCE
	draw_texture_rect(illustration.get_texture(),Rect2(origin+Vector2(12,38),Vector2(400,168)),false)
	for i in lines.size():
		draw_string(ThemeDB.fallback_font,origin+Vector2(15,27+i*23+(180 if i else 0)),lines[i],HORIZONTAL_ALIGNMENT_LEFT,-1,18 if i==0 else 15,COLORS[e.kind] if i==0 else Color.WHITE)

func _draw():
	hits.clear()
	if network and unit()>0:
		# 停止中のズームでも線路と列車に同じ座標変換を使う。
		var tr := Transform2D(Vector2(unit(),0),Vector2(0,-unit()),project(Vector2.ZERO))
		layout_tracks.build(network.lines,tr,size,4.0 if zoom<1 else 5.6)
	var pitch := clampf(11+log(zoom)*5,8,30)*0.6
	var pinned := {}
	var all_states := states+extra_states
	if national and shared and national.enabled:
		var area := Rect2(center*Vector2(1,-1)-size/2/unit(),size/unit())
		all_states.append_array(national.runs.active(national.seconds,area))
	var cells := {}
	for state in all_states:
		var p := project(state.point)
		if state.entity.kind==8 and shared and route_visible[8]:
			var sea_route = shared.routes[state.entity.sea_index]
			preload("res://sea_lanes.gd").layout(sea_route,unit())
			p = project(preload("res://sea_lanes.gd").marker(sea_route,state))
		if not Rect2(Vector2.ZERO,size).has_point(p):
			continue
		var e = state.entity
		var external: bool = e.has("national")
		if unit()<120 and e.name!=focus and e.kind<7:
			var cell := Vector2i((p/19).floor())
			if cells.has(cell):
				continue
			cells[cell] = true
		if e.kind>=7:
			if unit()<100 and e.name!=focus:
				var slot := Vector3i(floori(p.x/17),floori(p.y/17),e.kind)
				if cells.has(slot):
					continue
				cells[slot] = true
			var heading := along(state,-1).angle_to_point(along(state,1))
			if e.kind==7:
				var leg = e.legs[0]
				var t: float = state.fraction
				var ahead := preload("res://route_manager.gd").position(leg,minf(1,t+0.01))
				var behind := preload("res://route_manager.gd").position(leg,maxf(0,t-0.01))
				heading = project(behind).angle_to_point(project(ahead))
			transport_art.marker(self,p,heading,e.vehicle,focus==e.name,COLORS[e.kind],unit()<100)
			var hit := {"pixel":p,"name":e.name,"cars":[p],"state":state}
			hits.append(hit)
			if focus==e.name:
				pinned = hit
			continue
		if zoom<TRAIN_DETAIL_ZOOM:
			var radius := 1.5 if unit()<100 else 2.0
			if focus==e.name:
				draw_circle(p,radius+1.75,Color.WHITE,true,-1,true)
			draw_circle(p,radius+0.65,Color("071929"),true,-1,true)
			var color: Color = Color(e.vehicle.stripe).lightened(0.25) if e.kind==4 else COLORS[e.kind]
			draw_circle(p,radius,color,true,-1,true)
			if e.kind==4 and show_sim_dots:
				draw_circle(p+Vector2(0,-radius-1),0.85,Color("ffa746"),true,-1,true)
			var compact := {"pixel":p,"name":e.name,"cars":[p],"state":state}
			hits.append(compact)
			if focus==e.name:
				pinned = compact
			continue
		var count := int(e.vehicle.cars)
		var cars := PackedVector2Array()
		if external:
			var sign_dir := -1 if state.reverse else 1
			var front := along(state,sign_dir*count*pitch/2)
			for i in count:
				var rear := along(state,sign_dir*(count*0.5-i-1)*pitch)
				var middle := along(state,sign_dir*(count*0.5-i-0.5)*pitch)
				cars.append(middle)
				paint_car(middle,rear.angle_to_point(front)+(PI if count>1 and i==count-1 else 0.0),pitch,e.vehicle,i==0 or i==count-1,focus==e.name)
				front = rear
			if show_sim_dots:
				draw_circle(p+Vector2(0,-7),2.4,Color("ffad42"))
			var sample := {"pixel":p,"name":e.name,"cars":cars,"state":state}
			hits.append(sample)
			if focus==e.name:
				pinned = sample
			continue
		var allowed := layout_tracks.train_group(e)
		p = layout_tracks.on_track(p,allowed)
		var b := layout_tracks.on_track(along(state,count*pitch/2),allowed)
		for i in count:
			var d := (float(count)/2-i-0.5)*pitch
			var a := layout_tracks.on_track(along(state,d-pitch/2),allowed)
			# カーブの弦の中点ではなく、各車の中心そのものを線路上から取る。
			var pos := p if d==0 else layout_tracks.on_track(along(state,d),allowed)
			var angle := a.angle_to_point(b) + (PI if count>1 and i==count-1 else 0.0)
			b = a
			var spec = Livery.car(e.vehicle,i)
			paint_car(pos,angle,pitch,spec,i==0 or (i==count-1 and not e.vehicle.has("engine")),focus==e.name)
			cars.append(pos)
		if e.kind==4 and show_sim_dots:
			draw_circle(p+Vector2(0,-7),2.9,Color("081724"))
			draw_circle(p+Vector2(0,-7),1.9,Color("ffad42"))
		var hit := {"pixel":p,"name":e.name,"cars":cars,"state":state}
		hits.append(hit)
		if focus==e.name:
			pinned = hit
	if focus.begins_with("模擬・") and not pinned:
		focus = ""
	if national and national.info.visible:
		panel_rect = Rect2()
		return
	if route_id>=0:
		schedule.hide()
		route_popup()
		return
	if pinned:
		schedule.hide()
		popup(pinned)
		return
	panel_name = ""
	panel_rect = Rect2()
	panel_drag = false
