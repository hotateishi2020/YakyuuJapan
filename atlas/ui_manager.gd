extends Control
const Data = preload("res://data_manager.gd")
const World = preload("res://map_controller.gd")
var clock = preload("res://simulation_clock.gd").new()
var world := World.new()
var national := preload("res://national.gd").new()
var marine := preload("res://marine.gd").new()
var mobility := HBoxContainer.new()
var modes := HBoxContainer.new()
var route_boxes := {}
var regional := OptionButton.new()
var simulated_japan := CheckBox.new()
var network := preload("res://rail_network.gd").new()
var loss_box := CheckBox.new()
var dot_box := CheckBox.new()
var line_list := OptionButton.new()
var manager
var journeys := preload("res://journey_manager.gd").new()
var transport := preload("res://transport.gd").new()
var corridors := OptionButton.new()
var corridor_groups := [[]]
var departure_rows := []
var departures := OptionButton.new()
var local_button: Button
var program := OptionButton.new()
var base_program := {}
var journey_buttons := HBoxContainer.new()
var filters := []
var credit := Label.new()
var dial := preload("res://dial.gd").new()
var loop_box := CheckBox.new()
var stamp := Label.new()
var details := Label.new()
var slider := HSlider.new()
var speed := OptionButton.new()
var rates := [0, 20, 40, 50, 60, 80] + range(100, 2001, 100)
var resume_rate := int(clock.rate)
var zero_pause := false
var elapsed := 0.0
var direction := 1

func bar(parent):
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation",8)
	parent.add_child(row)
	return row

func label_at(row, node, value, font_size):
	node.text = value
	node.add_theme_font_size_override("font_size",font_size)
	row.add_child(node)

func button(row, value, action):
	var b := Button.new()
	b.text = "  "+value+"  "
	b.pressed.connect(action)
	row.add_child(b)
	return b

func _ready():
	var demo := Data.saga()
	if demo.is_empty():
		label_at(self,Label.new(),"時刻表を読み込めません。SQLite と data/saga.db を確認してください。",18)
		set_process(false)
		return
	world.network = network
	for key in demo.connections:
		var path := PackedVector2Array()
		for xy in demo.connections[key]:
			path.append(Vector2(xy[0],xy[1]))
		world.connections[key] = path
	world.stations = demo.stations
	for train in network.scheduled(demo.entities):
		demo.entities.append(train)
		demo.earliest = mini(demo.earliest,train.legs.front().start)
		demo.duration = maxi(demo.duration,train.legs.back().end)
	for xy in demo.track:
		world.track.append(Vector2(xy[0],xy[1]))
	manager = preload("res://entity_manager.gd").new(demo.entities)
	clock.epoch = Time.get_unix_time_from_datetime_string("2022-09-22T21:00:00")
	var column := VBoxContainer.new()
	add_child(column)
	column.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	column.add_theme_constant_override("separation",10)
	var top = bar(column)
	button(top,"全国",open_national)
	button(top,"路線検索",func():
		marine.hide()
		national.drawer.visible = not national.drawer.visible
		if national.drawer.visible:
			national.search.grab_focus())
	top.add_child(dial)
	label_at(top,stamp,"",19)
	for k in [0,1,2,3,5]:
		var b := CheckButton.new()
		b.text = ["在来線特急","西九州新幹線","九州新幹線","普通列車","","山陽新幹線"][k]
		b.button_pressed = true
		b.add_theme_color_override("font_color",World.COLORS[k])
		b.add_theme_color_override("font_pressed_color",World.COLORS[k])
		b.toggled.connect(func(on):
			base_program.manager.enabled[k] = on
			update_view())
		filters.append(b)
		top.add_child(b)
	top.add_child(journey_buttons)
	world.national = national
	world.shared = transport
	world.visible_modes = transport.plan.manager.enabled
	for xy in demo.local:
		world.local_track.append(Vector2(xy[0],xy[1]))
	world.size_flags_vertical = SIZE_EXPAND_FILL
	var nav = bar(column)
	for key in national.REGIONS:
		regional.add_item(key)
	regional.custom_minimum_size.x = 96
	regional.fit_to_longest_item = false
	regional.text = "地方選択"
	regional.item_selected.connect(func(i):
		national.region_view(national.REGIONS.keys()[i])
		regional.select(-1)
		regional.text = "地方選択")
	nav.add_child(regional)
	button(nav,"九州全線",func():
		line_list.select(0)
		national.region_view("九州"))
	for key in World.AREAS:
		button(nav,key,func():
			line_list.select(0)
			national.clear_selection()
			world.show_prefecture(key))
	line_list.add_item("九州の路線（%d）" % network.lines.size())
	for line in network.lines:
		line_list.add_item(("時刻あり　" if line.timed else "模擬のみ　")+line.name)
	line_list.item_selected.connect(func(i):
		national.clear_selection()
		world.show_line(i-1))
	line_list.fit_to_longest_item = false
	line_list.custom_minimum_size.x = 204
	line_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nav.add_child(line_list)
	corridors.add_item("航路・バス路線を選択")
	var lookup := {}
	for i in transport.routes.size():
		var route = transport.routes[i]
		var key = route.get("connection",i)
		if not lookup.has(key):
			lookup[key] = corridor_groups.size()
			corridor_groups.append([])
		route.menu_index = lookup[key]
		corridor_groups[route.menu_index].append(i)
	for group in corridor_groups.slice(1):
		var route = transport.routes[group[0]]
		var title = route.title if group.size()==1 else route.from+" ⇄ "+route.to
		if group.all(func(i):return transport.routes[i].trips.is_empty()):
			title = ("時刻未収録　" if route.get("outline",false) else "運航なし　")+title
		corridors.add_item(title)
	for menu in [corridors,departures]:
		menu.fit_to_longest_item = false
		menu.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		menu.custom_minimum_size.x = 265 if menu==corridors else 220
	corridors.item_selected.connect(choose_corridor)
	mobility.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(mobility)
	mobility.add_child(modes)
	for k in [7,8,9]:
		var toggle := CheckButton.new()
		toggle.text = ["飛行機","船","バス"][k-7]
		toggle.button_pressed = true
		toggle.add_theme_color_override("font_color",World.COLORS[k])
		toggle.add_theme_color_override("font_pressed_color",World.COLORS[k])
		toggle.toggled.connect(func(on):
			if not on and world.schedule.kind==k:
				world.schedule.hide()
			transport.plan.manager.enabled[k] = on
			world.refresh_map()
			update_view())
		modes.add_child(toggle)
	for kind in [7,8]:
		var box := CheckBox.new()
		box.text = "空路" if kind==7 else "航路"
		box.tooltip_text = "飛行機の経路線だけを表示・非表示" if kind==7 else "船の経路線だけを表示・非表示"
		box.button_pressed = world.route_visible[kind]
		box.add_theme_color_override("font_pressed_color",World.COLORS[kind])
		box.toggled.connect(func(on):
			if not on and world.schedule.kind==kind:
				world.schedule.hide()
			world.route_visible[kind] = on
			world.rails.queue_redraw())
		route_boxes[kind] = box
		mobility.add_child(box)
	simulated_japan.text = "九州外の模擬列車"
	simulated_japan.button_pressed = true
	simulated_japan.toggled.connect(func(on):
		national.enabled = on
		update_view())
	mobility.add_child(simulated_japan)
	button(mobility,"御船印・船",marine.toggle)
	mobility.add_child(corridors)
	departures.item_selected.connect(jump_trip)
	mobility.add_child(departures)
	departures.hide()
	dot_box.text = "橙の点"
	dot_box.tooltip_text = "模擬列車に付くオレンジ色の点だけを表示・非表示"
	dot_box.button_pressed = world.show_sim_dots
	dot_box.toggled.connect(func(on):
		world.show_sim_dots = on
		world.queue_redraw())
	nav.add_child(dot_box)
	loss_box.text = "赤字区間を点滅"
	loss_box.tooltip_text = "全国の収録済み赤字区間。未収録区間の黒字・赤字は不明です。"
	loss_box.toggled.connect(func(on):
		world.loss_layer.visible = on
		national.pulse.visible = on)
	nav.add_child(loss_box)
	column.add_child(world)
	world.add_child(national)
	world.add_child(marine)
	marine.setup(self)
	world.polygons = national.land
	world.background.queue_redraw()
	world.overview.call_deferred()
	world.selected.connect(func(_name): update_view())
	label_at(bar(column),details,"",16)
	details.clip_text = true
	details.size_flags_horizontal = SIZE_EXPAND_FILL
	details.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	clock.earliest = demo.earliest
	slider.min_value = clock.earliest
	clock.duration = demo.duration
	slider.max_value = clock.duration
	slider.value_changed.connect(func(v):
		clock.offset = v
		play(0))
	column.add_child(slider)
	local_button = button(top,"長崎本線",func():
		line_list.select(0)
		national.clear_selection()
		world.local_view())
	base_program = {"manager":manager,"first":clock.earliest,"last":clock.duration,"epoch":clock.epoch,"offset":clock.offset}
	var controls = bar(column)
	program.add_item("総合再生")
	for plan in journeys.catalog:
		program.add_item(plan.menu)
	program.add_item("総合再生・深夜便含む")
	program.tooltip_text = "総合再生の時間範囲と観光・寝台列車の専用ダイヤを選択"
	program.item_selected.connect(switch_program)
	controls.add_child(program)
	button(controls,"先頭",func():
		clock.offset = clock.earliest
		play(1))
	button(controls,"◀ 逆再生",func(): play(-1))
	button(controls,"停止",func(): play(0))
	button(controls,"再生 ▶",func(): play(1))
	button(controls,"早送り",fast_forward)
	for rate in rates:
		speed.add_item(str(rate)+" ×")
	speed.select(rates.find(resume_rate))
	speed.item_selected.connect(func(index):
		if rates[index] == 0:
			play(0)
			zero_pause = true
		elif clock.rate or zero_pause:
			play(direction))
	controls.add_child(speed)
	loop_box.text = "ループ再生"
	loop_box.toggled.connect(func(on): clock.looping = on)
	controls.add_child(loop_box)
	button(controls,"全画面 ⇄",toggle_fullscreen)
	label_at(controls,credit,"国土数値情報（加工）・Natural Earth",12)
	update_view()
	if "--national" in OS.get_cmdline_user_args():
		open_national.call_deferred()
	elif "--transport" in OS.get_cmdline_user_args():
		program.select(3)
		switch_program.call_deferred(3)
	elif "--seven-stars" in OS.get_cmdline_user_args():
		program.select(1)
		switch_program.call_deferred(1)

func switch_program(index: int):
	if manager==base_program.manager:
		base_program.offset = clock.offset
	var multimodal := index==3
	var plan: Dictionary = transport.plan if multimodal else (base_program if index==0 else journeys.get_program(index-1))
	world.transport = transport if multimodal else null
	national.clear_selection()
	world.shared = transport if index in [0,3] else null
	marine.hide()
	marine.pin = ""
	marine.highlighted = 0
	mobility.visible = world.shared!=null
	world.background.queue_redraw()
	world.panel_rect = Rect2()
	line_list.visible = true
	local_button.visible = true
	corridors.visible = true
	corridors.select(0)
	departures.hide()
	manager = plan.manager
	clock.epoch = plan.epoch
	clock.earliest = plan.first
	clock.duration = plan.last
	clock.offset = plan.get("offset",plan.first)
	slider.set_block_signals(true)
	slider.min_value = plan.first
	slider.max_value = plan.last
	slider.set_block_signals(false)
	world.focus = ""
	world.schedule.hide()
	line_list.select(0)
	world.overview()
	for b in filters:
		b.visible = index in [0,3]
	dot_box.visible = index in [0,3]
	loss_box.visible = true
	world.loss_layer.visible = loss_box.button_pressed
	for child in journey_buttons.get_children():
		journey_buttons.remove_child(child)
		child.queue_free()
	if index in [1,2]:
		label_at(journey_buttons,Label.new(),"参考ダイヤ",15)
		for train in plan.trains:
			var jump = button(journey_buttons,train.name.trim_prefix("寝台特急 "),func():
				line_list.select(0)
				clock.offset = train.legs.front().start
				world.overview()
				world.focus = train.name
				play(1))
			jump.tooltip_text = train.info+"　発車時刻から再生"
		world.focus = plan.trains[0].name
	play(1)

func choose_corridor(index: int, operator_route := -1):
	world.schedule.hide()
	marine.pin = ""
	marine.highlighted = 0
	world.route_id = -1
	national.clear_selection()
	departures.visible = index>0
	if not index:
		world.overview()
		return
	departures.clear()
	# 御船印から開いた場合は指定事業者の便を優先して表示する。
	var group = corridor_groups[index] if operator_route<0 else [operator_route]
	var route = transport.routes[group[0]]
	departure_rows.clear()
	for id in group:
		for trip in transport.routes[id].trips:
			departure_rows.append([id,trip])
	if departure_rows.is_empty():
		marine.highlighted = group[0]+1 if route.kind==8 else 0
		departures.hide()
		world.focus = ""
		modes.get_child(route.kind-7).button_pressed = true
		frame_route(route,false)
		update_view()
		return
	if group.size()>1:
		departure_rows.sort_custom(func(a,b):return a[1].legs[0].start<b[1].legs[0].start)
	for row in departure_rows:
		var trip = row[1]
		var suffix = "　"+trip.info+" "+trip.model if group.size()>1 else ""
		departures.add_item(trip.get("summary",trip.legs[0].label)+suffix)
	departures.select(0)
	jump_trip(0)

func jump_trip(index: int):
	national.clear_selection()
	world.route_id = -1
	var row = departure_rows[index]
	var route = transport.routes[row[0]]
	var trip = row[1]
	marine.highlighted = row[0]+1 if route.kind==8 else 0
	modes.get_child(route.kind-7).button_pressed = true
	if trip.legs[0].start<clock.earliest or trip.legs[-1].end>clock.duration:
		clock.earliest = transport.plan.first
		clock.duration = transport.plan.last
		slider.min_value = clock.earliest
		slider.max_value = clock.duration
	clock.offset = trip.legs[0].start
	world.schedule.hide()
	world.focus = trip.name
	frame_route(route,true)
	play(1)

func frame_route(route, panel: bool):
	var box := Rect2(route.poly[0],Vector2.ZERO)
	for p in route.poly:
		box = box.expand(p)
	var span := (box.size*1.5).max(Vector2(0.035,0.035))
	world.frame_area(box.get_center(),span)
	# 右上の情報パネルに経路が隠れないよう左寄せにする。
	if panel:
		world.zoom *= 0.73
		world.center.x += 246/world.unit()
	world.refresh_map()

func fast_forward():
	speed.select(mini(speed.selected + 1, rates.size() - 1))
	play(1)

func play(sign_value):
	zero_pause = false
	if sign_value:
		direction = sign_value
		if speed.selected == 0:
			speed.select(rates.find(resume_rate))
		resume_rate = rates[speed.selected]
	clock.rate = sign_value*rates[speed.selected]
	update_view()

func _process(delta):
	if clock.rate:
		clock.advance(delta)
		elapsed += delta
		if elapsed >= 0.05 or not clock.rate:
			elapsed = 0
			update_view()

func update_view():
	dial.seconds = clock.offset + 21600
	dial.queue_redraw()
	stamp.text = "%s JST   %s" % [clock.stamp().left(10), "停止" if not clock.rate else "%+d×" % int(clock.rate)]
	slider.set_value_no_signal(clock.offset)
	world.portrait.night = not world.transport and manager!=base_program.manager and (int(dial.seconds)+18000)%86400<39600
	national.seconds = floorf(clock.offset)
	var date := clock.stamp().left(10)
	world.states = manager.active(national.seconds,date)
	world.extra_states = []
	if world.shared:
		var other = base_program.manager if world.transport else transport.plan.manager
		world.extra_states = other.active(national.seconds,date)
		world.extra_states.append_array(network.simulate(national.seconds))
		details.text = "鉄道 2022年・航空／船／バス 2026年の参考時刻を同じ時刻帯で再生　／　九州は模擬列車を含む・九州外は模擬　／　位置は推定"
		if marine.pin and world.visible_modes[8]:
			details.text = marine.pin+"　／　概略位置"
		if corridors.selected>0 and departure_rows.is_empty():
			details.text = corridors.text
	else:
		details.text = "観光・寝台列車  /  参考ダイヤ　上部の列車名で発車時刻から再生"
	if world.focus and not world.focus.begins_with("模擬・"):
		for state in world.states+world.extra_states:
			var e = state.entity
			if e.name == world.focus:
				details.text = "   |   ".join([e.name,e.info,state.status,e.certainty,e.source])
				world.queue_redraw()
				return
		world.focus = ""
	world.queue_redraw()

func open_national():
	national.region_view("全国")

func _input(event):
	if marine.visible and event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
		marine.hide()
		return
	if marine.search.has_focus():
		return
	if national.search.has_focus():
		if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
			national.drawer.hide()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			get_viewport().set_input_as_handled()
			play(0 if clock.rate else direction)
		elif event.keycode == KEY_F11:
			toggle_fullscreen()
		elif event.keycode == KEY_ESCAPE and get_window().mode == Window.MODE_FULLSCREEN:
			get_window().mode = Window.MODE_WINDOWED

func toggle_fullscreen():
	var window := get_window()
	window.mode = Window.MODE_WINDOWED if window.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
