extends SceneTree

func _initialize():
	run.call_deferred()

func run():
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
	assert(app.transport.routes.filter(func(r):return r.trips.is_empty()).size()==4)
	assert(map.project(Vector2(128.4,27.04)).y<map.size.y)
	assert(kinds==[18,243,50])
	assert(app.clock.earliest==-21300 and app.clock.duration==97800)
	assert(app.transport.stamp(-5400)=="04:30")
	assert(app.clock.stamp()=="2026-12-24 09:15:00")
	for k in 3:
		var toggle = app.journey_buttons.get_child(k)
		assert(map.states.any(func(s):return s.entity.kind==k+7))
		toggle.button_pressed = false
		assert(not map.states.any(func(s):return s.entity.kind==k+7))
		toggle.button_pressed = true
	for i in range(app.transport.routes.size()+1):
		app.corridors.select(i)
		app.choose_corridor(i)
		if i and app.transport.routes[i-1].trips.is_empty():
			assert(not app.departures.visible and not map.focus)
			continue
		if i:
			var trip = app.transport.routes[i-1].trips[0]
			app.clock.offset = (trip.legs[0].start+trip.legs.back().end)/2
			app.play(0)
		await process_frame
		await process_frame
		await process_frame
		if i:
			assert(map.panel_name==map.focus and map.panel_rect.has_area())
			var hit = map.hits.filter(func(h):return h.name==map.focus)[0]
			assert(map.pick(hit.pixel).name==map.focus)
		if DisplayServer.get_name()!="headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("/tmp/atlas-transport-%d.png"%i)
	app.switch_program(0)
	assert(map.transport==null and app.clock.offset==4200)
	print("交通ダイヤ PASS ",kinds)
	quit()
