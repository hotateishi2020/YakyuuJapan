extends PanelContainer

var choice := OptionButton.new()
var table := Tree.new()
var caption := Label.new()
var footer := Label.new()
var groups := []
var world
var moving := false
var grab := Vector2.ZERO
var placed := false
var kind := 0
var frame := StyleBoxFlat.new()
var row_count := 0

func _ready():
	world = get_parent()
	frame.bg_color = Color("071827fc")
	frame.set_border_width_all(1)
	frame.set_corner_radius_all(6)
	frame.set_content_margin_all(10)
	add_theme_stylebox_override("panel",frame)
	choice.add_theme_color_override("font_disabled_color",Color.WHITE)
	hide()
	var column := VBoxContainer.new()
	add_child(column)
	var bar := HBoxContainer.new()
	column.add_child(bar)
	caption.size_flags_horizontal = SIZE_EXPAND_FILL
	caption.mouse_filter = MOUSE_FILTER_STOP
	caption.gui_input.connect(drag_header)
	caption.mouse_default_cursor_shape = CURSOR_MOVE
	bar.add_child(caption)
	var close := Button.new()
	close.text = "  ×  "
	close.pressed.connect(hide)
	bar.add_child(close)
	choice.fit_to_longest_item = false
	choice.item_selected.connect(fill)
	column.add_child(choice)
	table.columns = 5
	table.hide_root = true
	table.column_titles_visible = true
	table.size_flags_vertical = SIZE_EXPAND_FILL
	for i in 5:
		table.set_column_title(i,["出発地","出発","到着地","到着","便名・船名等"][i])
		table.set_column_expand_ratio(i,[23,14,23,17,27][i])
	column.add_child(table)
	footer.add_theme_font_size_override("font_size",14)
	column.add_child(footer)
	world.resized.connect(fit)

func fit():
	size = Vector2(650,155+min(9,max(1,row_count))*31).min(world.size-Vector2(28,28))
	position = world.keep_inside(position if placed else Vector2(world.size.x-size.x-14,14),size)

func drag_header(event):
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		moving = event.pressed
		grab = event.position
	elif moving and event is InputEventMouseMotion:
		placed = true
		position = world.keep_inside(position+event.position-grab,size)

# 描画と同じ折れ線をクリック時だけ検査。上下便や他社便は両端の港・空港でまとめる。
func candidates(at: Vector2) -> Array:
	var found := {}
	if not world.shared:
		return []
	var point: Vector2 = (at-world.size/2)/world.unit()+world.center
	point.y *= -1
	var tolerance: float = 5.0/world.unit()
	for route in world.shared.routes:
		if route.kind not in [7,8] or not world.visible_modes[route.kind] or not world.route_visible[route.kind]:
			continue
		if route.kind==8:
			preload("res://sea_lanes.gd").layout(route,world.unit())
		var line = route.get("display",route.poly)
		if not route.get("display_bounds",route.bounds).grow(tolerance).has_point(point):
			continue
		var key = route.connection
		var best := INF
		for i in range(1,line.size()):
			var a = line[i-1]
			var b = line[i]
			if Rect2(a,Vector2.ZERO).expand(b).grow(tolerance).has_point(point):
				best = minf(best,point.distance_to(Geometry2D.get_closest_point_to_segment(point,a,b)))
		if best<=tolerance:
			var group = found.get_or_add(key,{"route":route,"distance":INF})
			group.distance = minf(group.distance,best*world.unit())
	var result = found.values()
	result.sort_custom(func(a,b):return a.distance<b.distance)
	return result

func open(matches):
	groups = matches
	choice.clear()
	for group in groups:
		var r = group.route
		choice.add_item(("空路　" if r.kind==7 else "航路　")+r.from+" 〜 "+r.to)
	choice.disabled = groups.size()==1
	choice.select(0)
	fill(0)
	show()

func fill(index):
	var route = groups[index].route
	kind = route.kind
	var rows := []
	var missing := false
	for r in world.shared.routes:
		if r.kind!=kind or r.connection!=route.connection:
			continue
		missing = missing or r.get("outline",false)
		for trip in r.trips:
			rows.append(trip)
	rows.sort_custom(func(a,b):return a.legs[0].start<b.legs[0].start)
	caption.text = "  発着時刻表　%s 発  /  JST　%d便" % [world.shared.data.date,rows.size()]
	caption.add_theme_color_override("font_color",world.COLORS[kind])
	frame.border_color = world.COLORS[kind]
	row_count = rows.size()
	table.clear()
	var root := table.create_item()
	for trip in rows:
		var item := table.create_item(root)
		var values = [trip.origin,world.shared.stamp(trip.legs[0].start),trip.destination,
			world.shared.stamp(trip.legs[-1].end)+("頃" if trip.approx else ""),trip.name if kind==7 else trip.model]
		for i in 5:
			item.set_text(i,values[i])
			item.set_tooltip_text(i," ")
			if i in [1,3]:
				item.set_custom_color(i,world.COLORS[kind])
	footer.text = "  出発順・参考ダイヤ　／　頃は到着見込み" + ("　／　一部時刻未収録" if missing else "")
	if rows.is_empty():
		footer.text = "  時刻表未収録" if missing else "  基準日の運航なし"
	fit()
	if root.get_first_child():
		table.scroll_to_item(root.get_first_child())
