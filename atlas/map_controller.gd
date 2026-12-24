extends Control
signal selected(name: String)
const COLORS = [Color("50e5c1"),Color("ffc56c"),Color("ee9fcf")]
var zoom := 1.0
var center := Vector2.ZERO
var background := Node2D.new()
var polygons := []
var states := []
var hits := []
var focus := ""
var down := Vector2.ZERO
var dragging := false

func _ready():
	clip_contents = true
	background.show_behind_parent = true
	add_child(background)
	background.draw.connect(draw_land)
	resized.connect(refresh_map)
	refresh_map()

func unit() -> float:
	return minf(size.x/360,size.y/180)*zoom

func project(point: Vector2) -> Vector2:
	return (Vector2(point.x,-point.y)-center)*unit()+size/2

func refresh_map():
	var limit := (Vector2(180,90)-size/(2*unit())).max(Vector2.ZERO)
	center = center.clamp(-limit,limit)
	background.position = size/2-center*unit()
	background.scale = Vector2.ONE*unit()
	background.queue_redraw()
	queue_redraw()

func draw_land():
	var step := 30 if zoom < 3 else 5
	for x in range(-180,181,step):
		background.draw_line(Vector2(x,-90),Vector2(x,90),Color("183044"),-1)
	for y in range(-90,91,step):
		background.draw_line(Vector2(-180,y),Vector2(180,y),Color("183044"),-1)
	for ring in polygons:
		background.draw_colored_polygon(ring,Color("245062"))
		background.draw_polyline(ring,Color("387184"),-1)

func _gui_input(event):
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				down = event.position
				dragging = true
			elif dragging:
				dragging = false
				if down.distance_to(event.position)<5:
					var best := 16.0
					focus = ""
					for hit in hits:
						var d: float = event.position.distance_to(hit.pixel)
						if d < best:
							best = d
							focus = hit.name
					selected.emit(focus)
					queue_redraw()
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			var cursor: Vector2 = event.position-size/2
			var anchor := center+cursor/unit()
			zoom = clampf(zoom*(1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8),1,64)
			center = anchor-cursor/unit()
			refresh_map()
	elif event is InputEventMouseMotion and dragging:
		center -= event.relative/unit()
		refresh_map()
	elif event is InputEventPanGesture:
		center += event.delta*12/unit()
		refresh_map()
	elif event is InputEventMagnifyGesture:
		zoom = clampf(zoom*event.factor,1,64)
		refresh_map()

func _draw():
	hits.clear()
	var cells := {}
	for state in states:
		var p := project(state.point)
		if not Rect2(Vector2.ZERO,size).has_point(p):
			continue
		var cell := Vector2i(p/15)
		var e: Dictionary = state.entity
		var chosen: bool = focus == e.name
		if cells.has(cell) and not chosen:
			continue
		cells[cell] = true
		hits.append({"pixel":p,"name":e.name})
		var color: Color = COLORS[int(e.kind)]
		draw_circle(p,10,Color("081925"),true,-1,true)
		if chosen:
			draw_circle(p,14,Color.WHITE,false,2,true)
		match int(e.kind):
			0:
				draw_rect(Rect2(p-Vector2(6,5),Vector2(12,10)),color)
				draw_line(p-Vector2(4,1),p+Vector2(4,-1),Color("143143"),3)
			1:
				draw_colored_polygon(PackedVector2Array([p+Vector2(-7,-3),p+Vector2(7,-7),p+Vector2(3,7),p]),color)
			2:
				draw_circle(p-Vector2(0,3),3,color)
				draw_line(p+Vector2(-5,4),p+Vector2(5,4),color,5)
		if zoom >= 2 or chosen:
			draw_string(ThemeDB.fallback_font,p+Vector2(15,5),e.name,HORIZONTAL_ALIGNMENT_LEFT,-1,15,Color.WHITE)
