extends SceneTree
const Data = preload("res://data_manager.gd")
const Livery = preload("res://livery.gd")
var portrait := preload("res://train_portrait.gd").new()
var samples := {}
var panel := Node2D.new()

func _initialize():
	run.call_deferred()

func run():
	var network = preload("res://rail_network.gd").new()
	for entry in network.runs:
		var v = entry.entity.vehicle
		samples[v.name+v.body] = v
	assert(samples.size()==35)
	for id in Data.fleet:
		samples[id] = Data.fleet[id]
	var journeys = preload("res://journey_manager.gd").new()
	for index in 2:
		for train in journeys.get_program(index).trains:
			samples[train.model] = train.vehicle
	for name in ["みどり11号","みどり22号"]:
		var combined = Data.formation(name).vehicle
		samples[name] = combined
		assert(Livery.car(combined,0).pattern==("orange" if name=="みどり11号" else "green"))
		assert(Livery.car(combined,0).body!=Livery.car(combined,7).body)
	var birds = Data.fleet["かわせみやませみ"]
	assert(Livery.car(birds,1).body!=birds.body)
	for op in ["甘木鉄道","平成筑豊鉄道","くま川鉄道"]:
		var example = Data.formation("普通",op)
		assert(example.title.begins_with("例 ") and example.vehicle.cars==1)
	var view := SubViewport.new()
	view.size = Vector2(2400,200*ceili(samples.size()/6.0))
	view.size *= 2
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	view.canvas_transform = Transform2D.IDENTITY.scaled(Vector2(2,2))
	view.add_child(panel)
	panel.draw.connect(draw_all)
	await process_frame
	await process_frame
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		var image := view.get_texture().get_image()
		image.shrink_x2()
		assert(image.get_pixel(1,1).b>0.4)
		assert(image.save_png("/tmp/atlas-designs.png")==OK)
	print("車両描画 PASS ",samples.size())
	quit()

func draw_all():
	var i := 0
	for key in samples:
		var origin := Vector2(i%6*400,floori(i/6.0)*200)
		var v = samples[key]
		var name: String = v.get("name",key)
		if key in ["横断","日豊4","山陽700","山陽500","山陽16","DB16","787系短"]:
			name = v.series+"　"+str(int(v.cars))+"両"
		if key=="不明":
			name = "形式不明の記号"
		if key=="みどり単独":
			name = "みどり（分離後）"
		var state := {"point":Vector2(131.0,32.8),"status":"","entity":{"info":"","name":name,"vehicle":v}}
		portrait.paint(panel,origin,state)
		panel.draw_string(ThemeDB.fallback_font,origin+Vector2(12,190),name)
		i += 1
