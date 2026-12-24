extends Control
const Data = preload("res://data_manager.gd")
const World = preload("res://map_controller.gd")
var clock = preload("res://simulation_clock.gd").new()
var world := World.new()
var manager
var stamp := Label.new()
var details := Label.new()
var slider := HSlider.new()
var speed := OptionButton.new()
var rates := [1,10,60,600,3600]
var elapsed := 0.0
var direction := 1

func bar(parent):
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation",14)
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
	var demo := Data.read("res://data/demo.json")
	manager = preload("res://entity_manager.gd").new(demo.entities)
	clock.epoch = Time.get_unix_time_from_datetime_string(demo.epoch)
	var column := VBoxContainer.new()
	add_child(column)
	column.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	column.add_theme_constant_override("separation",10)
	var top = bar(column)
	label_at(top,Label.new(),"ATLAS   /   時空地図",22)
	label_at(top,stamp,"",19)
	for k in 3:
		var b := CheckButton.new()
		b.text = ["列車","航空機","人物"][k]
		b.button_pressed = true
		b.add_theme_color_override("font_color",World.COLORS[k])
		b.add_theme_color_override("font_pressed_color",World.COLORS[k])
		b.toggled.connect(func(on):
			manager.enabled[k] = on
			update_view())
		top.add_child(b)
	world.polygons = Data.land()
	world.size_flags_vertical = SIZE_EXPAND_FILL
	column.add_child(world)
	world.selected.connect(func(_name): update_view())
	label_at(bar(column),details,"",16)
	slider.max_value = 86400
	slider.value_changed.connect(func(v):
		clock.offset = v
		clock.rate = 0
		update_view())
	column.add_child(slider)
	var controls = bar(column)
	button(controls,"先頭",func():
		clock.offset = 0
		play(1))
	button(controls,"◀ 逆再生",func(): play(-1))
	button(controls,"停止",func(): play(0))
	button(controls,"再生 ▶",func(): play(1))
	button(controls,"早送り",func():
		speed.select(mini(speed.selected+1,4))
		play(1))
	for rate in rates:
		speed.add_item(str(rate)+" ×")
	speed.select(3)
	speed.item_selected.connect(func(_i):
		if clock.rate: play(direction))
	controls.add_child(speed)
	label_at(controls,Label.new(),"架空データ   /   Natural Earth",13)
	update_view()

func play(sign_value):
	if sign_value:
		direction = sign_value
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
	stamp.text = "%s UTC   %s" % [clock.stamp(), "停止" if not clock.rate else "%+d×" % int(clock.rate)]
	slider.set_value_no_signal(clock.offset)
	world.states = manager.active(floorf(clock.offset),clock.stamp().left(10))
	details.text = "%d 件   •   クリックで詳細    /    スクロールで拡大縮小    /    ドラッグで移動" % world.states.size()
	if world.focus:
		for state in world.states:
			var e = state.entity
			if e.name == world.focus:
				details.text = "   |   ".join([e.name,e.info,state.status,e.certainty,e.source])
				world.queue_redraw()
				return
		world.focus = ""
	world.queue_redraw()
