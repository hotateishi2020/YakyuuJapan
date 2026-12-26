extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	test_sea_lanes()
	root.gui_disable_input = true
	var app = load("res://main.tscn").instantiate()
	root.add_child(app)
	app.play(0)
	await process_frame
	await process_frame
	app.program.select(3)
	app.switch_program(3)
	app.play(0)
	var map = app.world
	var kinds := [0,0,0]
	var names := {}
	for trip in app.transport.trips:
		assert(not names.has(trip.name),trip.name)
		names[trip.name] = true
		kinds[trip.kind-7] += 1
		var begin = trip.legs.front().start
		var end = trip.legs.back().end
		var sample = preload("res://movement_engine.gd")
		assert(end>begin and not sample.sample(trip,end,""))
		assert(sample.sample(trip,begin,"").point.distance_to(trip.shape[0])<0.0001)
		var p = sample.sample(trip,(begin+end)/2,"").point
		sample.sample(trip,end-1,"")
		assert(p.is_finite() and p==sample.sample(trip,(begin+end)/2,"").point)
	var night = app.transport.trips.filter(func(t):return t.name=="太古 23:45 博多発")[0]
	var engine = preload("res://movement_engine.gd")
	var stop = engine.sample(night,79200,"")
	assert(stop.status.contains("停泊中") and stop.point==engine.sample(night,79300,"").point)
	assert(app.transport.stamp(79200)=="翌04:00")
	assert(app.transport.routes.filter(func(r):return r.trips.is_empty() and not r.get("outline",false)).size()==4)
	assert(map.project(Vector2(128.4,27.04)).y<map.size.y)
	assert(kinds==[116,896,50])
	assert(app.clock.earliest==-21300 and app.clock.duration==211500)
	assert(app.transport.stamp(-5400)=="04:30")
	assert(app.clock.stamp()=="2026-12-24 09:15:00")
	for k in 3:
		var toggle = app.modes.get_child(k)
		assert(map.states.any(func(s):return s.entity.kind==k+7))
		toggle.button_pressed = false
		assert(not map.states.any(func(s):return s.entity.kind==k+7))
		toggle.button_pressed = true
	assert(not app.route_boxes[7].button_pressed and not map.route_visible[7])
	assert(app.route_boxes[8].button_pressed and map.route_visible[8])
	assert(map.extra_states.any(func(state):return state.entity.kind==4))
	app.route_boxes[7].button_pressed = true
	for kind in [7,8]:
		var box = app.route_boxes[kind]
		assert(box.button_pressed and map.route_visible[kind])
		box.button_pressed = false
		await process_frame
		await process_frame
		assert(not map.route_visible[kind] and map.route_visible[15-kind])
		assert(map.hits.any(func(h):return h.state.entity.kind==kind))
		box.button_pressed = true
	for port in ["大間","大阪南港","羽田空港","鹿児島港"]:
		var route = app.transport.routes.filter(func(r):return r.from==port or r.to==port)[0]
		app.frame_route(route,false)
		await process_frame
		await process_frame
		var board = map.schedule
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		var line = route.get("display",route.poly)
		for j in range(1,route.poly.size()):
			click.position = map.project(line[j].lerp(line[j-1],0.5))
			if map.pick(click.position):
				continue
			click.pressed = true
			map._gui_input(click)
			click.pressed = false
			map._gui_input(click)
			if board.visible and board.choice.text.contains(route.from) and board.choice.text.contains(route.to):
				break
			board.hide()
		assert(board.visible and board.kind==route.kind,port)
		assert(app.clock.offset==11700 and not map.focus)
		var rows = board.table.get_root().get_children()
		assert(rows.size()>=route.trips.size())
		if port=="大間":
			assert(rows.size()==4 and rows[0].get_text(1)=="06:50" and rows[0].get_text(3)=="08:20")
			assert(rows[1].get_text(0)=="函館港")
		if port=="大阪南港":
			assert(rows[0].get_text(3)=="翌05:30")
		if DisplayServer.get_name()!="headless":
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("/tmp/atlas-transport-%d.png"%(1000+["大間","大阪南港","羽田空港","鹿児島港"].find(port)))
		var toggle = app.route_boxes[route.kind]
		toggle.button_pressed = false
		assert(not board.visible and not board.candidates(click.position).any(func(g):return g.route.kind==route.kind))
		toggle.button_pressed = true
	assert(app.transport.stamp(171300)=="翌々05:35")
	var marine = app.marine
	assert(marine.members.size()==173)
	for member in marine.members:
		var prefix = "%03d  " % int(member[0])
		assert(marine.rows.any(func(r):return r[0].begins_with(prefix)),member[1])
	marine.toggle()
	marine.show_sites.button_pressed = true
	marine.timed.button_pressed = true
	assert(marine.list.item_count==98)
	marine.timed.button_pressed = false
	marine.filter_rows("東京湾フェリー")
	marine.choose(0)
	assert(app.clock.offset==11700 and not app.departures.visible and marine.highlighted>0)
	marine.toggle()
	marine.filter_rows("八甲田丸")
	assert(marine.list.item_count==1)
	var old_offset = app.clock.offset
	marine.choose(0)
	assert(marine.pin.contains("八甲田丸") and app.clock.offset==old_offset)
	marine.toggle()
	await process_frame
	await process_frame
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/atlas-transport-999.png")
	marine.show_sites.button_pressed = false
	marine.search.text = "大間"
	marine.filter_rows("大間")
	assert(marine.list.item_count==1)
	marine.choose(0)
	assert(app.departures.item_count==4 and not marine.pin)
	assert(map.focus=="大函丸 06:50 大間発")
	marine.filter_rows("大阪南港 新門司")
	assert(marine.list.item_count==1)
	marine.choose(0)
	assert(app.departures.item_count==4)
	app.jump_trip(1)
	assert(app.clock.offset==49800 and app.clock.duration>=95400)
	marine.filter_rows("くれない")
	assert(marine.list.item_count==1)
	marine.choose(0)
	assert(map.focus.contains("くれない"))
	app.jump_trip(1)
	assert(map.focus.contains("むらさき"))
	marine.filter_rows("らいらっく")
	marine.choose(0)
	assert(app.transport.stamp(app.clock.duration)=="翌々16:45")
	marine.filter_rows("")
	assert(app.corridors.item_count < app.transport.routes.size()+1)
	for i in range(app.corridors.item_count):
		app.corridors.select(i)
		app.choose_corridor(i)
		if i:
			var count := 0
			for id in app.corridor_groups[i]:
				count += app.transport.routes[id].trips.size()
			assert(count==app.departures.item_count)
		if i and app.departure_rows.is_empty():
			assert(not app.departures.visible and not map.focus)
			continue
		if i:
			var trip = app.departure_rows[0][1]
			app.clock.offset = (trip.legs[0].start+trip.legs.back().end)/2
			app.play(0)
		await process_frame
		await process_frame
		await process_frame
		if i:
			assert(map.panel_name==map.focus and map.panel_rect.has_area())
			var hit = map.hits.filter(func(h):return h.name==map.focus)[0]
			assert(map.pick(hit.pixel).name==map.focus)
		if DisplayServer.get_name()!="headless" and i in [0,55,56,57,58,62,64,79]:
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("/tmp/atlas-transport-%d.png"%i)
	app.switch_program(0)
	assert(map.transport==null and app.clock.offset==4200)
	print("交通ダイヤ PASS ",kinds)
	quit()

func test_sea_lanes():
	var lanes = preload("res://sea_lanes.gd")
	var path := PackedVector2Array([Vector2(1,0),Vector2(2,0),Vector2(3,0)])
	var a := {"kind":8,"from":"甲","to":"乙","poly":path,"trips":[],"bounds":Rect2(1,0,2,0)}
	var b := a.duplicate(true)
	b.poly.reverse()
	b.from = "丙"
	var back := b.duplicate(true)
	back.from = "乙"
	back.to = "甲"
	lanes.prepare([a,b,back])
	assert(back.draw_edges.count(1)==0 and b.draw_edges.count(1)==2)
	for scale in [100.0,1000.0]:
		lanes.layout(a,scale)
		lanes.layout(b,scale)
		lanes.layout(back,scale)
		assert(back.display[1]==a.display[1])
		assert(a.display[0]==b.display[-1] and a.display[-1]==b.display[0])
		assert(absf(a.display[1].distance_to(b.display[1])*scale-3.2)<0.01)
		var state := {"point":path[1],"entity":{"sea_reverse":true},"segment":0}
		assert(lanes.marker(a,state).is_equal_approx(a.display[1]))
