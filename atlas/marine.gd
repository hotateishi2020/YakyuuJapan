extends PanelContainer
# 御船印の取扱状態は運航可否ではない。時刻のない航路と施設は時計を変更しない。
var members: Array = preload("res://data_manager.gd").read("res://data/marine_members.json").members
var app
var search := LineEdit.new()
var list := ItemList.new()
var count := Label.new()
var timed := CheckBox.new()
var rows := []
var pin := ""
var highlighted := 0
var show_sites := CheckBox.new()
var point := Vector2.ZERO

func setup(host):
	app = host
	host.world.marine = self
	set_anchors_preset(PRESET_LEFT_WIDE)
	offset_left = 8
	offset_right = 410
	offset_top = 8
	offset_bottom = -8
	hide()
	var side := VBoxContainer.new()
	add_child(side)
	var bar := HBoxContainer.new()
	side.add_child(bar)
	count.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.add_child(count)
	host.button(bar,"×",hide)
	search.placeholder_text = "御船印番号・船会社・港・施設名"
	search.clear_button_enabled = true
	search.text_changed.connect(filter_rows)
	side.add_child(search)
	timed.text = "時刻表から再生できる航路のみ"
	timed.toggled.connect(func(_on):filter_rows(search.text))
	side.add_child(timed)
	show_sites.text = "遊覧船の拠点・関連施設を地図に表示"
	show_sites.toggled.connect(func(_on):app.world.rails.queue_redraw())
	side.add_child(show_sites)
	list.size_flags_vertical = SIZE_EXPAND_FILL
	list.item_selected.connect(choose)
	side.add_child(list)
	host.label_at(side,Label.new(),"青緑は再生可、灰青は時刻未収録・拠点のみ",14)
	var by_operator := {}
	for i in host.transport.routes.size():
		var route = host.transport.routes[i]
		if route.kind==8:
			by_operator.get_or_add(route.operator,[]).append(i+1)
	for m in members:
		var prefix = "%03d  %s" % [int(m[0]),m[1]]
		var operator = "十島村" if int(m[0])==90 else m[1]
		var status = "御船印："+m[2]+"（運航状況とは別）"
		for i in by_operator.get(operator,[]):
			add_route(i,prefix,status)
		by_operator.erase(operator)
		for site in m[3]:
			rows.append([prefix+"　"+site[0]+"（"+site[3]+"）",0,site,status])
	for op in by_operator:
		for i in by_operator[op]:
			add_route(i,"＋  "+op,"その他の航路")
	for row in rows:
		var names = row[0]
		if row[1]:
			for trip in app.transport.routes[row[1]-1].trips:
				if not names.contains(trip.model):
					names += " "+trip.model
		row.append(names)
	filter_rows("")

func add_route(i,prefix,status):
	var route = app.transport.routes[i-1]
	var ports = "〜".join(route.stops.keys()) if route.has("stops") else route.from+"〜"+route.to
	var model = route.title.get_slice("　",1).get_slice("（",0)
	var note = "時刻未収録" if route.get("outline",false) else "運航なし"
	if route.trips:
		note = "%d便" % route.trips.size()
	rows.append([prefix+"　"+ports+"　"+note+("・"+model if model!=route.operator else ""),i,[],status])

func filter_rows(query: String):
	list.clear()
	var terms := Array(query.replace("　"," ").split(" ",false))
	for row in rows:
		var active = row[1]>0 and not app.transport.routes[row[1]-1].trips.is_empty()
		if (timed.button_pressed and not active) or not terms.all(func(t):return row[4].containsn(t)):
			continue
		var i = list.add_item(row[0])
		list.set_item_metadata(i,row)
		list.set_item_tooltip(i,row[0]+"\n"+row[3])
		list.set_item_custom_fg_color(i,Color("6de1dc") if active else Color("abc4d8"))
	count.text = "御船印 %d社・ほか  ／  %d件" % [members.size(),list.item_count]

func toggle():
	app.national.drawer.hide()
	visible = not visible
	if visible:
		search.grab_focus()
		search.select_all()

func choose(i):
	var row = list.get_item_metadata(i)
	hide()
	app.national.clear_selection()
	highlighted = 0
	app.corridors.select(app.transport.routes[row[1]-1].menu_index if row[1] else 0)
	if row[1]:
		app.choose_corridor(app.corridors.selected,row[1]-1)
		return
	app.departures.hide()
	app.modes.get_child(1).button_pressed = true
	app.world.focus = ""
	app.world.schedule.hide()
	app.world.route_id = -1
	point = Vector2(row[2][1],row[2][2])
	pin = row[0]
	app.world.frame_area(point,Vector2(0.32,0.24))
	app.update_view()

func draw_sites(world):
	if show_sites.button_pressed:
		var frame := Rect2(Vector2.ZERO,world.size)
		for row in rows:
			if row[1] or row[0]==pin:
				continue
			var site = row[2]
			var at = world.project(Vector2(site[1],site[2]))
			if frame.has_point(at):
				world.rails.draw_circle(at,4,Color("091929"))
				world.rails.draw_circle(at,2.5,Color("f4c877"))
				if world.unit()>240:
					world.add_label(row[0].substr(5),at,3)
	if pin:
		var at = world.project(point)
		world.rails.draw_circle(at,9,Color("091929"))
		world.rails.draw_circle(at,6,Color("f4c877"))
		world.add_label(pin,at,0)
