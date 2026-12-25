extends Control
const Data = preload("res://data_manager.gd")
const World = preload("res://map_controller.gd")
var clock = preload("res://simulation_clock.gd").new()
var world := World.new()
var network := preload("res://rail_network.gd").new()
var simulate_box := CheckBox.new()
var dot_box := CheckBox.new()
var line_list := OptionButton.new()
var manager
var journeys := preload("res://journey_manager.gd").new()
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
	label_at(top,Label.new(),"ATLAS   /   九州",22)
	top.add_child(dial)
	label_at(top,stamp,"",19)
	for k in [0,1,2,3,5]:
		var b := CheckButton.new()
		b.text = ["在来線特急","西九州新幹線","九州新幹線","普通列車","","山陽新幹線"][k]
		b.button_pressed = true
		b.add_theme_color_override("font_color",World.COLORS[k])
		b.add_theme_color_override("font_pressed_color",World.COLORS[k])
		b.toggled.connect(func(on):
			manager.enabled[k] = on
			update_view())
		filters.append(b)
		top.add_child(b)
	top.add_child(journey_buttons)
	world.polygons = Data.land("res://data/kyushu.json")
	for xy in demo.local:
		world.local_track.append(Vector2(xy[0],xy[1]))
	world.size_flags_vertical = SIZE_EXPAND_FILL
	var nav = bar(column)
	button(nav,"九州全線",func():
		line_list.select(0)
		world.overview())
	for key in World.AREAS:
		button(nav,key,func():
			line_list.select(0)
			world.show_prefecture(key))
	line_list.add_item("路線を選択（%d路線）" % network.lines.size())
	for line in network.lines:
		line_list.add_item(("時刻あり　" if line.timed else "模擬のみ　")+line.name)
	line_list.item_selected.connect(func(i): world.show_line(i-1))
	nav.add_child(line_list)
	simulate_box.text = "模擬運行"
	simulate_box.tooltip_text = "代表車両を使った架空の往復運行を全線に重ねる"
	simulate_box.toggled.connect(func(_on): update_view())
	nav.add_child(simulate_box)
	dot_box.text = "橙の点"
	dot_box.tooltip_text = "模擬列車に付くオレンジ色の点だけを表示・非表示"
	dot_box.button_pressed = world.show_sim_dots
	dot_box.toggled.connect(func(on):
		world.show_sim_dots = on
		world.queue_redraw())
	nav.add_child(dot_box)
	column.add_child(world)
	world.overview.call_deferred()
	world.selected.connect(func(_name): update_view())
	label_at(bar(column),details,"",16)
	clock.earliest = demo.earliest
	slider.min_value = clock.earliest
	clock.duration = demo.duration
	slider.max_value = clock.duration
	slider.value_changed.connect(func(v):
		clock.offset = v
		play(0))
	column.add_child(slider)
	button(top,"長崎本線",func():
		line_list.select(0)
		world.local_view())
	base_program = {"manager":manager,"first":clock.earliest,"last":clock.duration,"epoch":clock.epoch,"offset":clock.offset}
	var controls = bar(column)
	program.add_item("通常ダイヤ・観光列車選択")
	for plan in journeys.catalog:
		program.add_item(plan.menu)
	program.tooltip_text = "通常ダイヤと観光・寝台列車の参考ダイヤを切り替えます"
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
	if "--seven-stars" in OS.get_cmdline_user_args():
		program.select(1)
		switch_program.call_deferred(1)

func switch_program(index: int):
	if manager==base_program.manager:
		base_program.offset = clock.offset
	var plan: Dictionary = base_program if index==0 else journeys.get_program(index-1)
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
	world.preview = ""
	line_list.select(0)
	world.overview()
	for b in filters:
		b.visible = index==0
	simulate_box.visible = index==0
	dot_box.visible = index==0
	for child in journey_buttons.get_children():
		journey_buttons.remove_child(child)
		child.queue_free()
	if index:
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
	world.portrait.night = manager!=base_program.manager and (int(dial.seconds)+18000)%86400<39600
	world.states = manager.active(floorf(clock.offset),clock.stamp().left(10))
	details.text = "%d 本   •   推定位置   •   列車にホバーで詳細・路線をクリックで情報表示    /    スクロールで拡大縮小    /    ドラッグで移動" % world.states.size()
	if manager!=base_program.manager:
		details.text = "観光・寝台列車  /  参考ダイヤ　上部の列車名で発車時刻から再生"
	elif simulate_box.button_pressed:
		var simulated := network.simulate(clock.offset)
		details.text = "公表時刻 %d本　＋　模擬 %d本（代表車両で往復）" % [world.states.size(),simulated.size()]
		world.states.append_array(simulated)
	if world.focus:
		for state in world.states:
			var e = state.entity
			if e.name == world.focus:
				details.text = "   |   ".join([e.name,e.info,state.status,e.certainty,e.source])
				world.queue_redraw()
				return
		world.focus = ""
	world.queue_redraw()

func _input(event):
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
