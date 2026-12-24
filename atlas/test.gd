extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	var app = load("res://main.tscn").instantiate()
	root.add_child(app)
	app.play(0)
	await process_frame
	await process_frame
	var map = app.world
	print("対象 ",map.states.size()," 描画 ",map.hits.size())
	assert(map.states.size()==25)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/atlas-preview.png")
	var before = map.states
	app.play(1)
	app.clock.advance(6)
	assert(app.clock.stamp()=="1900-01-02 00:00:00")
	app.play(-1)
	app.clock.advance(6)
	app.play(0)
	for i in 25:
		assert(before[i].point == map.states[i].point)
	var m = app.manager
	assert(m.active(24000,"1900-01-02")[0].point == m.active(25199,"1900-01-02")[0].point)
	assert(m.active(45000,"1900-01-02").size()==20)
	assert(m.active(18000,"1850-01-01").size()==20)
	assert(m.active(18000,"1950-01-01").size()==20)
	assert(before[20].status.ends_with("29歳"))
	assert(m.active(21600,"1900-01-02")[20].status.ends_with("30歳"))
	for k in 3:
		m.enabled[k] = false
		assert(m.active(18000,"1900-01-01").size()==[15,15,20][k])
		m.enabled[k] = true
	var click := InputEventMouseButton.new()
	click.position = map.project(before[0].point)
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	map._gui_input(click)
	click.pressed = false
	map._gui_input(click)
	assert(app.details.text.contains("星風"))
	click.button_index = MOUSE_BUTTON_WHEEL_UP
	click.pressed = true
	map._gui_input(click)
	assert(map.zoom > 1)
	click.button_index = MOUSE_BUTTON_LEFT
	map._gui_input(click)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(-40,0)
	var center = map.center
	map._gui_input(motion)
	assert(map.center != center)
	for count in [1000,10000]:
		var rows := []
		for i in count:
			var row = before[i%25].entity.duplicate(true)
			row.name = str(i)
			rows.append(row)
		var batch = load("res://entity_manager.gd").new(rows)
		var start := Time.get_ticks_usec()
		var results = batch.active(18000,"1900-01-01")
		assert(results.size()==count)
		print(count,"件 位置計算 ",Time.get_ticks_usec()-start," μs")
	print("PASS")
	quit()
